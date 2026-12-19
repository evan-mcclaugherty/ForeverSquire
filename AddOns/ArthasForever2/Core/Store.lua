-- Store: the facts (docs/history/FACTS.md). One store; every fact carries when it was read (`at`) and from where
-- (`src`); never read is nil, not empty; every change bumps a version so the plan is rebuilt.
-- Readers (Game/) write here; the planner reads only through a View, which records what it read
-- so a snapshot holds exactly the facts its plan used.
local _, NS = ...
local U = NS.U
local Store = {}
Store.__index = Store
NS.Store = Store

Store.SCHEMA = 1

-- Every kind of fact, and what its key is. A write to a kind not listed here is a bug (a typo
-- would otherwise be a fact nobody reads).
Store.KINDS = {
    identity = 'character', equipped = 'character', bags = 'character', bank = 'character',
    mailbox = 'character', transit = 'character',
    recentBuys = 'character', -- what the addon bought, {[item] = {at, rule}}, kept 2 hours (SELL-20)
    planBuys = 'character',   -- BAG-34a: what the addon bought for a plan and still holds, {[item] = {n, held, rule, at}}
    holdBin = 'character',    -- BAG-33: his holding bin, {[item key] = {at, by = 'him'|'buy'}}
    guideItems = 'character', -- BAG-34: held items a quest on his route uses, {[item key] = {guide, quest, route}}
    trainerReads = 'character', -- TRAIN-15a: the last class or pet trainer reads, what each saw (Game/Readers.lua)
    booksDone = 'character',  -- BAG-35: the library books this character has turned in, {[quest id] = true}
    houseQuirks = '"account"', -- AH-19b: what the house was seen to take: {copper = true|false, at}
    saleIncome = 'character', -- {gold, town}: what the last plan sells to vendors in this town (MONEY-24a)
    mailFlag = 'character',   -- the game's new-mail flag, the inbox believed for 3 minutes after it was seen empty (MAIL-23)
    skills = 'character', recipes = 'character',
    spells = 'character', pet = 'character', field = 'character', quests = 'character',
    gearBought = 'character', skips = 'character', favor = 'character', crates = 'character',
    where = 'character',      -- zone, subzone, map, town, capital, instance (changes on zone and town only)
    training = 'character',   -- the class (and pet) trainer's list as last read by this character
    visit = 'character',      -- this town visit: clicks out (SELL-09, MAIL-20), places done
    settings = 'character or "account"',
    house = 'market',
    vendor = 'npc id', trainer = 'npc id',
    sells = 'item key',       -- the live vendors that sell an item: {npc, ...}
    vendorsIn = 'zone name',  -- the live vendors recorded in a zone: {npc, ...}
    campItems = '"account"',  -- every item a profession window files under Camping: {[id] = true} (CAMP-02)
    deadItems = '"account"',  -- dead weight he chose to leave alone, never asked again: {[item key] = at} (BANK-23a)
    place = 'place kind',
    item = 'item key',        -- what the game taught about an item (a vendor refuses it, bag size...)
    iteminfo = 'item id',     -- the client's item info (name, quality, class, sell price, stack)
    score = 'character|item key',
}

-- Capped logs: the newest are kept.
Store.LOGS = {ledger = 5000, farm = 2000, giveup = 200, slow = 100,   -- farm: ~0.8 MB at the cap
    trips = 200,              -- UI-42: each new place the arrow leads to, with the row and why (a read-out)
    route = 100,              -- ROUTE-15: each hand-over between Shortest Path and our arrow, and why (a read-out)
    finds = 50,               -- UI-14a: each Find press, what it found and what it did (a read-out)
    said = 600, house = 600,  -- the addon's chat lines and the house's calls, kept over reloads (Game/Debug.lua)
    blocked = 100,            -- OTHER-14d: every addon's action the game blocked or forbade, kept over reloads
    addonsOff = 100,          -- OTHER-14d: every addon switched off, and what switched it off
    addonsAtLogin = 40,       -- OTHER-14d: at each login, which addons were off (a batch off between two: not Lua)
    blockTrail = 20,          -- OTHER-14l: a block with the addon's own calls of the 30 s before it
    npcTalk = 150,            -- QUEST-06o: each step of a conversation with an NPC, the game's and ours (a read-out)
    taintSeen = 60}           -- OTHER-14o: a game value found carrying an addon's name, the first time (a read-out)

-- Sources, best first: a live read beats another player's shared one, which beats the guide data.
Store.SOURCES = {live = 1, import = 1, shared = 2, guide = 3}

function Store.new(db, clock)
    db = db or {}
    db.schema = db.schema or Store.SCHEMA
    db.rev = db.rev or 0
    db.kindRev = db.kindRev or {}
    db.facts = db.facts or {}
    db.logs = db.logs or {}
    db.observed = db.observed or {}
    db.snaps = db.snaps or {}
    -- The clock comes from the caller (the game's server time; a test's own): the core reads no game.
    return setmetatable({db = db, clock = clock or os.time, refs = {}, listeners = {}}, Store)
end

function Store:now() return self.clock() end
function Store:rev() return self.db.rev end
function Store:kindRev(kind) return self.db.kindRev[kind] or 0 end

