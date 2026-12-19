-- Act: the bridge from a companion row to the actions (docs/history/BUILD-C.md, "The game side").
-- Every row kind has a handler, registered by the Exec*.lua files: the big button's label, the secure
-- attributes a bag item or a spell needs (UI-09), the press, and the stacks a row will act on (the
-- popups). Work of many steps (every junk stack, the whole take list, every mail) is a run: one press
-- starts it, each step goes through NS.Exec (check, one action, the confirming event, a timeout,
-- retries, a give-up chat line), and the next starts only once the last has finished.
--
--   NS.Act.label(row)  -> text, 'ready' | 'busy' | 'grey'
--   NS.Act.secure(row) -> nil, or {type = 'item', item = 'bag slot'} / {type = 'spell', spell = name,
--                         ['target-bag'] = b, ['target-slot'] = s}; the button clears every other
--                         attribute (type, item, spell, target-bag, target-slot, macrotext)
--   NS.Act.press(row)  -> what happened ('acting', 'shown', 'away', 'busy', 'skip', 'secure',
--                         'nothing', 'grey'), and a few words for the chat or the button
--   NS.Act.list(row)   -> {{stack, item, name, count, value, to, money, skipped}} for the popups
--   NS.Act.onFinish(fn) -> fn(kind, run) when a run ends (the companion goes back to To do, MAIL-21)
local _, NS = ...
local G, U = NS.Game, NS.U
local A = {kinds = {}, listeners = {}, queue = {}, open = {}, npc = {}, shown = {}, visit = {}}
NS.Act = A

A.WAIT = 0.35        -- seconds between looks while something still moves (Q-BAG-08, Q-BANK-06)
A.WAITS = 20         -- looks before a step still locked is skipped (about 7 s, Q-BANK-06)
A.POLL = 0.1         -- a step in flight is looked at this often: no event is sure to come (Q-BAG-09)

A.CLOSED = {merchant = 'the vendor closed', mail = 'the mailbox closed', bank = 'the bank closed',
    trainer = 'the trainer closed'}
-- Why a run stops at once instead of going on to its next step.
A.STOPS = {['the vendor closed'] = true, ['the mailbox closed'] = true, ['the bank closed'] = true,
    ['the trainer closed'] = true, ['bags full'] = true, ['the bank is full'] = true,
    ['your bags changed'] = true, ['not enough gold for the stamps'] = true}

local function on(event, fn) pcall(G.on, event, fn) end    -- Q-EVT-01: one unknown event never stops the file
A.on = on

function A.later(seconds, fn)
    C_Timer.After(seconds, function()
        local ok, err = pcall(fn)
        if not ok then G.say('an action failed: ' .. tostring(err)) end
    end)
end
function A.clock() return G.clock() end
function A.money() return G.call('GetMoney') or 0 end
function A.me() return G.charKey() end
function A.say(text) G.say(text) end

---------------------------------------------------------------------------------------------------
-- Windows: open now, never "open a moment ago" (Q-MAIL-07, Q-BANK-04, Q-VEND-06, Q-EVT-13).
local WINDOWS = {merchant = {'MERCHANT_SHOW', 'MERCHANT_CLOSED'}, mail = {'MAIL_SHOW', 'MAIL_CLOSED'},
    bank = {'BANKFRAME_OPENED', 'BANKFRAME_CLOSED'}, trainer = {'TRAINER_SHOW', 'TRAINER_CLOSED'},
    loot = {'LOOT_OPENED', 'LOOT_CLOSED'}, tradeskill = {'TRADE_SKILL_SHOW', 'TRADE_SKILL_CLOSE'}}
-- The popup is shown on the first press of each visit to its window (SELL-09, MAIL-20).
local POPUP_OF = {merchant = 'vendor-sell', mail = 'mail-send'}
A.onOpen, A.onClose = {}, {}
for w, ev in pairs(WINDOWS) do
    A.onOpen[w], A.onClose[w] = {}, {}
    on(ev[1], function()
        A.open[w] = true
        local id, kind = NS.Readers.npc()
        A.npc[w] = {id = id, kind = kind}
        if POPUP_OF[w] then A.shown[POPUP_OF[w]] = nil end
        for _, fn in ipairs(A.onOpen[w]) do pcall(fn) end
    end)
    on(ev[2], function()
        A.open[w] = false
        if POPUP_OF[w] then A.shown[POPUP_OF[w]] = nil end     -- leaving forgets (SELL-09)
        A.closed(w)
        for _, fn in ipairs(A.onClose[w]) do pcall(fn) end
    end)
end

function A.up(w)
    if not A.open[w] then return false end
    if w == 'mail' then
        local n = A.npc.mail
        if n and (n.kind == 'Creature' or n.kind == 'Vehicle') then return false end   -- an NPC's mail window (Q-MAIL-16)
    elseif w == 'merchant' then
        local f = _G.MerchantFrame                                                       -- Q-VEND-06
        if type(f) == 'table' and f.IsShown then
            local ok, shown = pcall(f.IsShown, f)
            if ok and not shown then return false end
        end
    end
    return true
end
function A.npcId(w) return A.npc[w] and A.npc[w].id end

