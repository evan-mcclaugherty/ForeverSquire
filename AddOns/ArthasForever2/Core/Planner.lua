-- Planner: the only code that decides (docs/history/REDESIGN.md, "The shape"). A pure function of the facts:
--   1. every rule says what each character wants, keeps and should be reminded of;
--   2. wants, in money-list order, claim the character's own stacks (moving them if needed);
--   3. what is still short gets its cheapest source: another character's spare (a stamp), or what
--      the source rules offer (house, vendor, craft, gather, farm), within the character's gold;
--   4. every stack nothing claimed gets its best fate from the fate rules (sell, vendor, ...).
-- Every step writes the why-trace, so the tooltip, the companion and /af why say the same thing.
local _, NS = ...
local U = NS.U
local P = {}
NS.Planner = P

-- The money list (round 7, 11-17: MONEY-01 fight, MONEY-02 training, MONEY-06 Favor, MONEY-03 the money ball,
-- MONEY-04 gear, MONEY-05 professions, MONEY-07 getting ahead), with 'must' first for what no rule may
-- ever take (quest items, tools). Only the planner decides (OTHER-01); every stack gets one fate
-- (BAG-01) and selling is the default for what nothing claims (BAG-02); the bank, the mail and what
-- is on its way all count as held (BANK-01, BANK-02).
-- CRATE-04 (11-17: "favor is like WAY up there in priority, like literally just below saving gold for new level
-- spells (to some extent)"; "#3, half the spare"): Favor comes right after training, and takes at most half of
-- what the purse has left at its step (above the floor); the other half flows on down the list.
-- PROF-04d, MONEY-02a (11-19: "we need to make a push for 150 in all crafts because i need the legacy points as soon as possible";
-- "1. yes" to right after class training, ahead of gear and Favor): 'legacy' is the crafts' climb to 150
-- MONEY-02g (11-27: "i didn't know these teleports are 10s a piece so we might not have the 2g"; "2. yes" to a stack
-- bought only from the gold left after his spells): 'reagents' is his spells' reagents (FIGHT-36a), after training
P.TIERS = {'must', 'fight', 'training', 'reagents', 'legacy', 'favor', 'money', 'gear', 'prof', 'ahead'}
-- MONEY-13b (11-20: "i think getting a character up and running for bags and training up to level 10 should be the
-- priority.. its really not that much gold"): a character under this level is set up first
P.STARTER_LEVEL = 10
P.FAVOR_SHARE = 0.5
P.TIER_RANK = {}
for i, t in ipairs(P.TIERS) do P.TIER_RANK[t] = i end

-- Where a character holds things, nearest first.
P.PLACES = {'worn', 'bags', 'bank', 'mail', 'transit'}
P.PLACE_RANK = {}
for i, p in ipairs(P.PLACES) do P.PLACE_RANK[p] = i end

-- Equal worth: the earlier fate wins (keeping beats selling at the same value).
P.FATES = {'keep', 'wear', 'bank', 'mail', 'open', 'sell', 'vendor', 'disenchant', 'destroy', 'hold'}
P.FATE_RANK = {}
for i, f in ipairs(P.FATES) do P.FATE_RANK[f] = i end

P.STAMP = 30        -- copper for each attachment slot filled (MAIL-04)
P.STAMP_FREE = 15          -- MAIL-04c: from this level stamps never wait for gold (11-17, asked: "Level 15")
P.GOLD_MIN = 100    -- a gold-only mail under 1s waits (MAIL-26, ours, adjustable)
P.SLICE = 200       -- planner steps between yields when it runs a slice a frame
P.SLICE_MS = 3      -- or this long, by P.clock (the game's ms clock, set by Game/Sched.lua; none in tests)

-- 11-17 ("wow is getting spikey"): one rule call ran a whole character's profession plan, 140-250 ms
-- in a single frame, every rebuild. A slice now ends after P.SLICE_MS as well as P.SLICE steps, and a
-- wants call runs in its own coroutine (P.yieldCall), so the long plans inside it yield too (P.deepTick).
local steps, sliceAt = 0, nil
local deep = false        -- inside a yieldable rule call, nothing between it and the tick that cannot yield
local function due()
    steps = steps + 1
    local now = P.clock and P.clock()
    if now and not sliceAt then sliceAt = now end
    if steps >= P.SLICE or (now and now - sliceAt >= P.SLICE_MS) then
        steps, sliceAt = 0, nil
        return true
    end
    return false
end

-- Called between rule calls and stacks only, never inside a pcall (Lua 5.1 cannot yield there).
function P.tick()
    if due() and coroutine.running() then coroutine.yield() end
end

-- Inside a rule's long work (the profession plan's loops). Yields only inside P.yieldCall, never under a
-- pcall of a rule's own (P.pcall).
function P.deepTick()
    if deep and due() and coroutine.running() then coroutine.yield() end
end

-- A rule call that may yield: its own coroutine (an error ends it as pcall would), each yield passed up
-- to the build's coroutine. Outside a coroutine (buildNow, tests) it is a plain pcall.
-- Nested (P.protect), it gives back the state it found, so the work around it still pauses.
-- OTHER-14 (11-27, "its jittery now": "plan" frames of 37-52 ms): each rule's longest piece of work between two pauses,
-- {[rule] = ms}, for Send debug: the rule that holds a frame.
P.ruleMs = {}
P.curRule = nil
local function pieceDone(t0)
    if not (t0 and P.curRule) then return end
    local dt = P.clock() - t0
    if dt > (P.ruleMs[P.curRule] or 0) then P.ruleMs[P.curRule] = dt end
end
function P.yieldCall(fn, ...)
    if not coroutine.running() then return pcall(fn, ...) end
    local was = deep
    local co = coroutine.create(fn)
    deep = true
    local t0 = P.clock and P.clock()
    local res = {coroutine.resume(co, ...)}
    pieceDone(t0)
    deep = was
    while coroutine.status(co) == 'suspended' do
        coroutine.yield()
        deep = true
        t0 = P.clock and P.clock()
        res = {coroutine.resume(co)}
        pieceDone(t0)
        deep = was
    end
    return unpack(res, 1, table.maxn(res))
end

-- A guarded call the plan may pause inside, for work that reaches P.deepTick (11-21, Ashgrove's stutter report: 200-300
-- ms "plan" frames): under a plain pcall each pause failed ("attempt to yield across metamethod/C-call boundary"), the
-- pcall took that error for the call's own, threw away its work and its answer (a recipe's source, the crates' gold a
-- Favor), and the frame ran on. Where the plan cannot pause, a plain pcall.
function P.protect(fn, ...)
    if deep and coroutine.running() then return P.yieldCall(fn, ...) end
    return pcall(fn, ...)
end

-- A rule's own pcall: what runs under it never yields (Lua 5.1 cannot yield across it).
function P.pcall(fn, ...)
    local was = deep
    deep = false
    local res = {pcall(fn, ...)}
    deep = was
    return unpack(res, 1, table.maxn(res))
end

local function short(char) return (tostring(char):match('^(.-)%-') or tostring(char)) end
P.short = short

-- Every stack a character holds. COD mail is not ours until paid, and is never taken (Q-MAIL-09).
function P.holdings(view, char)
    local out = {}
    local function add(place, bag, slot, it, extra)
        if not it or not it.item then return end
        local h = {id = char .. '|' .. place .. '|' .. bag .. '|' .. slot, char = char, place = place,
            bag = bag, slot = slot, item = it.item, count = it.count or 1, bound = it.bound, link = it.link,
            lockedBox = it.lockedBox, damaged = it.damaged}
        if extra then for k, v in pairs(extra) do h[k] = v end end
        out[#out + 1] = h
    end
    local eq = view:get('equipped', char)
    -- The ammo slot (0) counts the bags' arrows again (GetInventoryItemCount): never a holding of its own.
    if eq then for slot, it in U.spairs(eq) do if slot ~= 0 then add('worn', 0, slot, it, {bound = true}) end end end
    for _, place in ipairs({'bags', 'bank'}) do
        local b = view:get(place, char)
        if b then
            for bag, info in U.spairs(b) do
                for slot, it in U.spairs(info.items) do add(place, bag, slot, it, {reagentBag = info.reagent}) end
            end
        end
    end
    local mb = view:get('mailbox', char)
    if mb then
        for i, m in ipairs(mb.mails or {}) do
            if (m.cod or 0) <= 0 then
                for j, it in ipairs(m.items or {}) do add('mail', i, j, it, {from = m.sender}) end
            end
        end
    end
    local tr = view:get('transit', char)
    if tr then for i, t in ipairs(tr) do add('transit', i, 1, t, {from = t.from, how = t.how}) end end
    return out
end

-- MAIL-04c: a character of level 15 or more pays its stamps whatever its gold (a few copper a letter).
function P.stampsFree(view, char)
    local id = view:get('identity', char)
    return (id and id.level or 0) >= P.STAMP_FREE
end

-- BAG-31a: the bag slots n of an item take when collected (whole stacks; an unknown stack size: one slot).
function P.slotsFor(view, item, n)
    local info = view:get('iteminfo', tostring(U.itemId(item) or ''))
    if not (info and info.stack) then return 1 end
    return math.max(1, math.ceil(math.max(0, n or 1) / math.max(1, info.stack)))
end

-- How a stack at `place` reaches `where`: nil = already there, a move name, or false = it cannot.
-- What is bought or sent and not collected yet is in the mailbox already (Q-MAIL-15, Q-MAIL-21): it is
-- collected there like the mail read (MAIL-23; 11-16: 5 Rough Stone bought "arrives by mail", and no
-- row said to get the mail, so the craft waiting on a Crab Meat bought hours before showed "here").
local MOVES = {
    any  = {worn = nil, bags = nil, bank = nil, mail = 'collect', transit = 'collect'},
    bags = {worn = nil, bags = nil, bank = 'take', mail = 'collect', transit = 'collect'},
    bank = {worn = false, bags = 'bank', bank = nil, mail = 'collect', transit = 'collect'},
    worn = {worn = nil, bags = 'equip', bank = 'take', mail = 'collect', transit = 'collect'},
    -- kept wherever it is, never moved: what the game will not hand over (a second totem in the mail,
    -- FIGHT-35a: "they have to just fall off in about 29 days")
    stay = {},
}
local MOVE_RANK = {none = 1, equip = 2, take = 3, bank = 4, collect = 5, wait = 6}
local function moveFor(place, where)
    local m = MOVES[where] or MOVES.any
    local v = m[place]
    if v == false then return false end
    return v
end
P.moveFor = moveFor

-- OTHER-11a (11-22: "why is our addon in game memory 250MB?"; "1-3 go"): each plan build threw away about 15 MB, which
-- the game cleans up in pauses (StutterAlert's "memory cleanup"); the "why" lines are written only for /af why (P.TRACE, off in the game's
-- background builds: Game/Sched.lua), never for every stack of every build.
P.TRACE = true
local function trace(plan, item, line)
    local t = plan.trace[item]
    if not t then t = {}; plan.trace[item] = t end
    t[#t + 1] = line
end

local function call(plan, rule, phase, char, fn, ...)
    local was = P.curRule
    P.curRule = rule.id .. (phase == 'wants' and '' or (' ' .. tostring(phase)))
    local t0 = phase ~= 'wants' and P.clock and P.clock() or nil
    local ok, err = (phase == 'wants' and P.yieldCall or pcall)(fn, ...)
    pieceDone(t0)
    P.curRule = was
    if not ok then
        plan.errors[#plan.errors + 1] = {rule = rule.id, phase = phase, char = char, err = tostring(err)}
    end
end

local function wantLess(a, b)
    local ta, tb = P.TIER_RANK[a.tier], P.TIER_RANK[b.tier]
    if ta ~= tb then return ta < tb end
    -- BAG-33: his holding bin claims before every other rule of its tier
    if (a.first and 1 or 0) ~= (b.first and 1 or 0) then return a.first and true or false end
    -- GEAR-17a: a wand class's wand upgrade (bought or the parts to make it) first of its step, whatever its rule
    if (a.lead and 1 or 0) ~= (b.lead and 1 or 0) then return a.lead and true or false end
    if a.rule ~= b.rule then return a.rule < b.rule end
    -- a rule may order its own wants (trickle-down serves the highest level first, FIGHT-40)
    if (a.order or 0) ~= (b.order or 0) then return (a.order or 0) < (b.order or 0) end
    if a.char ~= b.char then return a.char < b.char end
    return a.seq < b.seq
end

local function wantText(w)
    local what = #w.items == 1 and w.items[1] or ('one of ' .. table.concat(w.items, ', '))
    return string.format('[%s] %s wants %d of %s (%s, %s): %s', w.rule, short(w.char), w.count, what,
        w.where, w.tier, tostring(w.why))
end

-- Build the plan. `view` is a Store view (it records what was read); `current` is the character
-- being played. Runs to the end, or a slice at a time inside a coroutine (Sched).
function P.build(view, current, rules)
    rules = rules or NS.Rules.list
    steps, sliceAt, deep = 0, nil, false
    local plan = {char = current, now = view.now, wants = {}, stacks = {}, reminders = {}, trace = {},
        errors = {}, chars = {}}

    -- Who is planned: every known character but the Resting ones; the one being played always.
    local chars = {}
    for _, c in ipairs(view:keys('identity')) do
        local s = view:get('settings', c)
        if c == current or not (s and s.resting) then chars[#chars + 1] = c end
    end
    if current and not view:get('identity', current) then chars[#chars + 1] = current end
    table.sort(chars)
    plan.chars = chars

    local holdings, byId, avail = {}, {}, {}
    for _, c in ipairs(chars) do
        holdings[c] = P.holdings(view, c)
        for _, h in ipairs(holdings[c]) do byId[h.id] = h; avail[h.id] = h.count end
    end
    plan.holdings = holdings

    local seq = 0
    local offers
    local out = {
        current = current,                -- BAG-12a: the character playing, for rules that buy for others
        holdingsOf = function(c) return holdings[c] or {} end,
        -- what a character may still spend on a tier, during the source phase (MONEY-22)
        budget = function(c, tier)
            if not plan.budget or not plan.budget[c] then return nil end
            local b = plan.budget[c] - (tier == 'fight' and 0 or (plan.floor and plan.floor[c] or 0))
            if tier == 'favor' and plan.favorLeft and plan.favorLeft[c] then b = math.min(b, plan.favorLeft[c]) end   -- CRATE-04
            return b
        end,
        want = function(w) seq = seq + 1; w.seq = seq; plan.wants[#plan.wants + 1] = w end,
        remind = function(r) seq = seq + 1; r.seq = seq; plan.reminders[#plan.reminders + 1] = r end,
        offer = function(o) offers[#offers + 1] = o end,
        -- PROF-01e: the wants that still lack an item in hand or on its way (gathering or buying planned for them
        -- does not count as had), in the plan's order
        shortOf = function(item)
            local list = {}
            for _, w in ipairs(plan.wants) do
                if w.acquire and (w.count or 0) - (w.have or 0) > 0 then
                    for _, it in ipairs(w.items) do if it == item then list[#list + 1] = w; break end end
                end
            end
            return list
        end,
    }

    -- PROF-70a: the routes first, where the plan may pause between frames
    if NS.Push and NS.Push.warm then
        call(plan, {id = 'PROF-70a'}, 'wants', current or chars[1], NS.Push.warm,
            NS.Rules.context(view, current or chars[1], current, {id = 'PROF-70a'}, out))
        P.tick()
    end

    -- 1. What every character wants.
    for _, c in ipairs(chars) do
        for _, rule in ipairs(rules) do
            if rule.wants then
                call(plan, rule, 'wants', c, rule.wants, NS.Rules.context(view, c, current, rule, out))
                P.tick()
            end
        end
    end
    table.sort(plan.wants, wantLess)
    for i, w in ipairs(plan.wants) do w.n = i; w.claims = {}; w.have = 0 end
    -- DUNGEON-01: getting ready for a dungeon, the playing character's bag keeps but the fight kit wait in the bank
    if NS.Dungeon and NS.Dungeon.adjustWants then
        local okD, errD = pcall(NS.Dungeon.adjustWants, plan, view, current)
        if not okD then plan.errors[#plan.errors + 1] = {rule = 'DUNGEON-01', phase = 'wants', char = current, err = tostring(errD)} end
    end
    -- MONEY-02b: the 150 push (Rules/Push.lua), when one runs: {char, cost, crafts}
    if NS.Push and NS.Push.target then
        local okP, t = pcall(NS.Push.target, NS.Rules.context(view, current or chars[1], current, {id = 'MONEY-02b'}, out))
        plan.push = okP and t or nil
    end
    table.sort(plan.reminders, function(a, b)
        if (a.urgent and 1 or 2) ~= (b.urgent and 1 or 2) then return a.urgent and true or false end
        local ta, tb = P.TIER_RANK[a.tier], P.TIER_RANK[b.tier]
        if ta ~= tb then return ta < tb end
        if a.rule ~= b.rule then return a.rule < b.rule end
        if a.char ~= b.char then return a.char < b.char end
        return a.seq < b.seq
    end)

    local function claim(w, h, n, move, how)
        avail[h.id] = avail[h.id] - n
        w.have = w.have + n
        w.claims[#w.claims + 1] = {stack = h.id, count = n, move = move, how = how, item = h.item}
        local s = plan.stacks[h.id]
        if not s then s = {stack = h, parts = {}}; plan.stacks[h.id] = s end
        if how == 'mail' then
            s.parts[#s.parts + 1] = {count = n, fate = 'mail', to = w.char, want = w.n, rule = w.rule, why = w.why}
        else
            s.parts[#s.parts + 1] = {count = n, fate = 'keep', move = move, want = w.n, rule = w.rule, why = w.why}
        end
        if P.TRACE then trace(plan, h.item, string.format('  %s %d from %s %s %s/%s%s', how == 'mail' and 'mail' or 'claims',
            n, short(h.char), h.place, tostring(h.bag), tostring(h.slot), move and (' (' .. move .. ')') or '')) end
    end

    -- 2. Wants claim their own character's stacks: already in place first, then the shortest move. A
    -- rule's `claimable` hook may hold a stack back from another rule's want (AH-62: flip stock).
    local claimRules = {}
    for _, rule in ipairs(rules) do if rule.claimable then claimRules[#claimRules + 1] = rule end end
    -- CRATE-12a (11-17): a want marked claimLast (a crate's fill) takes only what every other want
    -- left of what is held, though its gold comes at its own (higher) step.
    local claimOrder = {}
    for _, w in ipairs(plan.wants) do if not w.claimLast then claimOrder[#claimOrder + 1] = w end end
    for _, w in ipairs(plan.wants) do if w.claimLast then claimOrder[#claimOrder + 1] = w end end
    for _, w in ipairs(claimOrder) do
        if P.TRACE then for _, item in ipairs(w.items) do trace(plan, item, wantText(w)) end end
        local rank = {}
        for i, item in ipairs(w.items) do rank[item] = i end
        local cands = {}
        for _, h in ipairs(holdings[w.char] or {}) do
            -- a want may name the very stacks it keeps (`only`, a set of stack ids: BAG-32a, the locked boxes)
            if rank[h.item] and avail[h.id] > 0 and (not w.only or w.only[h.id]) then
                local mv = moveFor(h.place, w.where)
                if mv ~= false then cands[#cands + 1] = {h = h, move = mv} end
            end
        end
        table.sort(cands, function(a, b)
            local ma, mb = MOVE_RANK[a.move or 'none'], MOVE_RANK[b.move or 'none']
            if ma ~= mb then return ma < mb end
            if rank[a.h.item] ~= rank[b.h.item] then return rank[a.h.item] < rank[b.h.item] end
            return a.h.id < b.h.id
        end)
        for _, cnd in ipairs(cands) do
            local need = w.count - w.have
            if need <= 0 then break end
            local n = math.min(need, avail[cnd.h.id])
            for _, rule in ipairs(claimRules) do
                if n > 0 and rule.id ~= w.rule then
                    local ok, m = pcall(rule.claimable, NS.Rules.context(view, w.char, current, rule, out), w, cnd.h, n)
                    if ok then n = math.max(0, math.min(tonumber(m) or 0, n))
                    else plan.errors[#plan.errors + 1] = {rule = rule.id, phase = 'claimable', char = w.char, err = tostring(m)} end
                end
            end
            if n > 0 then claim(w, cnd.h, n, cnd.move, 'own') end
        end
        P.tick()
    end

    -- Disagreements (OTHER-14): a want left short because another rule's want of the same character
    -- took the same item. Most are the money list at work; the rule checker's tests name each one.
    plan.contests = {}
    for _, w in ipairs(plan.wants) do
        if w.have < w.count then
            local mine = {}
            for _, item in ipairs(w.items) do mine[item] = true end
            for _, o in ipairs(plan.wants) do
                if o ~= w and o.char == w.char and o.rule ~= w.rule then
                    for _, cl in ipairs(o.claims) do
                        if mine[cl.item] and cl.how ~= 'mail' then
                            plan.contests[#plan.contests + 1] = {char = w.char, item = cl.item,
                                took = {rule = o.rule, tier = o.tier, where = o.where},
                                short = {rule = w.rule, tier = w.tier, where = w.where}}
                            break
                        end
                    end
                end
            end
        end
    end

    -- 3. What is still short: the cheapest source this character's gold allows, tier by tier.
    -- The purse counts the gold waiting in its mailbox (MONEY-21). Every tier but ready-to-fight keeps
    -- the character's floor (MONEY-18, MONEY-19). Training due holds its gold ahead of everything
    -- below it on the money list (MONEY-02, MONEY-09), so gear and professions never spend it.
    local budget, floor = {}, {}
    for _, c in ipairs(chars) do
        local id = view:get('identity', c)
        local mailGold = NS.Money and NS.Money.mailGold and NS.Money.mailGold(view, c) or 0
        -- gold mailed to it and not collected yet counts as its own at once (MAIL-27)
        local coming = 0
        for _, t in ipairs(view:get('transit', c) or {}) do coming = coming + (t.money or 0) end
        -- MONEY-24a: and what the last plan sells to vendors in this town (Rules/Mail.lua Money.saleIncome)
        coming = coming + (NS.Money and NS.Money.saleIncome and NS.Money.saleIncome(view, c) or 0)
        budget[c] = (id and id.money or 0) + mailGold + coming
        floor[c] = NS.Money and NS.Money.floor and NS.Money.floor(id and id.level or 1) or 0
    end
    plan.budget, plan.floor = budget, floor
    -- MONEY-30 (11-27: "5 yes"): each "can he pay" answer's margin, per payer: how little an affordable one had to spare
    -- (low) and how little an unaffordable one lacked (high); a change of gold inside them changes no answer
    plan.goldBand = {}
    local function margin(c, spare)
        if not c or type(spare) ~= 'number' then return end
        local b = plan.goldBand[c] or {}
        plan.goldBand[c] = b
        if spare >= 0 then b.low = math.min(b.low or spare, spare)
        else b.high = math.min(b.high or -spare, -spare) end
    end
    -- BAG-31a (11-17, Bumblewit at the Stormwind mailbox with 0 of 56 free and 7 mails left: "addon was unaware of
    -- number of open bag slots after buying in the auction and collecting at the mail"): what the house sells
    -- comes by mail and needs bag slots when collected, and a vendor's goes straight in. The character playing buys
    -- only what fits in its general bags' free slots less what already waits in its mail and on its way; the rest
    -- waits for room (greyed: "Waits for bag room"), higher tiers first. Room is unknown (no bags read): nothing
    -- waits for it.
    local room
    do
        local bags = view:get('bags', current)
        if bags and NS.Bag and NS.Bag.freeSlots then
            room = NS.Bag.freeSlots(bags)
            for _, h in ipairs(holdings[current] or {}) do
                if h.place == 'mail' or h.place == 'transit' then room = room - P.slotsFor(view, h.item, h.count) end
            end
            room = math.max(0, room)
        end
    end
    plan.room = room
    -- What n of an item need in the bags: whole stacks, less the room left in the bags' stacks of it. That room
    -- is shared by every want of the item (11-17: three wants of Coarse Thread each counted the same half stack,
    -- and 22 were bought into a bag with one free slot).
    local partLeft = {}
    local function sizeOf(item)
        local info = view:get('iteminfo', tostring(U.itemId(item) or ''))
        return info and info.stack and math.max(1, info.stack) or nil   -- not loaded: decided on nothing (Q-ITEM-02)
    end
    local function partOf(item, size)
        if partLeft[item] == nil then
            local part = 0
            for _, h in ipairs(holdings[current] or {}) do
                if h.place == 'bags' and h.item == item and not h.reagentBag then part = part + math.max(0, size - (h.count or 1)) end
            end
            partLeft[item] = part
        end
        return partLeft[item]
    end
    local function slotsNeeded(item, n)
        local size = sizeOf(item)
        if not size then return 0, 1, 0 end
        local part = partOf(item, size)
        return math.max(0, math.ceil((n - part) / size)), size, part
    end
    -- n taken: the stacks' room first, then whole slots (whose leftover room the next want of it may use).
    local function takeRoom(item, n)
        local size = sizeOf(item)
        if not size then return 0 end
        local part = partOf(item, size)
        local fromPart = math.min(part, n)
        local slots = math.ceil((n - fromPart) / size)
        partLeft[item] = part - fromPart + (slots * size - (n - fromPart))
        return slots
    end
    local reserved = false
    -- MONEY-09a (11-18, asked: "Yes, from later levels"): of the gold held for spells, the part for spells 2 or more
    -- levels away (a save row's `lend`) may go to a big gear upgrade (a want's `lend`); the next level's stays held
    plan.lendLeft, plan.lent = {}, {}
    local lendLeft = plan.lendLeft
    local function reserveTraining()
        reserved = true
        plan.reserved = {}
        for _, r in ipairs(plan.reminders) do
            -- MONEY-02c: during the 150 push the savings for later levels (MONEY-09) wait for it; training due now holds
            if plan.push and r.kind == 'save' and r.tier == 'training' then
                r.grey, r.pushWait = 'Waits for the 150 push', true
            elseif r.tier == 'training' and (r.cost or 0) > 0 and budget[r.char] then
                local hold = math.max(0, math.min(r.cost, budget[r.char] - floor[r.char]))
                r.held = hold
                budget[r.char] = budget[r.char] - hold
                plan.reserved[r.char] = (plan.reserved[r.char] or 0) + hold
                if (r.lend or 0) > 0 then lendLeft[r.char] = (lendLeft[r.char] or 0) + math.min(r.lend, hold) end
            end
        end
    end
    local function lendFor(w)
        return (w.lend and w.tier == 'gear' and lendLeft[w.char]) or 0
    end
    -- MONEY-02d (11-21, the 150 push: "above everything, everything goes on hold to accomplish this"): once the push's
    -- own buys have had their turn (after ready to fight and training), every character's spare gold is held for what the
    -- push still takes up front, the push character's own first, then the others' (the most spare first), so nothing
    -- below it on the money list spends it; the others' is mailed when the push's buys need it (step 5). Past what the
    -- push still takes, the gold flows on down the list as before.
    plan.pushHold, plan.pushSpent = {}, 0
    local pushReserved = false
    local function reservePush()
        pushReserved = true
        local t = plan.push
        if not t then return end
        local need = math.max(0, (t.cost or 0) - (plan.pushSpent or 0))
        local order, others = {t.char}, {}
        -- PROF-72a ("3. no"): a leveling character's gold stays its own, never held for the push
        -- JOURNEY-06 (11-27: "the entire resources of my game from all aspects go to that one character in crafting
        -- mode"): every character's spare gold, leveling or not (was: a leveling character's kept its own, PROF-72a)
        for _, c in ipairs(chars) do
            if c ~= t.char and budget[c] then others[#others + 1] = c end
        end
        table.sort(others, function(a, b)
            local sa, sb = budget[a] - floor[a], budget[b] - floor[b]
            if sa ~= sb then return sa > sb end
            return a < b
        end)
        for _, c in ipairs(others) do order[#order + 1] = c end
        for _, c in ipairs(order) do
            if need <= 0 then break end
            if budget[c] then
                local h = math.max(0, math.min(budget[c] - floor[c], need))
                if h > 0 then plan.pushHold[c] = h; budget[c] = budget[c] - h; need = need - h end
            end
        end
    end
    -- CRATE-04: Favor's half, set when a character's first Favor want is reached (after training is held)
    plan.favorLeft = {}
    local favorLeft = plan.favorLeft
    -- MONEY-29a (11-25 audit): what the money tier had when the plan reached it, for "Gold to work with"
    plan.moneyBall = {}
    local moneyTaken = false
    local function takeMoney()
        moneyTaken = true
        for _, c in ipairs(chars) do
            if budget[c] then plan.moneyBall[c] = math.max(0, budget[c] - (floor[c] or 0)) end
        end
    end
    for _, w in ipairs(plan.wants) do
        if not reserved and P.TIER_RANK[w.tier] > P.TIER_RANK.training then reserveTraining() end
        if not pushReserved and P.TIER_RANK[w.tier] > P.TIER_RANK.legacy then reservePush() end        -- MONEY-02d
        if not moneyTaken and P.TIER_RANK[w.tier] >= P.TIER_RANK.money then takeMoney() end      -- MONEY-29a
        -- MONEY-02d: being ready to fight never waits for the push: a fight or camp kit buy (a top-off too) may use what
        -- the push holds of this character's gold
        local release = (plan.pushHold[w.char] or 0) > 0 and (tostring(w.rule):find('^FIGHT%-') or tostring(w.rule):find('^CAMP%-'))
            and plan.pushHold[w.char] or nil
        if release then budget[w.char], plan.pushHold[w.char] = budget[w.char] + release, nil end
        if w.tier == 'favor' and favorLeft[w.char] == nil and budget[w.char] then
            favorLeft[w.char] = math.floor(math.max(0, budget[w.char] - (floor[w.char] or 0)) * P.FAVOR_SHARE)
        end
        w.unmet = w.count - w.have
        w.sources = {}
        if w.unmet > 0 and w.acquire then
            local tried = 0
            while w.unmet > 0 and tried < 4 do
                tried = tried + 1
                offers = {}
                -- Another character's spare, for a stamp a stack (MAIL-01). Never a bound stack,
                -- never a worn one, never from a character on its way to it.
                if w.mail ~= false then
                    for _, c in ipairs(chars) do
                        if c ~= w.char then
                            local stacks, got, cost = {}, 0, 0
                            local cands = {}
                            for _, h in ipairs(holdings[c]) do
                                if avail[h.id] > 0 and not h.bound and (h.place == 'bags' or h.place == 'bank' or h.place == 'mail') then
                                    for _, item in ipairs(w.items) do
                                        if h.item == item then cands[#cands + 1] = h; break end
                                    end
                                end
                            end
                            -- MAIL-01a (11-23, Idlewood at the Darnassus bank: "Stuck trying to take peacebloom from the
                            -- bank": 1 taken out of the bank for Ashgrove's Mana Well while the 1 in the bags went in to
                            -- wait for Ashgrove's Alchemy): what the bags (or the mailbox) hold goes first, the bank only
                            -- for the rest; then the fewest stamps, biggest stacks first
                            table.sort(cands, function(a, b)
                                local pa, pb = a.place == 'bank' and 2 or 1, b.place == 'bank' and 2 or 1
                                if pa ~= pb then return pa < pb end
                                if avail[a.id] ~= avail[b.id] then return avail[a.id] > avail[b.id] end
                                return a.id < b.id
                            end)
                            for _, h in ipairs(cands) do
                                if got >= w.unmet then break end
                                local n = math.min(w.unmet - got, avail[h.id])
                                -- the mail rules may hold a stack back or change the count (MAIL-05, 06)
                                for _, rule in ipairs(rules) do
                                    if rule.mailable and n > 0 then
                                        local ok, m = pcall(rule.mailable, NS.Rules.context(view, c, current, rule, out), w, h, n, avail[h.id])
                                        if ok then n = math.max(0, math.min(tonumber(m) or 0, avail[h.id]))
                                        else plan.errors[#plan.errors + 1] = {rule = rule.id, phase = 'mailable', char = c, err = tostring(m)} end
                                    end
                                end
                                if n > 0 then
                                    stacks[#stacks + 1] = {h = h, n = n}
                                    got = got + n
                                    cost = cost + P.STAMP
                                end
                            end
                            if got > 0 then
                                offers[#offers + 1] = {kind = 'mail', from = c, count = got, cost = cost,
                                    stacks = stacks, rule = 'MAIL-01', why = short(c) .. ' has it spare'}
                            end
                        end
                    end
                end
                -- A want that only another character's spare may fill (a trickle-down bank stack,
                -- FIGHT-40) is never bought.
                for _, rule in ipairs(rules) do
                    -- PROF-64, PROF-69: a want only its own rule supplies (a dip buy, a pattern hunted at the house)
                    if rule.source and not w.onlyMail and (not w.onlyRule or rule.id == w.onlyRule) then
                        call(plan, rule, 'source', w.char, rule.source,
                            NS.Rules.context(view, w.char, current, rule, out), w)
                    end
                end
                local usable = {}
                for _, o in ipairs(offers) do
                    o.count = math.min(o.count or w.unmet, w.unmet)
                    o.cost = o.cost or 0
                    -- MAIL-04a: the sender pays the stamps, above its floor (11-17: Tidwell at 43c was sent to
                    -- mail three stacks the receiver's purse had been charged for; "yes keep the small gold floor")
                    o.payer = (o.kind == 'mail' and o.stacks and o.from) or w.char
                    if o.payer ~= w.char then
                        -- MAIL-04c: from level 15 the sender's stamps are always paid
                        o.affordable = o.cost <= (budget[o.payer] or 0) - (floor[o.payer] or 0) or P.stampsFree(view, o.payer)
                        if o.cost > 0 then margin(o.payer, (budget[o.payer] or 0) - (floor[o.payer] or 0) - o.cost) end   -- MONEY-30
                    else o.affordable = o.cost <= 0 or (o.cost <= budget[w.char] - (w.tier == 'fight' and 0 or floor[w.char])
                            + lendFor(w)                                                     -- MONEY-09a
                            and (w.tier ~= 'favor' or w.free or o.cost <= (favorLeft[w.char] or 0)))   -- CRATE-04, CRATE-04d
                        or (o.kind == 'mail' and P.stampsFree(view, w.char))
                        if o.cost > 0 and budget[w.char] then                                               -- MONEY-30
                            margin(w.char, budget[w.char] - (w.tier == 'fight' and 0 or floor[w.char]) + lendFor(w) - o.cost)
                        end
                    end
                    if o.hold then o.affordable = false end                          -- GEAR-22a: shown, never bought
                    -- QUEST-11b: a want with its most a piece takes no offer over it (his own and his characters' spare
                    -- cost only stamps)
                    if w.maxEach and o.kind ~= 'mail' and o.count > 0 and o.cost / o.count > w.maxEach then
                        o.affordable, o.tooDear = false, true
                    end
                    -- BAG-31a: a house or vendor buy by the character playing fits its bags, or as much of it as
                    -- fits (11-17: Bumblewit at 1 free slot, the vendor refused Coarse Thread, Empty Vial and Mild Spices)
                    if (o.kind == 'house' or o.kind == 'vendor') and w.char == current and room ~= nil and o.affordable then
                        local need, size, part = slotsNeeded(o.item or w.items[1], o.count)
                        if need > room then
                            local fit = room * size + part
                            if fit > 0 then
                                o.cost = math.floor(o.cost * fit / o.count + 0.5)
                                o.count = fit
                            else
                                o.affordable, o.noRoom = false, true
                            end
                        end
                    end
                    if o.count > 0 then usable[#usable + 1] = o end
                end
                offers = usable
                if #offers == 0 then break end
                table.sort(offers, function(a, b)
                    if a.affordable ~= b.affordable then return a.affordable end
                    local ua, ub = a.cost / math.max(1, a.count), b.cost / math.max(1, b.count)
                    if ua ~= ub then return ua < ub end
                    if (a.minutes or 0) ~= (b.minutes or 0) then return (a.minutes or 0) < (b.minutes or 0) end
                    -- at the same price the house comes last: a vendor's price is certain and needs no
                    -- house check (11-16: 9 Coarse Thread at 10c went to the house over the vendor by name)
                    if (a.kind == 'house') ~= (b.kind == 'house') then return b.kind == 'house' end
                    if a.kind ~= b.kind then return tostring(a.kind) < tostring(b.kind) end
                    return tostring(a.rule) < tostring(b.rule)
                end)
                local lines = {}
                if P.TRACE then                                                -- OTHER-11a: only for the why lines
                    for _, o in ipairs(offers) do
                        lines[#lines + 1] = string.format('%s %s (%s)', o.kind, U.money(o.cost), o.rule)
                    end
                end
                local best = offers[1]
                for _, item in ipairs(w.items) do
                    if P.TRACE then trace(plan, item, string.format('  %d short; offers: %s -> %s%s', w.unmet,
                        table.concat(lines, ', '), best.kind, best.affordable and ''
                            or (best.noRoom and ' (waits for bag room)' or ' (waits for gold)'))) end
                end
                local src = {kind = best.kind, rule = best.rule, cost = best.cost, count = best.count,
                    place = best.place, from = best.from, minutes = best.minutes, why = best.why,
                    item = best.item, npc = best.npc, waiting = not best.affordable or nil, guess = best.guess,
                    room = best.noRoom, hold = best.hold, waitText = best.waitText,
                    limit = best.limit,                                                  -- CRATE-04d: its own price cap
                    anywhere = best.anywhere}                                            -- PROF-27: a trip however far
                w.sources[#w.sources + 1] = src
                -- MONEY-02d: what the push holds keeps it waiting: said so
                local held = plan.pushHold[best.payer or w.char]
                if src.waiting and not src.room and held and held > 0 and best.cost <= (budget[best.payer or w.char] or 0)
                        - (floor[best.payer or w.char] or 0) + held then
                    src.waitText = 'On hold for the 150 push'
                end
                if not best.affordable then break end
                -- MONEY-09a: what the free gold does not cover comes out of the lendable savings
                if best.payer == w.char and lendFor(w) > 0 then
                    local free = math.max(0, budget[w.char] - floor[w.char])
                    local over = math.min(lendFor(w), math.max(0, best.cost - free))
                    if over > 0 then
                        lendLeft[w.char] = lendLeft[w.char] - over
                        plan.lent[w.char] = (plan.lent[w.char] or 0) + over
                        src.lent = over
                    end
                end
                budget[best.payer] = budget[best.payer] - best.cost
                if plan.push and w.char == plan.push.char and w.tier == 'legacy' then             -- MONEY-02d
                    plan.pushSpent = plan.pushSpent + best.cost
                end
                if w.tier == 'favor' and best.payer == w.char and favorLeft[w.char] then
                    favorLeft[w.char] = math.max(0, favorLeft[w.char] - best.cost)
                end
                if (best.kind == 'house' or best.kind == 'vendor') and w.char == current and room ~= nil then   -- BAG-31a
                    room = math.max(0, room - takeRoom(best.item or w.items[1], best.count))
                end
                if best.kind == 'mail' then
                    for _, st in ipairs(best.stacks) do claim(w, st.h, st.n, 'mail', 'mail') end
                    w.unmet = w.count - w.have
                else
                    w.unmet = w.unmet - best.count
                end
            end
        end
        if w.unmet <= 0 then
            local moved = false
            for _, cl in ipairs(w.claims) do if cl.move or cl.how == 'mail' then moved = true end end
            w.status = (#w.sources > 0 and 'acquire') or (moved and 'move') or 'met'
        elseif #w.sources > 0 and w.sources[#w.sources].waiting then
            w.status = 'waiting'
        elseif #w.sources > 0 then
            w.status = 'acquire'
        else
            w.status = w.acquire and 'short' or 'missing'
        end
        if release then                                                                       -- MONEY-02d: held again
            local back = math.max(0, math.min(release, budget[w.char] - floor[w.char]))
            if back > 0 then plan.pushHold[w.char], budget[w.char] = back, budget[w.char] - back end
        end
        P.tick()
    end

    if not reserved then reserveTraining() end
    if not pushReserved then reservePush() end                                               -- MONEY-02d
    if not moneyTaken then takeMoney() end                                                   -- MONEY-29a

    -- 4. Every stack nothing claimed: the best worth the fate rules offer, else hold it.
    for _, c in ipairs(chars) do
        for _, h in ipairs(holdings[c]) do
            local n = avail[h.id]
            if n > 0 then
                offers = {}
                local stack = {id = h.id, char = h.char, place = h.place, bag = h.bag, slot = h.slot,
                    item = h.item, count = n, bound = h.bound, link = h.link, reagentBag = h.reagentBag, lockedBox = h.lockedBox,
                    damaged = h.damaged}
                if h.place ~= 'transit' then
                    for _, rule in ipairs(rules) do
                        if rule.fate then
                            call(plan, rule, 'fate', c, rule.fate, NS.Rules.context(view, c, current, rule, out), stack)
                        end
                    end
                end
                table.sort(offers, function(a, b)
                    -- FIGHT-21a: a fate he asked for in so many words beats any worth (its worth stays true)
                    if (a.wish and 1 or 0) ~= (b.wish and 1 or 0) then return a.wish and true or false end
                    if (a.value or 0) ~= (b.value or 0) then return (a.value or 0) > (b.value or 0) end
                    local fa, fb = P.FATE_RANK[a.fate] or 99, P.FATE_RANK[b.fate] or 99
                    if fa ~= fb then return fa < fb end
                    return tostring(a.rule) < tostring(b.rule)
                end)
                local s = plan.stacks[h.id]
                if not s then s = {stack = h, parts = {}}; plan.stacks[h.id] = s end
                local best = offers[1]
                if best then
                    -- MAIL-04a: the sender pays the stamp above its floor; a letter it cannot pay for yet waits,
                    -- the stack held for it
                    local waiting
                    if best.fate == 'mail' then
                        -- MAIL-04c (11-17: "at some point postage really doesn't matter anymore ... i'd rather just send
                        -- the mail when its just gonna 'sit' ... and wait for a few copper"): from level 15 always paid
                        if (budget[c] or 0) - (floor[c] or 0) >= P.STAMP or P.stampsFree(view, c) then budget[c] = (budget[c] or 0) - P.STAMP
                        else waiting = true end
                    end
                    local fate, why = best.fate, best.why
                    -- MAIL-04b (11-17: "i'm guessing we are saving money instead of mailing right now. then why not put
                    -- them in the bank?"): a letter that waits for its stamps' gold waits in the bank, not the bags; it
                    -- comes out to be mailed once the gold is there
                    if waiting and c == current and h.place == 'bags' and not h.bound then
                        fate, waiting = 'bank', nil
                        why = 'Waits in the bank until the stamps are paid for (then mailed): ' .. tostring(best.why)
                    end
                    s.parts[#s.parts + 1] = {count = n, fate = fate, value = best.value, to = fate == 'mail' and best.to or nil,
                        rule = best.rule, why = why, waiting = waiting, deposit = best.deposit}         -- MONEY-20c
                else
                    s.parts[#s.parts + 1] = {count = n, fate = 'hold', rule = h.place == 'transit' and 'transit' or 'none',
                        why = h.place == 'transit' and 'on its way' or 'no rule has a use or a price for it'}
                end
                local lines = {}
                if P.TRACE then                                                -- OTHER-11a: only for the why lines
                    for _, o in ipairs(offers) do lines[#lines + 1] = string.format('%s %s (%s)', o.fate, U.money(o.value or 0), o.rule) end
                end
                if P.TRACE then trace(plan, h.item, string.format('  %d spare at %s %s %s/%s; offers: %s -> %s', n, short(c),
                    h.place, tostring(h.bag), tostring(h.slot), #lines > 0 and table.concat(lines, ', ') or 'none',
                    s.parts[#s.parts].fate)) end
                avail[h.id] = 0
                P.tick()
            end
        end
    end
    -- DUNGEON-04: getting ready for a dungeon, a spare stack in the bags waiting for the house, the mail or nothing goes
    -- in the bank
    if NS.Dungeon and NS.Dungeon.adjustFates then
        local okD, errD = pcall(NS.Dungeon.adjustFates, plan, view, current)
        if not okD then plan.errors[#plan.errors + 1] = {rule = 'DUNGEON-04', phase = 'fate', char = current, err = tostring(errD)} end
    end

    -- 5. Gold between characters (MONEY-13), after the fates so a gold mail can ride on a letter
    -- that goes anyway.: a training or gear need a character cannot afford is paid by
    -- gold mailed from whoever has the most to spare above its floor and after its own needs. Gold
    -- moves only on such a recorded need, and a receiver never passes it on (MONEY-26). A gold-only
    -- mail under 1s waits unless a mail to that character goes anyway (MAIL-26). The mail action puts
    -- the gold in the receiver's transit, where it counts at once (MAIL-27). Nothing goes to or from a
    -- Resting character, who is not planned (MAIL-30).
    plan.gold = {}
    local received = {}
    -- MONEY-13b: for a character under level 10 (`deep`), the givers' own training savings count too
    local trainingGift = false
    -- MONEY-13d (11-21, Tidwell at the Stormwind mailbox: "stuck sending Sparkwright 7s and 59c on loop": three letters of
    -- 7s 59c in 7 s, each counted as Sparkwright's at once (MAIL-27) and spent on his bigger gear first, so his gloves and
    -- cloak asked again): while a letter of gold from a giver to a character is on its way (not collected), that giver
    -- sends it no more; once collected, the gold it holds decides
    local function onItsWay(g, c)
        for _, t in ipairs(view:get('transit', c) or {}) do
            if (t.money or 0) > 0 and t.from == g then return true end
        end
        return false
    end
    local function giverFor(c, need, deep)
        local best, bestSpare
        for _, g in ipairs(chars) do
            if g ~= c and not received[g] and not onItsWay(g, c) then
                local sp = budget[g] - floor[g] + (deep and plan.reserved and plan.reserved[g] or 0)
                    + (trainingGift and plan.pushHold[g] or 0)                                   -- MONEY-02d
                if sp >= need + P.STAMP and (not bestSpare or sp > bestSpare) then best, bestSpare = g, sp end
            end
        end
        return best
    end
    local function mailGoesAnyway(from, to)
        for _, id in ipairs(U.keys(plan.stacks)) do
            local st = plan.stacks[id]
            if st.stack.char == from then
                for _, p in ipairs(st.parts) do if p.fate == 'mail' and p.to == to and not p.waiting then return true end end
            end
        end
        return false
    end
    local function payable(g, to, need) return g and (need >= P.GOLD_MIN or mailGoesAnyway(g, to)) end
    local function send(from, to, amount, why, n)
        budget[from] = budget[from] - amount - P.STAMP
        budget[to] = budget[to] + amount
        received[to] = true
        plan.gold[#plan.gold + 1] = {from = from, to = to, amount = amount, why = why, want = n}
        -- MONEY-02d: training comes before the push: what the giver's floor lacks comes out of the push's hold
        local held = plan.pushHold[from]
        if held and held > 0 and budget[from] < floor[from] then
            local take = math.min(held, floor[from] - budget[from])
            plan.pushHold[from], budget[from] = held - take, budget[from] + take
        end
    end
    local function starter(c)
        local id = view:get('identity', c)
        return (id and id.level or P.STARTER_LEVEL) < P.STARTER_LEVEL
    end
    for _, w in ipairs(plan.wants) do
        local src = w.sources and w.sources[#w.sources]
        -- a letter waiting for its sender's stamps is the sender's gold to find, not the receiver's (MAIL-04a)
        if w.status == 'waiting' and (w.tier == 'training' or w.tier == 'gear') and src and src.kind ~= 'mail' and not src.hold then
            local need = src.cost - math.max(0, budget[w.char] - floor[w.char])
            local g = need > 0 and giverFor(w.char, need, w.starter or starter(w.char))
            if payable(g, w.char, need) then
                send(g, w.char, need, w.why, w.n)
                budget[w.char] = budget[w.char] - src.cost
                src.waiting, src.gold = nil, g
                w.unmet = w.unmet - (src.count or w.unmet)
                w.status = w.unmet <= 0 and 'acquire' or 'waiting'
            end
        end
    end
    for _, r in ipairs(plan.reminders) do
        -- CRATE-04b: and the Favor of the character whose recipes earn the most (Rules/Crate.lua's favor-gold)
        if (r.tier == 'training' or (r.tier == 'favor' and r.favorGold)) and r.waiting and (r.cost or 0) > 0 and budget[r.char] then
            local need = r.cost - (r.held or 0)
            -- MONEY-13b: its training up to level 10 before anyone's savings
            local deep = r.tier == 'training' and starter(r.char) and (r.level or 0) <= P.STARTER_LEVEL
            -- MONEY-02d: training before the push: its gold may come out of the push's hold; Favor waits for the push
            trainingGift = r.tier == 'training'
            -- TRAIN-02a: a letter of gold already on its way covers it: the lesson waits for it in the mailbox
            local coming = 0
            for _, t in ipairs(r.tier == 'training' and view:get('transit', r.char) or {}) do coming = coming + (t.money or 0) end
            if coming > 0 and need <= 0 then           -- what it holds for the lesson counts the letter (MAIL-27)
                if r.trainText then r.text = r.trainText end
                r.waitText = 'Waits for the gold in your mailbox'
                need = 0
            end
            local g = need > 0 and not (plan.push and r.tier == 'favor') and giverFor(r.char, need, deep)
            trainingGift = false
            if payable(g, r.char, need) then
                send(g, r.char, need, r.why or r.text, nil)
                budget[r.char] = budget[r.char] - need                  -- MONEY-02d: the gift is the lesson's, spent
                r.goldFrom = g
                if r.trainText then r.text = r.trainText end         -- FARM-21a: the gold is coming: the lesson's own row
                -- TRAIN-02a (11-23, Idlewood sent 4,000 yd to Firodren Mooncaller for Expert Herbalist with 35s of its 50s,
                -- the rest still in Tidwell's bags: "send me to the herbalist trainer to train with not enough money to
                -- train"): gold another character is only to send is not gold in hand: the lesson's row stays greyed,
                -- no trip, until the letter comes; Favor's gift is the recipes' own and goes on as before
                if r.tier == 'training' then
                    r.waitText = 'Waits for gold from ' .. P.short(g)
                else
                    r.waiting = nil
                end
            end
        end
    end

    -- MONEY-02d (11-21: "3. pause their crafting and send gold"): the push's buys its character cannot pay: the gold the
    -- others hold for it is mailed to it (one letter a giver, the most held first, never under MAIL-26's 1s unless a
    -- letter goes anyway), and its waiting buys go ahead in plan order as far as that gold reaches. PROF-72: in leveling
    -- mode the held gold stays with each character ("3. no keep it")
    -- PROF-72a: the push character never levels (Rules/Push.lua), and no leveling character holds gold for it
    if plan.push then
        local t = plan.push.char
        local waiting, need = {}, 0
        for _, w in ipairs(plan.wants) do
            local src = w.sources and w.sources[#w.sources]
            if w.char == t and w.tier == 'legacy' and w.status == 'waiting' and src and src.kind ~= 'mail' and not src.hold
                    and not src.room then
                waiting[#waiting + 1] = w
                need = need + (src.cost or 0)
            end
        end
        if budget[t] and (plan.pushHold[t] or 0) > 0 then
            budget[t] = budget[t] + plan.pushHold[t]
            plan.pushHold[t] = nil
        end
        -- MONEY-02d: the character he plays sends what it holds for the push at once (one letter), so the gold waits for
        -- the push character in its mailbox
        local craftsText0 = NS.Push.craftsText and NS.Push.craftsText(plan.push) or 'its crafts'
        local cur = current
        if cur and cur ~= t and budget[t] and (plan.pushHold[cur] or 0) > P.STAMP then
            local h = plan.pushHold[cur]
            local amount = h - P.STAMP
            if payable(cur, t, amount) then
                budget[cur] = budget[cur] + h
                plan.pushHold[cur] = nil
                send(cur, t, amount, 'the 150 push (' .. craftsText0 .. ' to 150)', nil)
            end
        end
        local short = need - math.max(0, (budget[t] or 0) - (floor[t] or 0))
        if short > 0 and budget[t] then
            local givers = {}
            for _, c in ipairs(chars) do if c ~= t and (plan.pushHold[c] or 0) > P.STAMP then givers[#givers + 1] = c end end
            table.sort(givers, function(a, b)
                if plan.pushHold[a] ~= plan.pushHold[b] then return plan.pushHold[a] > plan.pushHold[b] end
                return a < b
            end)
            local craftsText = NS.Push.craftsText and NS.Push.craftsText(plan.push) or 'its crafts'
            for _, g in ipairs(givers) do
                if short <= 0 then break end
                local h = plan.pushHold[g]
                local amount = math.min(short, h - P.STAMP)
                if amount > 0 and payable(g, t, amount) then
                    budget[g] = budget[g] + h
                    plan.pushHold[g] = nil
                    send(g, t, amount, 'the 150 push (' .. craftsText .. ' to 150)', nil)
                    local rest = math.max(0, h - amount - P.STAMP)
                    if rest > 0 then plan.pushHold[g], budget[g] = rest, budget[g] - rest end
                    short = short - amount
                end
            end
        end
        for _, w in ipairs(waiting) do
            local src = w.sources[#w.sources]
            if (src.cost or 0) <= (budget[t] or 0) - (floor[t] or 0) then
                budget[t] = budget[t] - (src.cost or 0)
                src.waiting, src.gold, src.waitText = nil, true, nil
                w.unmet = w.unmet - (src.count or w.unmet)
                w.status = w.unmet <= 0 and 'acquire' or 'waiting'
            end
        end
    end

    -- MONEY-09a: the save row says what it lent to gear (once a character, on its first row that may lend)
    local told = {}
    for _, r in ipairs(plan.reminders) do
        local lent = plan.lent[r.char]
        if r.kind == 'save' and (r.lend or 0) > 0 and lent and lent > 0 and not told[r.char] then
            told[r.char] = true
            r.lent = lent
            r.why = string.format('%s. %s of it goes to gear first (an upgrade of +50%% or more); the level %d spells wait '
                .. 'for it to come back', tostring(r.why), U.money(lent), r.level or 0)
        end
    end

    -- His never-lists (OTHER-14): a part that would break one is held and reported.
    plan.violations = NS.Guard and NS.Guard.check and NS.Guard.check(plan, view) or {}
    return plan
end

-- The decisions alone, for snapshots and replay: what a replay must reproduce exactly.
function P.decisions(plan)
    local d = {wants = {}, stacks = {}, reminders = {}, errors = {}}
    for i, w in ipairs(plan.wants) do
        local src = {}
        for j, s in ipairs(w.sources or {}) do src[j] = {kind = s.kind, rule = s.rule, cost = s.cost, count = s.count, from = s.from, waiting = s.waiting} end
        d.wants[i] = {rule = w.rule, char = w.char, items = w.items, count = w.count, where = w.where,
            tier = w.tier, have = w.have, unmet = w.unmet, status = w.status, sources = src}
    end
    for id, s in pairs(plan.stacks) do
        local parts = {}
        for i, p in ipairs(s.parts) do parts[i] = {count = p.count, fate = p.fate, move = p.move, to = p.to, want = p.want, rule = p.rule} end
        d.stacks[id] = parts
    end
    for i, r in ipairs(plan.reminders) do d.reminders[i] = {rule = r.rule, char = r.char, id = r.id, text = r.text} end
    for i, e in ipairs(plan.errors) do d.errors[i] = {rule = e.rule, phase = e.phase, char = e.char} end
    d.gold = {}
    for i, g in ipairs(plan.gold or {}) do d.gold[i] = {from = g.from, to = g.to, amount = g.amount} end
    d.violations = {}
    for i, v in ipairs(plan.violations or {}) do d.violations[i] = {guard = v.guard, stack = v.stack, fate = v.fate, rule = v.rule} end
    return d
end

function P.digest(plan) return U.hash(U.serialize(P.decisions(plan))) end
