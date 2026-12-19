-- ForeverSquire service: Camping (squire/spec/items.md, squire/spec/professions.md; ArthasForever2's Rules/Camp.lua and
-- Rules/Prof.lua P.campChoice: CAMP-01..11, Q-ITEM-13, Q-CRAFT-08, 09).
-- Forever's camp items are never sold or destroyed and ride in the bags as field kit, the bank's coming out (CAMP-03, 09).
-- Each character that makes a camp item keeps five of it in its bags, made again once one is left (CAMP-04, 05, 05a);
-- campfire kits a stack of 20, made again at 10 (CAMP-04a), of the best tier it can both place and make (CAMP-07). One it
-- cannot make goes to one that does (CAMP-06). Flint and Tinder lives in the bank, taken out to make campfires and put
-- back once the bags hold them (CAMP-10), a tool never sold or mailed (CAMP-11). What is made goes through the crafting
-- core's executor (Services/Professions.lua), on his press, in a city.
local _, FS = ...
local C = FS.module('Camping', {
    job = "Forever's camp items and campfires: kept as field kit, and made by each character that can.",
    saved = {version = 1, limit = 20000},
    init = function(m)
        local b = m:imported()                          -- ArthasForever2's campItems: what its windows filed under Camping
        local ci = b and type(b.campItems) == 'table' and b.campItems.account
        ci = type(ci) == 'table' and (type(ci.v) == 'table' and ci.v or ci) or nil
        if type(ci) == 'table' then
            local s = m:saved()
            s.fromWindows = s.fromWindows or {}
            for id, on in pairs(ci) do if on and tonumber(id) then s.fromWindows[tostring(id)] = true end end
        end
    end,
})
-- Q-ITEM-13: Forever's own ids (ArthasForever2's L.CAMP_IDS): Basic, Journeyman (Cooking 90) and Expert (Cooking 220)
-- campfires, the kits, bowl, candle, tent and torch, the Faction Banner and the Lodestone; anything else whose tooltip says
-- campfire is found by Bags' item looks, and anything under a window's Camping header by the books (CAMP-02).
C.KNOWN = {[279981] = 'Basic Campfire', [279961] = 'Journeyman Campfire', [279974] = 'Expert Campfire',
           [279973] = 'Faction Banner', [279960] = 'Lodestone', [279967] = 'a camp item', [279962] = 'a camp item',
           [279978] = 'a camp item', [279246] = 'a camp item'}
C.FLINT = 4471
C.COUNT, C.REFILL_AT = 5, 1               -- CAMP-04: five of each; CAMP-05: nothing more until one is left
-- CAMP-04a (11-18: "campfires can stack so why not just have a stack too?"; "A stack of 20"): a campfire kit is a stack,
-- made again once down to half
C.FIRE_COUNT, C.FIRE_REFILL_AT = 20, 10
-- CAMP-07: the campfires, weakest first, with the Cooking each needs to be placed (Q-ITEM-13).
C.CAMPFIRES = {{279981, 0}, {279961, 90}, {279974, 220}}
C.CAMPFIRE = {}
for _, f in ipairs(C.CAMPFIRES) do C.CAMPFIRE[tostring(f[1])] = true end

local function me() return FS.game.me() end
local function short(key) return (FS.ask('Characters', 'char', key) or {}).name or tostring(key or ''):match('^(.-)%-') or tostring(key) end
local function count(item, where, key) return FS.ask('Characters', 'count', tostring(item), where, key) or 0 end

-- CAMP-02, Q-CRAFT-09: every product the account's windows file under a Camping header (and what ArthasForever2's did).
local windowsMemo = {}
-- OTHER-11r (12-02, "continue": every bag change, an arrow shot in a fight too, read every recipe of every character's
-- books again, ~8 KB a time): kept until a profession window is read or a trainer teaches, a minute at most
local WINDOWS_SAID = {'Professions.read', 'Professions.trainer', 'Core.ready'}
local function fromWindows()
    local stamp, sig = FS.game.now(), FS.busSig(WINDOWS_SAID)
    if windowsMemo.out and windowsMemo.sig == sig and stamp - windowsMemo.at < 60 then return windowsMemo.out end
    local out = {}
    windowsMemo.at, windowsMemo.out, windowsMemo.sig = stamp, out, sig
    for id in pairs(C:saved().fromWindows or {}) do out[id] = true end
    for key in pairs(FS.ask('Characters', 'all') or {}) do
        for _, book in pairs(FS.ask('Professions', 'books', key) or {}) do
            for k, r in pairs(type(book) == 'table' and book or {}) do
                if type(k) == 'number' and type(r) == 'table' and r.item and type(r.header) == 'string'
                        and r.header:lower():find('camping', 1, true) then
                    out[tostring(FS.game.itemId(r.item) or r.item)] = true
                end
            end
        end
    end
    return out
