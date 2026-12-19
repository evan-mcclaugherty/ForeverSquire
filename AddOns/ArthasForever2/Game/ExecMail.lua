-- ExecMail: at an open mailbox. One press collects every mail, the last first (MAIL-16); one press
-- sends a row's letters, up to 12 stacks each, one letter at a time (MAIL-13). What is sent counts as the
-- receiver's at once, and leaves that list once it is in the receiver's inbox or taken (MAIL-27, Q-MAIL-15).
local _, NS = ...
local G, U, A = NS.Game, NS.U, NS.Act
local M = {}
NS.ExecMail = M

M.TAKE_GAP = 0.6       -- Q-MAIL-10
M.SEND_GAP = 0.4       -- Q-MAIL-08: the next letter a moment after the last one's success
M.SEND_WAIT = 10       -- Q-MAIL-06: a send nobody answers is let go
M.STAMP = 30           -- Q-MAIL-01, MAIL-04: a stamp for each attachment slot filled; a gold-only mail one
M.SETTLE = 120         -- Q-MAIL-15
M.HOUSE_SETTLE = 15    -- Q-MAIL-21: a buy's mail is there at once; a few seconds for the server (ours)
M.TRIES = 2            -- MAIL-17, Q-MAIL-12: a mail the game will not give is asked for twice, then left

local function errorText(a, b) return type(b) == 'string' and b or (type(a) == 'string' and a or 'error') end

-- One inbox mail by its header (Q-MAIL-20); its signature leaves out the days left (they tick).
function M.header(i)
    local _, _, sender, subject, money, cod, days, att = G.call('GetInboxHeaderInfo', i)
    if sender == nil and subject == nil and money == nil then return nil end
    money, cod, att = money or 0, cod or 0, att or 0
    return {i = i, sender = sender, subject = subject, money = money, cod = cod, days = days, att = att,
        sig = table.concat({tostring(sender), tostring(subject), tostring(money), tostring(att)}, '|')}
end
-- FIGHT-35a: a mail of nothing but a totem already carried: the game gives no second (a banked totem
-- comes back as "Lost Item" from Steamwheedle Lost and Found and waits out its days).
function M.onlyCarriedTotems(i, att)
    local T = NS.Lib and NS.Lib.TOTEMS
    if not T or (att or 0) <= 0 then return false end
    local seen = 0
    for a = 1, (ATTACHMENTS_MAX_RECEIVE or 16) do
        local _, id = G.call('GetInboxItem', i, a)
        if id then
            if not T[tonumber(id) or 0] or A.count(tostring(id)) < 1 then return false end
            seen = seen + 1
        end
    end
    return seen > 0
end

-- Never cash on delivery (Q-MAIL-09); only what has gold or things in it; never a mail the game will
-- not hand over (FIGHT-35a), unless it carries gold too.
local function takeable(m)
    if m == nil or m.cod > 0 or (m.money <= 0 and m.att <= 0) then return false end
    if m.money <= 0 and M.onlyCarriedTotems(m.i, m.att) then return false end
    return true
end

