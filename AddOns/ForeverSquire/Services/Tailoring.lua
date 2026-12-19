-- ForeverSquire service: Tailoring (squire/spec/tailoring.md; ArthasForever2's Rules/Prof.lua P.bagPlan and P.bagBuy,
-- Rules/Bag.lua B.allocate, B.bagKind and B.bagSize, Rules/Bank.lua BK.bagPrices, Game/ExecItems.lua 'equip-bag' and
-- 'swap-bag': BAG-10, 11, 12, 12a, 13, 16, 17, 17a, MONEY-13b, 13c, MONEY-02c, PROF-01a, 19, 20, 20a, 21, AH-55, MAIL-03,
-- 06, 08, 30, Q-BAG-01..03, 07..11, 15, Q-UNSURE-10).
-- Bags for every character. Every playing character's four bag slots (empty, or holding a plain bag) and its reagent
-- slot are filled first from the bags the account already holds, unworn or on their way (BAG-16): a character's own bags
-- go on its own smaller slots, then each spare goes to whoever it adds the most slots to (BAG-10). For every slot still
-- smaller than the biggest plain bag the account's tailor makes, the character playing buys the best bags its spare gold
-- affords at the house or a vendor, of the sizes sold bigger than the tailor's or cheaper than making it (BAG-12a), and
-- the tailor makes the rest in a city (BAG-12, PROF-01a); reagent bags the same way, made (BAG-13). The holder mails each
-- spare to its owner; the owner puts it on with the Quick button, over a smaller bag in one press (BAG-17, 17a).
-- Read again only when bags, banks, skills, the windows, the routes, prices or gold change; never on a timer.
local _, FS = ...
local T = FS.module('Tailoring', {
    job = "Bags for every character: the tailor's biggest bag in every smaller slot, bought instead when cheaper.",
    saved = {version = 1, limit = 40000},
})
T.GENERAL = {1, 2, 3, 4}        -- Q-BAG-01: the four bag slots after the backpack
T.REAGENT = 5                   -- Q-BAG-01: Enum.BagIndex.ReagentBag where the client has it
T.CONTAINER, T.PLAIN, T.REAGENT_SUB = 1, 0, 11   -- Q-BAG-03: a plain bag is class 1 / 0, a reagent bag class 1 / 11
T.STARTER_LEVEL = 10            -- MONEY-13b: a character under level 10 is set up first
T.PACK_GOLD = 10000             -- MONEY-13e: the starter pack's gold, 1g (his pick)
T.PACK_SIZE = 12                -- MONEY-13e: its bags, 12-slot (his pick, about 65s each)
T.ENOUGH = 12                   -- BAG-12b: a plain bag counts for at most 12 slots, bag and bank bag slots (his pick)
T.UNPRICED = 50000              -- PROF-19: a part with no price counts 5g a unit (ours)
T.FIRST_MINUTES = 1e6           -- MONEY-13b: first, before every other ask but the reserve (ours: the push's rank)
T.SLOT_MINUTES = 10             -- BAG-12a: each slot a bag adds counts as 10 minutes of play saved (ours, adjustable)
T.LIVE = 3600                   -- AH-30: the house's own check is live for an hour
T.NEED_OVER, T.PART_OVER = 1.15, 5   -- AH-43, AH-43b: a part pays at most 15% over usual, and 5c a unit
T.GAP = 0.3                     -- BAG-17a: one move a step (ArthasForever2's swap gap)
T.LAND = 3                      -- Q-BAG-09: a move not landed after 3 s counts as refused
T.STEPS = 60                    -- BAG-17a: at most this many steps in one swap (ArthasForever2's)
T.SEND_WAIT = 10                -- Q-MAIL-06: a send nobody answers is let go after this many seconds

local function me() return FS.game.me() end
local function now() return FS.game.now() end
local function say(t) FS.game.say(t) end
local function idOf(item) return FS.game.itemId(item) end
local function key(item) local id = idOf(item); return id and tostring(id) or nil end
local function nameOf(item) return FS.ask('Item data', 'name', idOf(item)) or tostring(item) end
local function charOf(k) return FS.ask('Characters', 'char', k) or {} end
local function short(k) return charOf(k).name or tostring(k or ''):match('^(.-)%-') or tostring(k) end
local function money(c) return FS.ask('House prices', 'money', c) or (tostring(c) .. 'c') end
local function held(item, k) return FS.ask('Characters', 'count', idOf(item) or item, nil, k) or 0 end
local function heldIn(item, where, k) return FS.ask('Characters', 'count', idOf(item) or item, where, k) or 0 end

local plan, dirty, sentSig = nil, true, {}
local asked = {}                -- items whose info this module asked the client for (Q-ITEM-02)

----------------------------------------------------------------------------------------------------- who plays
-- The playing characters: every known one but the Resting, of his side (MAIL-30, OTHER-09); a second record of the one
-- he plays (OTHER-15: the same name under another realm) is never one of them.
function T.playing()
    local list = FS.ask('Craft routes', 'playing')
    if not list then
        list = {}
        local side = (FS.ask('Characters', 'me') or {}).side
        for k, c in pairs(FS.ask('Characters', 'all') or {}) do
            if not c.resting and (not side or not c.side or c.side == side) then list[#list + 1] = k end
        end
        table.sort(list)
    end
    local out, mine = {}, short(me())
    for _, k in ipairs(list) do
        if k == me() or short(k) ~= mine then out[#out + 1] = k end
    end
    return out
end

------------------------------------------------------------------------------------------------------ what a bag is
-- A bag item's kind (Q-BAG-03): 'plain' (class 1, subclass 0), 'reagent' (subclass 11), 'special' (herb, soul, ...);
-- nothing for anything else, or while the client cannot say. Quivers are class 11: the ammo's (BAG-11, never pooled).
local kinds = {}
function T.kindOf(item)
    local id = idOf(item)
    if not id then return nil end
    local k = kinds[id]
    if k ~= nil then return k or nil end
    local cls, sub
    local i = FS.game.itemKind and FS.game.itemKind(id)
    if i then
        cls, sub = i.class, i.sub
    else
        local it = FS.ask('Item data', 'item', id)
        if not it then asked[id] = true; return nil end            -- not loaded: asked, read again when it arrives
        cls, sub = it.classId, it.subclassId
    end
    if cls ~= T.CONTAINER then k = false
    elseif sub == T.PLAIN then k = 'plain'
    elseif sub == T.REAGENT_SUB then k = 'reagent'
    else k = 'special' end
    kinds[id] = k
    return k or nil
end

-- A bag's slots (Q-BAG-15: Forever made some bags bigger than the Classic data, a Red Linen Bag holds 8): a worn copy
-- first (its real size, saved per item), then its tooltip ("N Slot Bag", "N Slot Reagent Bag", Q-BAG-03), then the
-- guide's; never a guide size kept. Nothing when none of them knows.
local tipSize, tipMiss = {}, {}
T.TIP_RETRY = 10                -- Q-ITEM-02: a tooltip still retrieving is read again at most every 10 s (ours)
local function guideBags() return FS.ask('World', 'bags') end
function T.sizeOf(item, worn)
    local id = idOf(item)
    if not id then return nil end
    if worn and worn[id] then return worn[id] end
    local s = T:saved()
    if s.sizes and s.sizes[id] then return s.sizes[id] end
    if tipSize[id] then return tipSize[id] end
    local miss = tipMiss[id]
    if not miss or (type(miss) == 'number' and now() - miss >= T.TIP_RETRY) then
        local lines = FS.game.itemLines and FS.game.itemLines(id)
        if lines then
            tipMiss[id] = true                                      -- read: no slot line, not a bag's tooltip
            for _, l in ipairs(lines) do
                local text = tostring(l[1] or '')
                local n = text:match('^(%d+) Slot')
                if n then
                    tipSize[id], tipMiss[id] = tonumber(n), nil
                    if text:find('Reagent', 1, true) then kinds[id] = 'reagent' end      -- Q-BAG-03: that line too
                    return tipSize[id]
                end
            end
        else
            tipMiss[id] = now()                                     -- Q-ITEM-02: asked, read again when it arrives
            asked[id] = true
            FS.ask('Item data', 'item', id)
        end
    end
    local g = guideBags()
    return g and g[id] or nil
end

-- BAG-12b (12-08: "i don't think our characters need more than 12 slot bags for bags and bank"): a plain bag counts
-- for at most T.ENOUGH slots wherever a bag is judged, in the bag slots and the bank bag slots: a slot at 12 or more
-- needs nothing, and nothing bigger is bought, made or swapped in. One held still goes on over a slot under 12.
-- BAG-13a (12-08: "everyone should have a 12 slot reagent bag yes"): a reagent bag the same, in the reagent slot.
function T.counted(size, kind)
    if (kind == 'plain' or kind == 'reagent') and size then return math.min(size, T.ENOUGH) end
    return size
end
-- BAG-12b: the sizes sold, none past T.ENOUGH (a copy: bagPrices keeps its own).
function T.enoughOnly(bySize)
    local out = {}
    for size, e in pairs(bySize or {}) do if size <= T.ENOUGH then out[size] = e end end
    return out
end

------------------------------------------------------------------------------------------------------- the account
-- One read of every playing character a build: its bags, its bank (as last seen), its level. Read as Characters keeps
-- them (its 'char' answer, never changed here), so a build makes no copy of every bank on the account.
local function readAccount()
    local cx = {chars = T.playing(), bags = {}, bank = {}, level = {}}
    for _, c in ipairs(cx.chars) do
        local ch = charOf(c)
        cx.bags[c], cx.bank[c], cx.level[c] = ch.bags, ch.bank, ch.level or 0
    end
    -- Q-BAG-15: every bag worn on the account (bags and bank bags), by item id, with its real size, kept for the account
    local s = T:saved()
    s.sizes = s.sizes or {}
    cx.worn = {}
    for _, c in ipairs(cx.chars) do
        for _, part in ipairs({'bags', 'bank'}) do
            for bag, box in pairs(cx[part][c] or {}) do
                if type(bag) == 'number' and type(box) == 'table' and box.bag and (box.size or 0) > 0 then
                    local id = idOf(box.bag)
                    if id then cx.worn[id] = box.size; s.sizes[id] = box.size end
                end
            end
        end
    end
    -- Q-BAG-01: the account has a reagent slot when the client says so, or once any character's reagent bag was read
    local idx = FS.game.reagentBagSlot and FS.game.reagentBagSlot()
    if idx then s.reagentSlot = idx end
    cx.reagent = s.reagentSlot
    if not cx.reagent then
        for _, c in ipairs(cx.chars) do
            for _, box in pairs(cx.bags[c] or {}) do
                if type(box) == 'table' and box.reagent then cx.reagent = T.REAGENT end
            end
        end
    end
    return cx
end

local function usedIn(box)
    local n = 0
    for _ in pairs(type(box) == 'table' and type(box.items) == 'table' and box.items or {}) do n = n + 1 end
    return n
end
local function general(box) return type(box) == 'table' and (box.family or 0) == 0 and not box.reagent end

-- A character's bag slots a plain bag may fill: empty, or holding a plain bag (never a quiver or a profession bag,
-- Q-BAG-05), with how many things each holds (BAG-17a); its reagent slot apart (BAG-13, BAG-11). nil while its bags were
-- never read.
local function slotsOf(bags, reagent)
    if not bags then return nil end
    local plain = {}
    for _, b in ipairs(T.GENERAL) do
        local box = bags[b]
        if not box or general(box) then
            plain[#plain + 1] = {bag = b, size = box and box.size or 0, item = box and key(box.bag), used = usedIn(box)}
        end
    end
    local r = {}
    if reagent then
        local box = bags[reagent]
        r[1] = {bag = reagent, size = box and box.size or 0, item = box and key(box.bag), used = usedIn(box)}
    end
    return {plain = plain, reagent = r}
end

-- Every unworn bag a character holds: in its bags, its bank, its mailbox (his own, as last read), and on its way to it
-- (BAG-16: mailed by any of ours, or bought at the house).
local function poolOf(cx, c, pool)
    local n = 0
    local function add(item, place, bag, slot, bound)
        local kind = T.kindOf(item)
        if kind ~= 'plain' and kind ~= 'reagent' then return end
        local size = T.sizeOf(item, cx.worn)
        if not size or size <= 0 then return end
        pool[#pool + 1] = {id = c .. '|' .. place .. '|' .. tostring(bag) .. '|' .. tostring(slot), char = c, item = key(item),
                           place = place, bag = bag, slot = slot, bound = bound and true or nil, size = size, kind = kind}
    end
    for _, part in ipairs({'bags', 'bank'}) do
        for bag, box in pairs(cx[part][c] or {}) do
            if type(bag) == 'number' and type(box) == 'table' and type(box.items) == 'table' then
                for slot, e in pairs(box.items) do
                    if e.item then add(e.item, part, bag, slot, e.bound) end
                end
            end
        end
    end
    local function way(list, place)
        for _, t in ipairs(list or {}) do
            if t.item then
                for _ = 1, math.max(1, math.floor(t.count or 1)) do n = n + 1; add(t.item, place, place, n) end
            end
        end
    end
    way(FS.ask('Mail', 'transit', c), 'transit')
    way(FS.ask('Job board', 'transit', c), 'transit')
    way((T:saved().transit or {})[c], 'transit')
    if c == me() then
        way(FS.ask('Bought', 'onTheWay'), 'transit')                -- AH-48: bought at the house, on its way by mail
        for _, m in ipairs(FS.ask('Mail', 'inbox') or {}) do
            for _, it in ipairs(m.items or {}) do
                for _ = 1, math.max(1, it.count or 1) do n = n + 1; add(tostring(it.id), 'mail', 'mail', n) end
            end
        end
    end
end

------------------------------------------------------------------------------------------------------ who gets what
-- The smallest slot; of equal ones, the one holding the fewest things (BAG-17a: the least to empty).
local function smallest(list)
    local best
    for _, s in ipairs(list or {}) do
        if not best or s.size < best.size or (s.size == best.size and (s.used or 0) < (best.used or 0)) then best = s end
    end
    return best
end

-- BAG-10, BAG-16 (ArthasForever2's B.allocate), the same from every character's view:
--   1. a character's own bags (held, in its mailbox or on their way) fill its own smaller slots first, biggest bag into
--      the smallest slot (BAG-04);
--   2. each spare unbound bag, biggest first, goes to whoever it adds the most slots to: an empty slot before a smaller
--      bag, the higher level on a tie (BAG-10; then the name, ours). Only what can be mailed now: in the bags or the bank.
-- Reagent bags the same way, in the reagent slot (BAG-13; BAG-11: never pooled with plain bags). The slots read as
-- filled afterwards. The bank's own bag slots are the Bank's (BANK-18..20).
function T.allocate(cx)
    local pool = cx.pool
    table.sort(pool, function(a, b)
        if a.size ~= b.size then return a.size > b.size end
        return a.id < b.id
    end)
    local own, give = {}, {}
    local function wear(p)
        local s = cx.slots[p.char] and smallest(cx.slots[p.char][p.kind])
        if s and s.size < T.counted(p.size, p.kind) then                    -- BAG-12b
            own[#own + 1] = {p = p, char = p.char, bag = s.bag, over = s.size, overItem = s.item, overUsed = s.used or 0,
                             size = p.size}
            p.own = true
            s.size, s.item, s.used, s.filled = p.size, p.item, 0, true
        end
    end
    -- MONEY-13e: a new character's own bags (held, or on their way to it) go on first; then bags of the pack's size the
    -- account holds (bought for it at the house, or a spare) fill its slots under cx.packBelow, the smallest such bag
    -- first, before any holder's own (BAG-10's own-first would keep them). The one playing counts its house mail too;
    -- what is not in the bags or the bank yet is kept for it, mailed once it is.
    local pack, isPack = cx.pack or {}, {}
    for _, c in ipairs(pack) do isPack[c] = true end
    for _, p in ipairs(pool) do if isPack[p.char] then wear(p) end end
    for _, c in ipairs(pack) do
        for i = #pool, 1, -1 do
            local s = smallest(cx.slots[c] and cx.slots[c].plain)
            if not s or s.size >= (cx.packBelow or T.PACK_SIZE) then break end
            local p = pool[i]
            local held = p.place == 'bags' or p.place == 'bank'
            local here = held or (p.char == me() and (p.place == 'mail' or p.place == 'transit'))
            if p.kind == 'plain' and p.size >= T.PACK_SIZE and here and not p.own and not p.pack and not p.bound
                    and not isPack[p.char] then
                p.pack = c
                if held then
                    give[#give + 1] = {p = p, from = p.char, to = c, over = s.size, size = p.size,
                                       gain = T.counted(p.size, 'plain') - s.size,
                                       pack = true}
                    p.given = c
                end
                s.size, s.item = p.size, p.item
            end
        end
    end
    for _, p in ipairs(pool) do if not isPack[p.char] and not p.pack then wear(p) end end
    for _, p in ipairs(pool) do
        if not p.own and not p.pack and not p.bound and (p.place == 'bags' or p.place == 'bank') then
            local best, bestGain, bestSlot
            for _, c in ipairs(cx.chars) do
                local s = c ~= p.char and cx.slots[c] and smallest(cx.slots[c][p.kind])
                local gain = s and (T.counted(p.size, p.kind) - s.size) or 0      -- BAG-12b
                if gain > 0 then
                    local lc, lb = cx.level[c] or 0, best and (cx.level[best] or 0) or 0
                    if not best or gain > bestGain or (gain == bestGain and (lc > lb or (lc == lb and c < best))) then
                        best, bestGain, bestSlot = c, gain, s
                    end
                end
            end
            if best then
                give[#give + 1] = {p = p, from = p.char, to = best, over = bestSlot.size, size = p.size, gain = bestGain}
                p.given = best
                bestSlot.size, bestSlot.item = p.size, p.item
            end
        end
    end
    -- BAG-10a (12-15, "why are we holding onto all the scrolls and extra bags?": Sparkwright, Ashgrove, Idlewood and Bumblewit held
    -- eleven 10-slot bags in their banks, each kept by BAG-14 for the same two 8-slot bank bags of Farstride's, none ever
    -- mailed): a spare plain bag no bag slot took goes to a bank bag slot it adds to (every bag slot holds as much by then,
    -- BANK-20): its holder's own first (put in at its bank: Bags' own plan, BAG-17, BANK-18a), else whoever it adds the most
    -- to (an empty slot before a smaller bag, the higher level on a tie), each slot filled once (BAG-16: one on its way
    -- fills it too). The one playing's go first, so what it holds goes now. What no slot takes is given up (it sells).
    local banks, playing, rest = cx.bankSlots or {}, me(), {}
    for _, p in ipairs(pool) do
        if p.kind == 'plain' and not p.own and not p.pack and not p.given then rest[#rest + 1] = p end
    end
    table.sort(rest, function(a, b)
        if a.size ~= b.size then return a.size > b.size end
        if (a.char == playing) ~= (b.char == playing) then return a.char == playing end
        return a.id < b.id
    end)
    for _, p in ipairs(rest) do                     -- every holder's own first, one on its way to it included (BAG-16)
        local mine = smallest(banks[p.char])
        if mine and mine.size < T.counted(p.size, 'plain') then
            p.bankOwn = true
            mine.size, mine.item = p.size, p.item
        end
    end
    for _, p in ipairs(rest) do
        local n = T.counted(p.size, 'plain')
        if not p.bankOwn and not p.bound and (p.place == 'bags' or p.place == 'bank') then
            local best, bestGain, bestSlot
            for _, c in ipairs(cx.chars) do
                local s = c ~= p.char and smallest(banks[c])
                local gain = s and (n - s.size) or 0
                if gain > 0 then
                    local lc, lb = cx.level[c] or 0, best and (cx.level[best] or 0) or 0
                    if not best or gain > bestGain or (gain == bestGain and (lc > lb or (lc == lb and c < best))) then
                        best, bestGain, bestSlot = c, gain, s
                    end
                end
            end
            if best then
                give[#give + 1] = {p = p, from = p.char, to = best, over = bestSlot.size, size = p.size, gain = bestGain,
                                   bank = true}
                p.given = best
                bestSlot.size, bestSlot.item = p.size, p.item
            end
        end
    end
    return own, give
end

-------------------------------------------------------------------------------------------------------- what it costs
-- PROF-60b, PROF-20: a vendor's unit price (unlimited, not behind a reputation); the house's on the offer a buy would be
-- made on (PROF-62c, as Craft routes reads it: its own check within the hour at a part's price, else the usual price of
-- what sells there every day); the cheaper, a vendor first at the same price.
local function vendorUnit(item)
    local v = FS.ask('World', 'vendorPrice', key(item))
    if not v or not v.unit or v.unit <= 0 then return nil end
    if v.faction and (v.rank or 0) > 3 then return nil end
    return v.unit
end
local function houseUnit(item)
    local k = key(item)
    local u = FS.ask('House prices', 'usual', k)
    local c = FS.ask('House checks', 'check', k, T.LIVE)
    if c then
        local limit = u and (u * T.NEED_OVER + T.PART_OVER) or nil
        if c.low and (not limit or c.low <= limit) then return c.low end
        return nil
    end
    if u and (FS.ask('House prices', 'perDay', k) or 0) >= 1 then return u end
    return nil
end
local function buyPrice(item)
    local v, h = vendorUnit(item), houseUnit(item)
    if v and (not h or v <= h) then return v, 'vendor' end
    if h then return h, 'house' end
    return nil
end

-- A character's learned recipes of a profession: its window's own read in ForeverSquire, else ArthasForever2's carried
-- list of what it learned, with Forever's recipe list for each (its product, parts and how many a craft makes), as Craft
-- routes reads them. {[spell] = {name, item, learned, reagents = {{item, count}}, qty}}; nothing when neither knows.
local carriedMemo = {}
local function recipesOf(c, prof)
    local book = FS.ask('Professions', 'book', prof, c)
    if type(book) == 'table' then return book end
    local list = FS.ask('Craft routes', 'carriedRecipes', c, prof)
    if not list then return nil end
    local k = c .. '|' .. prof
    local m = carriedMemo[k]
    if m and m.src == list then return m.book end
    local out = {}
    for spell in pairs(list) do
        local fr = FS.ask('Recipe data', 'recipe', tonumber(spell))
        if fr and fr.i and tonumber(spell) then
            local parts = {}
            for _, g in ipairs(fr.r or {}) do parts[#parts + 1] = {item = tostring(g[1]), count = g[2] or 1} end
            out[tonumber(spell)] = {name = fr.n, item = tostring(fr.i), learned = true, reagents = parts,
                                    qty = (fr.c or 1) > 1 and fr.c or nil, carried = true}
        end
    end
    carriedMemo[k] = {src = list, book = out}
    return out
end

-- A character's learned recipe that makes an item, from any of its windows read (else its carried Tailoring): spell,
-- entry, profession.
-- OTHER-11i (12-01, the vendor counter's longest step: every item asked walked every recipe of every book of his): an
-- index by item a character, made again when a profession window is read
local recipeIdx = {}
T:listen('Professions.read', function() recipeIdx = {} end)
local function indexBook(book, map, prof)
    for spell, r in pairs(type(book) == 'table' and book or {}) do
        if type(spell) == 'number' and type(r) == 'table' and r.learned and r.item and type(r.reagents) == 'table'
                and #r.reagents > 0 then
            local k = key(r.item)
            if k and not map[k] then map[k] = {spell, r, prof} end
        end
    end
end
local function recipeFor(c, item)
    local want = key(item)
    local books = FS.ask('Professions', 'books', c)
    local idx = recipeIdx[c or '']
    if not idx or idx.books ~= (books or false) then
        idx = {books = books or false, map = {}}
        for prof, book in pairs(books or {}) do indexBook(book, idx.map, prof) end
        if not (books and books.Tailoring) then indexBook(recipesOf(c, 'Tailoring'), idx.map, 'Tailoring') end
        recipeIdx[c or ''] = idx
    end
    local hit = want and idx.map[want]
    if hit then return hit[1], hit[2], hit[3] end
end

-- PROF-20: one more of a part, the cheapest way: bought, or made by this character from bought parts (PROF-19: a part
-- with no price at 5g).
local function unitCost(c, item)
    local p = buyPrice(item)
    local _, r = recipeFor(c, item)
    if r then
        local sum = 0
        for _, g in ipairs(r.reagents) do sum = sum + (buyPrice(g.item) or T.UNPRICED) * (g.count or 1) end
        sum = sum / math.max(1, r.qty or 1)
        if not p or sum < p then p = sum end
    end
    return p or T.UNPRICED
end
-- PROF-15 (memory, gear-before-craft-leveling): a held part counts at what it would fetch, never more than buying it.
local function heldWorth(item)
    local w = FS.ask('House prices', 'worth', key(item), 1) or 0
    local b = buyPrice(item)
    if b and b < w then w = b end
    return w
end
-- One craft at full price (ArthasForever2's P.cost): held parts at their worth, the rest the cheapest way.
function T.costOf(c, r)
    local total = 0
    for _, g in ipairs(r.reagents or {}) do
        local need = g.count or 1
        local have = math.min(held(g.item, c), need)
        total = total + have * heldWorth(g.item) + (need - have) * unitCost(c, g.item)
    end
    return math.floor(total + 0.5)
end

-- BAG-11 (ArthasForever2's BK.bagPrices): the plain bags the account knows (worn, held, or in the guide, so a bigger
-- one only the house sells is weighed too), the cheapest of each size: a vendor's price or the house's usual. AH-55: a
-- bag the house had none of this visit is no house buy. Kept until a price, a vendor or the visit changes, or a bag the
-- account had not held turns up.
-- BAG-13a: the reagent bags the same (worn, held, or made by a Tailoring or Leatherworking recipe: Forever's own, the
-- guide has none); a recipe's product counts once the game's instant answer says it is a reagent bag (no item asked
-- for), its slots from the game (Q-BAG-15).
local prices = {dirty = true, kinds = {}}
local recipeBags
local function reagentRecipeBags()
    if recipeBags then return recipeBags end
    local out = {}
    for _, prof in ipairs({'Tailoring', 'Leatherworking'}) do
        for _, r in pairs(FS.ask('Recipe data', 'recipes', prof) or {}) do
            local id = type(r) == 'table' and tonumber(r.i)
            local k = id and FS.game.itemKind and FS.game.itemKind(id)
            if k and k.class == T.CONTAINER and k.sub == T.REAGENT_SUB then out[#out + 1] = id end
        end
    end
    if FS.ask('Recipe data', 'stamp') then recipeBags = out end                     -- read again until the data is in
    return out
end
function T.bagPrices(cx, want)
    want = want or 'plain'
    local items, n = {}, 0
    local function add(id) if id and not items[id] then items[id] = true; n = n + 1 end end
    for id in pairs(cx.worn) do add(id) end
    for _, p in ipairs(cx.pool) do if p.kind == want then add(tonumber(p.item)) end end
    local guide = want == 'plain' and guideBags() or {}
    for id in pairs(guide) do add(tonumber(id)) end
    if want == 'reagent' then for _, id in ipairs(reagentRecipeBags()) do add(id) end end
    if prices.dirty then prices.kinds, prices.dirty = {}, false end
    local m = prices.kinds[want]
    if m and m.n == n then return m.out end
    local bySize = {}
    for id in pairs(items) do
        local kind = T.kindOf(id)
        if kind == nil and guide[id] then kind = 'plain' end              -- a guide bag the client does not know yet
        if kind == want then
            local size = T.sizeOf(id, cx.worn)
            local v = vendorUnit(id)
            local h = FS.ask('House prices', 'usual', tostring(id))
            if h and FS.ask('Buying', 'passed', tostring(id)) then h = nil end       -- AH-55
            local price, how
            if v and (not h or v <= h) then price, how = v, 'vendor' elseif h then price, how = h, 'house' end
            if size and size > 0 and price and price > 0 then
                local cur = bySize[size]
                if not cur or price < cur.price or (price == cur.price and id < cur.id) then
                    bySize[size] = {size = size, item = tostring(id), id = id, price = price, how = how}
                end
            end
        end
    end
    prices.kinds[want] = {n = n, out = bySize, items = items}
    return bySize
end

-- BAG-12a (ArthasForever2's P.bagBuy): of the sizes sold (bigger than the tailor's own, or cheaper than making it), the
-- one that adds the most slots for the gold, the bigger on a tie, filling the smallest slots first. opts: only (a
-- character filter), empty (only empty slots: MONEY-13c), skip (slots already bought for), spent (gold already spent),
-- kind ('plain', else 'reagent': BAG-13a).
-- OTHER-11am (12-14, his Stormwind vendor: each coin a sale brought made the whole bag plan again, 46-80 ms a sale in
-- his game): the plan reads the gold only for what it affords, so it keeps the band of gold within which every choice it
-- made on the gold stands (each comparison and each "how many for the gold" narrows it); a coin that leaves the gold
-- inside the band changes nothing, and no plan is made again for it. `g` is the gold read; `v` it less what was set aside.
local function goldLess(band, g, v, x)                    -- v < x
    if band then
        local off = g - v
        if v < x then band.hi = math.min(band.hi, x + off) else band.lo = math.max(band.lo, x + off) end
    end
    return v < x
end
local function goldUnits(band, g, v, unit)               -- math.floor(math.max(0, v) / unit)
    local a = math.floor(math.max(0, v) / unit)
    if band and unit > 0 then
        local off = g - v
        if a > 0 then band.lo = math.max(band.lo, off + a * unit) end
        band.hi = math.min(band.hi, off + (a + 1) * unit)
    end
    return a
end
T.goldLess, T.goldUnits = goldLess, goldUnits
local function pickBuy(cx, sold, best, each, gold, opts)
    local list = {}
    for _, c in ipairs(cx.chars) do
        if not opts.only or opts.only(c) then
            for _, s in ipairs((cx.slots[c] or {})[opts.kind or 'plain'] or {}) do
                if not (opts.skip and opts.skip[s]) and not (opts.empty and (s.size or 0) > 0) then
                    list[#list + 1] = {s = s, char = c}
                end
            end
        end
    end
    table.sort(list, function(x, y)
        if x.s.size ~= y.s.size then return x.s.size < y.s.size end
        if x.char ~= y.char then return x.char < y.char end
        return x.s.bag < y.s.bag
    end)
    local g0 = gold or 0
    gold = g0 - (opts.spent or 0)
    local sizes = {}
    for size in pairs(sold) do sizes[#sizes + 1] = size end
    table.sort(sizes)
    local pick
    for _, size in ipairs(sizes) do
        local p = sold[size]
        if not best or size > best.size or not each or p.price < each then
            local afford = goldUnits(opts.band, g0, gold, p.price)                    -- OTHER-11am
            local k, gain, covered, whom = 0, 0, {}, {}
            for _, e in ipairs(list) do
                if k >= afford or e.s.size >= size then break end
                k, gain = k + 1, gain + (size - e.s.size)
                covered[e.s] = true
                whom[e.char] = (whom[e.char] or 0) + 1
            end
            if k > 0 and (not pick or gain > pick.gain or (gain == pick.gain and size > pick.size)) then
                pick = {p = p, k = k, size = size, gain = gain, covered = covered, whom = whom}
            end
        end
    end
    return pick
end

-- MONEY-13e: the pack's bag: of the sizes sold at 12 slots or more (bigger than the tailor's, or cheaper than making it,
-- as BAG-12a), the cheapest, the bigger at the same price. Nothing when none is sold now: the slots go back to BAG-12a and
-- MONEY-13b.
function T.packBag(sold, best, each)
    local pick
    for size, e in pairs(sold or {}) do
        if size >= T.PACK_SIZE and (not best or size > best.size or not each or e.price < each) then
            if not pick or e.price < pick.price or (e.price == pick.price and size > pick.size) then pick = e end
        end
    end
    return pick
end

-- MONEY-13e: the characters whose starter pack may still be due: playing (not Resting, his side), under level 10, its
-- bags read, not the one playing (another of ours gives it); the lowest level first, then the name. Its gold goes once
-- (kept for the account), its bags while a slot of it is under the pack's line.
local function packsSent() local s = T:saved(); s.packs = s.packs or {}; return s.packs end
function T.packChars(cx)
    local out = {}
    for _, c in ipairs(cx.chars) do
        if c ~= me() and (cx.level[c] or 0) < T.STARTER_LEVEL and cx.slots[c] then out[#out + 1] = c end
    end
    table.sort(out, function(a, b)
        local la, lb = cx.level[a] or 0, cx.level[b] or 0
        if la ~= lb then return la < lb end
        return a < b
    end)
    return out
end

-- 'you' for the character playing, else its name, with how many: "Corwin Tidwell 3, you".
local function names(whom)
    local list = {}
    for c, n in pairs(whom) do list[#list + 1] = {c = c, n = n} end
    table.sort(list, function(a, b) return a.c < b.c end)
    local out = {}
    for _, e in ipairs(list) do
        out[#out + 1] = ((e.c == me()) and 'you' or short(e.c)) .. (e.n > 1 and (' ' .. e.n) or '')
    end
    return table.concat(out, ', ')
end

------------------------------------------------------------------------------------------------------- the tailor
-- The tools of a recipe are held by the character (anywhere: the bank's is taken out, PROF-52).
local function toolsHeld(c, r)
    for _, t in ipairs(r.tools or {}) do if held(t, c) <= 0 then return false end end
    return true
end
-- BAG-12, BAG-13: the biggest bag of a kind the account's tailor makes: a learned Tailoring recipe (his window's own
-- read, else what ArthasForever2 read of it; never assumed) whose product is that kind of bag; of the same size,
-- Tailoring's leveler first, then the name. None bigger than 12 slots (BAG-12b; a reagent bag too, BAG-13a).
function T.tailor(cx, kind)
    local lead = FS.ask('Craft routes', 'leveler', 'Tailoring')
    local best
    for _, c in ipairs(cx.chars) do
        local book = recipesOf(c, 'Tailoring')
        for spell, r in pairs(type(book) == 'table' and book or {}) do
            if type(spell) == 'number' and type(r) == 'table' and r.learned and r.item and type(r.reagents) == 'table'
                    and #r.reagents > 0 and T.kindOf(r.item) == kind and toolsHeld(c, r) then
                local size = T.sizeOf(r.item, cx.worn)
                local rank = (c == lead) and 0 or 1
                if size and size <= T.ENOUGH                                     -- BAG-12b, BAG-13a
                        and (not best or size > best.size or (size == best.size and (rank < best.rank
                        or (rank == best.rank and (c < best.char or (c == best.char and spell < best.spell)))))) then
                    best = {char = c, spell = spell, r = r, size = size, rank = rank, item = key(r.item)}
                end
            end
        end
    end
    return best
end

-- MONEY-02c (11-21, the 150 push: "everything goes on hold"; "3. pause their crafting"): while the push runs (Crafting
-- Mode, squire/spec/crafting.md) no bag is made for anyone; buys, letters and putting bags on go on.
-- 11-29: Crafting Mode is account-wide and its push picks itself; bag crafts wait while it is on (his pick: keep them
-- waiting), whoever the push is (edited by the crafting worker).
local function pushRuns()
    if FS.ask('Crafting', 'on') ~= true then return nil end
    local cr = FS.ask('Crafting', 'crafter')
    return "the legacy push: " .. (cr and (short(cr) .. "'s crafts") or "Crafting Mode's push") .. ' come first (MONEY-02c)'
end

-- PROF-20, PROF-20a: what the tailor's bag crafts take, and the parts it makes itself one level down (a bolt from its
-- cloth), each only as far as the bags it is for can be made this visit: the bag's other parts held or sold by a vendor.
local function partsOf(c, jobs)
    local need, order, subs = {}, {}, {}
    local function want(item, n, why)
        local k = key(item)
        if not need[k] then need[k] = {n = 0, why = why}; order[#order + 1] = k end
        need[k].n = need[k].n + n
    end
    for _, j in ipairs(jobs) do
        for _, g in ipairs(j.r.reagents) do want(g.item, j.n * (g.count or 1), j.why) end
    end
    for _, j in ipairs(jobs) do
        for _, g in ipairs(j.r.reagents) do
            local k = key(g.item)
            local short = need[k].n - held(k, c)
            if short > 0 and not vendorUnit(k) and not need[k].sub then
                local spell, r, prof = recipeFor(c, k)
                if r then
                    need[k].sub = true                                    -- made, never bought (PROF-20)
                    local possible = j.n                                  -- PROF-20a: as far as the bags can be made
                    for _, o in ipairs(j.r.reagents) do
                        if key(o.item) ~= k and not vendorUnit(o.item) then
                            possible = math.min(possible, math.floor(held(o.item, c) / math.max(1, o.count or 1)))
                        end
                    end
                    local q = math.max(1, r.qty or 1)
                    local crafts = math.ceil(math.max(0, possible * (g.count or 1) - held(k, c)) / q)
                    if crafts > 0 then
                        subs[#subs + 1] = {key = 'part:' .. k, item = k, spell = spell, prof = prof, count = crafts,
                                           why = string.format('%d %s for %s', crafts * q, nameOf(k), j.why)}
                        for _, g2 in ipairs(r.reagents) do want(g2.item, crafts * (g2.count or 1), j.why) end
                    end
                end
            end
        end
    end
    return need, order, subs
end

---------------------------------------------------------------------------------------------------------- the plan
-- {own = {{p, char, bag, over, overItem, overUsed, size}}, give = {{p, from, to, over, size, gain}}, buys = {item =
-- {item, count, size, price, how, minutes, why, maxUnit, gain}}, crafts = {[char] = {requests}}, parts = {need, order,
-- tailor}, best = {plain, reagent}, each = {plain, reagent}, made = {plain, reagent}, paused}.
function T.build()
    local cx = readAccount()
    cx.slots, cx.pool = {}, {}
    for _, c in ipairs(cx.chars) do cx.slots[c] = slotsOf(cx.bags[c], cx.reagent) end
    for _, c in ipairs(cx.chars) do poolOf(cx, c, cx.pool) end
    -- BAG-10a: each bank's bag slots as last seen (the Bank's read), a copy the allocation fills
    cx.bankSlots = {}
    for _, c in ipairs(cx.chars) do
        local list = FS.ask('Bank', 'bagSlots', c)
        if type(list) == 'table' then
            local copy = {}
            for _, s in ipairs(list) do copy[#copy + 1] = {bag = s.bag, size = s.size or 0, item = s.item, used = s.used} end
            cx.bankSlots[c] = copy
        end
    end
    -- MONEY-13e: the starter packs: a slot under the tailor's own bag (or the pack's size, without a tailor) is the pack's;
    -- a bag he wears from the tailor stays (MONEY-13c)
    local bestPlain = T.tailor(cx, 'plain')
    cx.pack = T.packChars(cx)
    cx.packBelow = bestPlain and math.min(T.PACK_SIZE, bestPlain.size) or T.PACK_SIZE
    local own, give = T.allocate(cx)
    local p = {own = own, give = give, buys = {}, buyList = {}, crafts = {}, best = {}, each = {}, made = {}, cx = cx,
               paused = pushRuns(), packs = {}, goldBand = {lo = -math.huge, hi = math.huge}}      -- OTHER-11am
    local band = p.goldBand
    local sent = packsSent()
    for _, c in ipairs(cx.pack) do
        local slots = {}
        for _, s in ipairs(cx.slots[c].plain or {}) do if s.size < cx.packBelow then slots[#slots + 1] = s end end
        table.sort(slots, function(a, b) if a.size ~= b.size then return a.size < b.size end return a.bag < b.bag end)
        local coming = 0
        for _, x in ipairs(cx.pool) do
            if x.pack == c and x.place ~= 'bags' and x.place ~= 'bank' then coming = coming + 1 end
        end
        p.packs[#p.packs + 1] = {char = c, slots = slots, gold = (sent[c] and sent[c].gold) and 0 or T.PACK_GOLD,
                                 bags = 0, coming = coming}
    end
    local buyer
    for _, c in ipairs(cx.chars) do if c == me() then buyer = c end end               -- BAG-12a: the one playing
    local function addBuy(pick, first, kind)
        local it = pick.p.item
        local b = p.buys[it]
        if not b then
            b = {item = it, id = pick.p.id, count = 0, size = pick.size, price = pick.p.price, how = pick.p.how, gain = 0,
                 minutes = 0, whom = {}, firstWhom = {}, restWhom = {}, packWhom = {}, kind = kind or 'plain'}
            p.buys[it] = b
            p.buyList[#p.buyList + 1] = b
        end
        b.count, b.gain = b.count + pick.k, b.gain + pick.gain
        for c, n in pairs(pick.whom) do
            b.whom[c] = (b.whom[c] or 0) + n
            local w = (first == 'pack' and b.packWhom) or (first and b.firstWhom) or b.restWhom      -- MONEY-13e
            w[c] = (w[c] or 0) + n
        end
        b.minutes = math.max(b.minutes, first and T.FIRST_MINUTES or (T.SLOT_MINUTES * b.gain))
        b.first = b.first or (first and true) or nil
        local onward = ''                                           -- BAG-10: mailed on to whoever is not the buyer
        for c in pairs(b.whom) do if c ~= me() then onward = ' (mailed on)' end end
        local segs = {}
        if next(b.packWhom) then
            segs[#segs + 1] = string.format('The starter pack: %d-slot bags for %s%s (MONEY-13e)', b.size, names(b.packWhom),
                onward)
        end
        if next(b.firstWhom) then
            segs[#segs + 1] = string.format('Setting up %s first: %d-slot bags, the best we can afford%s (MONEY-13b)',
                names(b.firstWhom), b.size, onward)
        end
        if next(b.restWhom) then
            if #segs == 0 then
                segs[1] = b.kind == 'reagent'
                    and string.format('The best reagent bags we can afford: %d-slot, for %s%s (BAG-13a)', b.size, names(b.whom),
                        onward)
                    or string.format('The best bags we can afford: %d-slot, for %s%s (BAG-12a)', b.size, names(b.whom), onward)
            else
                segs[#segs + 1] = 'for ' .. names(b.restWhom) .. ' (BAG-12a)'
            end
        end
        b.why = table.concat(segs, '; and ')
    end
    for _, kind in ipairs({'plain', 'reagent'}) do
        local best = kind == 'plain' and bestPlain or T.tailor(cx, kind)
        p.best[kind] = best
        local each = best and T.costOf(best.char, best.r) or nil
        p.each[kind] = each
        local covered = {}
        if kind == 'plain' and buyer then
            local sold = T.enoughOnly(T.bagPrices(cx))                       -- BAG-12b
            p.prices = sold
            local gold = FS.ask('Gold', 'spendable') or FS.game.money()
            -- MONEY-13e (12-03: "we need to give each new character a starter pack of gold and really nice bags."): each
            -- new character's pack before anything else, the lowest level first: its 1g, then a 12-slot bag for each of its
            -- smaller slots, with the stamps; the first pack the gold does not cover stops the rest. Its slots wait for it
            -- (no smaller bag bought or made for them) while a pack bag is sold.
            local left, spent = gold, 0
            local bag = T.packBag(sold, best, each)
            p.packBag = bag
            for _, pk in ipairs(p.packs) do
                if pk.gold > 0 then
                    if goldLess(band, gold, left, pk.gold + FS.game.STAMP) then pk.short = true; break end
                    left = left - pk.gold - FS.game.STAMP
                    pk.funded = true
                end
                if bag and #pk.slots > 0 then
                    local unit = bag.price + FS.game.STAMP
                    local k = math.min(#pk.slots, goldUnits(band, gold, left, unit))
                    if k > 0 then
                        local gain, cov = 0, {}
                        for i = 1, k do gain = gain + (bag.size - pk.slots[i].size); cov[pk.slots[i]] = true end
                        addBuy({p = bag, k = k, size = bag.size, gain = gain, covered = cov, whom = {[pk.char] = k}}, 'pack')
                        left = left - k * unit
                        spent = spent + k * bag.price
                        pk.bags = k
                    end
                    if k < #pk.slots then pk.short = true; break end
                end
            end
            for _, pk in ipairs(p.packs) do
                spent = spent + (pk.funded and pk.gold or 0)
                if bag then for _, s in ipairs(pk.slots) do covered[s] = true end end
            end
            -- MONEY-13b, 13c: a character under level 10 first, its empty slots only
            local first = pickBuy(cx, sold, best, each, gold, {empty = true, skip = covered, spent = spent, band = band, only = function(c)
                return (cx.level[c] or 0) < T.STARTER_LEVEL
            end})
            if first then
                addBuy(first, true)
                for s in pairs(first.covered) do covered[s] = true end
                spent = spent + first.k * first.p.price
            end
            local pick = pickBuy(cx, sold, best, each, gold, {skip = covered, spent = spent, band = band})
            if pick then
                addBuy(pick, false)
                for s in pairs(pick.covered) do covered[s] = true end
            end
            -- PROF-21: a bag no bigger than the tailor's is bought only while it is cheaper than making it
            for _, b in ipairs(p.buyList) do
                if b.kind == 'plain' and best and each and b.size <= best.size then b.maxUnit = math.max(1, each - 1) end
            end
        elseif kind == 'reagent' and buyer then
            -- BAG-13a (12-08: "everyone should have a 12 slot reagent bag yes"): reagent bags from the house too, as BAG-12a's
            -- plain ones: of the sizes sold, none past 12 (bigger than the tailor's own, or cheaper than making it), the
            -- one that adds the most reagent slots for the gold the plain bags left, mailed on by BAG-10 (PROF-21 the same)
            local sold = T.enoughOnly(T.bagPrices(cx, 'reagent'))
            p.reagentPrices = sold
            local gold = FS.ask('Gold', 'spendable') or FS.game.money()
            local spent = 0
            for _, pk in ipairs(p.packs) do if pk.funded then spent = spent + (pk.gold or 0) end end
            for _, b in ipairs(p.buyList) do spent = spent + b.count * b.price end
            -- BAG-13b (12-09, "why are you having me buy 6 slot reagent bags when there are much bigger reagent bags?":
            -- Linen Reagent Bags, 6 slots at 4s, bought over the Mageweave Reagent Bag, 12 slots at 2g 34s): only the
            -- biggest sold (12 slots, BAG-13a's), never a smaller one for being cheaper a slot; none while the gold is short
            local top, big = {}, nil
            for size in pairs(sold) do if not big or size > big then big = size end end
            if big then top[big] = sold[big] end
            local pick = pickBuy(cx, top, best, each, gold, {kind = 'reagent', spent = spent, band = band})
            if pick then
                addBuy(pick, false, 'reagent')
                for s in pairs(pick.covered) do covered[s] = true end
                local b = p.buys[pick.p.item]
                if best and each and b.size <= best.size then b.maxUnit = math.max(1, each - 1) end
            end
        end
        -- BAG-12: the tailor makes its biggest bag for every slot still smaller (BAG-13: reagent slots the same way)
        if best then
            local made, gain, whom = 0, 0, {}
            for _, c in ipairs(cx.chars) do
                for _, s in ipairs((cx.slots[c] or {})[kind] or {}) do
                    if s.size < best.size and not covered[s] then
                        made, gain = made + 1, gain + (best.size - s.size)
                        whom[c] = (whom[c] or 0) + 1
                    end
                end
            end
            if made > 0 then
                local why = string.format('%d-slot %s for %s (%s)', best.size, kind == 'reagent' and 'reagent bags' or 'bags',
                    names(whom), kind == 'reagent' and 'BAG-13' or 'BAG-12')
                p.made[kind] = {n = made, gain = gain, whom = whom, why = why, best = best}
            end
        end
    end
    -- the tailor's crafts and their parts, unless the push runs (MONEY-02c)
    local jobs = {}
    for _, kind in ipairs({'plain', 'reagent'}) do
        local m = p.made[kind]
        if m and not p.paused then
            local c = m.best.char
            p.crafts[c] = p.crafts[c] or {}
            table.insert(p.crafts[c], {key = 'bag:' .. kind, item = m.best.item, spell = m.best.spell, prof = 'Tailoring',
                                       count = m.n, urgency = 'soon', why = m.why})
            jobs[c] = jobs[c] or {}
            table.insert(jobs[c], {r = m.best.r, n = m.n, why = m.why, gain = m.gain})
        end
    end
    p.parts = {}
    for c, list in pairs(jobs) do
        local need, order, subs = partsOf(c, list)
        local gain = 0
        for _, j in ipairs(list) do gain = gain + j.gain end
        p.parts[c] = {need = need, order = order, gain = gain}
        for _, s in ipairs(subs) do
            s.urgency = 'soon'
            table.insert(p.crafts[c], s)
        end
    end
    p.at = now()
    return p
end

function T.plan()
    if plan and dirty and FS.fieldRest() then return plan end                -- OTHER-11e: the town remakes it
    if dirty or not plan then
        dirty = false
        plan = T.build()
    end
    return plan
end

------------------------------------------------------------------------------------------------------ the asks
-- The executor's crafts (Services/Professions.lua): on the tailor, its bags and the bolts they take, made in a city
-- (PROF-01a), on his press.
T:answer('crafts', function(k)
    local list = T.plan().crafts[k or me()]
    local out = {}
    for _, r in ipairs(list or {}) do
        out[#out + 1] = {key = r.key, item = r.item, spell = r.spell, prof = r.prof, count = r.count, urgency = r.urgency,
                         why = r.why}
    end
    return out
end)

-- The tailor's parts (PROF-20): his own visit's parts ride in his bags (PROF-40), the bank's taken out, a vendor's bought
-- in a city (PROF-01a); asked for another tailor, the parts no vendor sells come by this character's mail (MAIL-06: a
-- vendor's each buys itself). BAG-12a: a bag Gold paid for at a vendor, bought there by the one playing.
T:answer('stock', function(k)
    k = k or me()
    local p = T.plan()
    local out = {}
    local parts = p.parts[k]
    if parts then
        local city = FS.ask('Professions', 'inCity')
        for _, item in ipairs(parts.order) do
            local e = parts.need[item]
            local sold = vendorUnit(item) ~= nil
            local get
            if k == me() then get = (sold and city) and {'bank', 'vendor'} or {'bank'}
            elseif not sold then get = {'mail'} end
            if get then
                out[#out + 1] = {item = item, bags = e.n, bank = 0, get = get, urgency = 'soon',
                                 why = 'For the bags: ' .. tostring(e.why)}
            end
        end
    end
    if k == me() then
        for _, b in ipairs(p.buyList) do
            if b.how == 'vendor' and FS.ask('Gold', 'funded', 'tailoring:vendor:' .. b.item) then
                out[#out + 1] = {item = b.item, bags = heldIn(b.item, 'bags') + b.count, bank = 0, get = {'vendor'},
                                 urgency = 'soon', why = b.why}
            end
        end
    end
    return out
end)

-- What the bags keep: a character's own bigger bags ride in its bags to go on (the bank's taken out: BAG-17), the spares
-- it holds for another ride in its bags for the letter (BAG-10), never sold, banked or destroyed; the tailor's parts are
-- never sold.
T:answer('claims', function(k)
    k = k or me()
    local p = T.plan()
    local byItem, order = {}, {}
    local function add(item, n, why, mail)
        local e = byItem[item]
        if not e then
            e = {item = item, count = 0, whys = {}, mail = false}
            byItem[item] = e
            order[#order + 1] = item
        end
        e.count = e.count + n
        e.whys[#e.whys + 1] = why
        e.mail = e.mail or mail
    end
    for _, o in ipairs(p.own) do
        if o.char == k and (o.p.place == 'bags' or o.p.place == 'bank') then
            add(o.p.item, 1, string.format('A %d-slot bag for your bag slot: put on (BAG-17)', o.size), false)
        end
    end
    for _, g in ipairs(p.give) do
        if g.from == k then
            add(g.p.item, 1, g.bank and string.format("For %s's bank bag slot, %d more bank slots: mailed (BAG-10a)",
                short(g.to), g.gain) or string.format("For %s's bag slot: mailed (BAG-10)", short(g.to)), true)
        end
    end
    local out = {}
    for _, item in ipairs(order) do
        local e = byItem[item]
        out[#out + 1] = {item = item, count = e.count, where = 'bags',
                         never = e.mail and {'sell', 'bank', 'destroy'} or {'sell', 'bank', 'mail', 'destroy'},
                         why = e.whys[1]}
    end
    local parts = p.parts[k]
    for _, item in ipairs(parts and parts.order or {}) do
        local e = parts.need[item]
        out[#out + 1] = {item = item, count = e.n, where = 'bags', never = {'sell'}, why = 'For the bags: ' .. tostring(e.why)}
    end
    return out
end)

-- BAG-12a, PROF-20: what the one playing buys at the house: the best bags its gold affords (a bag no bigger than the
-- tailor's only while cheaper than making it, PROF-21), and the tailor's raw parts no vendor sells and none of ours
-- holds (another's spare comes by mail, MAIL-01). Buying checks and buys each on the house's own answer; Gold pays.
T:answer('houseBuys', function(k)
    if k and k ~= me() then return {} end
    local p = T.plan()
    local out = {}
    for _, b in ipairs(p.buyList) do
        if b.how == 'house' then
            out[#out + 1] = {item = b.item, count = b.count, maxUnit = b.maxUnit, minutes = b.minutes, why = b.why,
                             urgency = 'soon'}
        end
    end
    local parts = p.parts[me()]
    if parts then
        for _, item in ipairs(parts.order) do
            local e = parts.need[item]
            local short = e.n - held(item, me())
            if short > 0 and not e.sub and not vendorUnit(item) then
                local others = false
                for _, c in ipairs(p.cx.chars) do
                    if c ~= me() and held(item, c) > 0 then others = true end
                end
                if not others then
                    out[#out + 1] = {item = item, count = short, part = true, minutes = T.SLOT_MINUTES * parts.gain,
                                     why = 'For the bags: ' .. tostring(e.why), urgency = 'soon'}
                end
            end
        end
    end
    return out
end)

-- MONEY-13e: the starter packs' bags alone, for Buying while the mode hides the rest (Farming, FARM-50): they show in every
-- mode.
T:answer('houseBuysAnyMode', function(k)
    if k and k ~= me() then return {} end
    local out = {}
    for _, b in ipairs(T.plan().buyList) do
        local n = 0
        for _, x in pairs(b.packWhom or {}) do n = n + x end
        if b.how == 'house' and n > 0 then
            out[#out + 1] = {item = b.item, count = n, maxUnit = b.maxUnit, minutes = T.FIRST_MINUTES, why = b.why,
                             urgency = 'soon', anyMode = true}
        end
    end
    return out
end)

-- Gold's contract: a bag bought at a vendor is asked for here (the house's are Buying's own asks).
T:answer('spend', function(k)
    if k and k ~= me() then return {} end
    local out = {}
    local p = T.plan()
    for _, b in ipairs(p.buyList) do
        if b.how == 'vendor' then
            out[#out + 1] = {id = 'tailoring:vendor:' .. b.item, cost = b.count * b.price, minutes = b.minutes,
                             words = string.format('Buy %d %s at a vendor', b.count, nameOf(b.item)), why = b.why}
        end
    end
    -- MONEY-13e: a starter pack's gold, kept for its letter ahead of every other buy
    for _, pk in ipairs(p.packs or {}) do
        if pk.funded and pk.gold > 0 then
            out[#out + 1] = {id = 'tailoring:pack:' .. pk.char, cost = pk.gold, minutes = T.FIRST_MINUTES,
                             words = 'Mail ' .. money(pk.gold) .. ' to ' .. short(pk.char),
                             why = 'The starter pack for ' .. short(pk.char) .. ' (MONEY-13e)'}
        end
    end
    return out
end)

-- For a bag item: whom it would add slots to now, the most first ({{char, gain, over}}), for the tooltip (UI-34).
T:answer('whom', function(item)
    local p = T.plan()
    local kind = T.kindOf(item)
    local size = (kind == 'plain' or kind == 'reagent') and T.sizeOf(item, p.cx.worn)
    if not size then return {} end
    local out, n = {}, T.counted(size, kind)                                 -- BAG-12b
    for _, c in ipairs(p.cx.chars) do
        local s = p.cx.slots[c] and smallest(p.cx.slots[c][kind])
        if s and s.size < n then out[#out + 1] = {char = c, gain = n - s.size, over = s.size} end
    end
    table.sort(out, function(a, b) if a.gain ~= b.gain then return a.gain > b.gain end return a.char < b.char end)
    return out
end)
-- BAG-10a: a character's bank bag slots once the spares are given (nil while its bank was never read)
T:answer('bankLeft', function(c) return T.plan().cx.bankSlots[c] end)
T:answer('kind', function(item) return T.kindOf(item) end)
T:answer('size', function(item) return T.sizeOf(item, plan and plan.cx.worn) end)
T:answer('counted', function(size, kind) return T.counted(size, kind) end)          -- BAG-12b
T:answer('plan', function() return T.plan() end)
T:answer('debug', function()
    local p = T.plan()
    local out = {paused = p.paused, own = {}, give = {}, buys = {}, crafts = {}}
    for _, kind in ipairs({'plain', 'reagent'}) do
        local b = p.best[kind]
        out[kind] = b and string.format('%s by %s (%d slots, parts %s)', nameOf(b.item), short(b.char), b.size,
            money(p.each[kind] or 0)) or 'no tailor makes one'
    end
    for _, o in ipairs(p.own) do out.own[#out.own + 1] = string.format('%s: %s over %d (%s)', short(o.char), nameOf(o.p.item), o.over, o.p.place) end
    for _, g in ipairs(p.give) do out.give[#out.give + 1] = string.format('%s to %s: %s (+%d)', short(g.from), short(g.to), nameOf(g.p.item), g.gain) end
    for _, b in ipairs(p.buyList) do out.buys[#out.buys + 1] = string.format('%d %s (%d slots) at the %s, %s each', b.count, nameOf(b.item), b.size, b.how, money(b.price)) end
    for c, list in pairs(p.crafts) do
        for _, r in ipairs(list) do out.crafts[#out.crafts + 1] = string.format('%s: %d %s', short(c), r.count, nameOf(r.item)) end
    end
    out.packs = {}                                                                         -- MONEY-13e
    for _, pk in ipairs(p.packs or {}) do
        out.packs[#out.packs + 1] = string.format('%s: gold %s, %d slots under %d, %d bags bought now, %d coming%s',
            short(pk.char), pk.gold == 0 and 'sent' or (pk.funded and 'paid' or 'waits'), #pk.slots, p.cx.packBelow or 0,
            pk.bags or 0, pk.coming or 0, pk.short and ', the gold falls short' or '')
    end
    out.packBag = p.packBag and string.format('%s (%d slots) %s', nameOf(p.packBag.item), p.packBag.size,
        money(p.packBag.price)) or 'none sold'
    return out
end)
T:answer('transit', function(k) return (T:saved().transit or {})[k] end)           -- MONEY-13e: the pack's gold too

------------------------------------------------------------------------------------------------------ the letters
-- BAG-10, MAIL-03 (a bag fills a need: it goes whatever its sale value), MAIL-08 (never bound), MAIL-30: the spares this
-- character holds, one letter to each owner, sent from the mailbox on his press (the Job board's way); a bag still in the
-- bank waits for the Bank row to take it out (MAIL-19a: one letter, one stamp). BAG-12a: a bag bought at a vendor is
-- mailed too (MAIL-06 is for a vendor's goods each buys itself; these are bought by the one playing for all).
local sending
local function lettersOf(p)
    local by, order = {}, {}
    for _, g in ipairs(p.give) do
        if g.from == me() then                                             -- MAIL-30: only playing characters get any
            local L = by[g.to]
            if not L then L = {to = g.to, items = {}, banked = 0}; by[g.to] = L; order[#order + 1] = L end
            L.items[#L.items + 1] = g
            if g.p.place == 'bank' then L.banked = L.banked + 1 end
        end
    end
    -- MONEY-13e: a starter pack's gold rides on the letter to it, else goes alone; it waits while that pack's bags are
    -- still coming here (the house's mail), so they go in one letter
    for _, pk in ipairs(p.packs or {}) do
        if pk.funded and pk.gold > 0 and (pk.coming or 0) == 0 then
            local L = by[pk.char]
            if not L then L = {to = pk.char, items = {}, banked = 0}; by[pk.char] = L; order[#order + 1] = L end
            L.money = pk.gold
        end
    end
    table.sort(order, function(a, b) return a.to < b.to end)
    return order
end
local function letterWords(L)
    local what
    if #L.items > 0 then
        local first, same = L.items[1].p.item, true
        for _, g in ipairs(L.items) do if g.p.item ~= first then same = false end end
        what = same and (#L.items .. ' ' .. nameOf(first)) or (#L.items .. ' bags')
    end
    local gold = L.money and money(L.money)                                            -- MONEY-13e
    return 'Mail ' .. ((what and gold) and (what .. ' and ' .. gold) or what or gold) .. ' to ' .. short(L.to)
end
local function nearest(kind)
    local list = {}
    for _, id in ipairs(FS.ask('World', 'places', kind) or {}) do
        local pl = type(id) == 'table' and id or FS.ask('World', 'npc', id)
        if pl and pl.map then list[#list + 1] = pl end
    end
    local best = FS.ask('Travel', 'nearest', list)          -- ROUTE-07: out of a town by the walk (Travel's)
    if not best then return nil end
    return {map = best.map, x = best.x, y = best.y, name = best.name or (kind == 'mailbox' and 'Mailbox' or 'Banker'),
            npc = best.id}
end

-- The stacks for a letter, where the game holds them now (MAIL-15, Q-BAG-07): unbound, unlocked, of each item as many
-- as the letter carries.
local function stacksFor(L)
    local want = {}
    for _, g in ipairs(L.items) do want[g.p.item] = (want[g.p.item] or 0) + 1 end
    local parts = {}
    local bags = FS.ask('Characters', 'bags') or {}
    local ids = {}
    for bag in pairs(bags) do if type(bag) == 'number' then ids[#ids + 1] = bag end end
    table.sort(ids)
    for _, bag in ipairs(ids) do
        local box = bags[bag]
        for slot = 1, (box and box.size or 0) do
            local e = box.items and box.items[slot]
            local k = e and key(e.item)
            if k and (want[k] or 0) > 0 and not e.bound then
                local live = FS.game.slotItem(bag, slot)
                if live and key(live.item) == k and not live.locked then
                    want[k] = want[k] - 1
                    parts[#parts + 1] = {bag = bag, slot = slot, item = live.item, count = live.count or 1}
                end
            end
        end
    end
    return parts
end

function T.send(to)
    local L
    for _, x in ipairs(lettersOf(T.plan())) do if x.to == to then L = x end end
    if not L then return end
    if not FS.game.mailShown() then say('Go to a mailbox: the letter goes from there.'); return end
    if sending then return end
    if L.banked > 0 then say('Take it from the bank first: the letter goes in one piece (MAIL-19a).'); return end
    local parts = stacksFor(L)
    local max = FS.game.maxAttachments()
    while #parts > max do table.remove(parts) end
    if #parts == 0 and not L.money then say('The bags for ' .. short(to) .. ' are not in your bags.'); return end
    if FS.game.money() < FS.game.STAMP * math.max(1, #parts) + (L.money or 0) then
        say('Not enough gold for the stamps.')
        return
    end
    local name = charOf(to).name or short(to)
    local from = tostring((FS.ask('Characters', 'me') or {}).name or 'your character')
    local subject = (L.money and 'A starter pack from ' or 'Bags from ') .. from                      -- MONEY-13e
    if not FS.game.sendLetter(name, subject, parts, L.money) then say('A bag would not attach: the letter waits.'); return end
    sending = {to = to, parts = parts, money = L.money, at = now()}
    local s = sending
    T:after(T.SEND_WAIT, function()
        if sending == s then sending = nil; FS.game.clearLetter(); T.show() end
    end, 'send wait')
    T.show()
end

T:listen('MAIL_SEND_SUCCESS', function()
    local s = sending
    if not s then return end
    sending = nil
    local saved = T:saved()
    saved.transit = saved.transit or {}
    saved.transit[s.to] = saved.transit[s.to] or {}
    for _, part in ipairs(s.parts) do                                      -- MAIL-27, BAG-16: the receiver's at once
        table.insert(saved.transit[s.to], {item = key(part.item), count = part.count or 1, at = FS.game.time(), from = me()})
    end
    local what = {}
    if #s.parts > 0 then what[1] = #s.parts .. (#s.parts == 1 and ' bag' or ' bags') end
    if s.money then                                                        -- MONEY-13e: once, for the account
        table.insert(saved.transit[s.to], {money = s.money, at = FS.game.time(), from = me()})
        packsSent()[s.to] = {gold = FS.game.time(), from = me()}
        what[#what + 1] = money(s.money)
    end
    say(string.format('Sent %s to %s.', table.concat(what, ' and '), short(s.to)))
    T.soon()
end)
T:listen('MAIL_FAILED', function() if sending then sending = nil; FS.game.clearLetter(); T.show() end end)
-- Q-MAIL-15: what was on its way here is in this inbox now.
-- OTHER-11s (12-02: every mailbox opening made the bag plan again, and its inbox read once more): only when something was
-- on its way here; the inbox's own read (MAIL_INBOX_UPDATE) makes it again
T:listen('MAIL_SHOW', function()
    local saved = T:saved()
    if saved.transit and saved.transit[me()] then saved.transit[me()] = nil; T.soon() end
end)

------------------------------------------------------------------------------------------------------ putting it on
-- BAG-17, 17a: the next of his own bigger bags that sits in his bags, the most slots gained first; BAG-28d: one that goes
-- on right here (an empty bag slot, or over a smaller bag with the room) before one that needs the bank.
local room
local function putOnNext(p)
    local best, bestHere
    for _, o in ipairs(p.own) do
        if o.char == me() and o.p.place == 'bags' then
            local gain = o.size - o.over
            local here = o.over == 0
            if not here then
                local inside, free = room(o)
                here = free >= inside + 1
            end
            if not best or (here and not bestHere)
                    or (here == bestHere and (gain > best.size - best.over or (gain == best.size - best.over and o.p.id < best.p.id))) then
                best, bestHere = o, here
            end
        end
    end
    return best, bestHere
end
-- The ordinary bags' free slots outside bag `skip` (Q-BAG-02, 04, 05: never the reagent bag, a profession bag or the
-- keyring), the open bank's after them, as the game holds them now.
local function homes(skip)
    local out = {}
    local reagent = FS.game.reagentBagSlot and FS.game.reagentBagSlot()
    for _, b in ipairs(FS.game.bagIds()) do
        if b ~= skip and b ~= reagent and FS.game.family(b) == 0 then out[#out + 1] = b end
    end
    if FS.ask('Characters', 'bankOpen') and FS.game.bankShown() ~= false then
        local ids = FS.game.bankIds()
        for _, b in ipairs(ids) do
            if b ~= skip and FS.game.family(b) == 0 then out[#out + 1] = b end
        end
    end
    return out
end
local function freeOutside(skip)
    for _, b in ipairs(homes(skip)) do
        for slot = 1, FS.game.slots(b) do
            if not FS.game.slotItem(b, slot) then return b, slot end
        end
    end
end
-- BAG-17a: how many things the old bag holds and the free slots outside it (the bank's too while it is open), from the
-- last read of the bags and bank.
room = function(o)
    local bags = FS.ask('Characters', 'bags') or {}
    local free = 0
    for bag, box in pairs(bags) do
        if type(bag) == 'number' and bag ~= o.bag and general(box) then free = free + (box.size or 0) - usedIn(box) end
    end
    if FS.ask('Characters', 'bankOpen') then
        for bag, box in pairs(FS.ask('Characters', 'bank') or {}) do
            if type(bag) == 'number' and general(box) then free = free + (box.size or 0) - usedIn(box) end
        end
    end
    return o.overUsed or 0, free
end

local function slotsWord(n) return n .. ' more free ' .. (n == 1 and 'slot' or 'slots') end
local run                     -- the swap in progress: {item, name, target, n, last, off}
local function finishRun(result)
    local r = run
    run = nil
    if not r then return end
    if result == 'done' then say('Put on ' .. tostring(r.name) .. '.')
    elseif result == 'bind' then                                                      -- BAG-17b
        say(tostring(r.name) .. ' binds to you when put on: click Okay on the game\'s box, or press Put on again.')
    else say('Swap in ' .. tostring(r.name) .. ' stopped (' .. tostring(result) .. ').') end
    T.soon()
end
-- BAG-17b (12-14, Sparkwright at a vendor: "can't vendor becuase 2nd todo is taken up by put on reagent bag"; his Mageweave
-- Reagent Bag's bind box shown and cancelled in one instant, twice): a bag that binds when put on waits on the cursor
-- while the game asks him; his press is his answer, as for gear (UI-10), but in the gamepad style (OTHER-14f), where the
-- box stays his. A box left up (a swap's last step, made a moment after his press) is answered by his next press.
local boxFor                  -- the bag whose bind box was left up: its name
local function answerBox(name, target)
    local answered = FS.game.answerBind(target and FS.game.bagInvSlot(target) or nil)
    if answered then
        boxFor = nil
        say('Put on ' .. name .. ': it is bound to you now.')
    else
        boxFor = name
        say(name .. ' binds to you when put on: click Okay on the game\'s box.')
    end
end
-- Where the new bag is now: a copy outside the bag slot it goes into, unlocked (it may have moved out of the old bag).
local function findNew(item, target)
    for _, b in ipairs(homes(target)) do
        for slot = 1, FS.game.slots(b) do
            local x = FS.game.slotItem(b, slot)
            if x and key(x.item) == item and not x.locked then return b, slot end
        end
    end
end
-- One step of the swap (BAG-17a): each thing in the old bag to a free slot outside it, a move at a time once the last
-- has landed (Q-BAG-08, 09); then the empty old bag off; then the new bag on in its place.
function T.step()
    local r = run
    if not r then return end
    local function again() T:after(T.GAP, T.step, 'swap') end
    r.n = r.n + 1
    if r.n > T.STEPS then return finishRun('too many steps') end
    if FS.game.inCombat() then return finishRun('a fight started') end
    if FS.game.cursorHas() then return again() end
    if r.last then
        local src = FS.game.slotItem(r.last.bag, r.last.slot)
        local dst = FS.game.slotItem(r.last.tb, r.last.ts)
        if (src and src.locked) or (dst and dst.locked) then return again() end
        if src and key(src.item) == r.last.item and not dst then
            if now() - r.last.at < T.LAND then return again() end
            return finishRun('a move did not land')
        end
        r.last = nil
    end
    local size = FS.game.slots(r.target)
    if size > 0 then
        for slot = 1, size do
            local it = FS.game.slotItem(r.target, slot)
            if it then
                if it.locked then return again() end
                local tb, ts = freeOutside(r.target)
                if not tb then return finishRun('no free slot') end
                if not FS.game.pickTo(r.target, slot, tb, ts) then return finishRun('refused') end
                r.last = {bag = r.target, slot = slot, item = key(it.item), tb = tb, ts = ts, at = now()}
                return again()
            end
        end
        if r.off then
            if now() - r.off < T.LAND then return again() end
            return finishRun('the old bag would not come off')
        end
        local tb, ts = freeOutside(r.target)
        if not tb then return finishRun('no free slot') end
        local ok, why = FS.game.takeBagOff(r.target, tb, ts)
        if not ok then return finishRun(why) end
        r.off = now()
        return again()
    end
    local bag, slot = findNew(r.item, r.target)
    if not bag then return finishRun('the new bag is not in your bags') end
    local ok, why = FS.game.putBagOn(bag, slot, r.target)
    if ok and why == 'bind' then boxFor = r.name end                                -- BAG-17b: his next press answers it
    finishRun(ok and (why == 'bind' and 'bind' or 'done') or why)
end

-- His press (inside his click): into an empty slot at once; over a smaller bag the whole swap in one press.
function T.putOn()
    if run then return end
    if boxFor and FS.game.bindBoxUp() and FS.game.cursorHas() then answerBox(boxFor); T.soon(); return end   -- BAG-17b
    boxFor = nil
    local o = putOnNext(T.plan())
    if not o then T.show(); return end
    local name = nameOf(o.p.item)
    if FS.game.inCombat() then say('Put on ' .. name .. ' after the fight.'); return end
    -- Q-BAG-07: the slot the plan saw, else the first copy in the bags, read now
    local bag, slot = o.p.bag, o.p.slot
    local live = FS.game.slotItem(bag, slot)
    if not live or key(live.item) ~= o.p.item or live.locked then
        bag, slot = findNew(o.p.item, o.bag)
        if not bag then say('Could not put on ' .. name .. ' (it moved).'); T.soon(); return end
    end
    if FS.game.slots(o.bag) == 0 then
        local ok, why = FS.game.putBagOn(bag, slot, o.bag)
        if ok and why == 'bind' then answerBox(name, o.bag)                                         -- BAG-17b
        elseif ok then say('Put on ' .. name .. '.') else say('Could not put on ' .. name .. ' (' .. tostring(why) .. ').') end
        T.soon()
        return
    end
    local inside, free = room(o)
    if free < inside + 1 then
        say(string.format('Put on %s: %s needed (or at the bank).', name, slotsWord(inside + 1 - free)))
        return
    end
    run = {item = o.p.item, name = name, target = o.bag, n = 0}
    T.step()
end

------------------------------------------------------------------------------------------------------ the rows
-- BAG-28d (12-05, Tidwell in Ironforge: "i have four bags i got for this character and i want to equip them all but i'm
-- immediately stopped by 'SELL JUNK' ... for just 1 item all the time"): a bag of his that goes on right here makes the
-- room, so while one waits the bags are not full for the junk's stop (BAG-28a, 28c) or a destroy (BAG-28): its name.
T:answer('putOnHere', function()
    if run then return run.name end
    local o, here = putOnNext(T.plan())
    if o and here then return nameOf(o.p.item) end
end)
local shown = {}
function T.show()
    local p = T.plan()
    local seen = {}
    local function need(k, n) seen[k] = true; T:need(k, n) end
    -- BAG-17, 17a, UI-61: the Quick button's "Put on X"; over a smaller bag with too little room, a bank stop
    local o = putOnNext(p)
    if o then
        local name = nameOf(o.p.item)
        local gain = o.size - o.over
        if run then
            need('puton', {words = 'Swapping in ' .. name .. '...', quick = true, urgency = 'now', wait = 'one move at a time'})
        elseif o.over == 0 then
            need('puton', {words = 'Put on ' .. name, quick = true, urgency = 'now', makesRoom = true,       -- BAG-09a
                           why = string.format('Your empty bag slot: %d more slots (BAG-17)', gain),
                           wait = FS.game.inCombat() and 'After the fight' or nil})
        else
            local inside, free = room(o)
            local why = string.format('A %d-slot bag over your %d-slot one: %d more slots. One press empties the old bag, '
                .. 'takes it off and puts this one on (BAG-17a)', o.size, o.over, gain)
            if free >= inside + 1 then
                need('puton', {words = 'Put on ' .. name, quick = true, urgency = 'now', why = why, makesRoom = true,
                               wait = FS.game.inCombat() and 'After the fight' or nil})
            else
                need('puton', {words = string.format('Put on %s at the bank: %s needed', name, slotsWord(inside + 1 - free)),
                               urgency = 'soon', why = why, place = nearest('bank')})
            end
        end
    end
    -- BAG-10: a letter to each owner
    local mailOpen = FS.game.mailShown()
    for _, L in ipairs(lettersOf(p)) do
        local lines = {}
        for _, g in ipairs(L.items) do
            local where = g.p.place == 'bank' and 'in your bank' or 'in your bags'
            if g.bank then                                                                     -- BAG-10a
                lines[#lines + 1] = g.over > 0
                    and string.format('%s: %d slots for their %d-slot bank bag (%s, BAG-10a)', nameOf(g.p.item), g.size, g.over, where)
                    or string.format('%s: %d slots for their empty bank bag slot (%s, BAG-10a)', nameOf(g.p.item), g.size, where)
            else
                lines[#lines + 1] = string.format('%s: %d slots for their %d-slot one (%s)', nameOf(g.p.item), g.size, g.over, where)
            end
        end
        if L.money then lines[#lines + 1] = 'The starter pack\'s ' .. money(L.money) .. ' (MONEY-13e)' end
        lines[#lines + 1] = #L.items > 0 and 'The stamp: 30c a bag (BAG-10)' or 'The stamp: 30c'
        local wait
        if sending then wait = 'sending'
        elseif L.banked > 0 then wait = 'Take it from the bank first (MAIL-19a)' end
        local pack = L.money ~= nil                                                       -- MONEY-13e: in every mode
        for _, g in ipairs(L.items) do if g.p.pack then pack = true end end
        need('mail:' .. L.to, {words = letterWords(L), urgency = 'soon', why = table.concat(lines, '\n'), wait = wait,
                               place = (not mailOpen) and nearest('mailbox') or nil, anyMode = pack or nil})
    end
    -- MONEY-02c: the tailor's bags wait while the push runs, said where it matters
    if p.paused then
        local n = 0
        for _, kind in ipairs({'plain', 'reagent'}) do
            local m = p.made[kind]
            if m and m.best.char == me() then n = n + m.n end
        end
        if n > 0 then
            need('paused', {words = string.format('Make %d bags for your characters', n), urgency = 'someday',
                            wait = 'Waits for ' .. p.paused, why = 'BAG-12: the tailor makes bags for every smaller bag slot'})
        end
    end
    for k in pairs(shown) do if not seen[k] then T:drop(k) end end
    shown = seen
end

------------------------------------------------------------------------------------------------------ what changes it
-- Gold and the executor hear of a change only when what they read of it changed.
local function signature()
    local p = T.plan()
    local parts = {}
    for _, b in ipairs(p.buyList) do parts[#parts + 1] = b.item .. 'x' .. b.count .. b.how .. b.minutes end
    for _, pk in ipairs(p.packs or {}) do
        if pk.funded and pk.gold > 0 then parts[#parts + 1] = 'pack:' .. pk.char end              -- MONEY-13e
    end
    local spend = table.concat(parts, ',')
    parts = {}
    local ks = {}
    for c in pairs(p.crafts) do ks[#ks + 1] = c end
    table.sort(ks)
    for _, c in ipairs(ks) do
        for _, r in ipairs(p.crafts[c]) do parts[#parts + 1] = c .. r.key .. 'x' .. r.count end
    end
    return spend, table.concat(parts, ',')
end
function T.refresh()
    T.plan()                                    -- built again only if something changed since (an ask may have done it)
    local spend, crafts = signature()
    if spend ~= sentSig.spend then sentSig.spend = spend; T:announce('spendChanged') end
    if crafts ~= sentSig.crafts then sentSig.crafts = crafts; T:announce('crafts') end
    T.show()
end
-- A burst of changes is one build, a frame later.
local queued = false
function T.soon()
    dirty = true
    if queued then return end
    queued = true
    T:task(function() queued = false; T.refresh(); return nil end, {label = 'bags', combat = true})
end
local function pricesMoved() prices.dirty = true; T.soon() end

-- 11-30 (his stutter: the whole bag plan was made again at every fight's start and end): a fight only changes what a
-- row says ("After the fight"), so the rows are shown again from the plan there is
local reshown = false
local function reshow()
    if reshown then return end
    reshown = true
    T:task(function() reshown = false; T.show(); return nil end, {label = 'rows', combat = true})
end
T:listen('PLAYER_REGEN_DISABLED', reshow)
T:listen('PLAYER_REGEN_ENABLED', reshow)
-- OTHER-11t (12-02, "keep going"): the bank's opening and closing change only the rows (a bag put on at the bank, the
-- bank's free slots counted while it is open), so the rows are shown again from the plan there is
T:listen('BANKFRAME_OPENED', reshow)
T:listen('BANKFRAME_CLOSED', reshow)
for _, e in ipairs({'Core.ready', 'Characters.bags', 'Characters.bank', 'Characters.profSkills', 'Characters.levelUp',
                    'Professions.read', 'Craft routes.built', 'Crafting.changed', 'Bought.changed', 'MAIL_INBOX_UPDATE',
                    'MAIL_CLOSED'}) do
    T:listen(e, function()                 -- 11-29: a bags read that moved no bag and no cloth changes nothing here
        if e == 'Characters.bags' then
            local ch = FS.ask('Characters', 'bagsChanged') or {}
            if not ch.containers and not FS.bagsTouched(FS.bagsIs.containers) then return end
            return FS.calm(T, 'bags', T.soon)                                   -- 11-30: one a while out there
        end
        T.soon()
    end)
end
-- What a bag costs: the house's prices and checks, a pass this visit (AH-55), a vendor's list read, a new visit.
for _, e in ipairs({'Auction.scanned', 'House checks.checked', 'Buying.note', 'Travel.town', 'Travel.walks'}) do
    T:listen(e, pricesMoved)
end
-- OTHER-11s (12-02: every vendor's opening priced the account's 82 bags again, 2.3 ms of a 4.5 ms plan): a vendor's list
-- moves a bag's price only when that vendor sells one of the bags priced, or the discount his reads measure moved (World
-- prices every vendor's list at it); looked at a frame later, once World has kept the read. A bag the plan never saw
-- prices them all again anyway (bagPrices counts them).
local rateSeen = false
T:listen('Vendor.read', function(_, goods)
    T:task(function()
        local rate = FS.ask('World', 'rate')
        local moved = rateSeen == false or rate ~= rateSeen
        rateSeen = rate
        local items = prices.items or {}
        for _, g in ipairs(type(goods) == 'table' and goods or {}) do
            if items[tonumber(g.id) or -1] then moved = true; break end
        end
        if moved then pricesMoved() end
        return nil
    end, {label = 'vendor read'})
end)
-- BAG-12a: the gold a buy may use matters where bags are bought (a town, an open vendor), not for every coin looted.
-- OTHER-11am: and there only when the gold left the band within which the plan's choices on it stand
function T.goldMoved()
    local b = plan and not dirty and plan.goldBand
    if not b then return true end
    local g = FS.ask('Gold', 'spendable') or FS.game.money()
    return not (g >= b.lo and g < b.hi)
end
T:listen('PLAYER_MONEY', function()
    if (FS.ask('Travel', 'inTown') or FS.ask('Vendor', 'open')) and T.goldMoved() then T.soon() end
end)
-- OTHER-11s: a vendor's opening is its list's read (Vendor.read, a beat later, above): a bag plan there only when the
-- read moved a bag's price
-- Resting and who levels Tailoring change who plays and who the tailor is.
T:listen('Core.settingChanged', function(name) if name == 'Characters' or name == 'Craft routes' then T.soon() end end)
-- Q-ITEM-02: an item this module asked about has arrived: its kind and size are read again.
T:listen('Item data.loaded', function(id)
    id = tonumber(id)
    if id and asked[id] then
        asked[id] = nil
        if type(tipMiss[id]) == 'number' then tipMiss[id] = nil end
        pricesMoved()
    end
end)
T:listen('Director.pressed', function(owner, k)
    if owner ~= 'Tailoring' then return end
    if k == 'puton' then T.putOn()
    else
        local to = tostring(k):match('^mail:(.+)$')
        if to then T.send(to) end
    end
end)