---------------------------------------------------------------------------------------------------
-- Bags and slots, read now (Q-BAG-06, Q-BAG-07: never a remembered slot).
function A.slot(bag, slot)
    if not (bag and slot) then return nil end
    local info = G.call('C_Container.GetContainerItemInfo', bag, slot)
    if type(info) ~= 'table' or not info.itemID then return nil end
    return {key = U.itemKey(info.hyperlink) or tostring(info.itemID), id = info.itemID, count = info.stackCount or 1,
        locked = info.isLocked and true or false, bound = info.isBound and true or false, link = info.hyperlink,
        quality = info.quality, hasLoot = info.hasLoot}
end
function A.size(bag) return G.call('C_Container.GetContainerNumSlots', bag) or 0 end
function A.bags() return NS.Readers.bagIds() end
function A.bankBags() return (NS.Readers.bankIds()) end

function A.reagentBag(bag)
    local r = Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag or 5
    return bag == r and (NUM_TOTAL_EQUIPPED_BAG_SLOTS or 0) >= r
end
-- An ordinary bag takes anything: not the keyring, the reagent bag or a bag of one kind (Q-BAG-02, 04, 05).
function A.ordinary(bag)
    if type(bag) ~= 'number' or bag < 0 or A.reagentBag(bag) then return false end
    local _, family = G.call('C_Container.GetContainerNumFreeSlots', bag)
    return (family or 0) == 0
end
-- Free ordinary bag slots (BAG-25, BAG-31, Q-MAIL-13).
function A.freeCount()
    local n = 0
    for _, bag in ipairs(A.bags()) do
        if A.ordinary(bag) then
            for slot = 1, A.size(bag) do if not A.slot(bag, slot) then n = n + 1 end end
        end
    end
    return n
end
-- The last free ordinary bag slot: a whole stack lands in the first, so a split goes in the last and
-- never meets one still on its way (Q-BAG-10). `used` = {"bag:slot" = true} already promised.
function A.freeBagSlot(used)
    local ids = A.bags()
    for i = #ids, 1, -1 do
        local bag = ids[i]
        if A.ordinary(bag) then
            for slot = A.size(bag), 1, -1 do
                if not (used and used[bag .. ':' .. slot]) and not A.slot(bag, slot) then return bag, slot end
            end
        end
    end
end
-- A free ordinary slot in the open bank (Q-BANK-05).
function A.freeBankSlot(used)
    for _, bag in ipairs(A.bankBags()) do
        local _, family = G.call('C_Container.GetContainerNumFreeSlots', bag)
        if (family or 0) == 0 then
            for slot = 1, A.size(bag) do
                if not (used and used[bag .. ':' .. slot]) and not A.slot(bag, slot) then return bag, slot end
            end
        end
    end
end
function A.cursor() return G.call('CursorHasItem') and true or false end
-- Anything still moving: a locked slot in the bags, or in the bank while it is open (Q-BAG-08).
function A.anyLocked()
    local lists = {A.bags()}
    if A.open.bank then lists[2] = A.bankBags() end
    for _, ids in ipairs(lists) do
        for _, bag in ipairs(ids) do
            for slot = 1, A.size(bag) do
                local it = A.slot(bag, slot)
                if it and it.locked then return true end
            end
        end
    end
    return false
end
-- Nothing on the cursor, nothing locked: the next move may go (Q-BAG-08).
function A.settled() return not A.cursor() and not A.anyLocked() end
-- How many of an item the bags hold now.
function A.count(key)
    local n = 0
    for _, bag in ipairs(A.bags()) do
        for slot = 1, A.size(bag) do
            local it = A.slot(bag, slot)
            if it and it.key == key then n = n + it.count end
        end
    end
    return n
end

-- A stack id is "char|place|bag|slot" (Core/Planner.lua).
function A.parse(id)
    local char, place, bag, slot = tostring(id or ''):match('^(.*)|(%a+)|(%-?%d+)|(%d+)$')
    return char, place, tonumber(bag), tonumber(slot)
end

-- What the store knows of an item, else the client (Q-ITEM-01, 02).
function A.info(item)
    local id = U.itemId(item)
    if not id then return nil end
    local i = NS.store and NS.store:get('iteminfo', tostring(id))
    if i then return i end
    local name, _, quality, _, _, _, _, stack, _, _, sell, class, sub = G.call('C_Item.GetItemInfo', id)
    if name then return {name = name, quality = quality, stack = stack, sell = sell, class = class, sub = sub} end
end
function A.flags(item)
    local id = U.itemId(item)
    return id and NS.store and NS.store:get('item', tostring(id)) or {}
end
function A.name(item)
    local i = A.info(item)
    return i and i.name or U.itemName(item)
end
function A.refused(item) return A.flags(item).refuse and true or false end

-- One split of `n` from bag/slot laid into tb/ts (Q-BANK-05, Q-MAIL-04). A drop that failed leaves the
-- item on the cursor: it goes back, and the move counts as refused (Q-BAG-11).
function A.splitTo(bag, slot, n, tb, ts)
    G.call('ClearCursor')
    G.call('C_Container.SplitContainerItem', bag, slot, n)
    G.call('C_Container.PickupContainerItem', tb, ts)
    if A.cursor() then G.call('ClearCursor'); return false end
    return true
