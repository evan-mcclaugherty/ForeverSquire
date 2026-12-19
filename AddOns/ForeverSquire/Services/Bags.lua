-- ForeverSquire service: Bags (squire/spec/items.md).
-- One fate for every stack in the bags (BAG-01), from what the modules claim and stock: kept in the bags (the field kit,
-- BANK-04), worn ('wear': a piece Gear says to put on, kept in the bags), banked (BANK-05: everything else that waits),
-- sold (Vendor's junk), destroyed ('destroy': bound gear nothing can sell, BAG-29), or left where it is ('wait': gear the
-- Gear module has not judged, an item the client has not loaded, Q-BANK-09: nothing is moved on a guess). A spare piece
-- of gear Gear judged goes the way out. What nothing claims goes to its best way out (BAG-02): each module that answers
-- `sells` may give it the house ('house') or a vendor ('vendor'); with no such answer it waits in the bank for the
-- house's check (BANK-07).
-- The bag rules (BAG-11, 14, 15, 17; Tailoring owns who wears which bag, BAG-10, 12, 16, 17a): a bag no bag slot of
-- anyone takes fills its holder's bank bag slots, the biggest first; an unbound one that would still add slots to anyone
-- waits; a soulbound one nothing needs is vendored; the rest sells as anything else.
-- The bank is judged the same way (BANK-09, BANK-23): what comes out for a vendor, the house or to open (SELL-18, BANK-08,
-- BANK-16), and the dead weight he is asked about at each bank opening (BANK-23a).
local _, FS = ...
local B = FS.module('Bags', {
    job = 'One fate for every stack in the bags and the bank: keep, bank, sell, destroy or wait; boxes opened on the Quick button.',
    saved = {version = 1, limit = 100000},
    init = function(m)
        local b = m:imported()                      -- ArthasForever2's holding bin, dead items and plan buys (docs/history/REBUILD-DATA.md)
        if b ~= nil then m:saved().carried = b end
    end,
})
-- The field kit's own items (BANK-04) that no other module owns yet: the Hearthstone and the gathering tools.
B.FIELD_KIT = {[6948] = 'Hearthstone', [2901] = 'Mining Pick', [7005] = 'Skinning Knife', [6256] = 'Fishing Pole',
               [6365] = 'Strong Fishing Pole', [6366] = 'Darkwood Fishing Pole', [6367] = 'Big Iron Fishing Pole',
               [12225] = 'Blump Family Fishing Pole', [19970] = 'Arcanite Fishing Pole', [5956] = 'Blacksmith Hammer'}
B.TOWN_ONLY = {[5956] = true}                 -- BANK-05: town-only tools wait in the bank (the hammer)
-- BAG-29a (11-29: "gather 20 to combine but i'm not doing that anymore so we can destroy them"): what he no longer wants
-- at all, nothing sells or uses: destroyed one stack a press (the Quick button), taken out of the bank for it.
B.UNWANTED = {[279276] = 'Mathystral Amulet Fragment: not combined any more'}
B.KEY_CLASS, B.QUEST_CLASS, B.CONTAINER_CLASS, B.RECIPE_CLASS = 13, 12, 1, 9
B.WEAPON_CLASS, B.ARMOR_CLASS = 2, 4
B.UNCOMMON, B.RARE = 2, 3                     -- BAG-29: green or lower; BAG-24, BANK-23a: never blue or better
B.QUEST_BOUND = 4                             -- BAG-05a: bound as a quest item

local function me() return FS.game.me() end
local function nameOf(item) return FS.ask('Item data', 'name', FS.game.itemId(item)) or tostring(item) end

-- BAG-33: his holding bin, a character's: {[item key] = time put in}. Seeded once from ArthasForever2's (its holdBin);
-- what he ticks in the vendor sale's list (SELL-09a) goes in and out. Never sold, vendored, mailed, banked, disenchanted
-- or destroyed, before every rule's claim; a thing held nowhere any more leaves it.
function B.bin(key)
    key = key or me()
    local s = B:saved()
    s.bins = s.bins or {}
    if not s.bins[key] then
        local carried = s.carried and s.carried.holdBin
        local old = type(carried) == 'table' and carried[key]
        if type(old) == 'table' and type(old.v) == 'table' then old = old.v end
        local bin = {}
        for item in pairs(type(old) == 'table' and old or {}) do bin[tostring(item)] = FS.game.time() end
        s.bins[key] = bin
    end
    return s.bins[key]
end
local function binKey(item) return tostring(item) end
local function readSlots()                                          -- the bags read (none: not yet, after a login)
    local n = 0
    for _, c in pairs(FS.ask('Characters', 'bags') or {}) do if type(c) == 'table' then n = n + (c.size or 0) end end
    return n
end
function B.inBin(item, key)
    local bin = B.bin(key)
    return bin[binKey(item)] ~= nil or bin[tostring(FS.game.itemId(item) or '')] ~= nil
end
function B.toggleBin(item, key)
    local bin, k = B.bin(key), binKey(item)
    local id = tostring(FS.game.itemId(item) or '')
    if bin[k] or bin[id] then bin[k], bin[id] = nil, nil else bin[k] = FS.game.time() end
    B:announce('bin', item, bin[k] ~= nil)
    return bin[k] ~= nil
end

B:answer('claims', function(key)
    local out = {}
    -- BAG-33: the holding bin's things, all of them where they are, before every rule
    local held = {}
    for _, part in ipairs({'bags', 'bank'}) do
        for bag, c in pairs(FS.ask('Characters', part, key) or {}) do
            for _, e in pairs(type(bag) == 'number' and type(c) == 'table' and type(c.items) == 'table' and c.items or {}) do
                if e.item then held[tostring(e.item)] = true; held[tostring(FS.game.itemId(e.item) or '')] = true end
            end
        end
    end
    local bin = B.bin(key)
    for item in pairs(bin) do
        if held[item] then
            out[#out + 1] = {item = item, where = 'any', bin = true,
                             never = {'sell', 'bank', 'mail', 'destroy', 'disenchant'}, why = 'In your holding bin (BAG-33)'}
        elseif (key == nil or key == me()) and readSlots() > 0 and next(FS.ask('Characters', 'bank') or {}) then
            bin[item] = nil                                              -- held nowhere any more: it leaves the bin
        end
    end
    if not key or key == me() then
        -- BAG-08, BANK-16: what opens rides in the bags, the bank's taken out to be opened (never a locked box: the
        -- rogue's, BAG-32)
        local seen = {}
        for _, part in ipairs({'bags', 'bank'}) do
            for bag, c in pairs(FS.ask('Characters', part) or {}) do
                for _, e in pairs(type(bag) == 'number' and type(c) == 'table' and type(c.items) == 'table' and c.items or {}) do
                    local l = B.looks(e.item)
                    -- BAG-32: a box that can be locked, picked or not, is the Rogue module's (it reads each slot)
                    if l and l.open and not seen[e.item] and not (l.locked or l.lockable) then
                        seen[e.item] = true
                        out[#out + 1] = {item = e.item, where = 'bags', never = {'sell', 'bank', 'mail', 'destroy'},
                                         why = 'Opened by whoever holds it (BAG-08)'}
                    end
                end
            end
        end
    end
    for id, name in pairs(B.FIELD_KIT) do
        if not B.TOWN_ONLY[id] then
            out[#out + 1] = {item = id, count = 1, where = 'bags', never = {'sell', 'mail', 'destroy'}, why = name .. ': field kit (BANK-04)'}
        end
    end
    return out
end)

-- Every module's claims and stock for this character, by item: {bags = n or 'all', bank = true, any = true, never = set,
-- why = {...}}. An id claim covers every suffix of the item.
-- 11-29 (his city stutter): worked out as a pass, a module a step, so it can be done a few modules a frame in the
-- background (below); B.wants does the whole pass at once. Enchanting's claims need everyone else's (what it may
-- disenchant), so it is asked last and handed what the others claimed in this same pass (`claimedBy`).
-- OTHER-11p (12-02, "keep going": a whole bag plan asked every module again, ~348 KB of throwaway in a capital, and at a
-- counter each sale, take or buy made another): a module's claims or stock list stands from pass to pass while nothing it
-- covers moved: no kind of item new to him (a stack sold away moves only the lists it is on), nothing else on the watch
-- list said (a quest, gear, the
-- bank, settings), none of the items on its list moved in the bags, and B.MODULE_KEEP seconds at most; what a press does
-- gets the moment's own (OTHER-11h). Enchanting, which weighs what the others keep, stands only when they all did.
B.MODULE_KEEP = 30
local listCache = {}                    -- [kind|module|key] = {list, psig, kseq, at, seq, items}
local bagSeq, seenSeq, movedAt = 0, nil, {}
B:listen('Characters.bags', function()
    bagSeq = bagSeq + 1
    seenSeq = FS.ask('Characters', 'bagsSeq')
    local ch = FS.ask('Characters', 'bagsChanged')
    if type(ch) ~= 'table' or ch.all then movedAt['*'] = bagSeq; return end
    for k in pairs(ch) do if k ~= 'kinds' and k ~= 'containers' then movedAt[k] = bagSeq end end
end)
local planSig, kinds                    -- below (the watch list less the bags' reads; Characters' bagKinds)
-- a module's list stands when the last of an item went (that item is on the lists it moves); only a new kind is news to all
local function arrivals() return FS.ask('Characters', 'bagArrivals') end
local function listOf(p, kind, name, key)
    local ck = kind .. '|' .. name .. '|' .. tostring(key)
    local c = listCache[ck]
    if c and not B.passFresh and FS.ask('Characters', 'bagsSeq') == seenSeq and c.psig == planSig() and c.kseq == arrivals()
            and FS.game.now() - c.at < B.MODULE_KEEP and (movedAt['*'] or 0) <= c.seq
            and not (B.CLAIM_LAST[name] and p.redone) then
        local moved = false
        for k in pairs(c.items) do if (movedAt[k] or 0) > c.seq then moved = true; break end end
        if not moved then return c.list end
    end
    local list = FS.ask(name, kind, key)
    list = type(list) == 'table' and list or {}
    local items = {}
    for _, e in ipairs(list) do
        if e.item ~= nil then
            items[tostring(e.item)] = true
            local id = FS.game.itemId(e.item)
            if id then items[tostring(id)] = true end
        end
    end
    listCache[ck] = {list = list, psig = planSig(), kseq = arrivals(), at = FS.game.now(), seq = bagSeq, items = items}
    p.redone = true
    return list