function Store:onChange(fn) self.listeners[#self.listeners + 1] = fn end

function Store:bump(kind)
    local db = self.db
    db.rev = db.rev + 1
    db.kindRev[kind] = (db.kindRev[kind] or 0) + 1
    for _, fn in ipairs(self.listeners) do fn(kind) end
end

-- The value and its record ({v, at, src}), or nil when never read.
function Store:get(kind, key)
    local k = self.db.facts[kind]
    local r = k and k[key]
    if r then return r.v, r end
end

-- Write a fact. The same value again only refreshes `at` (no new plan). A weaker source never
-- replaces a stronger one's value (a guide row never overwrites a live capture).
function Store:set(kind, key, value, src, at)
    if not Store.KINDS[kind] then error('unknown fact kind: ' .. tostring(kind), 2) end
    if key == nil then error('fact without a key: ' .. kind, 2) end
    src = src or 'live'
    at = at or self.clock()
    local facts = self.db.facts
    local k = facts[kind]
    if not k then k = {}; facts[kind] = k end
    local r = k[key]
    if r and (Store.SOURCES[src] or 9) > (Store.SOURCES[r.src] or 9) then return false end
    if r and U.deepEqual(r.v, value) then
        r.at = at; r.src = src
        return false
    end
    k[key] = {v = value, at = at, src = src}
    self:bump(kind)
    return true
end

-- OTHER-14 (11-27, StutterAlert: "mostly right when i loot"): a weighing written with its own time (`field`, 'at') is
-- no change when all else is the same, so it starts no plan build of its own.
function Store:setLoose(kind, key, value, field)
    field = field or 'at'
    local k = self.db.facts[kind]
    local r = k and k[key]
    if r and type(r.v) == 'table' and type(value) == 'table' then
        local mine = value[field]
        value[field] = r.v[field]
        local same = U.deepEqual(r.v, value)
        value[field] = mine
        if same then return false end
    end
    return self:set(kind, key, value)
end

-- Back to unknown (nil), e.g. a character removed from the account.
function Store:forget(kind, key)
    local k = self.db.facts[kind]
    if k and k[key] ~= nil then
        k[key] = nil
        self:bump(kind)
        return true
    end
    return false
end

function Store:append(log, entry)
    local cap = Store.LOGS[log]
    if not cap then error('unknown log: ' .. tostring(log), 2) end
    local l = self.db.logs[log]
    if not l then l = {seq = 0, items = {}}; self.db.logs[log] = l end
    l.seq = l.seq + 1
    entry.seq = l.seq
    entry.at = entry.at or self.clock()
    l.items[#l.items + 1] = entry
    local extra = #l.items - cap
    if extra > 0 then
        local keep = {}
        for i = extra + 1, #l.items do keep[#keep + 1] = l.items[i] end
        l.items = keep
    end
    -- a log is no fact: listeners hear it, but the facts' version (what a plan was built from) stays
    -- (11-17: the house's calls kept in a log would otherwise never let a plan be current)
    local kind = 'log:' .. log
    self.db.kindRev[kind] = (self.db.kindRev[kind] or 0) + 1
    for _, fn in ipairs(self.listeners) do fn(kind) end
    return entry.seq
end

function Store:log(log) local l = self.db.logs[log]; return l and l.items or {} end

-- A quirk's first look (docs/history/FACTS.md, principle 8): only the first answer is kept. True when new.
function Store:observe(id, value)
    if self.db.observed[id] ~= nil then return false end
    self.db.observed[id] = {v = value, at = self.clock()}
    self:bump('observed')
    return true
end

-- Read-only reference data (Data.lua, GuideData.lua, ...), stamped so a snapshot knows which.
function Store:addRef(name, data, stamp)
    self.refs[name] = {data = data or {}, stamp = stamp}
end

-- The planner's window on the facts. It records every fact it hands out.
local View = {}
View.__index = View
NS.View = View

function Store:view(now)
    return setmetatable({store = self, now = now or self.clock(), reads = {}, refReads = {}}, View)
end

local function mark(t, kind, key)
    local r = t[kind]
    if not r then r = {}; t[kind] = r end
    r[key] = true
end

function View:get(kind, key)
    local held = self.held
    -- OTHER-14 (11-27, his stutter reports: this mark was a build's biggest maker of memory): a held view's own record
    -- of each read is the list of what it read (View:readSet), so only a live view marks its reads
    if not held then mark(self.reads, kind, key); return self.store:get(kind, key) end
    local k = held[kind]
    if not k then k = {}; held[kind] = k end
    local e = k[key]
    if e == nil then                                   -- OTHER-11a: the record itself (false: never read), no pair table
        local _, r = self.store:get(kind, key)
        e = r or false
        k[key] = e
    end
    if e then return e.v, e end
    return nil
end

-- A build a slice a frame reads each fact once and keeps that read to its end, so a fact that changes
-- halfway (the bags, the gold, where he stands) never gives a plan half old and half new; the change
-- marks the next build (Game/Sched.lua). Released when the build is done: the errands read live.
function View:hold() self.held = {} end
function View:release() self.wasHeld = self.held; self.held = nil end
-- What the view read, by kind: {[kind] = {[key] = true-ish}} (the marks, and what a held build kept).
function View:readSet()
    local out = {}
    for kind, keys in pairs(self.reads) do
        local o = {}
        for key in pairs(keys) do o[key] = true end
        out[kind] = o
    end
    for kind, keys in pairs(self.held or self.wasHeld or {}) do
        local o = out[kind] or {}
        for key in pairs(keys) do o[key] = true end
        out[kind] = o
    end
    return out
end

-- Every key of a kind, in order. The snapshot then keeps the whole kind.
function View:keys(kind)
    mark(self.reads, kind, '*')
    return U.keys(self.store.db.facts[kind])
end

function View:ref(name, key)
    mark(self.refReads, name, key)
    local r = self.store.refs[name]
    return r and r.data[key]
end

-- A whole reference table (a rule that must look at every row of it); the snapshot keeps it all.
function View:refAll(name)
    mark(self.refReads, name, '*')
    local r = self.store.refs[name]
    return r and r.data or {}
end

function View:observed(id)
    local o = self.store.db.observed[id]
    return o and o.v
end