end
-- CAMP-01: a camp item is on the known list, says "campfire" in its tooltip, or sits under a Camping header. Flint and
-- Tinder is a tool, not a camp item (CAMP-11).
function C.isCamp(item, windows)
    local id = FS.game.itemId(item) or 0
    if id == C.FLINT then return false end
    if C.KNOWN[id] then return true end
    local l = FS.ask('Bags', 'looks', tostring(item))
    if l ~= nil and l.camp == true then return true end
    return (windows or fromWindows())[tostring(id)] == true
end
function C.countOf(item) return C.CAMPFIRE[tostring(FS.game.itemId(item) or item)] and C.FIRE_COUNT or C.COUNT end
function C.refillAt(item) return C.CAMPFIRE[tostring(FS.game.itemId(item) or item)] and C.FIRE_REFILL_AT or C.REFILL_AT end

-- What a character's windows make, learned: {[item id] = {prof, spell, qty}}; nil before any window was read (the
-- conservative reading of CAMP-03/04: until then every camp item held is kept where it is and nothing is made).
function C.makes(key)
    local books = FS.ask('Professions', 'books', key)
    if type(books) ~= 'table' or next(books) == nil then return nil end
    local out = {}
    for prof, book in pairs(books) do
        for k, r in pairs(type(book) == 'table' and book or {}) do
            if type(k) == 'number' and type(r) == 'table' and r.learned and r.item then
                local id = tostring(FS.game.itemId(r.item) or r.item)
                if not out[id] then out[id] = {prof = prof, spell = k, qty = math.max(1, r.qty or 1)} end
            end
        end
    end
    return out
end
-- CAMP-04, 07: the camp items a character keeps (those it makes), the campfires cut to the best tier it can both place
-- and make. {[item id] = make}, or nil before its windows are read.
function C.wanted(key, windows)
    local makes = C.makes(key)
    if not makes then return nil end
    windows = windows or fromWindows()
    local out = {}
    for item, m in pairs(makes) do
        if not C.CAMPFIRE[item] and C.isCamp(item, windows) then out[item] = m end
    end
    local cooking = FS.ask('Professions', 'skill', 'Cooking', key) or 0
    for i = #C.CAMPFIRES, 1, -1 do
        local id, need = tostring(C.CAMPFIRES[i][1]), C.CAMPFIRES[i][2]
        if makes[id] and cooking >= need then out[id] = makes[id]; break end
    end
    return out
end
-- CAMP-08: what a character holds of an item, everywhere: bags, bank and what is on its way to it.
local function heldBy(key, item)
    local n = count(item, nil, key) - count(item, 'worn', key)
    for _, who in ipairs({'Mail', 'Job board'}) do
        for _, t in ipairs(FS.ask(who, 'transit', key) or {}) do
            if t.item and tostring(FS.game.itemId(t.item)) == tostring(FS.game.itemId(item) or item) then n = n + (t.count or 0) end
        end
    end
    return n