end
-- BANK-10d: a whole stack picked up and laid on a stack of the same item with room: the game merges them.
function A.pickTo(bag, slot, tb, ts)
    G.call('ClearCursor')
    G.call('C_Container.PickupContainerItem', bag, slot)
    G.call('C_Container.PickupContainerItem', tb, ts)
    if A.cursor() then G.call('ClearCursor'); return false end
    return true
end

---------------------------------------------------------------------------------------------------
-- In transit (MAIL-27, Q-MAIL-15, Q-MAIL-21): sent or bought and not collected yet, counted as the
-- receiver's at once so nothing is sent twice. Entries: {item, count, from, how, at} or {money, from, how, at}.
-- SELL-20 (11-17: Mild Spices bought at Edna Mullby and a stack sold back two minutes later): what the
-- addon buys is remembered 2 hours, with the rule it was bought for, so the selling rules never sell it back.
A.RECENT_BUY = 7200
function A.boughtNow(item, rule, n)
    local store = NS.store
    if not store or not item then return end
    local me, now = A.me(), G.now()
    local t = U.copy(store:get('recentBuys', me) or {})
    for k, v in pairs(t) do if type(v) ~= 'table' or now - (v.at or 0) > A.RECENT_BUY then t[k] = nil end end
    t[tostring(item)] = {at = now, rule = rule}
    store:set('recentBuys', me, t)
    -- BAG-34: bought for a plan, it stays that plan's (never the quest keep's) until it is used (Game/Hold.lua)
    if NS.Hold and NS.Hold.notePlanBuy then pcall(NS.Hold.notePlanBuy, item, rule, n) end
end

