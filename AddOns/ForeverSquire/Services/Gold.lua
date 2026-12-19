-- ForeverSquire service: Gold (squire/spec/gold.md).
-- One pot, needs by value (11-28): every module that wants gold says what it costs and what it saves in minutes; Gold
-- pays first what saves the most minutes per copper, while it saves more than the gold took to earn. The reserve (next
-- level's training and repairs) is never spent; the fight kit never waits (Vendor buys it whenever he can pay).
local _, FS = ...
local G = FS.module('Gold', {
    job = 'What gold is worth in minutes, what is never spent, and which purchases are paid first.',
    saved = {version = 1, limit = 300000},
})
G.WINDOW = 10 * 3600          -- played seconds of income the rate is measured over (ours)
G.MIN_HOURS = 1               -- an hour measured before gold counts as minutes (ours)
G.REPAIR_DAYS = 14            -- the dearest repair asked in this many days is held back (ours)
G.LOG_KEEP = 2000

local function mine() return G:charSaved() end
local function me() return FS.ask('Characters', 'me') or {} end

-------------------------------------------------------------------------------------------------- the income
-- Where a money change came from: the window open at that moment.
local windows = {}
local function source()
    -- a house sale arrives by mail and is new gold; gold from his own characters, refunds and outbid returns are not
    if windows.mail then
        local k = windows.mailKind
        return (k and k.kind == 'sale' and FS.game.now() - k.at <= 5) and 'house' or 'mail'
    end
    if windows.house then return 'house' end
    if windows.merchant then return 'vendor' end
    if windows.trainer then return 'trainer' end
    if windows.taxi then return 'flight' end
    if windows.loot then return 'loot' end
    if windows.quest and FS.game.now() - windows.quest <= 3 then return 'quest' end
    return 'other'
end
local last
local function moneyChanged()
    local now = FS.game.money()
    if last == nil then last = now; return end
    local d = now - last
    last = now
    if d == 0 then return end
    local s = mine()
    s.log = s.log or {}
    s.log[#s.log + 1] = {t = FS.game.time(), p = FS.ask('Pace', 'played') or 0, d = d, src = source()}
    while #s.log > G.LOG_KEEP do table.remove(s.log, 1) end
end

-- His gold an hour: income (never gold mailed between his characters) over the played hours it came in.
function G.rate()
    local s = mine()
    local played = FS.ask('Pace', 'played') or 0
    local from = played - G.WINDOW
    local income, first = 0, nil
    for _, e in ipairs(s and s.log or {}) do
        if e.p >= from and e.d > 0 and e.src ~= 'mail' then
            income = income + e.d
            if not first or e.p < first then first = e.p end
        end
    end
    if not first or played - first < G.MIN_HOURS * 3600 then return nil end
    return math.floor(income * 3600 / (played - first) + 0.5)
end
-- New gold since a time (the realm's clock): every gain but gold moved between his characters.
function G.income(since)
    local n = 0
    for _, e in ipairs((mine() or {}).log or {}) do
        if e.t > (since or 0) and e.d > 0 and e.src ~= 'mail' then n = n + e.d end
    end
    return n
end
function G.minutes(copper)
    local r = G.rate()
    if not r or r <= 0 then return 0 end                      -- nothing measured: gold counts as no minutes
    return copper / r * 60
end

-------------------------------------------------------------------------------------------------- the reserve
-- 11-29 (Ashgrove: all his 2g 6s held for training while WhatsTraining showed 1g 93s 50c for his next spells at
-- Ironforge): WhatsTraining's own view first, the lessons it lists available now, missing a rank first, or coming at
-- most one level on, at the price at the trainer he picked there (the reputation discount in it); what he told it to
-- ignore is not saved for. Read again when WhatsTraining or his level or spells change. Without it, Forever's trainer
-- data at its listed cost, each lesson his spell book lacks.
local wtTotal
local WT_DUE = {available = true, missingReqs = true, nextLevel = true}
function G.wtTraining()
    if wtTotal ~= nil then return wtTotal or nil end
    local list = FS.game.wtSpells()
    local c = me()
    if not (list and c.level) then return nil end
    local total = 0
    for _, s in ipairs(list) do
        if WT_DUE[s.status or ''] and (s.level or 0) <= c.level + 1 then total = total + (s.cost or 0) end
    end
    wtTotal = total
    return total
end
local function wtStale() wtTotal = nil end
-- `anyMode`: what his next level's training costs whatever the mode (FARM-58: what a farmer keeps for himself).
function G.training(anyMode)
    local c = me()
    if not (c.class and c.level) then return 0 end
    -- 11-29 (Tidwell's push waited behind 3g 88s kept for his next spells): in Crafting Mode no trainer comes up (TRAIN-18)
    -- and all the gold serves the push (JOURNEY-06): nothing is kept for training; repairs still are
    if not anyMode and FS.ask('Crafting', 'on') == true then return 0 end
    if not anyMode and FS.ask('Director', 'mode') == 'Farming' then return 0 end   -- FARM-50: farming holds nothing for leveling
    local wt = G.wtTraining()
    if wt then return wt end
    local total = 0
    for _, l in ipairs(FS.ask('Trainer data', 'upTo', c.class, c.level + 1, c.side) or {}) do
        if not l.talent and FS.game.knowsSpell(l.spell) == false then total = total + (l.cost or 0) end
    end
    return total
end
function G.repairs()
    local s = mine()
    local now, most = FS.game.time(), 0
    for _, r in ipairs(s and s.repairs or {}) do
        if now - r.t <= G.REPAIR_DAYS * 86400 and r.cost > most then most = r.cost end
    end
    return most
end
function G.reserve() return G.training() + G.repairs() end
function G.spendable() return math.max(0, FS.game.money() - G.reserve()) end

---------------------------------------------------------------------------------------------------- the plan
-- MONEY-22 (11-09: "if we can swing it in the AH buy it ... when there isn't enough gold there just isn't enough"):
-- materials come from the house when the gold is there; otherwise they are gathered or farmed. A house buy of a material
-- (a craft's part or a trade good) that Gold does not pay is marked `gathered` (with its item and count) when Farming
-- can farm it, and Farming asks for it (`farmWants`' short purse). FARM-19 (11-09, "you said to buy a tigers eye then
-- lower on the list it says to kill for a tigers eye"): a material gathered for one buy is gathered for every buy of it,
-- none of it bought; the gold that frees goes down the list again. A material Farming cannot farm (green or "Scarce",
-- FARM-18, or nowhere in his reach) simply waits for its gold.
G.FARMS_KEEP = 60            -- seconds Farming's "can farm it" answer stands for an item (ours)
local farmsMemo = {}
local function farms(item)
    local m = farmsMemo[item]
    local t = FS.game.now()
    if m and t - m.at < G.FARMS_KEEP then return m.v end
    local v = FS.ask('Farming', 'farms', item) == true
    farmsMemo[item] = {at = t, v = v}
    return v
end
-- The house buys that are materials: {[gold id] = {item, count}} (Buying's wants: 'house:' .. want id).
local function materials()
    local out = {}
    for _, e in ipairs(FS.ask('Buying', 'wants') or {}) do
        local it = FS.ask('Item data', 'item', FS.game.itemId(e.item))
        if e.part or (it and it.classId == 7) then out['house:' .. tostring(e.id)] = {item = tostring(e.item), count = e.count} end
    end
    return out
end

local plan, funded = {}, {}
-- MONEY-24a (11-17, "count the money from things it's about to sell to a vendor in this town" - "yes"): in a town, what
-- the vendor visit sells (the junk and the selling rules' vendor stacks) counts as gold for the plan; never the house's
-- sales, which are not sure. Each buy still waits for the gold in hand (MONEY-20). (Added by the crafting worker.)
function G.townSales()
    if FS.ask('Travel', 'inTown') ~= true then return 0 end
    local n = 0
    for _, e in ipairs(FS.ask('Vendor', 'saleList') or {}) do n = n + (tonumber(e.worth) or 0) end
    return n
end
local townSales = 0
local function fund(asks, gathered, mats)
    local left = G.spendable() + townSales
    funded = {}
    for _, a in ipairs(asks) do
        local m = mats[a.id]
        a.item, a.count, a.gathered = m and m.item, m and m.count, nil
        if m and gathered[m.item] then
            a.paid, a.gathered = false, true
            a.waits = 'gathered or farmed instead: the gold does not cover all of it (MONEY-22, FARM-19)'
        elseif not a.always and (a.minutes or 0) <= a.costMinutes then           -- PROF-72b: the pace's always count
            a.paid, a.waits = false, 'it saves less time than the gold took to earn'
        elseif a.cost > left then
            a.paid, a.waits = false, 'waits for gold: what saves more comes first, and the reserve is kept'
        else
            a.paid, a.waits = true, nil
            left = left - a.cost
            funded[a.id] = true
        end
    end
end
local askSigs = {}
function G.build(echo, pre)
    local asks = {}
    for _, name in ipairs(pre and pre.names or FS.answering('spend')) do
        local list
        if pre then list = pre.got[name] else list = FS.ask(name, 'spend', FS.game.me()) end
        for _, a in ipairs(list or {}) do
            if a.id and (a.cost or 0) > 0 then
                local e = {}
                for k, v in pairs(a) do e[k] = v end
                e.by, e.costMinutes = name, G.minutes(a.cost)
                e.per = (a.minutes or 0) / a.cost
                asks[#asks + 1] = e
            end
        end
    end
    -- 11-30 later: back and forth (the asks of two plans ago again, on a plan's own echo): the plan stands
    local sig = {}
    for _, a in ipairs(asks) do sig[#sig + 1] = tostring(a.id) .. '=' .. tostring(a.cost) end
    table.sort(sig)
    sig = table.concat(sig, ',')
    if echo and sig == askSigs[1] and sig ~= askSigs[2] then
        G.flipFlops = (G.flipFlops or 0) + 1
        return
    end
    askSigs[1], askSigs[2] = askSigs[2], sig
    -- PROF-72b: the pace's asks after the others, in their own order
    table.sort(asks, function(a, b)
        if (a.last or false) ~= (b.last or false) then return not a.last end
        if a.per ~= b.per then return a.per > b.per end
        return tostring(a.id) < tostring(b.id)
    end)
    local s = mine()
    if s then s.reserve, s.repairsKept = G.reserve(), G.repairs() end   -- 11-29: what it keeps, for the push worked out elsewhere
    local mats = materials()
    townSales = pre and pre.sales or G.townSales()          -- MONEY-24a
    fund(asks, {}, mats)
    -- MONEY-22, FARM-19: a material left unpaid is gathered in full, when Farming can farm it; the rest paid again
    local gathered = {}
    for _, a in ipairs(asks) do
        if not a.paid and a.item and not gathered[a.item] and farms(a.item) then gathered[a.item] = true end
    end
    if next(gathered) then fund(asks, gathered, mats) end
    G.noteShort(asks)                             -- FARM-58
    plan = asks
    G:announce('plan', plan)
    return plan
end

-- FARM-58 (11-29: "mailed to whoever needs it by whatever standard we use whether its training, regents, gear, saving
-- money for mounts, whatever"): what a leveling character is short of, kept for the others to read: its next level's
-- training and repairs and the buys its plan waits on for gold (gear, reagents, supplies, the pace's crafts), never
-- flips, crafts to sell or the push's jobs, nor a buy its plan turned down (it saves less than its gold) or gathers
-- instead. Noted only while it levels (the switch's Leveling side, not farming): a farmer's own plan is hidden.
G.NOT_NEEDS = {Flips = true, ['Crafts to sell'] = true, ['Job board'] = true}
function G.noteShort(asks)
    local s = mine()
    if not s then return end
    if FS.ask('Director', 'goal') == 'Crafting' or FS.ask('Director', 'mode') == 'Farming' then return end
    local needs = 0
    for _, a in ipairs(asks or plan) do
        if not G.NOT_NEEDS[a.by] and not a.gathered and not (a.waits and a.waits:find('saves less time', 1, true)) then
            needs = needs + (a.cost or 0)
        end
    end
    local keep = G.reserve()
    s.short = {at = FS.game.time(), needs = needs, keep = keep, money = FS.game.money(),
               total = math.max(0, keep + needs - FS.game.money())}
end
-- What another character was short of when last worked out (its letters in transit come off at the mailbox, not here).
function G.shortOf(key)
    local all = G:charsSaved()
    local s = all and all[key]
    local sh = type(s) == 'table' and s.short or nil
    return type(sh) == 'table' and tonumber(sh.total) or 0
end
-- What a farmer on the Leveling side keeps for himself: his next level's training and repairs, and the buys his own plan
-- waited on when he last leveled; the rest he can spare.
function G.keepForSelf()
    local s = mine()
    local own = type(s and s.short) == 'table' and tonumber(s.short.needs) or 0
    return G.training(true) + G.repairs() + own
end
function G.spareForOthers() return math.max(0, FS.game.money() - G.keepForSelf()) end
G:answer('shortOf', G.shortOf)
G:answer('spareForOthers', G.spareForOthers)
G:answer('rate', G.rate)
G:answer('income', G.income)
G:answer('minutes', G.minutes)
G:answer('reserve', function() return G.reserve(), G.training(), G.repairs() end)
G:answer('spendable', G.spendable)
G:answer('townSales', G.townSales)                -- MONEY-24a
-- What a character keeps (his own now; another's as its last session worked it out, nothing if never).
G:answer('reserveOf', function(key)
    if not key or key == FS.game.me() then return G.reserve() end
    local all = G:charsSaved()
    local s = all and all[key]
    if s and FS.ask('Crafting', 'on') == true then return tonumber(s.repairsKept) or 0 end   -- no training kept then
    return s and tonumber(s.reserve) or 0
end)
G:answer('plan', function() return plan end)
G:answer('funded', function(id) return funded[id] == true end)
G:answer('debug', function()
    local out = {rate = G.rate(), money = FS.game.money(), reserve = G.reserve(), training = G.training(),
                 repairs = G.repairs(), spendable = G.spendable(), asks = {}, short = (mine() or {}).short,
                 spareForOthers = G.spareForOthers(),
                 trainingFrom = G.wtTraining() and 'WhatsTraining' or 'trainer data'}
    for _, a in ipairs(plan) do out.asks[#out.asks + 1] = tostring(a.id) .. (a.paid and ' paid' or (' waits: ' .. tostring(a.waits))) end
    return out
end)

G.def.init = function(m)
    local b = m:imported()
    if b then m:saved().carried = b end                      -- ArthasForever2's ledger of house sales, kept
end

-- 11-29: the plan is worked out in the frame-budgeted queue, once a frame at most, never inside another module's news
-- (his game, 07:44-07:54: a spend change made the plan at once, and every listener of the plan with it, 45-81 ms a time)
-- OTHER-11af (12-06, his Stormwind visit: 9 plans in 2 minutes at 73-80 ms a time, every module's spending asked in one
-- frame, Buying's 33-37 ms of it): the plan's task asks the modules in turn, G.PLAN_MS of them a frame, then the vendor's
-- sale worth, then works the plan out; a spend change while it asks starts the asking again (G.PLAN_RESTARTS times at
-- most), so the plan is made once, from answers of the same moment
G.PLAN_MS, G.PLAN_RESTARTS = 4, 3
local buildQueued = false
local builtAt, echoBuild = -1e9, false
local gathering = nil
local function buildSoon()
    if buildQueued then
        local g = gathering
        if g and g.i > 0 and g.restarts < G.PLAN_RESTARTS then
            g.restarts, g.i, g.got, g.sales = g.restarts + 1, 0, {}, nil
        end
        return
    end
    buildQueued, gathering = true, nil
    G:task(function()
        local g = gathering
        if not g then g = {names = FS.answering('spend'), i = 0, got = {}, restarts = 0}; gathering = g end
        local t0 = FS.game.ms()
        while g.i < #g.names do
            g.i = g.i + 1
            local name = g.names[g.i]
            g.got[name] = FS.ask(name, 'spend', FS.game.me()) or {}
            if FS.game.ms() - t0 >= G.PLAN_MS then return true end
        end
        if g.sales == nil then
            g.sales = G.townSales()
            if FS.game.ms() - t0 >= G.PLAN_MS then return true end
        end
        buildQueued, gathering = false, nil
        local echo = echoBuild
        echoBuild = false
        G.build(echo, g)
        builtAt = FS.game.now()
        return nil
    end, {label = 'plan'})
end
G.buildSoon = buildSoon
-- 11-30 later (his stutter: the plan and the house buys moved each other back and forth, 4-5 plans of 77-102 ms in 10 s:
-- a buy exists only while the plan leaves gold for it): a spend change within G.ECHO seconds of a plan may be its own
-- echo; when the asks it brings are the ones of two plans ago (back and forth), the plan stands (G.build)
G.ECHO = 3
local function spendChanged()
    if FS.game.now() - builtAt < G.ECHO then echoBuild = true end
    buildSoon()
end
G:listen('PLAYER_MONEY', function() moneyChanged(); G.moneyBuild() end)      -- 11-29: the log always; the plan below
G:listen('Core.ready', function()
    last = FS.game.money()
    -- a module whose asks for gold change (a house check gave a buy its price) says so: '<module>.spendChanged'
    for _, name in ipairs(FS.answering('spend')) do G:listen(name .. '.spendChanged', spendChanged) end
    G.build()
end)
-- 11-29: a loot in the field changes no gold decision (buys happen in towns): the plan is worked out again on a bag change
-- only in a town, and on entering a town.
-- OTHER-11p: a burst of them (a sale press: a stack every 0.25 s, each with its gold) makes it once, G.SETTLE after the last
G.SETTLE = 1
local function settledBuild() FS.settle(G, 'plan', G.SETTLE, buildSoon) end
G:listen('Characters.bags', function() if FS.ask('Travel', 'inTown') ~= false then settledBuild() end end)
-- 11-29 (his stutter: every coin looted made the whole plan again): a money change makes it again in a town or at an open
-- vendor, once a frame; in the field nothing is bought
function G.moneyBuild()
    if FS.ask('Travel', 'inTown') ~= false or FS.ask('Vendor', 'open') then settledBuild() end      -- OTHER-11p
end
G:listen('Travel.town', buildSoon)
-- WhatsTraining's view of his lessons (11-29): read again when it, his level or his spells change.
for _, e in ipairs({'Game.wtChanged', 'Characters.levelUp', 'Characters.spells', 'TRAINER_CLOSED', 'Crafting.changed',
                    'Director.mode'}) do
    G:listen(e, function() wtStale(); buildSoon() end)
end
G:listen('Core.ready', function() FS.game.watchWt() end)
local function window(name, on) return function() windows[name] = on end end
for name, ev in pairs({merchant = {'MERCHANT_SHOW', 'MERCHANT_CLOSED'}, mail = {'MAIL_SHOW', 'MAIL_CLOSED'},
                       house = {'AUCTION_HOUSE_SHOW', 'AUCTION_HOUSE_CLOSED'}, trainer = {'TRAINER_SHOW', 'TRAINER_CLOSED'},
                       taxi = {'TAXIMAP_OPENED', 'TAXIMAP_CLOSED'}, loot = {'LOOT_OPENED', 'LOOT_CLOSED'}}) do
    G:listen(ev[1], window(name, true))
    G:listen(ev[2], window(name, false))
end
G:listen('Quests.turnedIn', function() windows.quest = FS.game.now() end)
G:listen('Mail.taking', function(kind) windows.mailKind = {kind = kind, at = FS.game.now()} end)
-- What a vendor asked to repair: the dearest of the last 14 days is held back.
G:listen('Vendor.repairCost', function(cost)
    if not cost or cost <= 0 then return end
    local s = mine()
    s.repairs = s.repairs or {}
    s.repairs[#s.repairs + 1] = {t = FS.game.time(), cost = cost}
    while #s.repairs > 50 do table.remove(s.repairs, 1) end
end)