end
-- CAMP-05, 05a (11-16: two Enchanted Lutes made of five, and with two held the rest were dropped): filled to full, then
-- nothing until the refill count is left; a refill once begun runs to full. {[item id] = {have, full, make}}.
function C.plan(key)
    key = key or me()
    local wanted = C.wanted(key)
    if not wanted then return nil end
    local mine = key == me()
    local cs = mine and C:charSaved() or nil
    local fill = cs and cs.fill
    local out = {}
    for item in pairs(wanted) do
        local have, full = heldBy(key, item), C.countOf(item)
        -- before the first record a part set counts as a refill under way (ArthasForever2's C.fillState)
        local filling = fill == nil and have < full or (fill and fill[item]) or false
        local make = (have <= C.refillAt(item) or (filling and have < full)) and (full - have) or 0
        out[item] = {have = have, full = full, make = make, m = wanted[item]}
    end
    if cs then
        cs.fill = {}
        for item, p in pairs(out) do if p.make > 0 then cs.fill[item] = true end end
    end
    return out
end
-- CAMP-10: whether this character makes a campfire this visit.
function C.makingCampfire(key)
    for item, p in pairs(C.plan(key) or {}) do if C.CAMPFIRE[item] and p.make > 0 then return true end end
    return false
end
-- CAMP-06: who a camp item held by a character that cannot make it goes to: of those that make it, the one holding the
-- fewest, then by key.
function C.target(item, windows)
    local best, bestN
    for _, c in ipairs(FS.ask('Craft routes', 'playing') or {}) do
        local w = C.wanted(c, windows)
        if w and w[tostring(FS.game.itemId(item) or item)] then
            local n = heldBy(c, item)
            if not best or n < bestN or (n == bestN and c < best) then best, bestN = c, n end
        end
    end
    return best
end
function C.whyText(item, have)
    local full = C.countOf(item)
    if C.CAMPFIRE[tostring(FS.game.itemId(item) or item)] then
        return string.format('Campfire kits: a stack in your bags, made again at %d (%d of %d, CAMP-04a)', C.refillAt(item), have, full)
    end
    return string.format('A camp item you make and place: five in your bags (%d of %d, CAMP-04, 05)', have, full)
end

-- Every camp item a character holds (bags and bank): {[item key] = {n, bound}}.
local function held(key, windows)
    local out = {}
    for _, where in ipairs({'bags', 'bank'}) do
        for _, c in pairs(FS.ask('Characters', where, key) or {}) do
            for _, e in pairs(type(c) == 'table' and c.items or {}) do
                if C.isCamp(e.item, windows) then
                    local k = tostring(e.item)
                    out[k] = out[k] or {n = 0, bags = 0}
                    out[k].n = out[k].n + (e.count or 1)
                    if where == 'bags' and not e.bound then out[k].bags = out[k].bags + (e.count or 1) end
                    if e.bound then out[k].bound = true end
                end
            end
        end
    end
    return out
end

function C.claimsOf(key)
    key = key or me()
    local windows = fromWindows()
    local out = {}
    -- CAMP-10, 11: Flint and Tinder out of the bank to make the campfires, back once the bags hold them; never sold or mailed
    if C.makingCampfire(key) then
        out[#out + 1] = {item = C.FLINT, count = 1, where = 'bags', never = {'sell', 'mail'},
                         why = 'Flint and Tinder: out of the bank to make your campfires (CAMP-10)'}
    else
        out[#out + 1] = {item = C.FLINT, where = 'bank', never = {'sell', 'mail'}, why = 'Flint and Tinder lives in the bank (CAMP-10, 11)'}
    end
    local wanted = C.wanted(key, windows)
    for item, h in pairs(held(key, windows)) do
        local id = tostring(FS.game.itemId(item) or item)
        if not wanted then
            out[#out + 1] = {item = item, where = 'any', never = {'sell', 'destroy'},
                             why = 'A camp item: never sold (your profession windows are not read yet, CAMP-03)'}
        elseif wanted[id] then
            -- CAMP-09: field kit in the bags, the bank's coming out up to the count; more than that kept where it is
            local full = C.countOf(item)
            out[#out + 1] = {item = item, count = full, where = 'bags', never = {'sell', 'destroy'},
                             why = C.whyText(item, heldBy(key, item)) .. ': field kit, never sold (CAMP-03, 09)'}
            if h.n > full then out[#out + 1] = {item = item, where = 'any', never = {'sell', 'destroy'}, why = 'A camp item: never sold (CAMP-03)'} end
        else
            local to = key == me() and C.target(item, windows) or nil
            if to and to ~= key and not h.bound and h.bags >= h.n then
                out[#out + 1] = {item = item, count = 0, where = 'bags', never = {'sell', 'bank', 'destroy'},
                                 why = 'A camp item only ' .. short(to) .. ' makes and places: mailed to it (CAMP-06)'}
            else
                out[#out + 1] = {item = item, where = 'any', never = {'sell', 'destroy'}, why = 'A camp item: never sold (CAMP-03)'}
            end
        end
    end
    return out
end
-- 11-29 (the stutter: 2-5 ms in the test game on every claims pass, every character's books and every slot read again):
-- worked out again only once something it reads is said (or after half a minute)
C.CLAIMS_EVENTS = {'Characters.bank', 'Characters.profSkills', 'Characters.levelUp', 'Professions.read',
                   'Craft routes.built', 'Job board.changed', 'MAIL_SEND_SUCCESS', 'MAIL_SHOW',
                   'Core.settingChanged', 'Core.ready', 'PLAYER_ENTERING_WORLD'}
C.CLAIMS_KEEP = 30
local claimsMemo = {}
local campMoved = 0                        -- bag reads that moved a camp item or Flint and Tinder (or that nobody can tell)
C:listen('Characters.bags', function()
    if FS.bagsTouched(function(id) return id == C.FLINT or C.isCamp(id) end) then campMoved = campMoved + 1 end
end)
-- OTHER-11h (12-01): an item loaded matters here only when he holds it (it was every one of the house's 600)
C:listen('Item data.loaded', function(id)
    if FS.holds(id) then campMoved = campMoved + 1 end          -- OTHER-11af: his held index, not two asks an item
end)
C:answer('claims', function(key)
    key = key or me()
    local sig, now = FS.busSig(C.CLAIMS_EVENTS) .. ':' .. campMoved, FS.game.now()
    local m = claimsMemo[key]
    if m and m.sig == sig and now - m.at < C.CLAIMS_KEEP then return m.out end
    local out = C.claimsOf(key)
    claimsMemo[key] = {sig = sig, at = now, out = out}
    return out
end)

-- CAMP-10: Flint and Tinder taken out of the bank (or bought) to make the campfires; CAMP-06: the camp items this
-- character holds that go to that maker (asked by this character's Mail).
C:answer('stock', function(key)
    key = key or me()
    local out = {}
    if key == me() and C.makingCampfire(key) then
        out[#out + 1] = {item = C.FLINT, bags = 1, get = {'bank', 'vendor'}, urgency = 'soon',
                         why = 'Flint and Tinder to make your campfires (CAMP-10)'}
    end
    if key ~= me() then
        local windows = fromWindows()
        local wanted = C.wanted(me(), windows)
        if wanted then
            for item, h in pairs(held(me(), windows)) do
                local id = tostring(FS.game.itemId(item) or item)
                if not wanted[id] and not h.bound and h.bags > 0 and C.target(item, windows) == key then
                    out[#out + 1] = {item = item, bags = count(item, nil, key) + h.bags, bank = 0, get = {'mail'}, urgency = 'soon',
                                     why = 'A camp item for ' .. short(key) .. ', who makes and places it (CAMP-06)'}
                end
            end
        end
    end
    return out
end)

-- CAMP-04, 05, 07: what this character makes this visit, through the executor (a city only, PROF-01a).
C:answer('crafts', function(key)
    key = key or me()
    local out = {}
    for item, p in pairs(C.plan(key) or {}) do
        if p.make > 0 then
            out[#out + 1] = {key = 'camp:' .. item, item = item, spell = p.m.spell, prof = p.m.prof, urgency = 'soon',
                             count = math.ceil(p.make / p.m.qty), why = C.whyText(item, p.have)}
        end
    end
    table.sort(out, function(a, b) return a.key < b.key end)
    return out
end)
C:answer('isCamp', function(item) return C.isCamp(item) end)
C:answer('plan', function(key) return C.plan(key) end)
C:answer('debug', function()
    local out = {}
    for item, p in pairs(C.plan() or {}) do out[#out + 1] = string.format('%s %d of %d, make %d', item, p.have, p.full, p.make) end
    return out
end)
for _, ev in ipairs({'Characters.bags', 'Characters.bank', 'Professions.read'}) do C:listen(ev, function() C:announce('crafts') end) end
