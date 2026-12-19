-- ForeverSquire service: Characters (squire/spec/characters.md).
-- Who each character is, where it stands, and what it holds and knows: level, experience, rested, money, map, bags, the
-- bank (as last seen), worn gear, skills and spells. Its switch: Resting (a character not being played, OTHER-09); there
-- is no banker (RULES.md retired it 11-15). Read from the game when something of it changes, never on a timer. ArthasForever2's last reads of every
-- character are carried over once, so the account is known from the first login.
local _, FS = ...
local C = FS.module('Characters', {
    job = 'Who each character is, where it stands, and what it holds and knows.',
    saved = {version = 1, limit = 800000},
    settings = {
        {key = 'resting', default = false, scope = 'character',
         words = 'Resting: this character is not being played; nothing is made, gathered, saved or sent for it'},
        {key = 'wellRested', default = true, scope = 'account',                                       -- QUEST-12f
         words = 'Well Rested (legacy perk, 5/5): rested experience grows 20% faster and its cap is 20% higher'},
    },
})
C.BAG_DELAY = 3               -- Q-BAG-14: seconds after entering the world before the bags are read
C.BANK_DELAY = 0.5            -- Q-EVT-13: a window's data is read a beat after it opens

-- QUEST-12b, 12d, 12f: rested experience between sessions
C.REST_CAP = 1.5              -- QUEST-12d: Classic's cap in bars (his own pools stop there: Ashgrove, Bumblewit, Wallet 12-05)
C.REST_NEAR = 0.02            -- bars short of the cap still counted full (ArthasForever2's)
C.REST_MIN_HOURS = 1          -- QUEST-12b: a growth is measured only over an hour or more away (ours)
C.REST_KEEP = 20              -- measured growths kept of each kind, resting and out (ours)
-- QUEST-12f: the legacy perk Well Rested at 5/5, as its own text says ("accumulates 20% faster", "cap is increased by
-- 20%": his screenshot, 12-05). Forever shows legacy perks neither in the spell book nor in the client's cache (Ashgrove's
-- book read 12-05: 37 spells, no Well Rested), so his Settings switch says he has it.
C.WELL_RESTED_FASTER = 0.20
C.WELL_RESTED_CAP = 0.20
C.WELL_RESTED_SINCE = 1796465700  -- 12-05 03:15 his time: he redid his legacy points between 02:58 and 03:29 (Bumblewit past
                                  -- 1.5 by 03:27); a logout before it counts Classic's cap away (the safe side)
C.REST_OVER = 0.003           -- bars past Classic's cap that show a pool grew past it away (25 minutes at an inn logged in)

local FIELDS = {'name', 'realm', 'key', 'side', 'level', 'xp', 'xpMax', 'rested', 'money', 'race', 'raceId', 'class',
                'classId', 'zone', 'sub'}
local bankOpen = false

local function copy(t, deep)
    if type(t) ~= 'table' then return t end
    local out = {}
    for k, v in pairs(t) do out[k] = deep and copy(v, true) or v end
    return out
end
local function mine() return C:charSaved() end
local function charOf(key)
    if not key or key == FS.game.me() then return mine() end
    local all = C:charsSaved()
    return all and all[key]
end

----------------------------------------------------------------------------------------------------------- reads
-- 11-29: at a logout the gold is never read: Sparkwright logged out to switch characters with about 3g and was saved with
-- none (his gold log, kept on every change, never saw it fall), so the push asked others for gold he had. His gold is
-- read on every change (PLAYER_MONEY) and at login.
function C.read(why)
    local s = mine()
    if not s then return end
    local p = FS.game.player()
    if why == 'logout' then p.money = nil end           -- game events hand C.read their own arguments
    -- QUEST-12e: at a logout the game no longer answers (its bar reads 0): the last bar and rested pool read stand
    if why == 'logout' and (p.xpMax or 0) == 0 then p.xp, p.xpMax, p.rested = nil, nil, nil end
    -- QUEST-12b: the first read that answers after a logout measures the pool's growth while he was away
    if s.loggedOut and (p.xpMax or 0) > 0 then
        s.loggedOut = nil
        C.measureRest(s, p)
    end
    local was = s.level
    for _, f in ipairs(FIELDS) do if p[f] ~= nil then s[f] = p[f] end end
    s.carried = nil
    s.at = FS.game.time()
    -- QUEST-12b, 12e: when the pool was last read and whether he was resting then (a logout's read when it still answers)
    if (p.xpMax or 0) > 0 then s.restAt, s.inRest = s.at, FS.game.resting() end
    local here = FS.ask('Travel', 'here')
    if here and here.map and not here.instance then
        s.map, s.x, s.y = here.map, here.x, here.y
        s.zmap, s.zx, s.zy = here.zmap, here.zx, here.zy        -- DATA-23: on a map with no world place, the zone's
        s.zone = here.zone or s.zone
    end
    if was and s.level and s.level > was then
        C:announce('levelUp', s.level)
        C.restingNote()                                                                       -- OTHER-09a
    end
    C:announce('changed')
end

-- OTHER-09a (12-07, "why isn't my partner's paladain getting the todo to put her talent point in? she doesn't have any
-- legacy points so she got her 1st at level 10": Lenna Tidwell, played at 12 with a point free, was set to Resting, so
-- Training asked nothing of her and nothing said why): the character played while set to Resting is said in chat a few
-- seconds after each login or reload and at each level it gains, with where to switch it off. Resting itself is unchanged
-- (OTHER-09: nothing is asked of it until he switches it off).
C.RESTING_NOTE_AFTER = 4      -- seconds after the login before the line (ours: after the login's own lines)
C.RESTING_WORDS = '%s is set to Resting: nothing is asked of it (no talent points, no training, no plans). '
    .. 'Playing it? Settings, Characters: press its Resting button.'
function C.restingNote()
    local s = mine()
    if not (s and FS.settingOf('Characters', 'resting') == true) then return false end
    FS.game.say(string.format(C.RESTING_WORDS, tostring(s.name or FS.game.me())))
    return true
end

-- 11-29 (his city stutter: every module worked everything out again on every loot): what a bags read changed, by item id
-- and by item key, {[id or key] = true}, and whether a bag itself (a container) changed. Modules hearing 'Characters.bags'
-- ask `bagsChanged` and work only when an item they care about moved.
local changed = {all = true}
local function countsOf(b)
    local out, bagIds = {}, {}
    for bag, c in pairs(type(b) == 'table' and b or {}) do
        if type(c) == 'table' then
            bagIds[#bagIds + 1] = tostring(bag) .. ':' .. tostring(c.size) .. ':' .. tostring(c.bag or c.item or '')
            for _, e in pairs(type(c.items) == 'table' and c.items or {}) do
                local k = tostring(e.item)
                out[k] = (out[k] or 0) + (e.count or 1)
            end
        end
    end
    table.sort(bagIds)
    return out, table.concat(bagIds, '|')
end
-- OTHER-11n (12-02): only the bags the read found changed are compared (an unchanged bag is the last read's own, Game.bags),
-- each item's count over all bags kept from read to read, so a new kind (OTHER-11m) is one he held none of anywhere
local totals                                    -- [item key] = his count over all bags at the last read
local function addCounts(c, into, sign)
    for _, e in pairs(type(c) == 'table' and type(c.items) == 'table' and c.items or {}) do
        local k = tostring(e.item)
        into[k] = (into[k] or 0) + sign * (e.count or 1)
    end
end
local function diffOf(old, new)
    if not totals then totals = countsOf(old) end
    local delta, containers = {}, false
    for bag, c in pairs(new) do
        local o = old[bag]
        if o ~= c then
            addCounts(o, delta, -1)
            addCounts(c, delta, 1)
            if type(o) ~= 'table' or type(c) ~= 'table' or o.size ~= c.size or (o.bag or o.item) ~= (c.bag or c.item) then
                containers = true
            end
        end
    end
    for bag, o in pairs(old) do
        if new[bag] == nil then addCounts(o, delta, -1); containers = true end
    end
    local out = {}
    for k, d in pairs(delta) do
        if d ~= 0 then
            out[k] = true; local id = FS.game.itemId(k); if id then out[tostring(id)] = true end
            local before = totals[k] or 0
            local after = before + d
            if before <= 0 or after <= 0 then out.kinds = true end          -- OTHER-11m: new to him, or the last gone
            if before <= 0 then out.arrived = true end                      -- OTHER-11p: new to him
            totals[k] = after > 0 and after or nil
        end
    end
    out.containers = containers or nil
    return out
end
-- OTHER-11m (12-02): each bags read that brought an item he did not hold, took the last of one or changed a bag, counted;
-- an arrow shot or one more of a stack he holds changes only counts
local kindsSeq, arrivedSeq = 0, 0
local function readBags()
    local s = mine()
    local b = FS.game.bags(s and s.bags)                                -- OTHER-11n: the last read's, kept where unchanged
    if not b then return false end
    if s.bags then changed = diffOf(s.bags, b) else changed = {all = true}; totals = countsOf(b) end
    if changed.all or changed.kinds or changed.containers then kindsSeq = kindsSeq + 1 end
    if changed.all or changed.arrived or changed.containers then arrivedSeq = arrivedSeq + 1 end   -- OTHER-11p
    s.bags, s.bagsAt = b, FS.game.time()
    s.bagsSeq = (s.bagsSeq or 0) + 1                 -- 11-29: every read counted (a second can hold two)
    C:announce('bags')
    if bankOpen then C.readBank() end
    return true
end
-- Q-BANK-03: a shutting tab bank answers no tabs and an empty main bank, and the open flag lags: once a read has seen
-- tabs, a read without them is dropped, and so is an all-empty read of another size than the last that held something.
local function emptyRead(b)
    local size, used = 0, 0
    for bag, c in pairs(b) do
        if bag ~= 'slots' and type(c) == 'table' then
            size = size + (c.size or 0)
            for _ in pairs(c.items or {}) do used = used + 1 end
        end
    end
    return used == 0, size
end
-- OTHER-11t (12-02, "keep going": every bank opening read the bank and said it changed, and some twenty modules made their
-- plans again, ~50 ms in the test game, though nothing in it had moved since the last visit): a read the same as the last
-- (each tab or bag, its size and each slot's item, count and state) keeps the last (the same table, so every count and plan made
-- from it stands) and says only 'bankRead' (the bank was read: the dead items' question at the bank waits on it); 'bank'
-- is said when something in it moved.
local function sameShallow(a, b)
    if type(a) ~= 'table' or type(b) ~= 'table' then return a == b end
    for k, v in pairs(a) do if type(v) ~= 'table' and b[k] ~= v then return false end end
    for k, v in pairs(b) do if type(v) ~= 'table' and a[k] ~= v then return false end end
    return true
end
local function sameBank(a, b)
    if type(a) ~= 'table' or type(b) ~= 'table' then return false end
    for k in pairs(a) do if b[k] == nil then return false end end
    for k, c in pairs(b) do
        local o = a[k]
        if k == 'slots' then
            if not sameShallow(o, c) then return false end
        elseif type(c) ~= 'table' or type(o) ~= 'table' then
            if c ~= o then return false end
        else
            if not sameShallow(o, c) then return false end                     -- size, family, the bag in the slot
            local ci, oi = type(c.items) == 'table' and c.items or {}, type(o.items) == 'table' and o.items or {}
            for slot, e in pairs(ci) do
                local f = oi[slot]
                if type(f) ~= 'table' or type(e) ~= 'table' or f.item ~= e.item or (f.count or 1) ~= (e.count or 1)
                        or f.link ~= e.link or f.bound ~= e.bound or f.noLoot ~= e.noLoot or f.damaged ~= e.damaged then
                    return false
                end
            end
            for slot in pairs(oi) do if ci[slot] == nil then return false end end
        end
    end
    return true
end
function C.readBank()
    if not bankOpen or FS.game.bankShown() == false then return false end
    local s = mine()
    local b = FS.game.bank()
    local acct = C:saved()
    if b.slots and b.slots.tabs then acct.sawTabs = true
    elseif acct.sawTabs then return false end
    local empty, size = emptyRead(b)
    if empty and s.bank and s.bankHeldSize and size ~= s.bankHeldSize then return false end
    if not empty then s.bankHeldSize = size end
    if s.bank and sameBank(s.bank, b) then                                    -- OTHER-11t: nothing in it moved
        s.bankAt = FS.game.time()
        C:announce('bankRead')
        return true
    end
    s.bank, s.bankAt = b, FS.game.time()
    s.bankSeq = (s.bankSeq or 0) + 1
    C:announce('bank')
    C:announce('bankRead')
    return true
end
-- OTHER-11k (12-01, his hunter's Duskwood ride: every arrow shot said the worn gear changed, and Gear planned all his
-- gear again, about 1 MB of throwaway every few seconds): the worn gear is kept at each read, but said only when what is
-- worn changes (an item, the ammo in use), or whether something needs repair or is broken; the arrows' count and each
-- durability tick are kept quietly (Vendor's repair rows ask only whether anything is worn, Hunter's which ammo)
local equippedSig
local function wornSig(eq)
    local parts, worn, broken = {}, false, false
    for slot = 0, FS.game.SLOTS or 19 do
        local e = eq[slot]
        if e then
            -- OTHER-08a: a kit, a spike or an enchant landing on a piece changes only its link's enchant
            parts[#parts + 1] = slot .. '=' .. tostring(e.item) .. '@' .. (tostring(e.link or ''):match('item:%-?%d+:(%-?%d*)') or '')
            if e.durMax and e.dur and e.dur < e.durMax then worn = true end
            if e.durMax and e.dur == 0 then broken = true end
        end
    end
    return table.concat(parts, ';') .. (worn and '|worn' or '') .. (broken and '|broken' or '')
end
local function readEquipped()
    local s = mine()
    local eq = FS.game.equipped()
    s.equipped = eq
    local sig = wornSig(eq)
    if sig == equippedSig then return end
    equippedSig = sig
    C:announce('equipped')
end
-- 11-30 (his stutter questing: a weapon or defence point every few blows made every craft plan again): 'skills' is said
-- only when a skill moved, with the names that did; 'profSkills' too when one of them is a profession's (what the
-- crafting modules listen to).
local function readSkills()
    local read, whole = FS.game.skills()
    if not read then return end
    local s = mine()
    local before = s.skills or {}
    local out = whole and {} or copy(before)
    for name, v in pairs(read) do out[name] = v end
    local moved, prof = {}, false
    local function look(name)
        local a, b = before[name], out[name]
        if (a and a.rank) ~= (b and b.rank) or (a and a.max) ~= (b and b.max) then
            moved[#moved + 1] = name
            if FS.game.isProfession(name) then prof = true end
        end
    end
    for name in pairs(out) do look(name) end
    for name in pairs(before) do if out[name] == nil then look(name) end end
    s.skills = out
    if #moved == 0 then return end
    table.sort(moved)
    C:announce('skills', moved)
    if prof then C:announce('profSkills', moved) end
end
-- QUEST-07e2 (12-08, Lenna sent to Samuel Hawke for Arathor Basic Care Package, which asks the League of Arathor's
-- Friendly: the reputation check had never been given his standing): his standing with each faction a quest asks one of,
-- kept for QUEST-07e's check (the game's and the app's plans). Read at login and when his reputation moves.
local function readReps()
    local s = mine()
    if not s then return end
    local out = {}
    for _, id in ipairs(FS.ask('Quest data', 'repFactions') or {}) do
        local st = FS.game.factionStanding(id)
        if st then out[id] = st end
    end
    s.reps = next(out) and out or nil
end
local function readSpells()
    local book = FS.game.spellBook()
    if not next(book.known) then return end
    mine().spells = book
    mine().spellsAt = FS.game.time()
    C:announce('spells')
end

-- One read of a kind at a time, a frame or a moment later: a burst of events reads once.
local queued = {}
local function soon(name, fn, delay)
    if queued[name] then return end
    queued[name] = true
    local function go() queued[name] = nil; fn() end
    if delay and delay > 0 then C:after(delay, go, name) else C:task(go, {label = name, combat = true}) end
end

------------------------------------------------------------------------------------------------- what he holds
-- How many of an item (its key, "id:suffix", or its id: every suffix) a character holds: in the bags, the bank (as last
-- seen), worn, or everywhere.
-- OTHER-11s (12-02: opening a vendor asked 273 counts, each walking every slot of his bags): a part's counts (the bags, the
-- bank, the worn) by exact key and by id, worked out once for each read of it (every read is a new table) and shared.
local countIndex = setmetatable({}, {__mode = 'k'})
local function indexOf(part, worn)
    local m = countIndex[part]
    if m then return m end
    local byKey, byId = {}, {}
    local function add(e)
        if type(e) ~= 'table' or e.item == nil then return end
        local n = e.count or 1
        if type(e.item) == 'string' then byKey[e.item] = (byKey[e.item] or 0) + n end
        local id = FS.game.itemId(e.item)
        if id then byId[id] = (byId[id] or 0) + n end
    end
    if worn then
        for _, e in pairs(part) do add(e) end
    else
        for _, c in pairs(part) do
            if type(c) == 'table' and type(c.items) == 'table' then for _, e in pairs(c.items) do add(e) end end
        end
    end
    m = {key = byKey, id = byId}
    countIndex[part] = m
    return m
end
local function countOf(part, item, byId, worn)
    if type(part) ~= 'table' then return 0 end
    local m = indexOf(part, worn)
    if byId then return m.id[byId] or 0 end
    return m.key[item] or 0
end
function C.count(item, where, key)
    local s = charOf(key)
    if not s then return 0 end
    local byId = type(item) == 'number' and item or nil
    item = tostring(item)
    local n = 0
    if not where or where == 'bags' then n = n + countOf(s.bags, item, byId) end
    if not where or where == 'bank' then n = n + countOf(s.bank, item, byId) end
    if not where or where == 'worn' then n = n + countOf(s.equipped, item, byId, true) end
    return n
end
-- 11-29 (the stutter): what a character holds by item (bags, bank and worn, as `count` adds them), worked out once a
-- read and shared: the 'bags' and 'bank' answers copy every slot, and a count of many items scanned every slot each time.
local countsMemo = setmetatable({}, {__mode = 'k'})
function C.counts(key)
    local s = charOf(key)
    if not s then return {} end
    local m = countsMemo[s]
    if m and m.bags == s.bags and m.bank == s.bank and m.worn == s.equipped then return m.n end
    local n = {}
    local function add(e) local k = tostring(e.item); n[k] = (n[k] or 0) + (e.count or 1) end
    for _, part in ipairs({s.bags or {}, s.bank or {}}) do
        for _, c in pairs(part) do
            if type(c) == 'table' and type(c.items) == 'table' then for _, e in pairs(c.items) do add(e) end end
        end
    end
    for _, e in pairs(s.equipped or {}) do if type(e) == 'table' and e.item then add(e) end end
    countsMemo[s] = {bags = s.bags, bank = s.bank, worn = s.equipped, n = n}
    return n
end
-- OTHER-11af: the ids a character holds in one part (the bags, else the bank), {[id] = count}: the part's own index, one
-- a read of it, shared and read-only (FS.holds checks many arriving items against it)
function C.heldIds(where, key)
    local s = charOf(key)
    local part = s and (where == 'bank' and s.bank or s.bags)
    if type(part) ~= 'table' then return {} end
    return indexOf(part).id
end
-- Free slots in the general bags (never the reagent bag, a profession bag or the keyring; BAG-25).
function C.free(key)
    local s = charOf(key)
    local free = 0
    for _, c in pairs(s and s.bags or {}) do
        if type(c) == 'table' and (c.family or 0) == 0 and not c.reagent then
            local used = 0
            for _ in pairs(c.items or {}) do used = used + 1 end
            free = free + (c.size or 0) - used
        end
    end
    return free
end

----------------------------------------------------------------------------------------------------- carried over
local CARRIED = {'bags', 'bank', 'equipped', 'skills', 'spells', 'mailbox', 'transit', 'proficiency', 'gearSpec'}
local function fromCarried(b, key)
    local id = b.identity and b.identity[key] and b.identity[key].v
    local where = b.where and b.where[key] and b.where[key].v
    local sum = b.summary and b.summary[key]
    if not (id or sum) then return nil end
    id = id or {}
    local c = {name = id.name, realm = id.realm, key = key, level = id.level or (sum and sum.level),
               xp = sum and sum.xp, xpMax = sum and sum.xpMax ~= 0 and sum.xpMax or nil, money = id.money,
               race = id.race, class = id.class, side = id.faction == 'Horde' and 'H' or (id.faction and 'A') or nil,
               map = where and where.map, zone = where and where.zone, sub = where and where.sub,
               at = (sum and sum.at) or id.at, carried = true}
    for _, part in ipairs(CARRIED) do
        local f = b[part] and b[part][key]
        if type(f) == 'table' and f.v ~= nil then c[part] = f.v; c[part .. 'At'] = f.at end
    end
    return c
end

C.def.init = function(m)
    local b = m:imported()
    if not b then return end
    local chars = m:charsSaved()
    local keys = {}
    for _, part in ipairs({'identity', 'summary'}) do for key in pairs(b[part] or {}) do keys[key] = true end end
    for key in pairs(keys) do
        if chars and not chars[key] then chars[key] = fromCarried(b, key) end
    end
    m:saved().carried = {rested = b.rested, restedRates = b.restedRates, restedMax = b.restedMax}
end

-------------------------------------------------------------------------------------------------------- rested
-- QUEST-12f (12-05: "now i also have this, can we account for this when we calculate rested eperience for characters and
-- how much they have?"): Well Rested from his Settings switch, its numbers its own text's. Logged in, a pool grows past
-- Classic's 1.5 bars (12-05: Bumblewit 54,620 of a 36,400 bar, Ashgrove 51,006 of 34,000). A pool left before the perk stops
-- at 1.5 away (Ashgrove came back from 37 h at an inn with 1.5; "i JUST changed these legacy talents right now. so it was
-- capped at 1.5 until literally just this last session"); one left since grows to the perk's cap, unless a pool left
-- since was seen coming back stopped at 1.5 (`restAway`).
function C.wellRested()
    if FS.setting('Characters', 'wellRested') == false then return nil end
    return {faster = C.WELL_RESTED_FASTER, cap = C.WELL_RESTED_CAP}
end
-- The cap in bars, logged in or away (c: the character away, its last read telling when it was left)
function C.restCap(away, c)
    local w = C.wellRested()
    if not w then return C.REST_CAP, nil end
    if away then
        local seen = C:saved().restAway
        local left = type(c) == 'table' and tonumber(c.restAt or c.at)
        if (left and left < C.WELL_RESTED_SINCE) or (type(seen) == 'table' and seen.cap == 'base') then return C.REST_CAP, w end
    end
    return C.REST_CAP * (1 + w.cap), w
end
C:answer('restCaps', function()
    local w = C.wellRested()
    if not w then return nil end
    return {away = C.restCap(true), logged = C.restCap(false)}
end)

-- QUEST-12b: the growth he measured, a share of a bar an hour without the perk, resting ('inn') or out: the middle of
-- the last ones (ArthasForever2's measurements carried over until his own)
function C.restRate(kind)
    local acc = C:saved()
    local list = acc.restRates and acc.restRates[kind]
    if type(list) ~= 'table' or #list == 0 then list = acc.carried and acc.carried.restedRates and acc.carried.restedRates[kind] end
    local l = {}
    for _, v in ipairs(type(list) == 'table' and list or {}) do if tonumber(v) then l[#l + 1] = tonumber(v) end end
    if #l == 0 then return nil end
    table.sort(l)
    if #l % 2 == 1 then return l[(#l + 1) / 2] end
    return (l[#l / 2] + l[#l / 2 + 1]) / 2
end
function C.measureRest(s, p)
    local t0, pool0, bar0 = s.restAt, tonumber(s.rested), tonumber(s.xpMax)
    if not (t0 and pool0 and bar0 and bar0 > 0 and s.inRest ~= nil) then return end
    if p.level ~= s.level or p.xpMax ~= bar0 then return end              -- a level between: not one bar
    local now = FS.game.time()
    local hours = (now - t0) / 3600
    if hours < C.REST_MIN_HOURS then return end
    local pool1 = tonumber(p.rested) or 0
    if pool1 < pool0 then return end
    local w = C.wellRested()
    local perk = w and t0 >= C.WELL_RESTED_SINCE
    local share0, share1 = pool0 / bar0, pool1 / bar0
    local kind = s.inRest and 'inn' or 'out'
    local acc = C:saved()
    -- QUEST-12f: away with the perk, the pool came back past Classic's cap, or stopped at it though its growth would have
    -- gone past
    local seen = type(acc.restAway) == 'table' and acc.restAway.cap == 'perk'
    if perk and share1 > C.REST_CAP + C.REST_OVER then
        acc.restAway = {cap = 'perk', at = now, by = s.key or FS.game.me(), share = share1, hours = hours}
    elseif perk and not seen and share1 >= C.REST_CAP - C.REST_OVER then
        local base = C.restRate(kind)
        if base and share0 + base * hours > C.REST_CAP + C.REST_NEAR then
            acc.restAway = {cap = 'base', at = now, by = s.key or FS.game.me(), share = share1, hours = hours}
        end
    end
    local capAway = C.restCap(true, s)
    if share0 >= capAway - C.REST_NEAR or share1 >= capAway - C.REST_NEAR then return end   -- stopped at the cap
    local rate = (pool1 - pool0) / bar0 / hours / (1 + (perk and w.faster or 0))
    acc.restRates = acc.restRates or {}
    local list = acc.restRates[kind]
    if not list then
        list = {}
        local carried = acc.carried and acc.carried.restedRates and acc.carried.restedRates[kind]
        for _, v in ipairs(type(carried) == 'table' and carried or {}) do list[#list + 1] = v end
        acc.restRates[kind] = list
    end
    list[#list + 1] = rate
    while #list > C.REST_KEEP do table.remove(list, 1) end
end

-- QUEST-12b, 12d, 12f: a character's rested pool now, in bars: {share, measured, cap, fullIn (hours to the cap), perk}.
-- The one playing: the game's own pool, under the cap logged in. The others: the pool kept at its last read, plus the
-- measured growth since (resting or out, as it was), faster by Well Rested, never past the cap away; without a growth
-- measured for its kind, as kept.
function C.restedNow(key)
    key = key or FS.game.me()
    local c = charOf(key)
    if type(c) ~= 'table' then return nil end
    local cap, w = C.restCap(key ~= FS.game.me(), c)
    local out = {cap = cap, perk = w and true or nil}
    if key == FS.game.me() then
        local _, bar = FS.game.xp()
        if bar and bar > 0 then
            out.share, out.measured, out.live = (FS.game.restedXp() or 0) / bar, true, true
            return out
        end
    end
    local pool, bar = tonumber(c.rested), tonumber(c.xpMax)
    if not (pool and bar and bar > 0) then return nil end
    local share0 = pool / bar
    local base = c.inRest ~= nil and C.restRate(c.inRest and 'inn' or 'out') or nil
    if not (base and c.restAt) then
        out.share, out.measured = math.min(share0, cap), false
        return out
    end
    local rate = base * (1 + (w and w.faster or 0))
    out.share = math.min(share0 + rate * math.max(0, (FS.game.time() - c.restAt) / 3600), cap)
    out.measured, out.rate, out.resting = true, rate, c.inRest
    if out.share < cap - C.REST_NEAR and rate > 0 then out.fullIn = (cap - out.share) / rate end
    return out
end
C:answer('restedNow', C.restedNow)

------------------------------------------------------------------------------------------------------------- asks
-- What the last bags read changed: {[item id or key] = true, containers = true when a bag itself changed}; {all = true} when
-- nothing was read before. `C.bagsTouch(set)` says whether any of a module's items moved.
C:answer('bagsChanged', function() return changed end)
C:answer('bagKinds', function() return kindsSeq end)                  -- OTHER-11m
C:answer('bagArrivals', function() return arrivedSeq end)            -- OTHER-11p: a kind new to him came
C:answer('bagsSeq', function() local s = mine(); return s and s.bagsSeq end)   -- OTHER-11p
function C.bagsTouch(items)
    if changed.all then return true end
    for k in pairs(items or {}) do if changed[tostring(k)] then return true end end
    return false
end
C:answer('bagsTouch', function(items) return C.bagsTouch(items) end)
-- OTHER-11i (12-01): the same record was copied for every asker, many times a frame (and the bags deep, for each): one
-- copy a frame, shared, made again after anything here changed (every change here is said, `C:announce`).
local copies, copiesAt = {}, nil
local function shared(k, make)
    local t = FS.game.now()
    if copiesAt ~= t then copies, copiesAt = {}, t end
    local v = copies[k]
    if v == nil then v = make(); if v ~= nil then copies[k] = v end end     -- nothing found is asked again
    return v
end
local announce = C.announce
function C:announce(...)
    copies = {}
    return announce(self, ...)
end
C.forgetCopies = function() copies = {} end
C:answer('me', function() return shared('me|' .. FS.game.me(), function() return copy(mine()) end) end)
C:answer('char', function(key)
    key = key or FS.game.me()
    return shared('char|' .. key, function() return copy(charOf(key)) end)
end)
C:answer('all', function()
    local out = {}
    for key, c in pairs(C:charsSaved() or {}) do
        if type(c) == 'table' and c.level then
            out[key] = {key = key, name = c.name, level = c.level, class = c.class, side = c.side, map = c.map,
                        money = c.money, carried = c.carried, at = c.at,
                        resting = FS.settingOf('Characters', 'resting', key)}
        end
    end
    return out
end)
for _, part in ipairs({'bags', 'bank', 'equipped', 'skills', 'spells'}) do
    C:answer(part, function(key)
        key = key or FS.game.me()
        return shared(part .. '|' .. key, function() local s = charOf(key); return s and copy(s[part], true) end)
    end)
end
C:answer('count', C.count)
C:answer('counts', function(key)                       -- {[item] = held}: a copy (a caller may change it)
    local out = {}
    for k, v in pairs(C.counts(key)) do out[k] = v end
    return out
end)
C:answer('heldIds', C.heldIds)
C:answer('free', C.free)
C:answer('skill', function(name, key)
    local s = charOf(key)
    local v = s and s.skills and s.skills[name]
    if v then return v.rank, v.max end
end)
C:answer('standing', function(faction, key)                                                     -- QUEST-07e2
    local s = charOf(key)
    return s and s.reps and s.reps[tonumber(faction)] or nil
end)
C:answer('knows', function(spell, key)
    local s = charOf(key)
    return s and s.spells and s.spells.known and s.spells.known[spell] == true or false
end)
C:answer('resting', function(key) return FS.settingOf('Characters', 'resting', key) == true end)
C:answer('bankOpen', function() return bankOpen end)
C:answer('debug', function()
    local s = mine() or {}
    local chars = 0
    for _ in pairs(C:charsSaved() or {}) do chars = chars + 1 end
    local acc = C:saved()
    return {level = s.level, xp = s.xp, xpMax = s.xpMax, map = s.map, raceId = s.raceId, classId = s.classId,
            free = C.free(), bagsAt = s.bagsAt, bankAt = s.bankAt, characters = chars,
            rest = {inn = C.restRate('inn'), out = C.restRate('out'), wellRested = C.wellRested(),     -- QUEST-12b, 12f
                    away = acc.restAway, capAway = C.restCap(true), capIn = C.restCap(false),
                    measured = acc.restRates, inRest = s.inRest, restAt = s.restAt}}
end)

----------------------------------------------------------------------------------------------------------- events
for _, e in ipairs({'PLAYER_ENTERING_WORLD', 'PLAYER_XP_UPDATE', 'UPDATE_EXHAUSTION', 'PLAYER_MONEY', 'ZONE_CHANGED_NEW_AREA'}) do
    C:listen(e, C.read)
end
-- The new level shows in UnitLevel a moment after the event (ArthasForever2 read it 0.5 s later).
C:listen('PLAYER_LEVEL_UP', function() C:after(0.5, C.read, 'level up') end)
C:listen('Core.ready', C.read)
C:listen('Core.ready', function() C:after(C.RESTING_NOTE_AFTER, C.restingNote, 'resting note') end)   -- OTHER-09a
C:listen('PLAYER_LOGOUT', function()
    C.read('logout')
    local s = mine()
    if s then s.loggedOut = true end                       -- QUEST-12b: the next login measures the growth
end)
C:listen('PLAYER_UPDATE_RESTING', function() C.read('resting') end)    -- QUEST-12e: into or out of a rest area
C:listen('PLAYER_ENTERING_WORLD', function()
    soon('bags', readBags, C.BAG_DELAY)
    soon('equipped', readEquipped, 0.5)
    soon('skills', readSkills, 2)
    soon('spells', readSpells, 2)
end)
-- OTHER-11p (12-02: a sale press sells a stack every 0.25 s, and every listener of the bags worked itself out for each):
-- while a sale run is under way the bags are read once a second (the run reads each slot from the game itself)
C.SALE_READ = 1
C:listen('BAG_UPDATE_DELAYED', function()
    if FS.ask('Vendor', 'selling') then soon('bags', readBags, C.SALE_READ) else soon('bags', readBags) end
end)
-- Q-BANK-07: the bank's own change events, read again half a second later.
for _, e in ipairs({'PLAYERBANKSLOTS_CHANGED', 'PLAYERBANKBAGSLOTS_CHANGED', 'BANK_TABS_CHANGED'}) do
    C:listen(e, function() if bankOpen then soon('bank', C.readBank, C.BANK_DELAY) end end)
end
C:listen('BANKFRAME_OPENED', function() bankOpen = true; soon('bank', C.readBank, C.BANK_DELAY) end)
C:listen('BANKFRAME_CLOSED', function() bankOpen = false end)
C:listen('PLAYER_EQUIPMENT_CHANGED', function() soon('equipped', readEquipped) end)
C:listen('UPDATE_INVENTORY_DURABILITY', function() soon('equipped', readEquipped, 1) end)
-- OTHER-08a: a kit or enchant landing on a worn piece changes its link (no equipment change).
C:listen('UNIT_INVENTORY_CHANGED', function(unit) if unit == 'player' then soon('equipped', readEquipped, 0.3) end end)
C:listen('SKILL_LINES_CHANGED', function() soon('skills', readSkills, 1) end)
C:listen('SPELLS_CHANGED', function() soon('spells', readSpells, 1) end)
C:listen('PLAYER_ENTERING_WORLD', function() soon('reps', readReps, 2) end)                    -- QUEST-07e2
C:listen('UPDATE_FACTION', function() soon('reps', readReps, 5) end)