function A.transitAdd(char, entries)
    if not (NS.store and char) or #entries == 0 then return end
    local list = U.copy(NS.store:get('transit', char) or {})
    for _, e in ipairs(entries) do
        e.at = e.at or G.now()
        list[#list + 1] = e
    end
    NS.store:set('transit', char, list)
end
function A.fromMatches(e, sender)
    if not sender then return false end
    if tostring(sender):find('Auction House', 1, true) then return e.how ~= 'mail' end   -- Q-MAIL-17
    return e.from ~= nil and NS.Planner.short(e.from) == sender
end
-- n of an item (item nil: n copper of gold) leaves char's transit list: only the sender's own entries,
-- never another sender's of the same item (that one is still on its way). An entry no collect matched
-- is settled by the inbox read (ExecMail, Q-MAIL-15).
function A.transitTake(char, item, n, sender)
    if not (NS.store and char) or (n or 0) <= 0 then return end
    local list = U.copy(NS.store:get('transit', char) or {})
    local left = n
    for _, e in ipairs(list) do
        if left > 0 and A.fromMatches(e, sender) then
            if item and e.item == item and (e.count or 0) > 0 then
                local k = math.min(left, e.count); e.count = e.count - k; left = left - k
            elseif not item and (e.money or 0) > 0 then
                local k = math.min(left, e.money); e.money = e.money - k; left = left - k
            end
        end
    end
    local keep = {}
    for _, e in ipairs(list) do if (e.count or 0) > 0 or (e.money or 0) > 0 then keep[#keep + 1] = e end end
    NS.store:set('transit', char, keep)
end

function A.ledger(entry)
    if not NS.store then return end
    entry.char = entry.char or A.me()
    pcall(NS.store.append, NS.store, 'ledger', entry)
end

---------------------------------------------------------------------------------------------------
-- Actions. Every one is NS.Exec's shape; Act adds `window` (leaving it cancels the action) and `poll`
-- (an event name from `events`: the step is looked at again every A.POLL seconds, since its confirm
-- reads the bags and no event is sure to come).
function A.define(def)
    local own = def.after
    def.after = function(step, result, why)
        if own then pcall(own, step, result, why) end
        A.afterJob(step, result, why)
    end
    return NS.Exec.define(def)
end

-- Part of a stack into an empty ordinary bag slot of its own, before a sale or a mail takes it whole
-- (MAIL-14, Q-MAIL-04: a part dropped straight on the mail went as the whole stack). It has landed
-- when that slot holds exactly the part, unlocked (Q-BAG-09). Never tried again on no answer: a late
-- landing plus a second split would move twice. step: {item, name, count, bag, slot, window}; once
-- done, step.target = {bag, slot} (the stack's own slot when it already is just the part).
A.define{name = 'split', events = {'BAG_UPDATE_DELAYED'}, poll = 'BAG_UPDATE_DELAYED', timeout = 4.5, retries = 0,
    check = function(s)
        local function no(why) s.why = why; return false, why end
        if s.window and not A.up(s.window) then return no(A.CLOSED[s.window]) end
        local it = A.slot(s.bag, s.slot)
        if not it or it.key ~= s.item or it.count < s.count then return no('moved') end
        if it.locked then return no('locked') end
        if it.count == s.count then s.target = {s.bag, s.slot}; return no('whole') end
        local tb, ts = A.freeBagSlot()
        if not tb then return no('no empty slot') end
        s.tb, s.ts = tb, ts
        return true
    end,
    act = function(s) s.refused = not A.splitTo(s.bag, s.slot, s.count, s.tb, s.ts) end,
    confirm = function(s)
        if s.refused then return false, 'refused' end
        local it = A.slot(s.tb, s.ts)
        if it and it.key == s.item and it.count == s.count and not it.locked then s.target = {s.tb, s.ts}; return true end
    end,
    say = function(s, why) return 'Could not split ' .. s.count .. ' ' .. tostring(s.name) .. ' off (' .. why .. ').' end,
}
-- Where a step that waited on a split acts now: the split's slot, or nil when the split did not land.
function A.fromSplit(s)
    if not s.from then return s.bag, s.slot end
    local t = s.from.target
    if t then return t[1], t[2] end
end

function A.poll()
    local b = NS.Exec.busy
    if b and not b.waitingPress and b.def.poll then NS.Exec.event(b.def.poll) end
end
on('PLAYER_LOGIN', function()
    if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(A.POLL, function() pcall(A.poll) end) end
end)

---------------------------------------------------------------------------------------------------
-- Runs: {kind, window, jobs = {{name, step}}, gen = fn(run) -> job (more jobs as it goes), gap,
-- ready = fn(job) -> true when the next may go, done = fn(run), label = fn(run) -> text}.
-- A job with `again = fn(job)` runs again after a success while that says so.
A.cur = nil
function A.start(r)
    r.i, r.jobs = 0, r.jobs or {}
    r.row = r.row or A.pressingRow                                        -- UI-08d: the row whose press started it
    if A.cur then A.queue[#A.queue + 1] = r; return 'acting' end
    A.cur = r
    A.step()
    return 'acting'
end

function A.finish(r, why)
    if A.cur ~= r then return end
    A.cur = nil
    r.over = why or 'done'
    -- UI-08d: a run its press started that did nothing, its last step turned down by the game: that row's "no"
    if r.row and (r.okCount or 0) == 0 then
        local last = r.jobs[#r.jobs]
        if last and last.result == 'skip' then A.noteAnswer(r.row, 'skip', last.why) end
    end
    if r.done then
        local ok, err = pcall(r.done, r, r.halt)
        if not ok then G.say('an action failed: ' .. tostring(err)) end
    end
    for _, fn in ipairs(A.listeners) do pcall(fn, r.kind, r) end
    local nxt = table.remove(A.queue, 1)
    if nxt then A.cur = nxt; A.later(0, A.step) end
end

function A.step()
    local r = A.cur
    if not r or r.waiting then return end
    if r.halt then return A.finish(r, r.halt) end
    local job = r.jobs[r.i + 1]
    if not job and r.gen then
        job = r.gen(r)
        if job then r.jobs[#r.jobs + 1] = job end
        r = A.cur                                         -- a generator may have halted the run
        if not r then return end
        if r.halt then return A.finish(r, r.halt) end
    end
    if not job then return A.finish(r) end
    if r.ready and not r.ready(job) then
        job.waits = (job.waits or 0) + 1
        if job.waits <= A.WAITS then return A.later(A.WAIT, A.step) end
        r.i = r.i + 1
        job.result, job.why = 'skip', 'locked'            -- still locked after ~7 s: skipped (Q-BANK-06)
        return A.later(0, A.step)
    end
    r.i = r.i + 1
    r.waiting = job
    local res, why = NS.Exec.press(job.name, job.step)
    if res == 'acting' or res == 'gave up' then return end   -- its after hook moves the run on
    r.waiting = nil
    if res == 'busy' then                                     -- another action is in flight
        r.i = r.i - 1
        job.busy = (job.busy or 0) + 1
        if job.busy > A.WAITS * 2 then r.halt = 'busy' end
        return A.later(A.WAIT, A.step)
    end
    job.result, job.why = res, why
    if why and A.STOPS[why] then r.halt = why end
    return A.later(0, A.step)
end

function A.afterJob(step, result, why)
    local r = A.cur
    local job = r and r.waiting
    if not job or job.step ~= step then return end
    r.waiting = nil
    job.result, job.why = result, why
    if result == 'done' then
        r.okCount = (r.okCount or 0) + 1
        if job.again and job.again(job) then
            table.insert(r.jobs, r.i + 1, {name = job.name, step = job.step, again = job.again})
        end
    elseif result == 'cancelled' then
        r.halt = why or 'cancelled'
    elseif why and A.STOPS[why] then
        r.halt = why
    end
    if result == 'gave up' and r.row then A.refuse(r.row, why) end            -- UI-08d
    A.later(r.gap or 0.25, A.step)
end

-- A window closed: what was in flight there is cancelled, and runs there end (Q-VEND-06, Q-BANK-04).
function A.closed(w)
    local b = NS.Exec.busy
    if b and b.def.window == w then NS.Exec.cancel(A.CLOSED[w]) end
    local keep = {}
    for _, r in ipairs(A.queue) do if r.window ~= w then keep[#keep + 1] = r end end
    A.queue = keep
    local r = A.cur
    if r and r.window == w then
        r.halt = A.CLOSED[w] or 'closed'
        if not r.waiting then A.finish(r, r.halt) end
    end
end

-- This town visit: what was done here (A.visit). CITY-08g: the table is the town visit's own `act` (Game/Sched.lua sets
-- it), kept over a /reload and forgotten when the visit ends; out of a town, an empty table.

---------------------------------------------------------------------------------------------------
-- The bridge. Handlers: {label = fn(row), press = fn(row), secure = fn(row), list = fn(row), defs = {names}}.
function A.kind(name, h) A.kinds[name] = h end
function A.onFinish(fn) A.listeners[#A.listeners + 1] = fn end

-- Rows that only inform: no action (login, plain reminders, step D's crafts and gathering).
local INFO = {label = function(row) return row.title or '', 'grey' end, press = function() return 'nothing' end}
for _, k in ipairs({'login', 'remind', 'next-city', 'craft', 'gather', 'farm'}) do A.kind(k, INFO) end

-- UI-08b (11-20, Sparkwright: "i have 1 book i can turn in and it didn't send me to the book"; the button held a greyed
-- "Copper Ore up 34% this week" with no place while the book was stop 1): a stop whose doing is his (talking to
-- someone: the library books' turn-in) is the button's while he is away from it, the press is the trip there; beside
-- it the row greys, "Talk to X", until the game's read says it is done.
local function awayFrom(row)
    local C = NS.Companion
    if not (C and C.away) then return true end
    local ok, away = pcall(C.away, row)
    return not ok or away
end
A.kind('goto', {
    label = function(row)
        if awayFrom(row) then return row.title or '', 'ready' end
        return 'Talk to ' .. tostring(row.placeName or 'them'), 'grey'
    end,
    press = function(row)
        if awayFrom(row) then return 'away', 'Go to ' .. tostring(row.placeName or row.title or 'the stop') end
        return 'nothing', 'Talk to ' .. tostring(row.placeName or 'them') .. ': that part is yours'
    end})

-- QUEST-06b: a quest's row. Away from its area, the press takes him there (the arrow near, Shortest Path far); in it
-- (A.QUEST_NEAR of the spot: an objective is an area, not a door) the fighting is his, or the button uses the item the
-- quest is done with (QUEST-06e: the game's own item for it, else the one the quest gave him when the game says it is
-- used), once it is in his bags.
A.QUEST_NEAR = 80           -- yd (ours)
function A.nearQuest(row)
    if not (row and row.place and NS.Pos and NS.Arrow and NS.Arrow.locate) then return false end
    local d = NS.Pos.distance(NS.Pos.read(), NS.Arrow.locate(row.place))
    return d ~= nil and d <= A.QUEST_NEAR
end
function A.questItem(row)
    local st = row and row.steps and row.steps[1]
    if not st then return nil end
    local id = tonumber(st.useItem)
    if not id and tonumber(st.srcItem) and G.call('GetItemSpell', st.srcItem) then id = tonumber(st.srcItem) end
    if not id then return nil end
    local n = G.call('C_Item.GetItemCount', id) or G.call('GetItemCount', id) or 0
    if (tonumber(n) or 0) > 0 then return id end
end
local function itemName(id)
    local n = G.call('C_Item.GetItemNameByID', id) or G.call('GetItemInfo', id)
    if not n and NS.QData then local it = NS.QData.item(id); n = it and it.n end
    return n or 'the quest item'
end
-- QUEST-10e: an objective inside the dungeon has no place (the game gives none inside): it stays on the button, in the
-- run's order, and a press only says so.
local function insideRow(row) local st = row and row.steps and row.steps[1]; return st and st.inside or nil end
A.kind('quest-obj', {
    label = function(row)
        if row.grey then return row.title or '', 'grey' end
        if insideRow(row) then return row.title or '', 'ready' end
        if not A.nearQuest(row) then return row.title or '', 'ready' end
        local it = A.questItem(row)
        if it then return 'Use ' .. itemName(it), 'ready' end
        -- in its area it stays on the button (a greyed label would hand the button and the arrow to another quest the
        -- moment he arrives, UI-08)
        return row.title or '', 'ready'
    end,
    secure = function(row)
        if row.grey or not A.nearQuest(row) then return nil end
        local it = A.questItem(row)
        if it then return {type = 'item', item = 'item:' .. it} end
    end,
    press = function(row, secured)
        if secured then return 'secure' end
        if row.grey then return 'nothing', tostring(row.grey) end
        if insideRow(row) then
            return 'shown', tostring(row.title) .. ': in ' .. tostring(insideRow(row)) .. ", in the run's order (no arrow inside)"
        end
        if not A.nearQuest(row) then return 'away', 'Go to ' .. tostring(row.placeName or row.title or 'the spot') end
        return 'nothing', tostring(row.title or 'Here') .. ': they are around you'
    end})
-- QUEST-06g (11-24: "as soon as i get close to the quest objective it immediately re-reoutes me. it should wait for me
-- to acutally do what it wants... like turn in a quest or accept a quest"): at the giver or the turn-in the row keeps
-- the button ("Talk to X") until the quest is taken or handed in, a greyed label would hand it on (UI-08)
A.kind('quest-go', {                                                  -- QUEST-07g
    label = function(row)
        if awayFrom(row) then return row.title or '', 'ready' end
        return row.title or '', 'grey'
    end,
    press = function(row)
        if awayFrom(row) then return 'away', 'Go to ' .. tostring(row.placeName or row.title) end
        return 'skip', 'You are there: its quests show as you meet their givers'
    end})
A.kind('quest-share', {                                               -- QUEST-13d: the game's share, on his press
    label = function(row) return row.title or '', 'ready' end,
    press = function(row)
        if not (NS.Partner and NS.Partner.share) then return 'nothing', 'Partner mode is not loaded' end
        return NS.Partner.share(row)
    end})
A.kind('partner', {                                                   -- QUEST-13b: a note, never the button
    label = function(row) return row.title or '', 'grey' end,
    press = function(row) return 'shown', tostring(row.title) end})
A.kind('quest-giveup', {                                              -- QUEST-25a: his choice, after 2 fails
    label = function(row) return row.title or '', 'ready' end,
    press = function(row)
        local T = NS.QuestTalk
        if not (T and T.giveUp) then return 'nothing', 'Quest talk is not loaded' end
        return T.giveUp(row)
    end})
A.kind('quest-abandon', {                                             -- QUEST-15b
    label = function(row)
        local T = NS.QuestTalk
        if T and T.refusedAbandon and T.refusedAbandon(row) then return 'Abandon it in your quest log', 'ready' end
        return row.title or '', 'ready'
    end,
    press = function(row)
        local T = NS.QuestTalk
        if not (T and T.abandon) then return 'nothing', 'Abandoning is not loaded' end
        return T.abandon(row)
    end})
A.kind('dungeon-ready', {                                             -- QUEST-09: a note, never the button
    label = function(row) return row.title or '', 'grey' end,
    press = function() return 'nothing', 'Go when you like: the quests are in your log' end})
-- QUEST-07i: an object gives it (a barrel, a poster): it is clicked, not talked to
local function giverVerb(row)
    local st = row and row.steps and row.steps[1]
    return (st and st.giverObj) and 'Click ' or 'Talk to '
end
A.kind('quest-pickup', {                                              -- QUEST-07a
    label = function(row)
        if awayFrom(row) then return row.title or '', 'ready' end
        return giverVerb(row) .. tostring(row.placeName or 'them'), 'ready'
    end,
    press = function(row)
        if awayFrom(row) then return 'away', 'Go to ' .. tostring(row.placeName or row.title or 'the giver') end
        return 'nothing', giverVerb(row) .. tostring(row.placeName or 'them') .. ' to take it'
    end})
A.kind('quest-turnin', {
    label = function(row)
        if row.grey then return row.title or '', 'grey' end
        if awayFrom(row) then return row.title or '', 'ready' end
        return 'Talk to ' .. tostring(row.placeName or 'them'), 'ready'                -- QUEST-06g
    end,
    press = function(row)
        if row.grey then return 'nothing', tostring(row.grey) end
        if awayFrom(row) then return 'away', 'Go to ' .. tostring(row.placeName or row.title or 'the stop') end
        return 'nothing', 'Talk to ' .. tostring(row.placeName or 'them') .. ' to turn it in'
    end})

local function house(row) return row.kind == 'house-sell' or row.kind == 'house-buy' end

-- The run of this row's kind, said on the button while it goes ("Selling 3 of 12...").
function A.label(row)
    if not row then return '', 'grey' end
    -- AH-27/28: while the house's checks run, every button shows one greyed line and nothing presses
    if NS.House and NS.House.status then
        local ok, st = pcall(NS.House.status)
        if ok and st and st.open and (st.checking or 0) > 0 then return st.text or 'Checking prices at the house...', 'grey' end
    end
    -- 11-27: while his Replan builds (or a new level's plan), one greyed line (Game/LevelPlan.lua)
    if NS.LevelPlan and NS.LevelPlan.busyText then
        local ok, text = pcall(NS.LevelPlan.busyText)
        if ok and text then return text, 'grey' end
    end
    if house(row) then
        if NS.House and NS.House.label then return NS.House.label(row) end
        return row.title or '', 'grey'
    end
    if row.grey then return row.title or '', 'grey' end              -- UI-08
    local r = A.cur
    if r then
        if r.kind == row.kind and r.label then
            local ok, text = pcall(r.label, r)
            if ok and text then return text, 'busy' end
        end
        return row.title or '', 'busy'
    end
    local b = NS.Exec.busy
    if b and not b.waitingPress then return row.title or '', 'busy' end
    local h = A.kinds[row.kind]
    local blocked = A.counterBlocks(row)                                  -- UI-41
    if blocked then return blocked, 'grey' end
    if not (h and h.label) then return row.title or '', 'grey' end
    local ok, text, state = pcall(h.label, row)
    if not ok then return row.title or '', 'grey' end
    return text or row.title or '', state or 'ready'
end

-- UI-41: a bag item used while a counter is open goes into it instead: the vendor buys it, the bank
-- stores it, the mail attaches it, the house lists it (11-16: "Learn Blood Sausage" pressed with a
-- vendor open sold the recipe). Which counter is open, and what a use would do there; nil when none.
-- Each counter is asked of its own frame too: an event flag alone stayed "open" after the mailbox
-- went away (11-16: "Close the mailbox first" with no mailbox in sight). No frame: the flag stands.
local function frameShown(name)
    local f = _G[name]
    if type(f) ~= 'table' or not f.IsShown then return true end
    local ok, shown = pcall(f.IsShown, f)
    return not ok or shown and true or false
end
function A.counterOpen()
    if A.up('merchant') then return 'vendor', 'sell it' end
    if A.open.bank and frameShown('BankFrame') then return 'bank', 'put it in the bank' end
    if A.open.mail and frameShown('MailFrame') then return 'mailbox', 'attach it to a letter' end
    if NS.House and NS.House.open and frameShown('AuctionHouseFrame') then return 'auction house', 'put it up for sale' end
    return nil
end
-- The words when a row would use a bag item with a counter open, else nil.
function A.counterBlocks(row)
    local where, what = A.counterOpen()
    if not where then return nil end
    local h = row and A.kinds[row.kind]
    if not (h and h.secure) then return nil end
    local ok, attrs = pcall(h.secure, row)
    if not (ok and type(attrs) == 'table' and attrs.type == 'item') then return nil end
    return 'Close the ' .. where .. ' first: using it now would ' .. what
end

-- UI-08c (11-23, Idlewood: "open Small Barnacled Clam broke", 30 presses each aiming at nothing and nothing said why): a
-- read-out for the debug trace of why a row's press found nothing to aim at: the row's own grey, a counter open, and
-- what each of its planned slots holds now.
function A.whyNoAim(row)
    if not row then return 'no row' end
    local out = {}
    if row.grey then out[#out + 1] = 'greyed: ' .. tostring(row.grey) end
    if G.inCombat() then out[#out + 1] = 'in combat' end
    local where = A.counterOpen()
    if where then out[#out + 1] = 'the ' .. where .. ' counts as open' end
    local h = A.kinds[row.kind]
    if not (h and h.secure) then out[#out + 1] = 'its kind ' .. tostring(row.kind) .. ' aims at nothing' end
    for i, s in ipairs(row.steps or {}) do
        if i > 4 then out[#out + 1] = '...'; break end
        local _, place, bag, slot = A.parse(s.stack)
        if bag then
            local it = place == 'bags' and A.slot(bag, slot) or nil
            local what
            if place ~= 'bags' then what = 'in the ' .. tostring(place)
            elseif not it then what = 'empty'
            else
                what = (it.key == s.item and 'it' or ('another item ' .. tostring(it.key)))
                    .. (it.locked and ', locked' or '') .. (it.hasLoot == false and ', no loot' or '')
            end
            out[#out + 1] = string.format('%s:%s %s', tostring(bag), tostring(slot), what)
        end
    end
    return #out > 0 and table.concat(out, '; ') or 'every slot holds it, unlocked'
end

function A.secure(row)
    if not row or row.grey or G.inCombat() then return nil end       -- Q-SEC-13: no attributes in combat
    local h = A.kinds[row.kind]
    if not (h and h.secure) then return nil end
    local ok, attrs = pcall(h.secure, row)
    if ok and type(attrs) == 'table' and attrs.type == 'item' and A.counterOpen() then return nil end   -- UI-41
    return ok and attrs or nil
end

function A.press(row, secured)
    if not row then return 'nothing' end
    if not secured and NS.Sched and NS.Sched.hurry then NS.Sched.hurry() end              -- UI-52
    if house(row) then
        if NS.House and NS.House.press then return NS.House.press(row) end
        return 'nothing'
    end
    if row.grey then return 'grey', row.grey end                      -- UI-08: never the button's
    local blocked = A.counterBlocks(row)                              -- UI-41: never a use into a counter
    if blocked then return 'skip', blocked end
    local h = A.kinds[row.kind]
    if not (h and h.press) then return 'nothing' end
    -- An action waiting for its own press gives way to a press on another row.
    local b = NS.Exec.busy
    if b and b.waitingPress then
        local mine = false
        for _, name in ipairs(h.defs or {}) do if name == b.def.name then mine = true end end
        if not mine then NS.Exec.cancel('another press') end
    end
    if A.cur then
        local ok, text = pcall(A.cur.label or function() end, A.cur)
        return 'busy', ok and text or nil
    end
    A.pressingRow = row
    local ok, res, text = pcall(h.press, row, secured)
    A.pressingRow = nil
    if not ok then G.say('the button failed: ' .. tostring(res)); return 'nothing' end
    -- UI-08d: a single action started by this press gives up against this row too
    local busy = NS.Exec.busy
    if res == 'acting' and busy and not busy.row and not A.cur then busy.row = row end
    A.noteAnswer(row, res, text)
    return res, text
end

-- UI-08d (11-23, the whole-process review: "Collect your mail" with nothing the collect could take, "Nothing to repair",
-- a vendor that does not sell it, a piece the game will not put on, each staying the big button press after press;
-- UI-08: "a row whose press can do nothing now counts as greyed"): the game's "no" to a press greys that row in place
-- with the answer, kept in the town visit (CITY-08g), until the row's own steps change, more gold comes (for an answer
-- about gold), A.REFUSE_FOR passes, or the visit ends. A "no" is: nothing to do, the thing not in the bags or locked,
-- an action given up, the vendor he stands at not selling it. An instruction ("Open your X window", "Close the
-- vendor first", "Press the big button") is no "no". Kinds with their own record (the house's passes, a craft's
-- state, the field's poisons and food, a turn-in's "Talk to X") are left to it.
A.REFUSE_FOR = 600          -- seconds a refused row stays greyed at most (ours)
-- (11-24: "Leveling mode: crafting waits", "Log into Corwin Ashgrove" and the like, clicked, read "the game said no": a row
-- that only informs has nothing to refuse.)
A.NO_REFUSE = {['house-sell'] = true, ['house-buy'] = true, ['house-cancel'] = true, ['goto'] = true, craft = true,
    login = true, remind = true, ['next-city'] = true, farm = true, ['dungeon-ready'] = true, save = true,
    poison = true, ['poison-none'] = true, eat = true, ['eat-none'] = true, sleep = true, finder = true,
    ['farm-spot'] = true, runplan = true, spec = true, ['open-window'] = true, hearth = true, teleport = true, gather = true,
    partner = true}                                                      -- QUEST-13b
A.REFUSE_SKIP = {'not in your bags', 'locked', 'does not sell', 'sold out', 'not enough', 'nothing to', 'no repairs here',
    'back and forth'}
-- A row's steps, for a refusal to match: what they do (the kind, item, count, where to), never the bag and slot it
-- sits in (11-24, his Raider's Belt: the bank's "back and forth", the bags sorted as the bank closed, the slot moved,
-- the refusal lost and the arrow back at the bank five times: a sort changes no step).
local function sigOf(row)
    local t = {}
    for _, s in ipairs(row.steps or {}) do
        t[#t + 1] = table.concat({tostring(s.kind), tostring(s.item), tostring(s.count), tostring(s.to)}, ':')
    end
    table.sort(t)
    return table.concat(t, ';')
end
function A.refuse(row, why)
    if not (row and row.id) or A.NO_REFUSE[row.kind] then return end
    local w = tostring(why or '')
    if w == '' then w = 'the game said no' end
    local lw = w:lower()
    A.visit.refused = type(A.visit.refused) == 'table' and A.visit.refused or {}
    A.visit.refused[row.id] = {why = w, sig = sigOf(row), at = G.now(), money = A.money(),
        gold = (lw:find('gold', 1, true) or lw:find('afford', 1, true) or lw:find('cost', 1, true)) and true or nil,
        whole = lw:find('back and forth', 1, true) and true or nil}      -- UI-08f: the bank's guard holds for the visit
    if NS.Craft and NS.Craft.note then pcall(NS.Craft.note, 'refused', tostring(row.title) .. ': ' .. w) end
    local C = NS.Companion                                                -- greyed now, not at the next plan
    if C and C.markRefused then pcall(C.markRefused, NS.errands and NS.errands.rows); if C.refresh then pcall(C.refresh) end end
end
function A.refusal(row)
    if row and A.NO_REFUSE[row.kind] then return nil end
    local all = row and row.id and type(A.visit.refused) == 'table' and A.visit.refused or nil
    local r = all and all[row.id]
    if not r then return nil end
    if r.sig ~= sigOf(row) or (not r.whole and G.now() - (r.at or 0) > A.REFUSE_FOR) or (r.gold and A.money() > (r.money or 0)) then
        all[row.id] = nil
        return nil
    end
    return r.why
end
function A.noteAnswer(row, code, why)
    if not row or A.NO_REFUSE[row.kind] then return end
    if code == 'nothing' then return A.refuse(row, why) end
    if code == 'skip' then
        local lw = tostring(why or ''):lower()
        for _, p in ipairs(A.REFUSE_SKIP) do
            if lw:find(p, 1, true) then return A.refuse(row, why) end
        end
    end
end

function A.list(row)
    local h = row and A.kinds[row.kind]
    if not (h and h.list) then return {} end
    local ok, out = pcall(h.list, row)
    return ok and out or {}
end

-- The visit's first press on a vendor or mail row shows its popup, and acts on the next press
-- (SELL-09, SELL-10, MAIL-20).
function A.popupFirst(row)
    if A.shown[row.kind] or not (NS.Popups and NS.Popups.show) then return false end
    A.shown[row.kind] = true
    local ok, err = pcall(NS.Popups.show, row.kind, row)
    if not ok then G.say('the list failed: ' .. tostring(err)); return false end
    return true
end

---------------------------------------------------------------------------------------------------
-- A "Pick your spec" row opens Settings (the spec decides the weapon style, GEAR-08; OneForAll reads it otherwise).
A.kind('spec', {
    label = function(row) return row.title or 'Pick your spec', 'ready' end,
    press = function()
        if NS.SettingsPage and NS.SettingsPage.show then NS.SettingsPage.show(); return 'shown' end
        return 'nothing'
    end,
})
