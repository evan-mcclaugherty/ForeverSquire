-- ForeverSquire service: Selling (squire/spec/gold.md, "Selling at the house"; ArthasForever2's Rules/House.lua AH-01 and
-- Rules/Sell.lua, and Game/House.lua's posting and mail; AH-01, AH-04, AH-05, AH-12a, AH-20..25, AH-64, SELL-05..07,
-- with Q-AH-01, 17, 21..25, 39, Q-SEC-01, Q-MAIL-17, 18). What nothing claims goes to its best way out (BAG-02): the
-- house, on its own check within the hour (AH-01, CITY-20), at the price House prices gives (AH-06..19); a vendor when it
-- pays at least 90% of what the house would net, or the house cannot sell it at a profit (SELL-05, 06, 07); else it
-- waits in the bank for the house's check (BANK-07). At the house a press posts one listing (Q-SEC-01), and how each
-- listing ended (sold, back unsold, refused) is kept by item, so the next price and the give-up (AH-12) follow from it.
local _, FS = ...
local S = FS.module('Selling', {
    job = 'What goes to the house, a vendor or the bank; posted on his press, and how each listing ended is kept.',
    saved = {version = 1, limit = 600000},
    logs = {posted = 200, giveup = 200},
})

-- Numbers. "Ours" are ArthasForever2's own, adjustable (RULES.md); the price rule's are House prices'.
S.CUT = 0.05                  -- Q-AH-04: a faction house keeps 5%
S.VENDOR_WINS = 0.90          -- SELL-05
S.JUNK_SHARE, S.JUNK_FLOOR = 0.005, 20                  -- SELL-07: 0.5% of spare gold, never under 20c (ours)
S.JUNK_CLASSES = {[0] = true, [2] = true, [4] = true}   -- SELL-07a: consumables (food, drink), weapons, armour
S.GIVE_UP = 3                 -- AH-12: 3 unsold returns in a row (the give-up log)
S.REFUSED_GIVE_UP = 2         -- AH-21a: a post the house refused on 2 visits running (ours)
S.REUSE = 15 * 60             -- AH-30: a check is reused for 15 min without a new search
S.LIVE = 60 * 60              -- AH-30, CITY-20: and counts as live for an hour
S.HOURS = {[1] = 2, [2] = 8, [3] = 24}                  -- Q-AH-01: the duration enum 1, 2, 3
S.MOVING = 0.20               -- AH-05: a price that moved 20% (ours) may list 8 h
S.BUSY_FROM, S.BUSY_TO = 14, 23                         -- AH-05, Q-AH-39: 2 pm to 11 pm on his clock
S.POST_WAIT = 8               -- AH-21, Q-AH-22: a post unanswered for 8 s is let go
S.ERROR_SPAN = 3              -- Q-AH-23: a red line this soon after a post is the post's
S.POSTED_HOLD = 3             -- AH-65a: a post done holds the row greyed until the bags show it gone, at most this long (ours)
S.RECENT = 2 * 3600           -- SELL-20
S.VISIT_GAP = 30 * 60         -- CITY-08g: a visit found 30 minutes old is over
S.WAITS = {below_floor = true, enough_listed = true}   -- holds that wait for a better day (BANK-07); others are a "no"
S.PASSING = {NotEnoughMoney = true, IsBusy = true, Unavailable = true, DatabaseError = true, ItemHasQuote = true,
             ['the purse'] = true}                     -- AH-21a: what never counts as a refusal
S.FINAL = {['it must be repaired first'] = true, ['it is bound'] = true, ['a quest item'] = true,
           ['its charges are used'] = true}             -- AH-21a: a refusal that stays gives the house up at once
S.SKIPPED = 'skipped by you'
S.STAY = 'Stay to finish it, or go: it scans on a later visit'   -- AH-37