end
function B.newPass(key)
    local p = {key = key or me(), out = {}, per = {}, so = {}, steps = {}, i = 0, lists = {claims = {}, stock = {}}}
    local last = {}
    for _, name in ipairs(FS.answering('claims')) do
        if B.CLAIM_LAST[name] then last[#last + 1] = name else p.steps[#p.steps + 1] = {'claims', name} end
    end
    for _, name in ipairs(last) do p.steps[#p.steps + 1] = {'claims', name} end
    for _, name in ipairs(FS.answering('stock')) do p.steps[#p.steps + 1] = {'stock', name} end
    return p
end
local function rec(p, item)
    local k = tostring(item)
    p.out[k] = p.out[k] or {bags = 0, never = {}, why = {}}
    return p.out[k], k
end
local function want(p, k, name, n)
    local per = p.per
    per[k] = per[k] or {}
    local cur = per[k][name]
    if n == 'all' or cur == 'all' then per[k][name] = 'all'
    else per[k][name] = math.max(cur or 0, n or 0) end
end
-- One module of the pass; true once the pass has asked them all.
function B.step(p)
    p.i = p.i + 1
    local st = p.steps[p.i]
    if not st then return true end
    local kind, name, key = st[1], st[2], p.key
    if kind == 'claims' then
        local outer = B.inPass[key]
        B.inPass[key] = p.so
        local list = listOf(p, 'claims', name, key)                                  -- OTHER-11p
        B.inPass[key] = outer
        p.lists.claims[name] = type(list) == 'table' and list or {}
        for _, c in ipairs(list or {}) do
            local r, k = rec(p, c.item)
            r.by = r.by or {}
            r.by[name] = true
            if not B.CLAIM_LAST[name] then p.so[k] = true end
            -- BAG-05c (12-01: "you only need to keep the amount the quest is asking for"): a quest's claim of only its
            -- count (`only`, `quests` = {[quest id] = how many}) keeps that many, a quest claimed by two modules counted
            -- once; its nevers hold for what it keeps, and a stack beyond is free unless another claim keeps it
            if c.only and c.count then
                r.onlyQuests = r.onlyQuests or {}
                for q, n in pairs(c.quests or {[name] = c.count}) do r.onlyQuests[q] = math.max(r.onlyQuests[q] or 0, n) end
                r.onlyNever = r.onlyNever or {}
                for _, n in ipairs(c.never or {}) do r.onlyNever[n] = true end
            else
                r.notOnly = true
                if c.where == 'bags' then want(p, k, name, c.count == nil and 'all' or c.count)
                elseif c.where == 'bank' then r.bank = true
                else r.any = true end
                for _, n in ipairs(c.never or {}) do r.never[n] = true end
            end
            r.why[#r.why + 1] = c.why or name
            if c.wear then r.wear = true end                 -- Gear: a piece to put on (the 'wear' fate)
            if c.mail then r.mail = (r.mail or 0) + c.mail end   -- FARM-55: held in the bags to be mailed
        end
    else
        local list = listOf(p, 'stock', name, key)                                   -- OTHER-11p
        p.lists.stock[name] = type(list) == 'table' and list or {}
        for _, stk in ipairs(list or {}) do
            local r, k = rec(p, stk.item)
            if stk.only and stk.quests and (stk.bank or 0) == 0 then   -- BAG-05c: a quest's own need, counted once
                r.onlyQuests = r.onlyQuests or {}
                for q, n in pairs(stk.quests) do r.onlyQuests[q] = math.max(r.onlyQuests[q] or 0, n) end
            else
                r.notOnly = true
                want(p, k, name, stk.bags or 0)
            end
            if (stk.bank or 0) > 0 then r.bank = true end
            r.why[#r.why + 1] = stk.why or name
        end
    end
    return p.i >= #p.steps
end
-- The pass's answer: one module's claim and stock of an item are one need (the larger); different modules' needs add up.
function B.finish(p)
    for k, r in pairs(p.out) do                               -- BAG-05c: the quests' counts, each quest once
        if r.onlyQuests then
            local n = 0
            for _, v in pairs(r.onlyQuests) do n = n + v end
            p.per[k] = p.per[k] or {}
            p.per[k]['(quests)'] = n
            r.only = not r.notOnly or nil
        end
    end
    for k, mods in pairs(p.per) do
        local total = 0
        for _, n in pairs(mods) do
            if n == 'all' then total = 'all'; break end
            total = total + n
        end
        p.out[k].bags = total
    end
    return p.out
end
function B.wants(key)
    local p = B.newPass(key)
    while not B.step(p) do end
    return B.finish(p), p.lists
end

B.CLAIM_LAST = {Enchanting = true}
B.inPass = {}
-- Every item some module other than `except` claims, {[item key] = true}: during a claims pass what was claimed so far
-- (the modules asked last are handed the others'), else from the shared wants.
local claimedMemo = setmetatable({}, {__mode = 'k'})
function B.claimedBy(key, except)
    key = key or me()
    local so = B.inPass[key]
    if so then return so end
    -- only a whole answer already shared: working one out here (inside the asker's own work) could store one without it
    local wants = B.sharedWants and B.sharedWants(key)
    if not wants then return nil end
    local byExcept = claimedMemo[wants]
    if not byExcept then byExcept = {}; claimedMemo[wants] = byExcept end
    local m = byExcept[except or '']
    if m then return m end
    m = {}
    for k, w in pairs(wants) do
        for name in pairs(w.by or {}) do
            if name ~= except then m[k] = true; break end
        end
    end
    byExcept[except or ''] = m
    return m
end

local function wantOf(wants, item)
    return wants[item] or wants[tostring(FS.game.itemId(item))]
end

-- Gear the Gear module judges: anything worn but a bag (the item list's slot 18 is a bag).
function B.isGear(it)
    if type(it) ~= 'table' then return false end
    -- FIGHT-15..21: ammo (the item list's slot 24) is the Hunter module's, never gear: what it does not keep goes the
    -- ways out (a weaker kind to a vendor, FIGHT-21a)
    if it.equipLoc == 'INVTYPE_AMMO' or (not it.equipLoc and it.slot == 24) then return false end
    return (it.equipLoc and it.equipLoc ~= '' and it.equipLoc ~= 'INVTYPE_BAG') or (not it.equipLoc and (it.slot or 0) > 0 and it.slot ~= 18) or false
end

-- BAG-02: a stack nothing claims, offered to the modules that sell (Selling: the house or a vendor, SELL-05, 06, 07). The
-- first that gives it 'house' or 'vendor' decides; one that keeps it for the house's next check says why it is banked
-- ('bank', BANK-07); {fate, why, rule, value} or nothing. place: 'bags' (the default) or 'bank' (BANK-09).
B.SOLD = {house = true, vendor = true, bank = true, destroy = true}       -- destroy: FIGHT-21b's dead ammo (the Hunter's row)
function B.sells(s, place)
    local banked
    for _, name in ipairs(FS.answering('sells')) do
        local a = FS.ask(name, 'sells', {item = s.item, count = s.count, bag = s.bag, slot = s.slot, bound = s.bound,
                                         damaged = s.damaged, place = place or 'bags'})
        if type(a) == 'table' and B.SOLD[a.fate] then
            local f = {fate = a.fate, why = a.why, rule = a.rule, value = a.value, by = name}
            if a.fate ~= 'bank' then return f end
            banked = banked or f
        end
    end
    return banked
end

-------------------------------------------------------------------------------------------------------- the bag rules
-- BAG-11: a bag is judged by its slots, not its name: Tailoring's kind (plain, reagent, special) and size (Q-BAG-15: a
-- worn copy, its tooltip, the guide). Quivers and profession bags are not pooled (BAG-11): they wait as before.
local function bagKind(item) return FS.ask('Tailoring', 'kind', item) end
local function bagSize(item) return FS.ask('Tailoring', 'size', item) end
-- BAG-12b: a plain bag counts for at most 12 slots (Tailoring's line)
local function counted(size, kind) return FS.ask('Tailoring', 'counted', size, kind) or size end
local function pooled(item)
    local k = bagKind(item)
    return k == 'plain' or k == 'reagent'
end
B.pooled = pooled

-- The playing characters but this one (MAIL-30: never a Resting one), his side.
local function others(key)
    local out = {}
    local side = (FS.ask('Characters', 'char', key) or {}).side
    for k, c in pairs(FS.ask('Characters', 'all') or {}) do
        if k ~= key and not c.resting and (not side or not c.side or c.side == side) then out[#out + 1] = k end
    end
    table.sort(out)
    return out
end

local function smallest(list)
    local best
    for _, s in ipairs(list or {}) do
        if not best or s.size < best.size or (s.size == best.size and (s.used or 0) < (best.used or 0)) then best = s end
    end
    return best
end

-- BAG-17, BANK-18, BANK-19 (ArthasForever2's B.allocate, step 3): this character's plain bags that no bag slot takes
-- (what the modules claim of a bag, Tailoring's own and spare ones, goes first) fill its own bank bag slots, the biggest
-- bag into the smallest slot (BAG-15: bound ones too). {[place:bag:slot] = {item, size, place, bag, slot, target, over,
-- overItem}, list = {...}}; nothing while the bank was never read (Q-BANK-08).
function B.bankBagPlan(key, wants)
    key = key or me()
    local slots = FS.ask('Bank', 'bagSlots', key)
    local out = {list = {}}
    if not slots then return out end
    wants = wants or B.wants(key)
    local work = {}
    for _, s in ipairs(slots) do work[#work + 1] = {bag = s.bag, size = s.size, item = s.item, used = s.used} end
    local pool, claimed = {}, {}
    for _, part in ipairs({'bags', 'bank'}) do
        local ids = {}
        local box = FS.ask('Characters', part, key) or {}
        for bag in pairs(box) do if type(bag) == 'number' then ids[#ids + 1] = bag end end
        table.sort(ids)
        for _, bag in ipairs(ids) do
            local c = box[bag]
            local list = {}
            for slot in pairs(type(c) == 'table' and type(c.items) == 'table' and c.items or {}) do list[#list + 1] = slot end
            table.sort(list)
            for _, slot in ipairs(list) do
                local e = c.items[slot]
                if bagKind(e.item) == 'plain' then
                    local w = wantOf(wants, e.item)
                    local keep = w and (w.bags == 'all' and math.huge or (w.bags or 0)) or 0
                    local k = tostring(FS.game.itemId(e.item))
                    claimed[k] = (claimed[k] or 0) + 1
                    local size = bagSize(e.item)
                    if claimed[k] > keep and size and size > 0 then
                        pool[#pool + 1] = {id = part .. ':' .. bag .. ':' .. slot, place = part, bag = bag, slot = slot,
                                           item = e.item, size = size, bound = e.bound}
                    end
                end
            end
        end
    end
    table.sort(pool, function(a, b)
        if a.size ~= b.size then return a.size > b.size end
        return a.id < b.id
    end)
    for _, p in ipairs(pool) do
        local s = smallest(work)
        if s and s.size < counted(p.size, 'plain') then                    -- BAG-12b
            local a = {item = p.item, size = p.size, place = p.place, bag = p.bag, slot = p.slot, target = s.bag,
                       over = s.size, overItem = s.item, overUsed = s.used or 0, bound = p.bound}
            out[p.id] = a
            out.list[#out.list + 1] = a
            s.size, s.item, s.used = p.size, p.item, 0
        end
    end
    return out
end

-- BAG-14: an unbound bag that would add slots to any character: one of its bag slots (Tailoring's `whom`) or a bank bag
-- slot (its bank as last seen; BAG-10a: the slots the account's spares were not given to). Who, or nothing.
function B.gainer(item, size, kind, key)
    local whom = FS.ask('Tailoring', 'whom', item)
    if type(whom) == 'table' and whom[1] then return whom[1].char, whom[1].gain end
    if kind ~= 'plain' then return nil end
    local n = counted(size, kind)                                            -- BAG-12b
    for _, c in ipairs(others(key or me())) do
        local s = smallest(FS.ask('Tailoring', 'bankLeft', c) or FS.ask('Bank', 'bagSlots', c))
        if s and s.size < n then return c, n - s.size end
    end
    return nil
end

-- BAG-15b (11-30 later, his answer for Farstride's Small Green Pouch: "its a 6 slot bag, its worthless, and we make bags
-- for cheap like 10 or 12 slot bags. so get rid of it"): a plain bag smaller than every plain bag he wears is given up
-- without waiting for his bank to be read (Q-BANK-08 waits for the rest); one that adds slots to anyone still goes there.
function B.underWorn(size, key)
    local c = FS.ask('Characters', 'char', key) or {}
    local least
    for bag, b in pairs(c.bags or {}) do
        if type(bag) == 'number' and bag >= 1 and type(b) == 'table' and (b.family or 0) == 0 and not b.reagent and b.size then
            least = least and math.min(least, b.size) or b.size
        end
    end
    return least ~= nil and size < least
end

-- A bag nothing takes (no bag slot of anyone, no bank bag slot of anyone smaller): it sells as anything else (BAG-02;
-- Selling asks this before it judges a bag).
function B.givenUp(item)
    if not pooled(item) then return false end
    local size = bagSize(item)
    if not size then return false end
    if B.gainer(item, size, bagKind(item), me()) then return false end
    if bagKind(item) ~= 'plain' then return true end
    local slots = FS.ask('Bank', 'bagSlots', me())
    if not slots then return B.underWorn(size, me()) end                 -- Q-BANK-08: never on a guess; BAG-15b
    local s = smallest(slots)
    return not (s and s.size < counted(size, 'plain'))                      -- BAG-12b
end

-- The bag rules' fate of a bag stack no module keeps: nil when not a pooled bag (quivers, profession bags: as before),
-- false when given up (it sells as anything else).
function B.bagFate(s, it, plan, key)
    if not pooled(s.item) then return nil end
    local kind, size = bagKind(s.item), bagSize(s.item)
    if not size then return {fate = 'wait', why = 'A bag whose size is not known yet: nothing is moved on a guess (Q-BAG-15)'} end
    local a = plan and plan[(s.place or 'bags') .. ':' .. s.bag .. ':' .. s.slot]
    if a then
        return {fate = 'bank', bankBag = a, rule = 'BAG-17',
                why = string.format('For a bank bag slot: %d more bank slots (BAG-17, BANK-18)', a.size - a.over)}
    end
    if not s.bound then
        local who, gain = B.gainer(s.item, size, kind, key)
        if who then
            local c = FS.ask('Characters', 'char', who) or {}
            return {fate = 'bank', rule = 'BAG-14', why = string.format('Kept: it would add %d slots to %s (BAG-14)', gain or 0,
                tostring(c.name or who))}
        end
    end
    -- Q-BANK-08: a bank never read is not empty: nothing given up on a guess about his bank bag slots
    if kind == 'plain' and not FS.ask('Bank', 'bagSlots', key) and not B.underWorn(size, key) then        -- BAG-15b
        return {fate = 'wait', why = 'A bag: your bank bag slots are not known yet (open your bank once, Q-BANK-08)'}
    end
    if not s.bound then return false end
    -- BAG-15: a soulbound bag none of his bag or bank bag slots needs is vendored
    if (it.sellPrice or 0) > 0 and not FS.ask('Vendor', 'refused', tostring(s.item)) then
        return {fate = 'vendor', rule = 'BAG-15', value = it.sellPrice * (s.count or 1),
                why = 'A soulbound bag none of your bag or bank bag slots needs: vendored (BAG-15)'}
    end
    return {fate = 'wait', rule = 'BAG-15', dead = true,
            why = 'A soulbound bag nothing needs and no vendor buys: you are asked at the bank (BANK-23a)'}
end

-- BAG-29: soulbound weapons and armor, green or lower, that no vendor buys and the house cannot take, not kept to wear
-- (Gear judged it a spare) and not a tool: destroyed, one a press. Gear only: never a hearthstone, key or quest item.
function B.trash(s, it, key)
    if B.UNWANTED[FS.game.itemId(s.item) or 0] then return true end                -- BAG-29a
    if not s.bound or not it or (it.quality or 0) > B.UNCOMMON then return false end
    if it.classId ~= B.WEAPON_CLASS and it.classId ~= B.ARMOR_CLASS then return false end
    if (it.sellPrice or 0) > 0 or B.FIELD_KIT[FS.game.itemId(s.item) or 0] then return false end
    if it.bind == B.QUEST_BOUND or it.classId == B.QUEST_CLASS then return false end
    return FS.ask('Gear', 'spare', s.item, key) == true
end

------------------------------------------------------------------------------------------------------------ the fates
-- The fate of every stack: {{bag, slot, item, count, fate, move (how many of it go), why}}.
function B.fates(key, wants)
    key = key or me()
    wants = wants or B.wants(key)             -- the Tooltip hands in the wants it already asked for (one read, not two)
    local junk = {}
    for _, j in ipairs(FS.ask('Vendor', 'junk') or {}) do junk[j.bag .. ':' .. j.slot] = true end
    local stacks = {}
    for bag, c in pairs(FS.ask('Characters', 'bags', key) or {}) do
        for slot, e in pairs(type(c) == 'table' and c.items or {}) do
            stacks[#stacks + 1] = {bag = bag, slot = slot, item = e.item, count = e.count or 1, bound = e.bound, damaged = e.damaged,
                                   place = 'bags'}
        end
    end
    table.sort(stacks, function(a, b)                       -- the biggest stacks of an item stay first
        if a.item ~= b.item then return a.item < b.item end
        if a.count ~= b.count then return a.count > b.count end
        return a.bag * 100 + a.slot < b.bag * 100 + b.slot
    end)
    local plan
    local function bagPlan()
        plan = plan or B.bankBagPlan(key, wants)
        return plan
    end
    local kept = {}
    local out = {}
    for _, s in ipairs(stacks) do
        local w = wantOf(wants, s.item)
        -- BAG-05c: a stack beyond what the quests ask for (no other claim on it) goes its way as anything nothing keeps
        local over
        if w and w.only and (w.bags == 'all' and math.huge or (w.bags or 0)) - (kept[s.item] or 0) <= 0 then
            over, w = w.bags, nil
        end
        local id = FS.game.itemId(s.item)
        local it = id and FS.ask('Item data', 'item', id)
        local f, bf
        if not w and it and it.classId == B.CONTAINER_CLASS then bf = B.bagFate(s, it, bagPlan(), key) end
        if junk[s.bag .. ':' .. s.slot] then
            f = {fate = 'sell', why = 'Junk: sold at the next vendor'}
        elseif w then
            local keep = w.bags == 'all' and math.huge or (w.bags or 0)
            local left = keep - (kept[s.item] or 0)
            if w.any and keep == 0 then
                f = {fate = 'keep', why = w.why[1]}
            elseif left >= s.count then
                f = {fate = 'keep', why = w.why[1]}
            elseif w.only then
                -- BAG-05c: the stack that holds the last of what the quests ask for stays whole (a vendor takes a stack)
                f = {fate = 'keep', why = string.format('%s; this stack of %d holds them, the other %d go their way once it is turned in',
                    tostring(w.why[1]), s.count, s.count - left)}
            elseif left <= 0 and it and it.classId == B.CONTAINER_CLASS and pooled(s.item) and not w.any and w.bags ~= 'all' then
                -- BAG-10a: a bag beyond what the modules keep of it (two of three mailed) is the bag rules' (BAG-14, 15,
                -- 17), its claim's "never banked" holding only for the ones it keeps
                f = B.bagFate(s, it, bagPlan(), key)
                if not f then f = B.sells(s) or {fate = 'bank', why = 'Waits in the bank: it is not field kit (BANK-05)'} end
                f.free = true
            elseif w.never.bank or (w.any and not w.bank) then
                f = {fate = 'keep', why = w.why[1]}
            elseif left > 0 then
                -- PROF-64c (11-30 later, Lenna: "why is half of it going into the bank and some in her bags?"): the split
                -- and what each part is kept for, never a bare "more than the bags need"
                f = {fate = 'bank', move = s.count - left,
                     why = string.format('%d stay in the bags, the rest waits in the bank. Kept for: %s', left,
                         table.concat(w.why or {}, ' / '))}
            else
                f = {fate = 'bank', why = (keep > 0 and string.format('The bags keep %d; this waits in the bank. Kept for: ', keep)
                                           or 'Waits in the bank, kept for: ') .. table.concat(w.why or {}, ' / ') .. ' (FIGHT-24)'}
                -- a bag beyond what the modules keep of it is the bag rules' (BAG-14, 15, 17)
                if it and it.classId == B.CONTAINER_CLASS and not w.bank then
                    local r = B.bagFate(s, it, bagPlan(), key)
                    if r then f = r elseif r == false then f = B.sells(s) or f; f.free = true end
                end
            end
            kept[s.item] = (kept[s.item] or 0) + math.min(s.count, math.max(0, left))
            if f.fate == 'keep' and w.wear then f.fate = 'wear' end        -- GEAR-03: kept in the bags to be put on
        elseif not it then
            f = {fate = 'wait', why = 'Not loaded yet: nothing is moved on a guess (Q-BANK-09)'}
        elseif it.classId == B.KEY_CLASS then
            f = {fate = 'keep', why = 'A key: field kit (BANK-04)'}
        elseif bf ~= nil then                                -- the bag rules (BAG-14, 15, 17); given up, it sells
            f = bf or B.sells(s) or {fate = 'bank', why = 'Waits in the bank: it is not field kit (BANK-05)'}
            f.free = true
        elseif B.isGear(it) and not FS.ask('Gear', 'spare', s.item, key) then     -- a spare Gear judged goes on (GEAR-21)
            f = {fate = 'wait', why = 'Gear: the Gear module judges it'}
        elseif it.name and it.name:find('Sleeping Bag', 1, true) then
            f = {fate = 'keep', why = 'A sleeping bag: field kit (BANK-04, FIELD-14)'}
        elseif it.name and it.name:find("Watchman's Torch", 1, true) then
            -- BANK-04b (11-30 later, Lenna: "she wants her torch to be lefti in her bags, the nights watch torch"): the
            -- Night Watchman's Torch (An Unfortunate End, Duskwood) lights dark places; known by its name, its id unread
            f = {fate = 'keep', why = "The Night Watchman's Torch: a light for dark places, kept in the bags (BANK-04b)"}
        elseif B.TOWN_ONLY[id] then
            f = {fate = 'bank', why = 'A town-only tool: it waits in the bank (BANK-05)'}
        elseif B.trash(s, it, key) then
            local unwanted = B.UNWANTED[id or 0]
            f = {fate = 'destroy', rule = unwanted and 'BAG-29a' or 'BAG-29',
                 why = unwanted and (unwanted .. ': destroyed (BAG-29a)') or 'Bound, and no vendor buys it: destroyed (BAG-29)'}
            f.free = true
        else
            f = B.sells(s) or {fate = 'bank', why = 'Waits in the bank: it is not field kit (BANK-05)'}
            f.free = true                                    -- nothing claims it: a module may sell it (BAG-02)
        end
        if over then f.why = string.format('More than the quests ask for (%d kept): %s', over, tostring(f.why)) end
        f.bag, f.slot, f.item, f.count, f.name = s.bag, s.slot, s.item, s.count, it and it.name
        out[#out + 1] = f
    end
    return out
end

--------------------------------------------------------------------------------------------------------- the bank
-- BANK-09, BANK-23, SELL-18, BANK-08: the bank's stacks no module keeps, judged as the bags' are: what comes out for a
-- vendor (junk, SELL-18; what will not sell, BANK-23; a bound bag nothing needs, BAG-15) or for the house (its own yes
-- within the hour, BANK-08), and what stays (BANK-07). {{bag, slot, item, count, fate, take = true, why}}.
-- BAG-05c (12-01): the bank's stacks no plan keeps, {['bag:slot'] = true}: nothing wants it, or it is beyond what the
-- quests ask for (only they keep it; the bags' count first, then the bank's biggest stacks)
function B.bankFree(key, wants)
    key = key or me()
    wants = wants or B.wants(key)
    local out, stacks = {}, {}
    for bag, c in pairs(FS.ask('Characters', 'bank', key) or {}) do
        for slot, e in pairs(type(bag) == 'number' and type(c) == 'table' and type(c.items) == 'table' and c.items or {}) do
            local w = wantOf(wants, e.item)
            if not w then out[bag .. ':' .. slot] = true
            elseif w.only then stacks[#stacks + 1] = {bag = bag, slot = slot, item = e.item, count = e.count or 1, w = w} end
        end
    end
    table.sort(stacks, function(a, b)
        if a.item ~= b.item then return tostring(a.item) < tostring(b.item) end
        if a.count ~= b.count then return a.count > b.count end
        return a.bag * 100 + a.slot < b.bag * 100 + b.slot
    end)
    local left = {}
    for _, s in ipairs(stacks) do
        local k = tostring(s.item)
        if left[k] == nil then
            left[k] = (s.w.bags == 'all' and math.huge or (s.w.bags or 0)) - (FS.ask('Characters', 'count', s.item, 'bags', key) or 0)
        end
        if left[k] <= 0 then out[s.bag .. ':' .. s.slot] = true else left[k] = left[k] - s.count end
    end
    return out
end

function B.bankFates(key, wants)
    key = key or me()
    wants = wants or B.wants(key)
    local out = {}
    local plan
    local free = B.bankFree(key, wants)                                    -- BAG-05c
    for bag, c in pairs(FS.ask('Characters', 'bank', key) or {}) do
        for slot, e in pairs(type(bag) == 'number' and type(c) == 'table' and type(c.items) == 'table' and c.items or {}) do
            local s = {bag = bag, slot = slot, item = e.item, count = e.count or 1, bound = e.bound, damaged = e.damaged, place = 'bank'}
            local it = FS.ask('Item data', 'item', FS.game.itemId(e.item))
            local f
            if free[bag .. ':' .. slot] and it and it.classId ~= B.KEY_CLASS and not B.FIELD_KIT[FS.game.itemId(e.item) or 0] then
                if (it.quality or 0) == 0 then
                    if (it.sellPrice or 0) > 0 and not FS.ask('Vendor', 'refused', tostring(e.item))
                            and not FS.ask('Vendor', 'bought', tostring(e.item)) then
                        f = {fate = 'sell', take = true, rule = 'SELL-18', why = 'Junk: out of the bank for the next vendor (SELL-18)'}
                    end
                elseif it.classId == B.CONTAINER_CLASS and pooled(e.item) then
                    plan = plan or B.bankBagPlan(key, wants)
                    local r = B.bagFate(s, it, plan, key)
                    if r == false then r = B.sells(s, 'bank') end
                    f = r
                elseif B.UNWANTED[FS.game.itemId(e.item) or 0] then                -- BAG-29a: out, to be destroyed
                    f = {fate = 'destroy', take = true, rule = 'BAG-29a',
                         why = B.UNWANTED[FS.game.itemId(e.item)] .. ': out of the bank to be destroyed (BAG-29a)'}
                elseif B.isGear(it) and not FS.ask('Gear', 'spare', e.item, key) then
                    f = nil                                                       -- Gear judges it
                elseif not B.trash(s, it, key) then
                    f = B.sells(s, 'bank')
                end
                if f and (f.fate == 'vendor' or f.fate == 'house') then
                    f.take = true
                    f.why = tostring(f.why) .. (f.fate == 'house' and ': out of the bank for the house (BANK-08)'
                        or ': out of the bank for the next vendor (SELL-18, BANK-23)')
                end
            end
            if f then
                f.bag, f.slot, f.item, f.count, f.name = bag, slot, e.item, e.count or 1, it and it.name
                out[#out + 1] = f
            end
        end
    end
    return out
end

-- What the bank press takes out to be sold, room permitting, after the plan's own takes (BANK-08, SELL-18): by item,
-- {item, count, why, sale = 'vendor'|'house'|'sell'}.
function B.bankTakes(key)
    local by, out = {}, {}
    for _, f in ipairs(B.bankFates(key)) do
        if f.take then
            local k = tostring(f.item)
            local e = by[k]
            if not e then
                e = {item = f.item, count = 0, why = f.why, sale = f.fate}
                by[k] = e
                out[#out + 1] = e
            end
            e.count = e.count + (f.count or 1)
        end
    end
    table.sort(out, function(a, b) return tostring(a.item) < tostring(b.item) end)
    return out
end

------------------------------------------------------------------------------------------------------- dead weight
-- BANK-23a (ArthasForever2's NS.Dead.list): dead weight is a stack in the bags or the bank that nothing uses, no vendor
-- buys, and the house cannot sell (bound, or no price where the price feed covers the market, DATA-04); never blue or
-- better, a key, a quest item (BAG-05a: never on a doubt), a recipe (the crafters'), an openable, a locked box, his
-- holding bin, the field kit, gear Gear has not judged, or an item not loaded (Q-ITEM-02). One he chose to leave alone
-- is never asked again. {item, name, count, link, why, stacks = {{place, bag, slot, count}}}, by name.
local function feedCovers()
    local m = FS.ask('House checks', 'market') or FS.game.market()
    for _, x in ipairs(FS.ask('Prices', 'markets') or {}) do if x == m then return true end end
    return false
end
local function leftAlone()
    local s = B:saved()
    s.deadLeft = s.deadLeft or {}
    return s.deadLeft
end
local function carriedLeft(item)
    local c = B:saved().carried
    local d = type(c) == 'table' and c.deadItems
    if type(d) == 'table' then d = d.account or d['"account"'] or d end
    if type(d) == 'table' and type(d.v) == 'table' then d = d.v end
    return type(d) == 'table' and d[tostring(item)] ~= nil
end
function B.deadList(key)
    key = key or me()
    local wants = B.wants(key)
    local left = leftAlone()
    local covers = nil
    local by, list = {}, {}
    for _, part in ipairs({'bags', 'bank'}) do
        for bag, c in pairs(FS.ask('Characters', part, key) or {}) do
            for slot, e in pairs(type(bag) == 'number' and type(c) == 'table' and type(c.items) == 'table' and c.items or {}) do
                local id = FS.game.itemId(e.item)
                local it = id and FS.ask('Item data', 'item', id)
                local l = B.looks(e.item)
                local dead = it and it.name and not wantOf(wants, e.item) and not left[e.item] and not carriedLeft(e.item)
                    and (it.quality or 0) < B.RARE and it.classId ~= B.KEY_CLASS and it.classId ~= B.QUEST_CLASS
                    and it.classId ~= B.RECIPE_CLASS and it.bind ~= B.QUEST_BOUND and not B.FIELD_KIT[id]
                    and not (l and (l.open or l.locked or l.lockable))
                    and not FS.ask('Bags', 'binned', e.item, key)
                    and ((it.sellPrice or 0) <= 0 or FS.ask('Vendor', 'refused', tostring(e.item)) ~= nil)
                if dead and B.isGear(it) and not FS.ask('Gear', 'spare', e.item, key) then dead = false end
                if dead and it.classId == B.CONTAINER_CLASS then
                    local r = B.bagFate({item = e.item, bag = bag, slot = slot, bound = e.bound, place = part, count = e.count},
                        it, nil, key)
                    if r and not r.dead then dead = false end                    -- kept by the bag rules (BAG-14, 17)
                end
                if dead and not e.bound then
                    if covers == nil then covers = feedCovers() end
                    local usual = FS.ask('House prices', 'usual', tostring(e.item))
                    dead = covers and not (usual and usual > 0)
                end
                if dead then
                    local en = by[e.item]
                    if not en then
                        en = {item = e.item, name = it.name, quality = it.quality, count = 0, stacks = {}, link = e.link,
                              why = e.bound and 'Bound: no vendor buys it, the house cannot take it, and nothing uses it'
                                  or 'No vendor buys it, the house has no price for it, and nothing uses it'}
                        by[e.item] = en
                        list[#list + 1] = en
                    end
                    en.count = en.count + (e.count or 1)
                    en.stacks[#en.stacks + 1] = {place = part, bag = bag, slot = slot, count = e.count or 1}
                end
            end
        end
    end
    table.sort(list, function(a, b)
        if a.name ~= b.name then return tostring(a.name) < tostring(b.name) end
        return tostring(a.item) < tostring(b.item)
    end)
    return list
end

-- The popup's list, kept for this bank opening (lines never move or vanish on a click), and what was done to each.
local dead = {entries = {}, done = {}, pending = false, shown = false}
B.STATE = {destroyed = 'destroyed', destroying = 'click Destroy for the next stack',
           left = 'left alone: never asked again', later = 'asked again at your next bank visit'}
local function tellDead() B:announce('dead', {entries = dead.entries, done = dead.done, states = B.STATE}) end
function B.showDead()
    dead.pending = false
    dead.entries, dead.done = B.deadList(), {}
    for _, e in ipairs(dead.entries) do e.next = 1 end
    if #dead.entries == 0 then return end
    dead.shown = true
    tellDead()
end
local function entryOf(item)
    for _, e in ipairs(dead.entries) do if tostring(e.item) == tostring(item) then return e end end
end
-- Destroy: one stack a click, in his click (Q-SEC-08); a bank stack only while the bank is open; never blue (BAG-24).
function B.destroyDead(item)
    local e = entryOf(item)
    if not e then return end
    local it = FS.ask('Item data', 'item', FS.game.itemId(e.item))
    if it and (it.quality or 0) >= B.RARE then return end
    while e.stacks[e.next] do
        local st = e.stacks[e.next]
        local s = FS.game.slotItem(st.bag, st.slot)
        if s and s.item == e.item and not s.locked and (st.place ~= 'bank' or FS.ask('Characters', 'bankOpen')) then
            if FS.game.destroySlot(st.bag, st.slot) then
                e.next = e.next + 1
                dead.done[e.item] = e.stacks[e.next] and 'destroying' or 'destroyed'
                FS.game.say('Destroyed ' .. tostring(e.name) .. (st.count > 1 and (' x' .. st.count) or '') .. ': nothing can use or sell it (your choice).')
            else
                FS.game.say('The game would not destroy ' .. tostring(e.name) .. ': click Destroy again.')
            end
            tellDead()
            return
        end
        e.next = e.next + 1                                   -- moved or gone: the next stack
    end
    dead.done[e.item] = 'destroyed'
    tellDead()
end
-- Leave it: never asked again (his choice, kept); a second click undoes it. Later: asked at the next bank opening.
function B.leaveDead(item)
    local e = entryOf(item)
    if not e then return end
    local left = leftAlone()
    if dead.done[e.item] == 'left' then
        left[e.item], dead.done[e.item] = nil, nil
        FS.game.say(tostring(e.name) .. ': asked about again.')
    else
        left[e.item], dead.done[e.item] = FS.game.time(), 'left'
        FS.game.say(tostring(e.name) .. ': left alone, never asked again (click Undo to take it back).')
    end
    tellDead()
end
function B.laterDead(item)
    local e = entryOf(item)
    if not e then return end
    if dead.done[e.item] == 'later' then dead.done[e.item] = nil
    else
        dead.done[e.item] = 'later'
        FS.game.say(tostring(e.name) .. ': asked again at your next bank visit.')
    end
    tellDead()
end
B:listen('BANKFRAME_OPENED', function() dead.pending = true end)
B:listen('Characters.bankRead', function() if dead.pending and FS.ask('Characters', 'bankOpen') then B.showDead() end end)   -- OTHER-11t
B:listen('BANKFRAME_CLOSED', function()
    dead.pending = false
    if dead.shown then dead.shown = false; B:announce('deadHide') end
end)
B:listen('Dead panel.destroy', B.destroyDead)
B:listen('Dead panel.leave', B.leaveDead)
B:listen('Dead panel.later', B.laterDead)
B:listen('Dead panel.close', function() if dead.shown then dead.shown = false; B:announce('deadHide') end end)

------------------------------------------------------------------------------------------------- item looks
-- What a slot's own tooltip says of an item (Q-ITEM-16, 16a, Q-OTHER-21, Q-ITEM-13): openable, locked, a camp item.
-- Read once per item a session and kept; an item that can be locked is read every time (whether this box is picked).
local looked = {}
function B.looks(key)
    local s = B:saved()
    local l = s and s.looks and s.looks[key]
    if l then return l end
    local carried = FS.ask('Item data', 'learned', key)
    return carried and {open = carried.open or nil, locked = carried.locked or nil, camp = carried.camp or nil,
                        lockable = carried.locked or nil} or nil
end
local function readLooks()
    local s = B:saved()
    s.looks = s.looks or {}
    local open, locked = FS.game.openableText(), FS.game.lockedText()
    for bag, c in pairs(FS.ask('Characters', 'bags') or {}) do
        for slot, e in pairs(type(c) == 'table' and c.items or {}) do
            local was = B.looks(e.item)
            if not looked[e.item] or (was and was.lockable) then
                local lines = FS.game.slotLines(bag, slot)
                if lines then
                    looked[e.item] = true
                    local l = {}
                    for i, t in ipairs(lines) do
                        if t == open or t:find('Right Click to Open', 1, true) then l.open = true end
                        if t == locked then l.locked, l.lockable = true, true end
                        if i > 1 and t:lower():find('campfire', 1, true) then l.camp = true end
                    end
                    if e.noLoot then l.open = nil end                      -- Q-ITEM-16: hasLoot false is not openable
                    if was and was.lockable then l.lockable = true end
                    s.looks[e.item] = l
                end
            end
        end
    end
end

-- BAG-08: the first openable stack (not a locked box) is the Quick button's: "Open X", one a press. BAG-09: opening
-- (and the mage's Comprehend Scroll) comes before destroying: BAG-29's "Destroy X" waits for them.
local function comprehendUp()
    for _, e in ipairs(FS.needs.list()) do
        if e.owner == 'Library' and e.key == 'comprehend' and not e.need.wait then return true end
    end
    return false
end
local opening = false
function B.openRow()
    readLooks()
    opening = false
    for bag, c in pairs(FS.ask('Characters', 'bags') or {}) do
        for slot, e in pairs(type(c) == 'table' and c.items or {}) do
            local l = B.looks(e.item)
            if l and l.open and not l.locked and not l.lockable then          -- BAG-32a: a picked box is the Rogue's
                local name = FS.ask('Item data', 'name', FS.game.itemId(e.item))
                B:need('open', {words = 'Open ' .. tostring(name), quick = true, urgency = 'now',
                                why = '<Right Click to Open>: opened by whoever holds it (BAG-08)',
                                act = {type = 'item', item = 'item:' .. tostring(FS.game.itemId(e.item))}})   -- OTHER-19
                opening = true
                B:drop('destroy')
                return
            end
        end
    end
    B:drop('open')
    B.trashRow()
end
-- BAG-29: the Quick button's "Destroy X", one stack a press, inside his press (Q-SEC-08).
local function trashNext()
    for _, f in ipairs(B.fates()) do
        if f.fate == 'destroy' and f.by ~= 'Hunter' then return f end       -- FIGHT-21b: the Hunter's own row
    end
end
-- Only when the bags hold a bound weapon or armor piece no vendor buys: the full fates are read then, not on every change.
local function trashHeld()
    for _, c in pairs(FS.ask('Characters', 'bags') or {}) do
        for _, e in pairs(type(c) == 'table' and c.items or {}) do
            if B.UNWANTED[FS.game.itemId(e.item) or 0] then return true end     -- BAG-29a
            if e.bound then
                local it = FS.ask('Item data', 'item', FS.game.itemId(e.item))
                if it and (it.classId == B.WEAPON_CLASS or it.classId == B.ARMOR_CLASS) and (it.sellPrice or 0) <= 0 then return true end
            end
        end
    end
    return false
end
function B.trashRow()
    if comprehendUp() or not trashHeld() then B:drop('destroy'); return end     -- BAG-09
    local f = trashNext()
    if not f then B:drop('destroy'); return end
    B:need('destroy', {words = 'Destroy ' .. tostring(f.name or nameOf(f.item)), quick = true, urgency = 'now',
                       why = f.rule == 'BAG-29a' and f.why or 'Soulbound, no vendor buys it and the house cannot take it; nothing wears it (BAG-29)'})
end
function B.destroyPress()
    if opening or comprehendUp() then return end                         -- BAG-09: open or read first
    local f = trashNext()
    if not f then B:drop('destroy'); return end
    local s = FS.game.slotItem(f.bag, f.slot)                              -- read now (Q-BAG-07)
    if not (s and s.item == f.item and not s.locked) then return end
    if FS.game.destroySlot(f.bag, f.slot) then
        FS.game.say('Destroyed ' .. tostring(f.name or nameOf(f.item)) .. (f.rule == 'BAG-29a' and ': you no longer want it (BAG-29a).'
            or ': bound, and no vendor buys it (BAG-29).'))
    else
        FS.game.say('The game would not destroy ' .. tostring(f.name or nameOf(f.item)) .. ' (BAG-27): press again.')
    end
end
-- OTHER-11n (12-02: every bag change, an arrow shot too, copied his bags twice and looked every item over for one to
-- open, ~15 KB a time): the bags are looked over when what moved holds an item not looked at this session, one that
-- opens or locks, or while the open row stands
B:listen('Characters.bags', function()
    if not opening and not FS.bagsTouched(function(id)
            local k = tostring(id)
            local l = B.looks(k)
            return not looked[k] or (l ~= nil and (l.open or l.lockable or l.locked) and true or false)
        end) then
        return
    end
    B.openRow()
end)
B:listen('Needs.changed', function()
    -- BAG-09: the scroll's row came or went: the destroy waits for it, or comes back
    local up = comprehendUp()
    if up ~= B.comprehending then B.comprehending = up; B:task(B.openRow, {label = 'open row'}) end
end)
B:listen('Director.pressed', function(owner, key) if owner == 'Bags' and key == 'destroy' then B.destroyPress() end end)

B:answer('looks', B.looks)
B:answer('isGear', function(item) return B.isGear(FS.ask('Item data', 'item', FS.game.itemId(item))) end)
-- BAG-33: his holding bin, carried over from ArthasForever2 (its holdBin): what is in it is never sold. The bin's own rows
-- and ticks come with the vendor window's sections (SELL-09a).
B:answer('binned', function(item, key) return B.inBin(item, key) end)
-- BAG-33: what he buys himself goes in by itself: a vendor buy by hand, an "Auction won" mail for what the addon did not buy
function B.binOwnBuy(item)
    if not item or B.inBin(item) then return end
    B.bin()[tostring(item)] = FS.game.time()
    B:announce('bin', item, true)
end
B:listen('PLAYER_LOGIN', function()
    FS.game.onMerchantBuy(function(item, ours) if not ours then B.binOwnBuy(item) end end)
end)
-- BAG-33c (12-05: Brightwell's Shadow Wand and Azure Stormsewn Cord, bought by the addon, were taken from the mail three
-- minutes later and went in his bin as buys of his own): a won auction is the addon's while its buy is on its way (Bought),
-- not only in the buy's first 2 minutes
-- BAG-33d (12-10, Brightwell's healing potions, bought by hand at the house, were put away and mailed off: "if i buy them
-- for myself they should stay in my bags"): only the Mail row's own take told the bin of a won letter, never one he took
-- by hand. Mail now tells every "Auction won" letter the mailbox shows; one the addon did not buy waits here until its
-- things are in the bags, however the letter is taken, then goes in the bin (the bin keeps only what is held). A wait the
-- bags never see is let go after the mail's 30 days.
B.WON_WAIT = 31 * 86400
local function perChar(name)
    local s = B:saved()
    s[name] = type(s[name]) == 'table' and s[name] or {}
    local k = me()
    s[name][k] = type(s[name][k]) == 'table' and s[name][k] or {}
    return s[name][k]
end
local function addonsBuy(item)
    for _, k in ipairs({item, tostring(FS.game.itemId(item) or item)}) do
        if FS.ask('Bought', 'recent', k) or (tonumber(FS.ask('Bought', 'transit', k)) or 0) > 0 then return true end
    end
    return false
end
function B.wonArrived()
    local w = perChar('wonWaiting')
    if next(w) == nil then return end
    local t = FS.game.time()
    for item, at in pairs(w) do
        if (FS.ask('Characters', 'count', item, 'bags') or 0) > 0 then
            w[item] = nil
            B.binOwnBuy(item)
        elseif t - (tonumber(at) or t) > B.WON_WAIT then
            w[item] = nil
        end
    end
end
function B.ownWon(item)
    item = tostring(item)
    if B.inBin(item) or addonsBuy(item) then return end
    local w = perChar('wonWaiting')
    w[item] = w[item] or FS.game.time()
    B.wonArrived()
end
B:listen('Mail.won', function(item) B.ownWon(item) end)
-- BAG-33d: Brightwell's healing potions, bought by hand and taken from the mail by hand before this fix, go in his bin
-- once, as the fix would have put them (12-10)
B.SEED_33D = {['Corwin Brightwell'] = {'929', '1710'}}
function B.seed33d()
    local s = perChar('seeded33d')
    if s.done then return end
    if readSlots() == 0 then return end                                     -- the bags not read yet
    local c = FS.ask('Characters', 'char', me()) or {}
    for _, id in ipairs(c.name and B.SEED_33D[c.name] or {}) do
        if (FS.ask('Characters', 'count', id, 'bags') or 0) > 0 then B.binOwnBuy(id) end
    end
    s.done = true
end
B:listen('Characters.bags', function() B.wonArrived(); B.seed33d() end)
B:answer('bin', function(key) return B.bin(key) end)
B:listen('Vendor panel.bin', function(item) B.toggleBin(item) end)
-- 11-29 (his debug: every module asking read every module's claims again, 45-110 ms a time in his game, several times a
-- frame): what the modules keep, and each stack's fate, are worked out once and shared until the frame ends or anything is
-- said on the bus (a house check, a bag change, a need: whatever could move a claim is said there). Nobody changes them.
local rawWants, rawFates = B.wants, B.fates
B.SHARE_FOR = 1                          -- seconds an answer is shared at most (11-29: was one frame; every ask paid)
B.STEP_MS = 2                            -- a background pass's work a frame (11-29, below)
-- OTHER-11h (12-01: "when i press the todo button.... it takes so long before it changes to the next thing"): at an open
-- counter (a vendor, the mailbox, the bank, the house: he stands still) a pass does more a frame, so the To do moves on
B.STEP_COUNTER = 6
B.stepCost = {}                          -- what each module's step took last time (ms)
local function counterUp()
    return FS.ask('Vendor', 'open') or (FS.game.anyCounterOpen and FS.game.anyCounterOpen() and FS.nearCounter and FS.nearCounter())
end
local function stepMs()
    if counterUp() then return B.STEP_COUNTER end
    return B.STEP_MS
end
-- what can move a claim, a stock or a fate (the bags, the bank, the gear, skills and spells, the plans, the house's word,
-- the quest log, buys, settings, a module stopped or switched): counted by the bus as each is said, so the shared answer
-- is let go before anyone hears it
B.WATCH = {'Characters.bags', 'Characters.bank', 'Characters.equipped', 'Characters.profSkills', 'Characters.spells',
                    'Characters.levelUp', 'Craft routes.built', 'Crafting.changed', 'Gear.changed', 'Gear.kept', 'Favor.changed',
                    "Merchant's Favor.changed", 'House checks.checked', 'Bought.changed', 'Quests.logChanged',
                    'Quests.accepted', 'Quests.removed', 'Quests.turnedIn', 'Professions.read', 'Core.settingChanged',
                    'Core.moduleSwitched', 'Core.moduleStopped', 'Vendor.read', 'MERCHANT_SHOW', 'BANKFRAME_OPENED',
                    'MAIL_SHOW', 'AUCTION_HOUSE_SHOW', 'Looting.clear', 'Selling.posted', 'Selling.returned',
                    'Selling.sold', 'Relisting.cancelled', 'Buying.bought', 'Vendor.bought', 'Auction.scanned',
                    'Mail.taking', 'Job board.changed', 'Director.mode', 'Bags.bin',   -- FARM-55: Farming's claims differ
                    'Quests.starter'}                                                  -- BAG-06b: a quest's starter came
local function watchSig()
    local c, n = FS.bus.counts or {}, 0
    for i = 1, #B.WATCH do n = n + (c[B.WATCH[i]] or 0) end
    return n
end
-- OTHER-11e, OTHER-11m: the watch list less the bags' reads (whether a read brought a new kind of item is Characters'
-- bagKinds): what else can move a claim (a quest, gear, skills, settings, a counter)
planSig = function()
    local c, n = FS.bus.counts or {}, 0
    for i = 1, #B.WATCH do
        local e = B.WATCH[i]
        if e ~= 'Characters.bags' then n = n + (c[e] or 0) end
    end
    return n
end
kinds = function() return FS.ask('Characters', 'bagKinds') end
-- 11-29 ("fix it now": every bag change, bank, vendor and trainer made every module's claims again inside whoever asked,
-- 13-21 ms a time in the test game, several times that in his): the last whole answer is shared; once something on the
-- watch list is said, or it is a second old, the next one is worked out in the background, a few modules a frame, and the
-- last one is handed out meanwhile. When the new one keeps anything differently, 'Bags.wants' is said, so whoever showed
-- the old one shows it again. What a press does (FS.act) and the loot room's choice get the moment's own answer.
local wantsBy, passes, fatesBy = {}, {}, {}      -- [key] = {w, sig, at}; [key] = a pass under way; [key] = {list, fresh}
local computing = {}
local function current(e) return e ~= nil and e.sig == watchSig() and FS.game.now() - e.at < B.SHARE_FOR end
B.PRESS_KEEP = 10                       -- OTHER-11u: seconds a whole answer serves a press while nothing it reads was said
function B.pressStands(e) return e ~= nil and e.sig == watchSig() and FS.game.now() - e.at < B.PRESS_KEEP end
-- OTHER-11f (11-30 later: at a vendor each sale's bag change worked Tidwell, Ashgrove, Bumblewit, Idlewood and Sparkwright out
-- again, ~30 frames each of 40-60 ms modules, and his own bag read waited 4.5 s behind them): another character's bags
-- do not move while he plays this one, so its last whole answer stands B.OTHERS_FOR seconds whatever is said; at an
-- open mailbox or bank, where those claims decide what moves (three scrolls waiting go to the mage, BAG-37), the usual.
B.OTHERS_FOR = 30
local function othersCurrent(key, e)
    if e == nil or key == me() or FS.game.now() - e.at >= B.OTHERS_FOR then return false end
    return not (FS.game.mailShown() or FS.ask('Characters', 'bankOpen'))
end
local function setSame(a, b)
    a, b = a or {}, b or {}
    for n in pairs(a) do if not b[n] then return false end end
    for n in pairs(b) do if not a[n] then return false end end
    return true
end
-- whether two answers keep everything alike (the why words aside: they only explain)
function B.sameWants(a, b)
    for k, x in pairs(a) do
        local y = b[k]
        if not y or x.bags ~= y.bags or (x.bank or false) ~= (y.bank or false) or (x.any or false) ~= (y.any or false)
                or (x.wear or false) ~= (y.wear or false) or not setSame(x.never, y.never) or not setSame(x.by, y.by) then
            return false
        end
    end
    for k in pairs(b) do if not a[k] then return false end end
    return true
end
-- whether two answers are alike in every word (the why words too: the fates carry them)
local function alike(a, b)
    if a == b then return true end
    if type(a) ~= 'table' or type(b) ~= 'table' then return false end
    for k, x in pairs(a) do if not alike(x, b[k]) then return false end end
    for k in pairs(b) do if a[k] == nil then return false end end
    return true
end
B.alike = alike
local function store(key, w, sig, at, lists, psig, kseq)
    local old = wantsBy[key]
    local e = {w = w, sig = sig, at = at, lists = lists or {claims = {}, stock = {}}, psig = psig, kseq = kseq}
    wantsBy[key] = e
    -- OTHER-11am (12-14, his vendor visit: each sale's bag read worked every stack's fate out twice, 63-101 ms each in his
    -- game: once on the bag read, again when the background pass then came back with the same claims): fates worked out
    -- from the last answer stand when the new one is the same in every word (they read nothing else of it)
    local f = fatesBy[key]
    if f and old and f.from == old and alike(old.w, w) then
        f.from = e
        f.fresh = f.fresh or current(e)
    else
        fatesBy[key] = nil
    end
    return not (old and B.sameWants(old.w, w))
end
local function said(key) B:task(function() B:announce('wants', key); return nil end, {label = 'wants changed'}) end
local eager
local function background(key)
    if passes[key] then return end
    local p = B.newPass(key)
    p.sig, p.at, p.psig, p.kseq = watchSig(), FS.game.now(), planSig(), kinds()
    passes[key] = p
    B:task(function()
        if passes[key] ~= p then return nil end                    -- worked out at once meanwhile
        local t0, budget = FS.game.ms(), stepMs()
        local first = true
        repeat
            -- OTHER-11i: a step starts in this frame only when what it took last time still fits (the first always),
            -- so a frame holds one long module at most, as at 2 ms. OTHER-11u (12-02): "the first" is the first step of
            -- the frame, not "nothing spent yet": the game's clock (debugprofilestop) has always moved a little, so a
            -- module that once took more than the budget never ran again and the pass never ended (his bag plan stood
            -- at its last whole answer; only a press worked one out)
            local nxt = p.steps[p.i + 1]
            local k = nxt and (nxt[1] .. ':' .. nxt[2])
            local spent = FS.game.ms() - t0
            if not first and k and spent + (B.stepCost[k] or 0) > budget then return true end
            first = false
            local s0 = FS.game.ms()
            local finished = B.step(p)
            if k then B.stepCost[k] = FS.game.ms() - s0 end
            if finished then
                passes[key] = nil
                if store(key, B.finish(p), p.sig, p.at, p.lists, p.psig, p.kseq) then B:announce('wants', key) end
                if key == me() and watchSig() ~= p.sig then eager() end      -- moved again while it was worked out
                return nil
            end
        until FS.game.ms() - t0 >= budget
        return true
    end, {label = 'wants', first = true})                          -- OTHER-11h: the To do waits on it
end
local function acting() return (FS.acting or 0) > 0 end
B.REST_FOR = 30                          -- OTHER-11m: seconds a resting answer stands at most (ours; OTHER-11f's 30 s)
B.STEP_FOR = 30                          -- OTHER-11ab: in a town, nothing on the watch list said (ours; OTHER-11f's 30 s)

-- OTHER-18a (12-02, his watcher design, "go on next"): the other characters' bag plans come from the app, worked out from
-- the saved file of his last /reload or logout (forever/squire_plans.py); their bags do not move while he plays this one,
-- so the game works none of them out (each was ~1.3 MB of throwaway: the mailbox's letters, the bank's takes asked all
-- five). Without a plan of the app's for this version and this account, they are worked out here as before.
function B.takeAppPlan()
    local mine, version = me(), FS.game.version()
    for _, p in pairs(type(FS.appPlans) == 'table' and FS.appPlans or {}) do
        local b = type(p) == 'table' and p.bags
        if type(b) == 'table' and p.version == version and type(p.keys) == 'table' and p.keys[mine] then
            local n = 0
            for key, e in pairs(b) do
                if key ~= mine and type(e) == 'table' and type(e.w) == 'table' then
                    wantsBy[key] = {w = e.w, lists = type(e.lists) == 'table' and e.lists or {claims = {}, stock = {}},
                                    at = FS.game.now(), sig = -1, fromApp = true}
                    n = n + 1
                end
            end
            B.fromApp = {stamp = p.stamp, n = n}
            return true
        end
    end
    return false
end
-- What the app writes into Data/Plans.lua: every character's whole answer, worked out now (the desk game's)
function B.forApp()
    local out = {}
    for key, c in pairs(FS.ask('Characters', 'all') or {}) do
        if type(c) == 'table' and (c.level or 0) > 0 then
            B.wants(key, true)
            local e = wantsBy[key]
            if e then out[key] = {w = e.w, lists = e.lists} end
        end
    end
    return out
end
-- In a town (or at a counter) the next answer is begun as soon as something on the watch list is said, so it is ready
-- before the rows ask; in the field only when asked (nothing there sells, banks or mails).
eager = function()
    if FS.ask('Travel', 'inTown') == false and not FS.ask('Characters', 'bankOpen') and not FS.ask('Vendor', 'open') then return end
    if FS.fieldRest() then return end                              -- OTHER-11e: a town not a capital, no counter open
    if not wantsBy[me()] then return end                           -- the first is worked out when first asked
    background(me())
end
for _, e in ipairs(B.WATCH) do B:listen(e, function() eager() end) end
-- the last whole answer, current or not (nil before the first)
function B.sharedWants(key)
    local e = wantsBy[key or me()]
    if not e or (acting() and not current(e)) then return nil end
    return e.w
end
function B.wants(key, fresh)
    key = key or me()
    local e = wantsBy[key]
    if current(e) or (not fresh and othersCurrent(key, e)) then return e.w end              -- OTHER-11f: another's stands
    -- what a press does needs this character's own answer of the moment; another's (its bags do not move under his
    -- press) is the last whole one (his game, 07:37: Mail's press worked every character out at once, 120 ms)
    if e and e.fromApp and key ~= me() then return e.w end         -- OTHER-18a: another's, from the app
    -- OTHER-11m (12-02, his Darkshire ride: each arrow shot worked his whole bag plan out again, ~1.3 MB of throwaway, for
    -- the vendor's shopping and the bag plan's own eagerness in a town that is no capital): where the town's work rests
    -- (OTHER-11e: out of a capital, no counter open, nothing pressed) the last whole answer stands while only counts moved
    -- in the bags (an arrow shot, one more of a stack he holds); a new kind of item (a clam to open, a quest's item), a
    -- quest taken or turned in, gear, skills, settings, a counter or a capital work it out as before
    if e and not fresh and not acting() and key == me() and e.psig == planSig() and e.kseq == kinds()
            and FS.game.now() - e.at < B.REST_FOR and FS.fieldRest() then
        return e.w
    end
    -- OTHER-11ab (12-05, "stuttter, its bad in the big city": in a capital his answer was shared B.SHARE_FOR = 1 s, so each 25 yd
    -- step's vendor trips worked every module's claims out again, Enchanting's alone ~30 ms, in 60-130 ms frames every 4 s as
    -- he walked Stormwind): where no counter is open and nothing is pressed, his last whole answer stands while nothing on
    -- the watch list was said since (a bag read, the bank, gear, a quest, a setting, a counter: each works it out again as
    -- before) and it is under B.STEP_FOR seconds old
    if e and not fresh and not acting() and key == me() and e.sig == watchSig() and FS.game.now() - e.at < B.STEP_FOR
            and not counterUp() then
        return e.w
    end
    -- OTHER-11u (12-02, "continue": the bank row's press worked his whole bag plan out again inside the click, ~17 ms and
    -- 2 MB in the test game, every module asked anew): a press takes his last whole answer while nothing on the watch list
    -- was said since (a counter's opening is on it, so the answer was made at this counter, every module's list with it)
    -- and it is under B.PRESS_KEEP seconds old; else the moment's own, as before
    if e and not fresh and acting() and key == me() and B.pressStands(e) then return e.w end
    if e and not fresh and (not acting() or key ~= me()) then
        background(key)
        return e.w
    end
    if not e and key ~= me() and not fresh then
        background(key)                       -- another character's first: worked out in the background, said when ready
        return {}
    end
    if computing[key] and e then return e.w end                    -- asked again inside its own working out
    passes[key] = nil                                              -- the first, or wanted right now: worked out here
    local sig, at, psig, kseq = watchSig(), FS.game.now(), planSig(), kinds()
    computing[key] = true
    local was = B.passFresh
    B.passFresh = was or fresh or acting()                                   -- OTHER-11p: a press gets the moment's own
    local ok, w, lists = pcall(rawWants, key)
    B.passFresh = was
    computing[key] = nil
    if not ok then error(w, 0) end
    if store(key, w, sig, at, lists, psig, kseq) and e then said(key) end
    return w
end
-- Each module's own claims and stock lists of the same pass ({claims = {[module] = list}, stock = {...}}), for those who
-- weigh them one module at a time (the bank's takes, Merchant's Favor's reserve): read-only. 11-29: each of them asked
-- every module again.
function B.lists(key, fresh)
    key = key or me()
    B.wants(key, fresh)
    local e = wantsBy[key]
    return e and e.lists or {claims = {}, stock = {}}
end
-- each stack's fate also reads Selling's records and the house's give-ups, not all said on the bus by name.
-- OTHER-11f (11-30 later, "town is extremely choppy": the fates, 50 ms, were shared only until anything at all was said,
-- so a step in a town, the town's edge, a hover on an item each worked them out again): they stand while the claims they
-- came from stand, nothing on the watch list (or of a vendor, a price or a sale) is said, and for B.FATES_KEEP seconds at
-- most; a press gets the moment's own.
B.FATES_KEEP = 10
B.FATES_WATCH = {'Vendor.refused', 'Prices.indexed', 'Relisting.note', 'Relisting.checkLater',
                 'Selling.checkFirst', 'MERCHANT_CLOSED', 'BANKFRAME_CLOSED', 'AUCTION_HOUSE_CLOSED'}
local fatesGen = 0
for _, e in ipairs(B.FATES_WATCH) do B:listen(e, function() fatesGen = fatesGen + 1 end) end
-- OTHER-11h (12-01, his Stormwind visit: 603 items loaded for the house's gear in 10 s, each one worked every stack's
-- fate out again): an item loaded changes the fates only when he holds it (bags or bank)
B:listen('Item data.loaded', function(id)
    if FS.holds(id) then fatesGen = fatesGen + 1 end            -- OTHER-11af: his held index, not two asks an item
end)
function B.fates(key, wants)
    key = key or me()
    if wants then return rawFates(key, wants) end
    local f = fatesBy[key]
    local now = FS.game.now()
    if f and (f.sig ~= watchSig() or f.gen ~= fatesGen or f.from ~= wantsBy[key] or now - f.at >= B.FATES_KEEP) then f = nil end
    if f and acting() and not f.fresh and not B.pressStands(wantsBy[key]) then f = nil end      -- OTHER-11u
    if not f then
        local w = B.wants(key)
        f = {list = rawFates(key, w), fresh = current(wantsBy[key]), sig = watchSig(), gen = fatesGen, from = wantsBy[key],
             at = now}
        fatesBy[key] = f
    end
    return f.list
end
B:answer('fates', B.fates)
B:answer('claimedBy', function(key, except) return B.claimedBy(key, except) end)
B:answer('bankFates', B.bankFates)
B:answer('bankFree', B.bankFree)
B:answer('bankTakes', B.bankTakes)
B:answer('bankBagPlan', function(key) return B.bankBagPlan(key) end)
B:answer('givenUp', B.givenUp)
B:answer('dead', function(key) return B.deadList(key) end)
B:answer('wants', B.wants)
B:answer('passing', function(key, detail)                    -- a pass under way (the To do waits on it)
    local p = passes[key or me()]
    if detail and p then return {i = p.i, steps = #p.steps, at = p.at, age = FS.game.now() - (p.at or 0)} end
    return p ~= nil
end)
B:answer('lists', B.lists)
B:answer('forApp', function() return B.forApp() end)                    -- OTHER-18a: the app's desk game
B:answer('fromApp', function() return B.fromApp end)
B:listen('Core.ready', function() B.takeAppPlan() end)                   -- OTHER-18a
B:answer('debug', function()
    local n = {fromApp = B.fromApp}                                          -- OTHER-18a
    n.going = {}                     -- OTHER-14q: each stack that leaves (sold, banked, destroyed) and why
    for _, f in ipairs(B.fates()) do
        n[f.fate] = (n[f.fate] or 0) + 1
        if f.fate ~= 'keep' and f.fate ~= 'wear' and #n.going < 40 then
            n.going[#n.going + 1] = string.format('%s x%d: %s (%s)', tostring(f.name or f.item), f.count or 1, f.fate,
                tostring(f.why))
        end
    end
    for _, f in ipairs(B.bankFates()) do local k = 'bank ' .. f.fate; n[k] = (n[k] or 0) + 1 end
    n.deadLeft = 0
    for _ in pairs(leftAlone()) do n.deadLeft = n.deadLeft + 1 end
    return n
end)