local function attachments(i)
    local out = {}
    for a = 1, (ATTACHMENTS_MAX_RECEIVE or 16) do
        local _, id, _, count = G.call('GetInboxItem', i, a)
        if id then
            out[#out + 1] = {item = U.itemKey(G.call('GetInboxItemLink', i, a)) or tostring(id), count = count or 1}
        end
    end
    return out
end

-- MAIL-18: a sale's invoice goes in the ledger as it is taken. Only the final one carries the gold; its
-- temporary twin has none and is never taken (Q-MAIL-19).
local function invoiceOf(m)
    local kind, name, _, bid, buyout, deposit, fee, _, _, _, count = G.call('GetInboxInvoiceInfo', m.i)
    if kind == 'seller' then
        return {ev = 'sold', name = name, gross = ((bid or 0) > 0 and bid) or buyout or 0, deposit = deposit,
            fee = fee, count = count, net = m.money, sender = m.sender}
    end
end
local function invoice(m)
    local e = invoiceOf(m)
    if e then A.ledger(e) end
end

-- How many mails wait to be taken now.
function M.waiting()
    if not A.up('mail') then return 0 end
    local n = 0
    for i = 1, (G.call('GetInboxNumItems') or 0) do if takeable(M.header(i)) then n = n + 1 end end
    return n
end

---------------------------------------------------------------------------------------------------
-- Collecting: one mail a step, from the last to the first, the inbox read again each step (Q-MAIL-10).
A.define{name = 'mail-take', window = 'mail', events = {'MAIL_INBOX_UPDATE', 'BAG_UPDATE_DELAYED', 'UI_ERROR_MESSAGE'},
    poll = 'MAIL_INBOX_UPDATE', timeout = 3, retries = M.TRIES - 1,
    check = function(s)
        if not A.up('mail') then return false, A.CLOSED.mail end
        local m = M.header(s.i)
        if not m or m.sig ~= s.sig then return false, 'moved' end
        return true
    end,
    act = function(s)
        s.items = s.moneyOnly and {} or attachments(s.i)
        invoice(s)
        G.call('GetInboxText', s.i)                      -- opened first, so the new-mail flag clears (Q-MAIL-11)
        if s.att > 0 and not s.moneyOnly then G.call('AutoLootMailItem', s.i) else G.call('TakeInboxMoney', s.i) end
    end,
    confirm = function(s, event, a, b)
        if event == 'UI_ERROR_MESSAGE' then return false, errorText(a, b) end
        local m = M.header(s.i)
        if not m or m.sig ~= s.sig then return true end
    end,
    after = function(s, result)
        if result == 'done' then
            -- 11-19 (Ashgrove: "even with empty bags its stopping short collecting mail"): returned auctions of one
            -- item are alike to the signature, so a taken mail gives its tries back for the next of its kind
            if A.cur and A.cur.tries then A.cur.tries[s.sig] = 0 end
            local me = A.me()
            for _, it in ipairs(s.items or {}) do A.transitTake(me, it.item, it.count, s.sender) end
            if s.money > 0 then A.transitTake(me, nil, s.money, s.sender) end
        elseif result == 'gave up' and A.cur and A.cur.left then
            A.cur.left[s.sig] = true
        end
    end,
    say = function(s, why)
        return string.format('Left in the mailbox: %s from %s (the game would not give it: %s).',
            tostring(s.subject or 'a mail'), tostring(s.sender or '?'), tostring(why))
    end,
}

-- MAIL-16a (11-20: "i happened to hit the 'Open All' button at the mailbox and it was super super fast.. why aren't we
-- just using that same button when i hit open mail on the todo?"): the game's own Open All takes the mail. What each mail
-- holds (and a sale's invoice, MAIL-18) is read first; each mail gone from the inbox when it is done is booked as taken
-- (MAIL-27); a mail it leaves is collected one by one after it (MAIL-16). Its own pace; done when its button is back,
-- nothing it was given is left, or the game says the bags are full.
M.OPEN_ALL_WAIT = 30
M.OPEN_ALL_QUIET = 3     -- seconds of an unchanged inbox, its button not busy, that end it (ours)
function M.openAllButton()
    local b = rawget(_G, 'OpenAllMail')
    if type(b) ~= 'table' or type(b.Click) ~= 'function' then return nil end
    local okV, vis = pcall(b.IsVisible, b)
    if not (okV and vis) then return nil end
    local okE, en = pcall(b.IsEnabled, b)
    if okE and en == false then return nil end
    return b
end
local function inboxSigs()
    local out = {}
    for i = 1, (G.call('GetInboxNumItems') or 0) do
        local m = M.header(i)
        if m then out[m.sig] = (out[m.sig] or 0) + 1 end
    end
    return out
end
local function openAllLeft(s)
    local now, n = inboxSigs(), 0
    for _, m in ipairs(s.before or {}) do
        if (now[m.sig] or 0) > 0 then now[m.sig] = now[m.sig] - 1; n = n + 1 end
    end
    return n
end
A.define{name = 'mail-openall', window = 'mail', events = {'MAIL_INBOX_UPDATE', 'BAG_UPDATE_DELAYED', 'UI_ERROR_MESSAGE'},
    poll = 'MAIL_INBOX_UPDATE', timeout = M.OPEN_ALL_WAIT, retries = 0,
    check = function()
        if not A.up('mail') then return false, A.CLOSED.mail end
        if not M.openAllButton() then return false, 'no Open All button' end
        return true
    end,
    act = function(s)
        s.before = {}
        for i = 1, (G.call('GetInboxNumItems') or 0) do
            local m = M.header(i)
            if takeable(m) then
                m.items = attachments(i)
                m.invoice = invoiceOf(m)
                s.before[#s.before + 1] = m
            end
        end
        s.clickAt = A.clock()
        local b = M.openAllButton()
        if b then pcall(b.Click, b) end
    end,
    confirm = function(s, event)
        if event == 'UI_ERROR_MESSAGE' then return true end                  -- the bags are full: what is left waits
        local b = rawget(_G, 'OpenAllMail')
        local ok, en = false, nil
        if type(b) == 'table' and type(b.IsEnabled) == 'function' then ok, en = pcall(b.IsEnabled, b) end
        if ok and en == false then s.opening = true; return nil end          -- still opening
        local left = openAllLeft(s)
        if left == 0 or (s.opening and ok and en) then return true end
        if left ~= s.lastLeft then s.lastLeft, s.changedAt = left, A.clock() end
        if A.clock() - (s.changedAt or s.clickAt or 0) >= M.OPEN_ALL_QUIET then return true end   -- it left these
    end,
    after = function(s)
        local now, me, n = inboxSigs(), A.me(), 0
        for _, m in ipairs(s.before or {}) do
            if (now[m.sig] or 0) > 0 then
                now[m.sig] = now[m.sig] - 1
            else
                n = n + 1
                if m.invoice then A.ledger(m.invoice) end
                for _, it in ipairs(m.items or {}) do A.transitTake(me, it.item, it.count, m.sender) end
                if m.money > 0 then A.transitTake(me, nil, m.money, m.sender) end
            end
        end
        s.taken = n
    end,
    say = function(_, why) return 'Open All stopped (' .. tostring(why) .. '); the rest one by one.' end,
}

local function collectNext(r)
    if not r.openAllTried then
        r.openAllTried = true
        if M.openAllButton() and M.waiting() > 0 then return {name = 'mail-openall', step = {}} end
    end
    for i = (G.call('GetInboxNumItems') or 0), 1, -1 do
        local m = M.header(i)
        if takeable(m) and not r.left[m.sig] and (r.tries[m.sig] or 0) < M.TRIES + 1 then
            -- Q-MAIL-13, BAG-31: attachments need a free ordinary bag slot; the gold is taken anyway.
            local full = m.att > 0 and A.freeCount() == 0
            if full then r.full = true end
            if not full or m.money > 0 then
                r.tries[m.sig] = (r.tries[m.sig] or 0) + 1
                m.moneyOnly = full or nil
                return {name = 'mail-take', step = m}
            end
        end
    end
end

local function collected(r)
    local n = 0
    for _, j in ipairs(r.jobs) do
        if j.name == 'mail-openall' then n = n + ((j.step and j.step.taken) or 0)      -- MAIL-16a
        elseif j.result == 'done' then n = n + 1 end
    end
    G.call('CheckInbox')                                 -- the client asks again and its flag follows (Q-MAIL-11)
    M.collected = true
    if r.full then A.say('Bags are full; collecting stopped.') end
    if n > 0 then A.say('Collected ' .. n .. ' mail' .. (n == 1 and '' or 's') .. '.') end
end

function M.collect()
    return A.start{kind = 'mail-collect', window = 'mail', gen = collectNext, tries = {}, left = {},
        gap = M.TAKE_GAP, done = collected, label = function() return 'Collecting your mail...' end}
end

A.kind('mail-collect', {defs = {'mail-take'},
    label = function(row) return row.title, 'ready' end,
    press = function()
        if not A.up('mail') then return 'away', 'Go to a mailbox' end            -- MAIL-22
        if M.waiting() == 0 then return 'nothing', 'No mail to collect' end
        return M.collect()
    end,
})

---------------------------------------------------------------------------------------------------
-- Sending.
local function address(char)
    local id = NS.store and NS.store:get('identity', char)
    return (id and id.name) or NS.Planner.short(char)       -- Forever's mail goes to "First Last" (Q-OTHER-02)
end

-- A row's letters: its stacks in the bags not taken out this visit (MAIL-20), up to 12 a letter
-- (MAIL-13, Q-MAIL-02); the row's gold rides on the first (MAIL-25).
function M.letters(row)
    local max = ATTACHMENTS_MAX_SEND or 12
    local out, cur, gold, to = {}, nil, 0, nil
    for _, s in ipairs(row.steps or {}) do
        to = to or s.to
        if (s.money or 0) > 0 and not s.stack then
            gold = gold + s.money
        else
            local _, place, bag, slot = A.parse(s.stack)
            if place == 'bags' and not NS.Visit.isSkipped('mail', s.item) then
                if not cur or #cur.parts >= max then cur = {to = s.to, parts = {}}; out[#out + 1] = cur end
                cur.parts[#cur.parts + 1] = {stack = s.stack, item = s.item, name = s.name, count = s.count, bag = bag, slot = slot}
            end
        end
    end
    if gold > 0 then
        if not out[1] then out[1] = {to = to, parts = {}} end
        out[1].money = gold
    end
    for _, L in ipairs(out) do L.name = address(L.to) end
    return out
end

local function subject(L)
    local first = L.parts[1]
    if not first then return 'Gold' end
    return tostring(first.name) .. (#L.parts > 1 and (' +' .. (#L.parts - 1)) or '')
end

A.define{name = 'mail-send', window = 'mail', events = {'MAIL_SEND_SUCCESS', 'MAIL_FAILED', 'BAG_UPDATE_DELAYED'},
    poll = 'BAG_UPDATE_DELAYED', timeout = M.SEND_WAIT, retries = 0,
    check = function(L)
        if not A.up('mail') then return false, A.CLOSED.mail end                 -- Q-MAIL-07
        local ready = {}
        for _, p in ipairs(L.parts) do
            local bag, slot = A.fromSplit(p)
            if not bag then
                if not p.told then                                                -- MAIL-14: the part waits
                    p.told = true
                    A.say(p.count .. ' ' .. tostring(p.name) .. ' wait: ' .. (p.from.why == 'no empty slot'
                        and 'no empty bag slot to split them off' or 'they could not be split off') .. '.')
                end
            else
                local it = A.slot(bag, slot)
                -- MAIL-15, Q-BAG-07: each stack still where the plan saw it, else the mail is planned again
                if not it or it.key ~= p.item or it.locked or it.count ~= p.count then return false, 'your bags changed' end
                if it.bound then                                                  -- MAIL-08, Q-MAIL-03
                    if not p.told then p.told = true; A.say(tostring(p.name) .. ' is bound to you: it cannot be mailed.') end
                else
                    p.bag, p.slot, p.from = bag, slot, nil
                    ready[#ready + 1] = p
                end
            end
        end
        if #ready == 0 and (L.money or 0) <= 0 then return false, 'nothing to send' end
        local cost = M.STAMP * math.max(1, #ready) + (L.money or 0)
        if A.money() < cost then
            A.say('Not enough gold to mail ' .. tostring(L.name) .. ': ' .. U.money(cost) .. ' needed.')
            return false, 'not enough gold for the stamps'
        end
        L.ready, L.failed = ready, nil
        return true
    end,
    act = function(L)
        G.call('ClearCursor')
        for i, p in ipairs(L.ready) do
            G.call('C_Container.PickupContainerItem', p.bag, p.slot)
            G.call('ClickSendMailItemButton', i)
            if A.cursor() then                                                    -- Q-BAG-11: it did not attach
                G.call('ClearCursor')
                G.call('ClearSendMail')
                L.failed = 'could not attach ' .. tostring(p.name)
                return
            end
        end
        if (L.money or 0) > 0 then G.call('SetSendMailMoney', L.money) end
        G.call('SetSendMailCOD', 0)                                               -- never cash on delivery (Q-MAIL-09)
        -- MAIL-04, Q-MAIL-01: the stamps as the open mailbox prices them, when it gives a price.
        local price = tonumber((G.call('GetSendMailPrice'))) or 0                -- one value (a second is tonumber's base)
        if price > 0 and A.money() < price + (L.money or 0) then
            G.call('ClearSendMail')
            L.failed = 'not enough gold for the stamps'
            return
        end
        G.call('SendMail', L.name, subject(L), '')
    end,
    confirm = function(L, event)
        if L.failed then return false, L.failed end
        if event == 'MAIL_SEND_SUCCESS' then return true end
        if event == 'MAIL_FAILED' then return false, 'the mail failed' end
    end,
    -- MAIL-27, Q-MAIL-08: what went counts as the receiver's at the success, gold too.
    after = function(L, result)
        if result ~= 'done' then
            if result == 'gave up' then G.call('ClearSendMail') end              -- what was attached goes back
            return
        end
        local me, entries = A.me(), {}
        for _, p in ipairs(L.ready) do entries[#entries + 1] = {item = p.item, count = p.count, from = me, how = 'mail'} end
        if (L.money or 0) > 0 then entries[#entries + 1] = {money = L.money, from = me, how = 'mail'} end
        A.transitAdd(L.to, entries)
        local n = #L.ready
        A.say('Sent ' .. (n > 0 and (n .. ' stack' .. (n == 1 and '' or 's')) or '')
            .. ((L.money or 0) > 0 and ((n > 0 and ' and ' or '') .. U.money(L.money)) or '') .. ' to ' .. tostring(L.name) .. '.')
    end,
    say = function(L, why) return 'The mail to ' .. tostring(L.name) .. ' was not sent (' .. why .. ').' end,
}

-- Parts of a stack are split into a slot of their own first (MAIL-14, Q-MAIL-04), then each letter goes.
local function sendJobs(row)
    local jobs = {}
    for _, L in ipairs(M.letters(row)) do
        for _, p in ipairs(L.parts) do
            local it = A.slot(p.bag, p.slot)
            if it and it.key == p.item and it.count > p.count then
                local sp = {item = p.item, name = p.name, count = p.count, bag = p.bag, slot = p.slot, window = 'mail'}
                jobs[#jobs + 1] = {name = 'split', step = sp}
                p.from = sp
            end
        end
        jobs[#jobs + 1] = {name = 'mail-send', step = L}
    end
    return jobs
end

-- MAIL-20a: every stack of a row taken out this visit, and no gold on it: the row greys in place and
-- the button goes on to the next (UI-08); a press shows the list again to put one back.
function M.allSkipped(row)
    local any = false
    for _, s in ipairs(row and row.steps or {}) do
        if (s.money or 0) > 0 and not s.stack then return false end
        if s.item then
            if not NS.Visit.isSkipped('mail', s.item) then return false end
            any = true
        end
    end
    return any
end
M.KEPT = 'Kept back this visit'

-- MAIL-19a (11-20, Sparkwright at the Ironforge mailbox: "mail is not sending"; its three things were still in the bank,
-- "2. Take 3 from the bank" the stop before it, and the open mailbox gave the mail row the button): a letter with things
-- still in the bank waits, its press saying so, until the bank stop has taken them out (one letter, one stamp); its
-- press can do nothing now, so the button goes on (UI-08).
M.IN_BANK = 'Take it from the bank first'
function M.inBank(row)
    for _, s in ipairs(row and row.steps or {}) do
        if s.stack and s.item and not NS.Visit.isSkipped('mail', s.item) then
            local _, place = A.parse(s.stack)
            if place and place ~= 'bags' then return true end
        end
    end
    return false
end

A.kind('mail-send', {defs = {'mail-send', 'split', 'mail-take'},
    label = function(row)
        if M.allSkipped(row) then return M.KEPT .. ': press to see the list', 'grey' end   -- MAIL-20a
        if M.inBank(row) then return M.IN_BANK, 'grey' end                                -- MAIL-19a
        if not A.up('mail') then return row.title, 'ready' end
        if not M.collected and M.waiting() > 0 then return 'Collect your mail first', 'ready' end
        return row.title, 'ready'
    end,
    -- MAIL-20a: the companion greys the row in place with this word, the undo in its tooltip
    skipped = function(row) return M.allSkipped(row) and 'kept back' or nil end,
    press = function(row)
        if M.allSkipped(row) then                                                 -- MAIL-20a: put one back
            if A.up('mail') and NS.Popups and NS.Popups.show and pcall(NS.Popups.show, row.kind, row) then
                return 'shown', M.KEPT .. ': click a stack to put it back'
            end
            return 'skip', M.KEPT .. ': at a mailbox, press it to put a stack back'
        end
        if M.inBank(row) then                                                     -- MAIL-19a
            return 'skip', M.IN_BANK .. ': the bank stop takes it out, then it goes in one letter'
        end
        if not A.up('mail') then return 'away', 'Go to a mailbox' end            -- MAIL-22
        if not M.collected and M.waiting() > 0 then return M.collect() end       -- MAIL-19: collect before send
        if A.popupFirst(row) then return 'shown' end                              -- MAIL-20
        local jobs = sendJobs(row)
        if #jobs == 0 then return 'nothing', 'Nothing to send' end
        return A.start{kind = 'mail-send', window = 'mail', jobs = jobs, gap = M.SEND_GAP, ready = A.settled,
            label = function() return 'Sending...' end}
    end,
    -- MAIL-20: who, each stack, the gold: every letter of the visit, not only the pressed row's (11-16:
    -- with two receivers the first popup showed only the first, and the second went without a list).
    list = function(row)
        local rows, seen = {row}, {[row.id or row] = true}
        for _, r in ipairs(NS.errands and NS.errands.rows or {}) do
            if r.kind == 'mail-send' and not r.grey and not seen[r.id or r] then
                seen[r.id or r] = true
                rows[#rows + 1] = r
            end
        end
        local out = {}
        for _, r in ipairs(rows) do
            for _, s in ipairs(r.steps or {}) do
                if (s.money or 0) > 0 and not s.stack then
                    out[#out + 1] = {to = s.to, money = s.money}
                else
                    out[#out + 1] = {stack = s.stack, item = s.item, name = s.name, count = s.count, to = s.to,
                        skipped = NS.Visit.isSkipped('mail', s.item) or nil}
                end
            end
        end
        return out
    end,
})

---------------------------------------------------------------------------------------------------
-- The inbox read whole (shown >= total, Q-MAIL-14): what was sent here and now sits in the inbox is
-- counted there, and what was sent over 120 s ago and is missing was taken (Q-MAIL-15).
function M.settle()
    if not A.up('mail') or not NS.store then return end
    local shown, total = G.call('GetInboxNumItems')
    shown = shown or 0
    if total and shown < total then return end
    local me = A.me()
    local list = NS.store:get('transit', me)
    if not list or #list == 0 then return end
    local items, gold = {}, {}
    for i = 1, shown do
        local m = M.header(i)
        if m and m.cod <= 0 then
            for _, it in ipairs(attachments(i)) do items[#items + 1] = {item = it.item, count = it.count, sender = m.sender} end
            if m.money > 0 then gold[#gold + 1] = {money = m.money, sender = m.sender} end
        end
    end
    local now, keep = G.now(), {}
    for _, e in ipairs(list) do
        local inBox = false
        if e.item then
            -- one buy may come as several mails (11-16: 68 Linen Cloth as 8 + 20 + 20 + 20): their sum counts
            local need, avail = e.count or 0, 0
            for _, it in ipairs(items) do
                if it.item == e.item and A.fromMatches(e, it.sender) then avail = avail + it.count end
            end
            if avail >= need and need > 0 then
                inBox = true
                for _, it in ipairs(items) do
                    if need > 0 and it.item == e.item and A.fromMatches(e, it.sender) then
                        local k = math.min(need, it.count); it.count = it.count - k; need = need - k
                    end
                end
            end
        elseif e.money then
            for _, g in ipairs(gold) do
                if not inBox and g.money >= e.money and A.fromMatches(e, g.sender) then inBox, g.money = true, g.money - e.money end
            end
        end
        -- a buy from the house is in the mailbox at once (Q-MAIL-21): not in it now, it was taken (the
        -- game's Open All, 11-16); another character's mail is given its two minutes (Q-MAIL-15)
        local house = e.from == 'house' or e.how == 'bought'
        local grace = house and M.HOUSE_SETTLE or M.SETTLE
        if not inBox and now - (e.at or now) <= grace then keep[#keep + 1] = e end
    end
    if #keep ~= #list then NS.store:set('transit', me, keep) end
end

local settling = false
A.on('MAIL_INBOX_UPDATE', function()
    if settling or not A.up('mail') then return end
    settling = true
    A.later(0.3, function() settling = false; M.settle() end)
end)
table.insert(A.onOpen.mail, function() M.collected = false end)