-- Not ours to sell yet: their owners are not built, and ArthasForever2 never sold them (its Rules/Bag.lua neverSell and
-- Rules/Lib.lua). Crafting tools on every character (item rules, 11-13: one of each is kept, the duplicates are the
-- crafting module's to judge), library books (BAG-35), the mage's scrolls (BAG-37). They wait in the bank as before.
S.TOOLS = {[5956] = true, [2901] = true, [7005] = true, [6219] = true, [10498] = true, [6218] = true, [6339] = true,
           [11130] = true, [11145] = true, [16207] = true, [9149] = true, [13503] = true, [6256] = true, [6365] = true,
           [6366] = true, [6367] = true, [12225] = true, [19970] = true, [19022] = true, [4471] = true}
S.BOOKS = {[203755] = true, [203754] = true, [209845] = true, [208860] = true, [209849] = true, [209850] = true,
           [209848] = true, [209844] = true, [208185] = true, [210177] = true, [209843] = true, [209847] = true,
           [208800] = true, [209846] = true, [209851] = true, [207972] = true, [213165] = true, [215815] = true,
           [215816] = true, [215820] = true, [215824] = true, [215683] = true, [215817] = true, [215822] = true,
           [220345] = true, [220349] = true, [220350] = true, [220352] = true, [220353] = true, [220346] = true,
           [220348] = true, [220347] = true, [228132] = true, [228141] = true, [228135] = true, [228138] = true,
           [228140] = true, [228133] = true, [228134] = true, [228136] = true}
S.CLASS = {container = 1, weapon = 2, armor = 4, tradeGoods = 7, recipe = 9, quiver = 11, quest = 12, key = 13}

local open = false
local pending, confirming = nil, nil       -- the post in flight; one the house asked to confirm (AH-22)
local posted = nil                         -- AH-65a: the post just done, until the bags show it gone
local kindAsked = {}                       -- Q-AH-17: items searched again because their kind was unknown, this opening
local notes = {}                           -- AH-64: what did not go through, said once at closing
local memo = {gen = 0}

local function me() return FS.game.me() end
local function say(text) FS.game.say(text) end
local function stamp() return FS.game.time() end
local function now() return FS.game.now() end
local function info(item) return FS.ask('Item data', 'item', FS.game.itemId(item)) end
local function nameOf(item) return FS.ask('Item data', 'name', FS.game.itemId(item)) or tostring(item) end
local function changed() memo.gen = memo.gen + 1 end

function S.money(c)
    c = math.floor(c or 0)
    local g, s, cc = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
    if g > 0 then return s > 0 and string.format('%dg %ds', g, s) or (g .. 'g') end
    if s > 0 then return cc > 0 and string.format('%ds %dc', s, cc) or (s .. 's') end
    return cc .. 'c'
end
local money = S.money
local function down(v) return math.floor(v + 1e-6) end              -- exactly: 100 x 1.15 is 114.99999 in floating point

----------------------------------------------------------------------------------------------- what it reads
-- The price rule is House prices' (Services/HousePrices.lua); these read it.
local function priced(ask, ...) return FS.ask('House prices', ask, ...) end
function S.market() return FS.ask('House checks', 'market') or FS.game.market() end
function S.price(item) return FS.ask('Prices', 'price', tostring(item), S.market()) end
function S.usual(item) return priced('usual', item) end
function S.vendorPrice(item) return priced('vendorPrice', item) or 0 end
function S.ladderLevel(item) return priced('ladderLevel', item) end
function S.commodity(item, check) return priced('commodity', item, check) end
function S.deposit(item, n, duration, check, commodity) return priced('deposit', item, n, duration, check, commodity) or 0 end
function S.depositFormula(item, n, duration) return priced('depositFormula', item, n, duration) or 0 end
function S.sellValue(net) return priced('sellValue', net) or 0 end
function S.gaveUp(item, n) return priced('gaveUp', item, n) == true end
function S.quote(item, count, check)
    return priced('quote', item, count, check) or {item = tostring(item), count = count, action = 'hold', code = 'unpriced', why = 'no price rule'}
end
function S.minListing() return priced('minListing') or 25 end

-- The house's check of an item (House checks), within maxAge.
function S.check(item, maxAge) return FS.ask('House checks', 'check', tostring(item), maxAge, S.market()) end

-- How its listings ended, by market and item (AH-12..14, AH-16, AH-21a, AH-26): {streak (unsold returns in a row), lost
-- (deposits lost since the last sale), sold, ask (the last unit price asked), tried (the lowest ask that came back
-- unsold), refused, refusedWhy, underFloor, cancels, chainFirst, cancelAt, relist = {stuck, target, at}, at}.
local function records(mkt)
    local s = S:saved()
    s.records = s.records or {}
    mkt = mkt or S.market()
    s.records[mkt] = s.records[mkt] or {}
    return s.records[mkt]
end
function S.record(item, mkt) return records(mkt)[tostring(item)] or {} end
local function setRecord(item, fn, mkt)
    local all = records(mkt)
    local k = tostring(item)
    local r = all[k] or {}
    fn(r)
    r.at = stamp()
    all[k] = r
    changed()
    return r
end

-- AH-19b: the house's answer to a single item priced with copper (House prices reads it).
local function quirks()
    local s = S:saved()
    s.quirks = s.quirks or {}
    return s.quirks
end

-- SELL-20: what was bought in the last 2 hours is never sold back, at a vendor or the house, unless it was bought to flip
-- (Bought answers only for the rest).
S.TIP_NAMES = 5                       -- the house row's tooltip names this many listings (ours)
S.PROOF_SALES, S.PROOF_DAYS = 10, 3   -- AH-59c: sales his scans saw in 7 days, on 3 days (FARM-57)
function S.proven(item)
    local sales, days = FS.ask('Prices', 'fields', tostring(item), nil, 'sales7', 'soldDays')
    return (tonumber(sales) or 0) >= S.PROOF_SALES and (tonumber(days) or 0) >= S.PROOF_DAYS
end

function S.justBought(item)
    local at = tonumber((FS.ask('Vendor', 'bought', tostring(item))))
    if at ~= nil and stamp() - at < S.RECENT then return true end
    return FS.ask('Bought', 'boughtNow', tostring(item)) == true
end

-- AH-62, AH-06: what a held item cost a unit, as the module that bought it says (Flips: the banker's flip stock, its cost
-- fading after 14 to 45 days held); nothing for the rest.
function S.heldCost(item)
    local best
    for _, name in ipairs(FS.answering('cost')) do
        local c = tonumber((FS.ask(name, 'cost', tostring(item))))
        if c and c > 0 and (not best or c > best) then best = c end
    end
    return best
end

-- What he holds of an item, bags and bank (SELL-07 weighs it all).
local function held(item)
    return (FS.ask('Characters', 'count', item, 'bags') or 0) + (FS.ask('Characters', 'count', item, 'bank') or 0)
end

-------------------------------------------------------------------------------------------------------- the visit
-- CITY-08g: what lasts "this visit" (the house's passes, AH-25; the under-floor counts, AH-12a) is kept with it, so a
-- reload at the house keeps it; it ends when he leaves the town, or is found 30 minutes old.
local function visit()
    local s = S:charSaved()
    s.visit = s.visit or {}
    local v = s.visit
    v.passed = v.passed or {}
    v.underFloor = v.underFloor or {}
    return v
end
function S.visitOver()
    local s = S:charSaved()
    if s and s.visit and (next(s.visit.passed or {}) or next(s.visit.underFloor or {})) then s.visit = {} end
    changed()
end
function S.passed(item) return visit().passed[tostring(item)] end
function S.pass(item, why)
    local v = visit()
    local k = tostring(item)
    if v.passed[k] then return false end
    v.passed[k] = {why = why, at = stamp()}
    changed()
    return true
end
local function note(full, short)
    for _, n in ipairs(notes) do if n.full == full then return end end
    notes[#notes + 1] = {full = full, short = short or full}
end
-- AH-21, AH-25: a post the press cannot make is left for this visit with its reason.
local function passSell(item, why)
    if S.pass(item, why) then note(string.format('%s: %s; left for this visit.', nameOf(item), why), string.format('%s (%s)', nameOf(item), why)) end
end

----------------------------------------------------------------------------------------------------------- fates
-- What Selling leaves alone, with why: not loaded, or not its to sell yet (see S.TOOLS); a quest item or a key is its
-- module's; a bag or quiver is the bag rules' (BAG-10, 15), a recipe the crafters' (SELL-04, MAIL-07), a locked box the
-- rogue's (mailed to him, MAIL), his holding bin his (BAG-33).
function S.notOurs(item, it)
    local id = FS.game.itemId(item) or 0
    if S.TOOLS[id] then return 'a crafting tool: one of each is kept' end
    if S.BOOKS[id] then return 'a library book (BAG-35)' end
    if it.name and it.name:find('^Scroll: ') then return "a scroll for the mage's Comprehend Scroll (BAG-37)" end
    local c = it.classId
    if c == S.CLASS.quest then return 'a quest item' end
    if c == S.CLASS.key then return 'a key' end
    -- a bag is the bag rules' (BAG-10..17); one they gave up (no bag or bank bag slot of anyone takes it) sells as
    -- anything else (BAG-02)
    if (c == S.CLASS.container or c == S.CLASS.quiver) and not FS.ask('Bags', 'givenUp', tostring(item)) then
        return 'a bag: the bag rules judge it (BAG-10)'
    end
    -- SELL-04a (12-04, the AH audit): a recipe one of his characters can still learn is the crafters' (MAIL-07 sends
    -- it); one none of them can use sells as anything else (Mail's canLearn: false only when none can)
    if c == S.CLASS.recipe and FS.ask('Mail', 'canLearn', tostring(item)) ~= false then
        return 'a recipe one of your characters can learn: the crafters judge it (SELL-04)'
    end
    local l = FS.ask('Bags', 'looks', tostring(item))
    if l and (l.locked or l.lockable) then return 'a locked box: the rogue opens it' end
    -- FIGHT-21a: ammo weaker than the slot's goes to a vendor whatever the house pays (the Hunter module's `sells`)
    if FS.ask('Hunter', 'weakerAmmo', tostring(item)) then return "weaker ammo than the slot's: a vendor takes it (FIGHT-21a)" end
    if FS.ask('Bags', 'binned', tostring(item)) then return 'in your holding bin (BAG-33)' end
    -- BAG-03 sells a trade good no plan needs; until a Crafting module says what its routes need (11-28, his "do
    -- whatever you think is best"), a profession's materials wait in the bank rather than a route's going for sale
    -- (what the banker bought to flip is never a route material: it is sold, AH-62)
    if c == S.CLASS.tradeGoods and FS.state('Craft routes') ~= 'ready' and not FS.ask('Flips', 'holds', tostring(item)) then
        return "a profession's material: it waits until Crafting says what the routes need"
    end
    return nil
end

-- How many one listing would hold (AH-20 posts what is held): one piece of what does not stack, everything held of
-- what does.
local function listingCount(item, count, it)
    if (it.stack or 1) <= 1 then return count end
    return math.max(count, held(item))
end

-- Why the vendor takes a stack the house could sell, on the usual price (Rules/Sell.lua reasonOf): SELL-06 (the house
-- gave up, has no price, or it nets under the minimum listing), SELL-07 (a white stack under the junk limit), SELL-05
-- (the vendor pays at least 90% of the house's net). Nothing: the house nets more.
-- "No price" means the app's feed for this market lacks the item; with no feed at all (the app has not written one) it
-- means nothing, and nothing goes to a vendor on that guess (Q-BANK-09).
function S.feedCovers()
    local m = S.market()
    for _, x in ipairs(FS.ask('Prices', 'markets') or {}) do if x == m then return true end end
    return false
end
function S.vendorReason(item, count, it, word)
    if word == 'no' then return 'SELL-06', 'The house will not sell it at a profit' end
    local usual = S.usual(item)
    local net = usual and usual * (1 - S.CUT)
    if not net then
        if not S.feedCovers() then
            -- SELL-07a (11-30: "why are you keeping old gear and old food and water in my bags": Corwin Farstride on the
            -- Forever realm, whose house we have no prices for, kept a Worn Dagger and water for a price that never came):
            -- with no house prices for his realm, common gear, food or drink worth little at a vendor is junk (a
            -- material waits: it may be worth far more at the house)
            if (it.quality or 0) <= 1 and S.JUNK_CLASSES[it.classId or -1] then
                local limit = math.max(S.JUNK_FLOOR, math.floor(FS.game.money() * S.JUNK_SHARE))
                if S.vendorPrice(item) * math.max(count, held(item)) < limit then
                    return 'SELL-07', 'No house prices for your realm, and a vendor pays little for it'
                end
            end
            return nil
        end
        return 'SELL-06', 'The house has no price for it'
    end
    if net * listingCount(item, count, it) < S.minListing() then
        return 'SELL-06', 'Under the minimum listing at the house'
    end
    if (it.quality or 0) <= 1 then
        local limit = math.max(S.JUNK_FLOOR, math.floor(FS.game.money() * S.JUNK_SHARE))
        if net * math.max(count, held(item)) < limit then return 'SELL-07', 'Under the junk limit' end
    end
    if S.vendorPrice(item) >= S.VENDOR_WINS * net then return 'SELL-05', 'The vendor pays about what the house would' end
    return nil
end

-- AH-66 (11-29: 21 Reinforced Woolen Shoulders posted, 26 a week selling; "4. yes" to posting about a week's sales and
-- vendoring the rest): of an item our scans saw sell (AH-59c), the house gets about a week of its sales, what is listed
-- already counted first, then the stacks held in order (the bags, then the bank, by bag and slot); the rest goes to a
-- vendor (or, worth more disenchanted, to the enchanter, PROF-44). An item with no such proof keeps the house's check.
function S.weekRoom(item)
    local ok, _, week = FS.ask('Craft routes', 'confirmed', item)
    if not ok or not week then return nil, nil end
    local listed = 0
    for _, l in ipairs(S.listings()) do if tostring(l.item) == tostring(item) then listed = listed + (l.count or 1) end end
    return math.max(0, math.floor(week) - listed), math.floor(week)
end
local function unitsBefore(item, st)
    local n = 0
    local mine = tostring(item)
    local function walk(where)
        local bags = {}
        for bag in pairs(FS.ask('Characters', where) or {}) do if type(bag) == 'number' then bags[#bags + 1] = bag end end
        table.sort(bags)
        for _, bag in ipairs(bags) do
            local cont = (FS.ask('Characters', where) or {})[bag]
            local slots = {}
            for slot, e in pairs(type(cont) == 'table' and type(cont.items) == 'table' and cont.items or {}) do
                if tostring(FS.game.itemId(e.item)) == mine then slots[#slots + 1] = {slot = slot, count = e.count or 1} end
            end
            table.sort(slots, function(a, b) return a.slot < b.slot end)
            for _, x in ipairs(slots) do
                if where == (st.place or 'bags') and bag == st.bag and x.slot == st.slot then return true end
                n = n + x.count
            end
        end
        return false
    end
    if walk('bags') then return n end
    if (st.place or 'bags') == 'bank' and walk('bank') then return n end
    return n
end
S.unitsBefore = unitsBefore

-- The fate of a stack nothing claims (Bags' `sells` hook, BAG-02): {fate = 'house'|'vendor'|'bank', rule, why, value} or
-- nothing (it waits in the bank for the house's check, BANK-07). st = {item, count, bound, damaged}.
S.GEAR_CLASSES = {[2] = true, [4] = true}                -- SELL-07b: weapons, armour
function S.fate(st)
    local item = tostring(st.item)
    local it = info(item)
    if not it or S.notOurs(item, it) then return nil end                     -- Q-ITEM-02: nothing on a guess
    if S.justBought(item) then return nil end                                -- SELL-20
    if (it.quality or 0) == 0 then return nil end                            -- SELL-01: grey is Vendor's junk
    local count = st.count or 1
    local vendor = S.vendorPrice(item)
    -- AH-62 (ArthasForever2's flip stock fate): bought to resell, it waits in the bank until a way out pays its cost
    local cost = S.heldCost(item)
    local function waitCost()
        return {fate = 'bank', rule = 'AH-62', why = string.format('Bought to resell at %s each: it waits until the house pays more (AH-62)', money(cost))}
    end
    local function toVendor(rule, why)
        if vendor <= 0 then return nil end                                   -- SELL-08: no vendor buys it
        if cost and vendor < cost * S.VENDOR_WINS then return waitCost() end -- AH-62: never sold under its cost
        return {fate = 'vendor', rule = rule, why = why .. ' (' .. rule .. ')', value = vendor * count}
    end
    if st.bound then return toVendor('SELL-06', 'Bound: the house cannot take it') end
    if st.damaged then return toVendor('SELL-06', 'Damaged: the house will not take it until repaired') end   -- AH-21b
    -- SELL-07b (11-30 later, his pick "vendor unless proven": "why are all these white armor pieces waiting on the bank?
    -- and why itsn't it selling the white weapons?"): a white weapon or piece of armour nothing keeps goes to a vendor
    -- unless our scans saw it sell (AH-59c's proof); a listing alone is no sale
    if (it.quality or 0) == 1 and S.GEAR_CLASSES[it.classId or -1] and not S.proven(item) then
        local v = toVendor('SELL-07b', 'White gear our scans never saw sell')
        if v then return v end
    end
    -- the house's word (Rules/Sell.lua houseSays): 'no' when it gave up (AH-12, 12a, 21a) or its check within the hour
    -- says it cannot sell at a profit; 'yes' with the quote; nothing: no word, the usual price stands in
    local word, q
    if S.gaveUp(item, count) then word = 'no'
    else
        local check = S.check(item, S.LIVE)
        if check then
            q = S.quote(item, count, check)
            if q.action == 'post' then word = 'yes' elseif not S.WAITS[q.code] then word = 'no' end
        end
    end
    local rule, why = S.vendorReason(item, count, it, word)
    if rule == 'SELL-07' then return toVendor(rule, why) end                 -- junk, whatever the house pays
    -- AH-01, CITY-20: the house only on its own check within the hour, not passed this visit (AH-25); DATA-05: a vendor
    -- paying 90% of the house's net wins (SELL-05)
    -- AH-66: past a week of its sales, what is left goes to a vendor (never under what it cost, AH-62)
    local function pastWeek()
        if not st.bag then return nil end
        local room, week = S.weekRoom(item)
        if not room or unitsBefore(item, st) < room then return nil end
        return toVendor('AH-66', string.format('A week of its sales (%d) is listed or going to the house already', week))
            or {fate = 'bank', rule = 'AH-66', why = 'A week of its sales is listed already: it waits in the bank (AH-66)'}
    end
    if word == 'yes' and not S.passed(item) then
        local over = pastWeek()
        if over then return over end
        if cost and q.net / q.count < cost then return waitCost() end        -- AH-62: the house must pay its cost
        local value = S.sellValue(down(q.net * count / q.count))
        if vendor * count > value then return toVendor('SELL-05', 'The vendor pays about what the house would') end
        return {fate = 'house', rule = 'AH-01', why = 'For the house: ' .. tostring(q.why) .. ' (AH-01)', value = value,
                unit = q.unit, posts = q.count}
    end
    if rule then return toVendor(rule, why) end
    -- FARM-57 (11-29: "2. yes"): farming, what sells often (the sales proof, AH-59c: 10 sales his scans saw in 7 days, on
    -- 3 days) goes to the house before the bank: a stop there on the feed's price; its own search still runs there
    -- before anything is posted (AH-23), and what that search turns down goes to the bank after all
    if not q and word == nil and FS.ask('Director', 'mode') == 'Farming' and S.proven(item) then
        local usual = S.usual(item)
        local over = pastWeek()
        if over then return over end
        if usual and usual > 0 then
            return {fate = 'house', rule = 'FARM-57', unchecked = true, unit = usual,
                    value = S.sellValue(down(usual * (1 - S.CUT) * count)),
                    why = 'For the house: it sells often, so its price is searched there before it posts (FARM-57)'}
        end
    end
    -- BANK-07: the house's own check says to wait for a better day: banked for its next check, saying why
    if q and q.action == 'hold' then return {fate = 'bank', rule = 'BANK-07', why = 'Waits in the bank for the house: ' .. tostring(q.why) .. ' (BANK-07)'} end
    return nil
end

------------------------------------------------------------------------------------------------- what to check
-- Whether the house might take a stack (Game/House.lua mightSell): one it would sell or bank, and one the vendor takes
-- only when the house could beat the vendor (its usual price does, or it is gear priced by item level, AH-16).
local function mightSell(st, fate)
    local item = tostring(st.item)
    local it = info(item)
    if not it or S.notOurs(item, it) or st.bound or st.damaged or (it.quality or 0) == 0 or S.justBought(item) then return false end
    if S.passed(item) then return false end
    if fate and fate.fate == 'vendor' then
        local usual = S.usual(item)
        if usual and usual * (1 - S.CUT) * S.VENDOR_WINS > S.vendorPrice(item) then return true end
        return S.ladderLevel(item) ~= nil
    end
    return true
end

-- AH-27, AH-31: the bags' stacks nothing claims first, then the bank's.
function S.houseChecks()
    local out, seen = {}, {}
    for _, f in ipairs(FS.ask('Bags', 'fates') or {}) do
        if f.free and not seen[f.item] and mightSell(f, f) then
            seen[f.item] = true
            out[#out + 1] = {item = f.item, bag = f.bag, slot = f.slot, order = 1, why = 'In your bags: is it worth posting?'}
        end
    end
    local bankFree = FS.ask('Bags', 'bankFree') or {}           -- BAG-05c: beyond what the quests ask for is free too
    for bag, c in pairs(FS.ask('Characters', 'bank') or {}) do
        for slot, e in pairs(type(c) == 'table' and type(c.items) == 'table' and c.items or {}) do
            local free = bankFree[bag .. ':' .. slot] == true
            -- 11-29 (Idlewood's bank: Dreamsinger Legguards, Raider's Belt, Soldier's Armor, spares Gear lets go, never
            -- searched, so never out of the bank): gear Gear has let go is searched as anything else
            local gear = FS.ask('Bags', 'isGear', e.item)
            if free and not seen[e.item] and (not gear or FS.ask('Gear', 'spare', e.item) == true) and mightSell(e) then
                seen[e.item] = true
                out[#out + 1] = {item = e.item, order = 3, why = 'In your bank: is it worth posting?'}
            end
        end
    end
    return out
end

--------------------------------------------------------------------------------------------------------- posting
-- What goes to the house now: Bags' 'house' fates in the bags, by item, the most worth first: {item, name, count, value,
-- why, stacks = {{bag, slot, count}}}. Read at most once a second (and again when the bags or a check change).
function S.forHouse()
    if memo.house and memo.houseGen == memo.gen and now() - memo.houseAt < 1 then return memo.house end
    local by, out = {}, {}
    for _, f in ipairs(FS.ask('Bags', 'fates') or {}) do
        if f.fate == 'house' then
            local g = by[f.item]
            if not g then
                g = {item = f.item, name = f.name or nameOf(f.item), count = 0, value = 0, why = f.why, stacks = {}}
                by[f.item] = g
                out[#out + 1] = g
            end
            g.count = g.count + (f.count or 1)
            g.value = g.value + (f.value or 0)
            g.stacks[#g.stacks + 1] = {bag = f.bag, slot = f.slot, count = f.count}
        end
    end
    table.sort(out, function(a, b) if a.value ~= b.value then return a.value > b.value end return a.item < b.item end)
    memo.house, memo.houseGen, memo.houseAt = out, memo.gen, now()
    return out
end

-- AH-65a (12-04: "when its done the todo button just briefly shows what i had just posted then it changes to the new item
-- to post"): the house answers a post before the bags lose it, so a post done holds the row greyed until a read of the
-- bags moves the item (or their count of it already moved from the press's, or S.POSTED_HOLD s pass); it comes out of
-- grey on the next listing. The post held, or nil.
local function inBags(item) return FS.ask('Characters', 'count', item, 'bags') or 0 end
function S.settling()
    local p = posted
    if not p then return nil end
    if p.bagsRead or not p.bagsAt or inBags(p.item) ~= p.bagsAt or now() - (p.doneAt or 0) >= S.POSTED_HOLD then
        posted = nil
        return nil
    end
    return p
end

-- Hours of a listing from `from` that fall in his busy hours, on this computer's clock (Q-AH-39).
function S.busyHours(from, hours)
    local n = 0
    for t = from, from + hours * 3600 - 1, 900 do
        local h = FS.game.localHour(t)
        if h and h >= S.BUSY_FROM and h < S.BUSY_TO then n = n + 900 end
    end
    return n / 3600
end

-- AH-05: 24 h. 8 h only for a moving price, with at least half of it in the busy hours, and never when 24 h costs the
-- same deposit.
function S.duration(item, commodity, n, slot)
    local p = S.price(item)
    local moving = p and (p.ref or 0) > 0 and (p.last or 0) > 0 and math.abs(p.last - p.ref) / p.ref > S.MOVING
    if not moving then return 3 end
    if S.busyHours(stamp(), S.HOURS[2]) < S.HOURS[2] * 0.5 then return 3 end
    local id = FS.game.itemId(item)
    local d8 = FS.game.houseDeposit(id, slot.bag, slot.slot, commodity, n, 2)
    local d24 = FS.game.houseDeposit(id, slot.bag, slot.slot, commodity, n, 3)
    if d8 and d24 and d8 >= d24 then return 3 end
    return 2
end

-- The post a press would make for an item, or nothing, why, and what to do instead: 'check' (search it first), 'pass'
-- (leave it for this visit), 'wait' (not in the bags).
function S.preparePost(g, dry)
    local key = g.item
    local check, age = S.check(key, S.LIVE)
    if not check or age > S.REUSE then return nil, 'checking its price first', 'check' end    -- AH-23, AH-30
    if check.commodity == nil and not kindAsked[key] then                                    -- Q-AH-17: the kind first
        if not dry then kindAsked[key] = true end
        return nil, 'checking how the house lists it', 'check'
    end
    local commodity = S.commodity(key, check)
    -- the plan's own stacks; Q-AH-21: what the bags hold now, never a count from the check
    local slot, have = nil, 0
    for _, x in ipairs(g.stacks) do
        local s = FS.game.slotItem(x.bag, x.slot)
        if s and s.item == key then
            have = have + math.min(s.count, x.count or s.count)
            if not slot and not s.locked then slot = {bag = x.bag, slot = x.slot} end
        end
    end
    if not slot or have <= 0 then return nil, 'not in your bags', 'wait' end
    local n = commodity and have or 1
    local q = S.quote(key, n, check)
    if q.action ~= 'post' then return nil, q.why, 'pass' end
    n = q.count
    local duration = S.duration(key, commodity, n, slot)
    local id = FS.game.itemId(key)
    local deposit = FS.game.houseDeposit(id, slot.bag, slot.slot, commodity, n, duration)
        or S.deposit(key, n, duration, nil, commodity)
    local purse = FS.game.money()
    if deposit > purse then                                                                   -- AH-21, Q-AH-22
        return nil, string.format('the deposit is %s and you have %s', money(deposit), money(purse)), 'pass'
    end
    return {item = key, id = id, name = g.name or nameOf(key), bag = slot.bag, slot = slot.slot, n = n, unit = q.unit,
            bid = q.bid, duration = duration, commodity = commodity, deposit = deposit, why = q.why, code = q.code,
            copperTest = (not commodity) and q.unit % 100 ~= 0 or nil}
end

-- What we listed (the auction it became, AH-26), the last ask (AH-14, AH-16); posted at last, the counts start again.
function S.listings(mkt)
    local s = S:saved()
    s.listings = s.listings or {}
    mkt = mkt or S.market()
    s.listings[mkt] = s.listings[mkt] or {}
    return s.listings[mkt]
end
function S.recordListing(p)
    local t = stamp()
    local keep = {}
    for _, l in ipairs(S.listings()) do
        if t - (l.at or 0) < (S.HOURS[l.duration or 3] + 48) * 3600 then keep[#keep + 1] = l end
    end
    keep[#keep + 1] = {item = p.item, name = p.name, count = p.n, unit = p.unit, deposit = p.deposit, duration = p.duration,
                       at = t, auction = p.auction, char = me()}
    S:saved().listings[S.market()] = keep
    setRecord(p.item, function(r)
        r.ask = p.unit
        r.refused, r.refusedWhy, r.underFloor = nil, nil, nil          -- AH-21a, AH-12a
        r.relist, r.bankTrip = nil, nil                                -- AH-26: relisted; BANK-08: posted at last
    end)
end

-- AH-19b: the house's answer to a single item priced with copper, kept for good.
function S.copperAnswer(p, ok)
    if not (p and p.copperTest) then return end
    local q = quirks()
    if q.copper == ok then return end
    q.copper, q.at = ok, stamp()
    say(ok and 'The house takes copper in a single item\'s price: whole silver is no longer needed.'
        or 'The house refused copper in a single item\'s price: back to whole silver.')
end

-- AH-21a: a refusal counts once a visit, kept with the item and its reason; one that stays gives the house up at once.
function S.recordRefusal(item, why)
    local r = setRecord(item, function(x)
        x.refused = (x.refused or 0) + 1
        if S.FINAL[why] then x.refused = math.max(x.refused, S.REFUSED_GIVE_UP) end
        x.refusedWhy = why
    end)
    return r.refused
end

function S.afterPost(p, result, why)
    if pending == p then pending = nil end
    if confirming == p then confirming = nil end
    p.gen = (p.gen or 0) + 1
    p.over = true
    if result == 'done' then
        posted, p.doneAt = p, now()                                                          -- AH-65a
        S:after(S.POSTED_HOLD + 0.1, function() if posted == p then S.show() end end, 'posted hold')
        S.copperAnswer(p, true)
        S.recordListing(p)
        say(string.format('Posted %d %s at %s each.', p.n, p.name, money(p.unit)))          -- AH-64: posted still says so
        S:log('posted', {item = p.item, n = p.n, unit = p.unit, deposit = p.deposit, duration = p.duration, at = stamp(), char = me()})
        S:announce('posted', p.item, p.n, p.unit, p.deposit)
        changed()
        S.show()
        return
    end
    -- AH-19b: a single item with copper refused: whole silver from now on, no refusal counted against the item
    if p.copperTest then
        S.copperAnswer(p, false)
        say(p.name .. ' was not posted: the house wants whole silver. Press again to post it in whole silver.')
        changed()
        S.show()
        return
    end
    local reason = why or 'no answer from the house'
    local first = S.pass(p.item, reason)                                                      -- AH-21, AH-25
    if first and p.refusal and not S.PASSING[p.refusal] then
        local n = S.recordRefusal(p.item, p.refusal)
        if n >= S.REFUSED_GIVE_UP then
            note(string.format('%s was not posted (%s): the house refused it on %d visits running, so it goes to a vendor (or waits in the bank if none buys it).',
                p.name, reason, n), p.name .. ' (refused: to a vendor)')
            S.show()
            return
        end
    end
    note(string.format('%s was not posted (%s); left for this visit.', p.name, reason), p.name .. ' (not posted)')
    S.show()
end

-- Q-SEC-01: called only inside his press. The post is pending before the call (Q-AH-23: a refusal can come during it);
-- AH-21: unanswered for 8 s it is let go; Q-AH-24: a post that answers true is confirmed in the same press.
function S.post(p, confirm)
    p.actedAt = now()
    pending = p
    p.gen = (p.gen or 0) + 1
    local gen = p.gen
    S:after(S.POST_WAIT, function()
        if pending == p and p.gen == gen then S.afterPost(p, 'failed', 'no answer from the house') end
    end, 'post wait')
    local ok, answer = FS.game.housePost(p, confirm)
    if p.over then return end
    if not ok then S.afterPost(p, 'failed', 'the house refused the post'); return end
    if answer == true and not confirm then FS.game.housePost(p, true) end
    S.show()
end

function S.press()
    if not open then say('Go to the auction house first: the arrow points to it.'); return end
    if FS.ask('Auction', 'scanning') then say(S.STAY .. '.'); return end                   -- AH-34
    if pending or S.settling() or (FS.ask('House checks', 'left') or 0) > 0 then return end     -- AH-27, AH-42, AH-65a
    if confirming then                                                                     -- AH-22: this press confirms
        local p = confirming
        confirming = nil
        p.over = nil
        S.post(p, true)
        return
    end
    for _, g in ipairs(S.forHouse()) do
        if not S.passed(g.item) then
            local p, why, kind = S.preparePost(g)
            if p then p.bagsAt = inBags(p.item); S.post(p); return end                       -- AH-65a: before the post
            if kind == 'check' then                                                        -- AH-23: its check first
                S:announce('checkFirst', g.item, g.stacks[1] and g.stacks[1].bag, g.stacks[1] and g.stacks[1].slot)
                S.show()
                return
            end
            if kind == 'pass' then passSell(g.item, why) end
        end
    end
    S.show()
end

------------------------------------------------------------------------------------------------------------- rows
-- At the house: one row the press posts with, the next listing's price each and its total (AH-24); greyed while the
-- checks run (AH-28), a scan runs (AH-34) or the house answers a post (AH-42). Away, in a town: a stop at the house,
-- only for what its own check said yes to within the hour (CITY-20).
function S.show()
    if not open then S:drop('post'); S.showAway(); return end
    S:drop('house')
    local groups = S.forHouse()
    local left = FS.ask('House checks', 'left') or 0
    -- AH-28a: while any check runs it says so, whatever there is to post yet; UI-28a (12-06): a scan too
    local scan = FS.ask('Auction', 'scanning')
    if #groups == 0 and not pending and not confirming and left == 0 and not scan then S:drop('post'); return end
    -- 11-29 ("this tooltip on the button is too long": every listing's why, 14 of them): the next few by name, the
    -- rest counted; each one's price and why is on the House tab
    local list = {}
    for i, g in ipairs(groups) do if i <= S.TIP_NAMES then list[#list + 1] = g.count .. ' ' .. tostring(g.name) end end
    local tip = #groups > 0 and string.format('%d to post: %s%s\nEach price and why: the House tab', #groups,
        table.concat(list, ', '), #groups > S.TIP_NAMES and (' and ' .. (#groups - S.TIP_NAMES) .. ' more') or '') or ''
    if scan then
        S:need('post', {words = 'Scanning the house...', urgency = 'now', wait = S.STAY, why = tip,
                        working = FS.ask('House checks', 'working') or {words = 'Scanning the house...'}})   -- UI-28b
        return
    end
    if left > 0 then
        local names = {}
        for _, c in ipairs(FS.ask('House checks', 'checking') or {}) do
            if not c.later then names[#names + 1] = (c.now and 'Searching: ' or 'Check: ') .. tostring(c.name) .. ' (' .. tostring(c.why) .. ')' end
        end
        S:need('post', {words = string.format('Checking prices at the house... %d left', left), urgency = 'now',
                        wait = 'Every check of the visit runs first (AH-27)', why = table.concat(names, '\n'),
                        working = FS.ask('House checks', 'working')})                                        -- UI-28b
        return
    end
    local busy = pending or S.settling()                                                    -- AH-65a: until the bags show it
    if busy then
        local w = string.format('Waiting for the house: %s (%d s)', busy.name, math.max(0, math.floor(now() - (busy.actedAt or now()))))
        S:need('post', {words = w, urgency = 'now', wait = 'the house is answering the post', why = tip,
                        working = {words = w}})                                                           -- UI-28b
        return
    end
    if confirming then
        local c = confirming
        S:need('post', {words = string.format('Confirm %d %s: %s each', c.n, c.name, money(c.unit)), urgency = 'now',
                        why = 'The house asks to confirm this listing (AH-22).\n' .. tip})
        return
    end
    local waiting
    for _, g in ipairs(groups) do
        if not S.passed(g.item) then
            local p, why, kind = S.preparePost(g, true)
            if p then
                S:need('post', {words = string.format('Post %d %s: %s each, %s', p.n, p.name, money(p.unit), money(p.unit * p.n)),
                                urgency = 'now', why = 'Why this price: ' .. tostring(p.why) .. '\n' .. tip})
                return
            end
            if kind == 'check' then
                S:need('post', {words = 'Check the price of ' .. tostring(g.name), urgency = 'now', why = tip})
                return
            end
            if kind == 'pass' then passSell(g.item, why) end
            if kind == 'wait' then waiting = g end
        end
    end
    S:drop('post')
end

function S.showAway()
    if open or not FS.ask('Travel', 'inTown') then S:drop('house'); return end
    local groups = S.forHouse()
    if #groups == 0 then S:drop('house'); return end
    local best, bestYd
    local reach = (FS.setting('Travel', 'townYards') or 300) * 4
    for _, id in ipairs(FS.ask('World', 'places', 'house') or {}) do
        local n = FS.ask('World', 'npc', id)
        local yd = n and n.map and not FS.ask('Auction', 'neutral', n.name) and FS.ask('Travel', 'yards', n)    -- AH-63
        if yd and yd <= reach and (not bestYd or yd < bestYd) then best, bestYd = n, yd end
    end
    if not best then S:drop('house'); return end
    local list = {}
    for _, g in ipairs(groups) do list[#list + 1] = g.count .. ' ' .. tostring(g.name) end
    S:need('house', {words = 'Post ' .. #groups .. (#groups == 1 and ' thing' or ' things') .. ' at the house', urgency = 'soon',
                     why = 'The house said yes to these within the hour (CITY-20):\n' .. table.concat(list, '\n'),
                     place = {map = best.map, x = best.x, y = best.y, name = best.name, npc = best.id}})
end

------------------------------------------------------------------------------------------ how a listing ended (mail)
-- Q-AH-03: a return loses its deposit, booked at the formula rate (what the 1s minimum took over it is the server's).
-- A price that came back is never asked again (AH-14, AH-16).
local function takeListing(mkt, test)
    local list = S.listings(mkt)
    for i, l in ipairs(list) do
        if test(l) then table.remove(list, i); return l end
    end
end
S.takeListing = takeListing

function S.recordReturn(mkt, key, count)
    local listing = takeListing(mkt, function(l) return l.item == key end)
    local formula = S.depositFormula(key, count, listing and listing.duration or 3)
    local lost = listing and listing.deposit and math.min(listing.deposit, formula) or formula
    local r = setRecord(key, function(x)
        x.streak = (x.streak or 0) + 1
        x.lost = (x.lost or 0) + lost
        if x.streak >= S.GIVE_UP then x.gaveUpAt = stamp() end                -- 11-12: parked, tried once a week
        local ask = listing and listing.unit or x.ask
        if ask then x.tried = math.min(x.tried or ask, ask) end
    end, mkt)
    if r.streak == S.GIVE_UP then
        S:log('giveup', {item = key, at = stamp(), why = 'came back unsold 3 times running (AH-12)', char = me()})
    end
    S:announce('returned', key, count, r.streak)
end

function S.recordSale(mkt, name)
    local listing = takeListing(mkt, function(l) return l.name == name end)
    local key = listing and listing.item
    if not key then
        local id = FS.ask('Item data', 'idByName', name)
        key = id and tostring(id)
    end
    if not key then return end
    setRecord(key, function(x)
        x.streak, x.lost, x.tried = 0, 0, nil
        x.cancels, x.chainFirst, x.relist = nil, nil, nil                 -- AH-26: a sale ends the chain of cancels
        x.sold = (x.sold or 0) + 1
    end, mkt)
    S:announce('sold', key)
end

-- Q-MAIL-17, 18: each house mail counted once, by what it says and its expiry within a minute. AH-72a (12-04): mails
-- alike in one read are each counted, each taking its own kept entry (the nearest expiry); a sale's gold is no part of
-- what it says (once taken it is gone, and the sale was counted again), its invoice is. Entries kept before (no v) match
-- on the sender and subject.
function S.readMail()
    if not FS.game.mailShown() then return end
    local s = S:charSaved()
    s.mailSeen = s.mailSeen or {}
    local seen = s.mailSeen
    local t = stamp()
    local mkt = FS.game.market()
    local used = {}
    for i, m in ipairs(FS.game.inbox() or {}) do
        if FS.game.isHouseSender(m.sender) then
            local kind, name = FS.game.houseMailKind(m.subject)
            if kind == 'expired' or kind == 'sold' or kind == 'cancelled' then
                local head = tostring(m.sender) .. '|' .. tostring(m.subject) .. '|'
                local inv = m.invoice
                local parts = {tostring(m.sender), tostring(m.subject), inv and table.concat({tostring(inv.item),
                               tostring(inv.count), tostring(inv.bid), tostring(inv.buyout)}, ',') or ''}
                for _, it in ipairs(m.items or {}) do parts[#parts + 1] = tostring(it.id) .. 'x' .. tostring(it.count or 1) end
                local sig = table.concat(parts, '|')
                local exp = t + (m.daysLeft or 0) * 86400
                local best, gap
                for j, e in ipairs(seen) do
                    local d = math.abs((tonumber(e.exp) or 0) - exp)
                    local same = e.sig == sig or (not e.v and tostring(e.sig):sub(1, #head) == head)
                    if same and d <= 60 and not used[j] and (not gap or d < gap) then best, gap = j, d end
                end
                if best then
                    used[best] = true
                else
                    seen[#seen + 1] = {sig = sig, exp = exp, v = 2}
                    used[#seen] = true
                    if kind == 'expired' then
                        local it = m.items and m.items[1]
                        if it then S.recordReturn(mkt, FS.game.inboxItemKey(i, it.slot) or tostring(it.id), it.count or 1) end
                    elseif kind == 'sold' then
                        S.recordSale(mkt, name)
                    end
                end
            end
        end
    end
    for i = #seen, 1, -1 do if seen[i].exp < t - 60 then table.remove(seen, i) end end
end

------------------------------------------------------------------------------------------------------ the visit's end
-- AH-12a: at each visit's end, every unbound item held whose check says the cheapest sits under its floor counts once
-- for this visit; one the house would take now starts its count again.
function S.noteUnderFloor()
    local v = visit()
    local seen = {}
    for _, where in ipairs({'bags', 'bank'}) do
        for _, c in pairs(FS.ask('Characters', where) or {}) do
            for _, e in pairs(type(c) == 'table' and type(c.items) == 'table' and c.items or {}) do
                local key = e.item
                if key and not e.bound and not seen[key] and not v.underFloor[key] then
                    seen[key] = true
                    local check = S.check(key, S.LIVE)
                    if check then
                        local q = S.quote(key, 1, check)
                        if q.action == 'hold' and q.code == 'below_floor' then
                            setRecord(key, function(x) x.underFloor = (x.underFloor or 0) + 1 end)
                            v.underFloor[key] = true
                        elseif q.action == 'post' and S.record(key).underFloor then
                            setRecord(key, function(x) x.underFloor = nil end)
                        end
                    end
                end
            end
        end
    end
end

----------------------------------------------------------------------------------------------------------- events
S:listen('AUCTION_HOUSE_SHOW', function()
    open = FS.ask('Auction', 'houseOpen') == true                                -- AH-63: never a neutral house
    if not open then return end
    local v = visit()
    if v.last and stamp() - v.last > S.VISIT_GAP then S.visitOver() end           -- CITY-08g
    kindAsked, notes, pending, confirming, posted = {}, {}, nil, nil, nil
    changed()
    S.show()
end)
S:listen('AUCTION_HOUSE_CLOSED', function()
    if not open then return end
    open = false
    S.noteUnderFloor()
    if pending then pending.over = true end
    pending, confirming, posted = nil, nil, nil
    visit().last = stamp()
    if #notes > 0 then                                                          -- AH-64: one line, at closing
        local parts = {}
        for _, n in ipairs(notes) do parts[#parts + 1] = n.short end
        say(string.format('Not done at the house this visit (%d): %s. Each row says why.', #parts, table.concat(parts, ', ')))
    end
    notes = {}
    S.show()
end)
-- CITY-08g: leaving the town ends the visit.
-- 11-29 (his stutter): on a town entered or left only (Travel.changed came every 25 yd)
S:listen('Travel.town', function(inTown) if inTown == false then S.visitOver() end; S.show() end)
local showQueued = false
local function showSoon()                  -- 11-29: in the frame-budgeted queue, once a frame (not inside the bag read)
    if showQueued then return end
    showQueued = true
    S:task(function() showQueued = false; S.show(); return nil end, {label = 'show'})
end
-- OTHER-11q (12-02, "keep going": at a vendor each sale made the house's sale list again): away from the house a burst of
-- bag changes is followed once, a second after it ends; at the house at once
S.SETTLE = 1
local function bagsShow()
    if FS.game.framesShown(FS.game.HOUSE_FRAMES) then showSoon() else FS.settle(S, 'show', S.SETTLE, showSoon) end
end
for _, e in ipairs({'Characters.bags', 'House checks.checked', 'House checks.started', 'House checks.stopped', 'House checks.searching',
                    'Auction.scanStarted', 'Auction.scanned', 'Auction.scanStopped', 'Core.ready'}) do
    S:listen(e, function()
        changed()
        if e == 'Characters.bags' and posted then                                            -- AH-65a: a read of it since
            local id = tostring(FS.game.itemId(posted.item))
            if FS.bagsTouched(function(i) return tostring(i) == id end) then posted.bagsRead = true end
        end
        if e == 'Characters.bags' and FS.ask('Travel', 'inTown') == false then return end   -- the house is in towns
        if e == 'Characters.bags' then bagsShow() else showSoon() end
    end)
end
-- 11-29: the claims worked out anew in the background keep something differently: what goes to the house follows
S:listen('Bags.wants', function(key)
    if key ~= nil and key ~= FS.game.me() then return end
    changed()
    if FS.ask('Travel', 'inTown') ~= false then bagsShow() end
end)
-- Q-AH-16: searched three times and never answered: left for this visit.
S:listen('House checks.unanswered', function(key, by)
    if by == S.name and S.pass(key, 'the house gave no answer') then
        note(nameOf(key) .. ': the house gave no answer; left for this visit.', nameOf(key) .. ' (no answer)')
    end
    S.show()
end)

-- A post's answer (Q-AH-23, 25): created, a red line within 3 s, the house's own error, or a confirm it asks for.
S:listen('AUCTION_HOUSE_AUCTION_CREATED', function(id)
    local p = pending
    if p then p.auction = tonumber(id); S.afterPost(p, 'done') end
end)
S:listen('UI_ERROR_MESSAGE', function(_, msg)
    local p = pending
    if p and p.actedAt and now() - p.actedAt <= S.ERROR_SPAN then S.afterPost(p, 'failed', tostring(msg)) end
end)
S:listen('AUCTION_HOUSE_SHOW_ERROR', function(code)
    local p = pending
    if not p then return end
    p.refusal = FS.game.houseErrorName(code)
    S.afterPost(p, 'failed', 'the house refused it: ' .. p.refusal)
end)
S:listen('AUCTION_HOUSE_POST_ERROR', function()                                -- Q-AH-23: "Internal Auction House Error"
    local p = pending
    if not p then return end
    p.refusal = 'post error'
    S.afterPost(p, 'failed', 'the house refused it')
end)
S:listen('AUCTION_HOUSE_POST_WARNING', function()                              -- AH-22, Q-AH-24: the next press confirms
    local p = pending
    if not p then return end
    pending = nil
    p.gen = (p.gen or 0) + 1
    p.over = true
    confirming = p
    say(p.name .. ': the house asks to confirm this listing. Press again to confirm it.')
    S.show()
end)

S:listen('MAIL_INBOX_UPDATE', function() S:after(0.3, S.readMail, 'house mail') end)    -- Q-MAIL-14
S:listen('MAIL_SHOW', function() S:after(0.3, S.readMail, 'house mail') end)

-- AH-26: a listing cancelled as stuck (Relisting): the chain of cancels, and the relist's price, on its record.
S:listen('Relisting.cancelled', function(c)
    if type(c) ~= 'table' or not c.item then return end
    setRecord(c.item, function(r)
        r.cancels = (r.cancels or 0) + 1
        r.chainFirst = r.chainFirst or c.unit
        r.cancelAt = stamp()
        if c.done then r.relist = {stuck = c.unit, target = c.target, at = stamp()} end
    end)
    if c.done then
        takeListing(S.market(), function(l)
            return (l.auction and l.auction == c.auction) or (not l.auction and l.item == c.item and l.unit == c.unit)
        end)
    end
end)
S:listen('Relisting.note', function(full, short) note(full, short) end)
S:listen('Buying.note', function(full, short) note(full, short) end)              -- AH-64: the buys' too

S:listen('Director.pressed', function(owner, key)
    if owner ~= 'Selling' then return end
    if key == 'post' then S.press()
    elseif key == 'house' then say('Go to the auction house first: the arrow points to it.') end
end)
-- AH-25: his click on an item leaves it for this visit; a second click brings it back (rows never vanish on a click).
S:listen('Selling panel.skip', function(item)
    local k = tostring(item)
    local v = visit()
    if v.passed[k] and v.passed[k].why == S.SKIPPED then v.passed[k] = nil else S.pass(k, S.SKIPPED) end
    changed()
    S.show()
end)

------------------------------------------------------------------------------------------------------------- asks
S:answer('sells', S.fate)
S:answer('houseChecks', S.houseChecks)
S:answer('record', function(item, mkt) return S.record(item, mkt) end)
S:answer('quirks', function() return quirks() end)
S:answer('passed', S.passed)
S:answer('listings', function() return S.listings() end)
-- AH-26: our own posting of an auction, by its auction id, else this character's latest listing of the item at that
-- price. None: posted by hand, left to run.
S:answer('listingOf', function(o)
    local best
    for _, l in ipairs(S.listings()) do if l.auction and l.auction == o.auction then return l end end
    for _, l in ipairs(S.listings()) do
        local unit = l.unit or 0
        local price = o.buyout and (o.buyout == unit or o.buyout == unit * (o.qty or 1) or o.buyout == unit * (l.count or 1))
        if not l.auction and l.item == o.key and (not l.char or l.char == me()) and (l.count or 0) >= (o.qty or 1) and price
                and (not best or (l.at or 0) > (best.at or 0)) then
            best = l
        end
    end
    return best
end)
-- AH-33, AH-41: a post in flight is busy; one waiting for his press is waiting.
S:answer('houseWork', function()
    if not open then return nil end
    if pending then return 'busy' end
    if confirming then return 'waiting' end
    for _, g in ipairs(S.forHouse()) do
        if not S.passed(g.item) then
            local p, _, kind = S.preparePost(g, true)
            if p or kind == 'check' then return 'waiting' end
        end
    end
    return nil
end)
S:answer('debug', function()
    local n, recs = 0, 0
    for _ in pairs(visit().passed) do n = n + 1 end
    for _ in pairs(records()) do recs = recs + 1 end
    -- 12-02 (his Stormwind visit: "needed to post but it got stuck"): what each thing for the house would do now, and
    -- the post row as shown
    local houseNow = {}
    for _, g in ipairs(S.forHouse()) do
        local ok, p, w, kind = pcall(S.preparePost, g, true)
        houseNow[#houseNow + 1] = tostring(g.name) .. ' x' .. tostring(g.count) .. ': '
            .. (not ok and ('error ' .. tostring(p)) or p and string.format('post %d at %s', p.n, money(p.unit))
                or (tostring(kind) .. ', ' .. tostring(w)))
    end
    local row = (FS.needs.get and FS.needs.get(S.name, 'post')) or nil
    return {open = open, pending = pending and pending.item, confirming = confirming and confirming.item, passed = n,
            records = recs, listings = #S.listings(), forHouse = #S.forHouse(), copper = quirks().copper,
            houseNow = houseNow, row = row and (tostring(row.words) .. (row.wait and (' (waits: ' .. tostring(row.wait) .. ')') or ''))}
end)

-------------------------------------------------------------------------------------------------- start and stop
-- ArthasForever2's house records (how his listings ended) and the house's copper answer (AH-19b), carried over once
-- from what the Auction module took of its data (docs/history/REBUILD-DATA.md). Its checks are hours old: never carried.
-- AH-71a (12-04, the AH audit): the realm Forever sells at the CAMWOW house (AH-71), so its records and listings kept
-- under its own market before 12-03 are folded into that market's once: a record the house's market lacks is moved, one
-- it has keeps the newer; the listings join its list.
function S.foldMarkets(s)
    for _, part in ipairs({'records', 'listings'}) do
        local all = s[part]
        if type(all) == 'table' then
            local moves = {}
            for mkt in pairs(all) do
                local region, realm, side = tostring(mkt):match('^([^:]*):(.*):([^:]*)$')
                local to = realm and FS.game.HOUSE_REALM[realm]
                if to then moves[#moves + 1] = {from = mkt, to = region .. ':' .. to .. ':' .. side} end
            end
            for _, mv in ipairs(moves) do
                local old = all[mv.from]
                all[mv.to] = type(all[mv.to]) == 'table' and all[mv.to] or {}
                local into = all[mv.to]
                if type(old) == 'table' and part == 'records' then
                    for item, r in pairs(old) do
                        local have = into[item]
                        if type(have) ~= 'table' or (type(r) == 'table' and (tonumber(r.at) or 0) > (tonumber(have.at) or 0)) then
                            into[item] = r
                        end
                    end
                elseif type(old) == 'table' then
                    for _, l in ipairs(old) do into[#into + 1] = l end
                end
                all[mv.from] = nil
            end
        end
    end
end
S.def.init = function(m)
    local s = m:saved()
    S.foldMarkets(s)                                                          -- AH-71a
    if s.tookCarried then return end
    local carried = FS.ask('Auction', 'carried')
    if type(carried) ~= 'table' then return end
    s.tookCarried = true
    s.records = s.records or {}
    for k, rec in pairs(type(carried.houseRecord) == 'table' and carried.houseRecord or {}) do
        local mkt, item = tostring(k):match('^(.*)|([^|]+)$')
        local v = type(rec) == 'table' and (rec.v ~= nil and rec.v or rec) or nil
        if mkt and item and type(v) == 'table' then
            s.records[mkt] = s.records[mkt] or {}
            if s.records[mkt][item] == nil then s.records[mkt][item] = v end
        end
    end
    local hq = type(carried.houseQuirks) == 'table' and carried.houseQuirks.account
    hq = type(hq) == 'table' and (hq.v ~= nil and hq.v or hq) or nil
    if type(hq) == 'table' and hq.copper ~= nil then quirks().copper = hq.copper end
end
S.def.off = function()
    if pending then pending.over = true end
    pending, confirming, open, posted = nil, nil, false, nil
    S:drop('post')
    S:drop('house')
end
