-- ForeverSquire service: Mail (squire/spec/gold.md; ArthasForever2's MAIL rules and Q-MAIL quirks).
-- At the mailbox, one press takes everything waiting (the house's gold, what his other characters sent), a mail a step
-- from the last to the first (Q-MAIL-10), and every house sale is booked (Q-MAIL-17, 19). Never cash on delivery
-- (Q-MAIL-09). Away from it, "Collect your mail" points at the nearest mailbox while mail waits (MAIL-22, 23). Sending
-- between characters: what another character's stock asks by mail, recipes to whoever can learn them (MAIL-07), outgrown
-- supplies only when the stamp is worth it (FIGHT-41).
local _, FS = ...
local M = FS.module('Mail', {
    job = 'The mailbox: what waits is taken, the house\'s sales booked; mail between your characters.',
    saved = {version = 1, limit = 200000},
    logs = {sales = 500},
})
M.READ_AFTER = 0.3            -- Q-MAIL-14: the inbox read 0.3 s after it arrives
M.STEP = 0.6                  -- Q-MAIL-10: one mail a step, about 0.6 s apart
M.TRIES = 2                   -- Q-MAIL-12: a mail the game will not hand over is asked for twice, then left
M.MAIL_LAG = 180              -- Q-MAIL-11, MAIL-23: the inbox seen empty is believed over the flag for 3 minutes
M.FLAG_AFTER = 0.5            -- MAIL-23: the flag read a beat after UPDATE_PENDING_MAIL (ArthasForever2's)
M.FULL = 'Bags full: make room first'                  -- BAG-31a

local open, inbox, running, tries = false, {}, false, {}
-- BAG-31b (12-14, Sparkwright in Ironforge: "forced to get mail with n o bag space"; 7 takes refused "Inventory is full."
-- while the bags read a slot still free: a letter's stacks come one a server round trip, Q-MAIL-12a, and the next step
-- came before the bags were read again): a take the game refuses for room ends the taking of things until the bags are
-- read again; the gold still comes
local roomGone = false
local sending, letters, shownLetters = nil, {}, false
local inboxReadAt                                       -- BAG-31a: when the inbox was last read (wall clock)

local function money(c)
    local g, s, cc = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
    if g > 0 then return string.format('%dg %ds', g, s) end
    if s > 0 then return string.format('%ds %dc', s, cc) end
    return cc .. 'c'
end
local function nameOfItem(item) return tostring(FS.ask('Item data', 'name', FS.game.itemId(item)) or item) end
local function free() return FS.ask('Characters', 'free') or 0 end
-- Q-MAIL-18: a mail's signature, the same across visits. Q-MAIL-12a (11-29: "both tidwell and idlewood didn't fully
-- collect all the mail"): what it still holds is part of it, so a letter giving its stacks one a server round trip is
-- a new one at each step (never counted as one the game will not hand over), and two letters alike from one sender in
-- one minute keep their own tries (Idlewood's third letter took both tries of the second, which was then left).
local function sig(m)
    local inv = m.invoice
    local held = {}
    for _, a in ipairs(m.items or {}) do held[#held + 1] = tostring(a.id) .. 'x' .. tostring(a.count) end
    return table.concat({tostring(m.sender), tostring(m.subject), tostring(m.money), inv and inv.kind or '',
                         inv and tostring(inv.item) or '', tostring(math.floor((m.daysLeft or 0) * 1440 + 0.5)),
                         table.concat(held, ',')}, '|')
end
local function takeable(m) return m.cod == 0 and (m.money > 0 or #m.items > 0) and (tries[sig(m)] or 0) < M.TRIES end
-- Q-MAIL-13, BAG-31a: with the general bags full a mail's items wait; its gold is still taken. BAG-31b: nor after a
-- refusal for room, until the bags are read again.
local function room() return not roomGone and free() > 0 end
local function canTake(m) return takeable(m) and (#m.items == 0 or m.money > 0 or room()) end

-- Q-MAIL-17, 19: the house's final seller invoice is a sale (its temporary twin is not booked). AH-72 (12-04, the AH
-- audit: 60 sales booked twice, the same mail read at two minutes or over a /reload): each sale is booked once for good,
-- kept with the character until the mail would have expired: by what never changes while it waits (who sent it, the
-- subject, the invoice; never its gold, which is gone once taken: his saved file had 53 of 155 sales booked again at
-- nothing a few seconds after the paid one) and its expiry (the read's clock plus its days left: within 2 minutes at
-- every read). Sales alike in one read are each booked, each taking its own kept entry (the nearest expiry): Red Woolen
-- Bag x2 and Fine Leather Pants x5 were real sales read together.
M.BOOK_SLACK = 120            -- AH-72: seconds two reads of one mail may put its expiry apart (ours)
local function bookKey(m)
    local inv = m.invoice
    return table.concat({tostring(m.sender), tostring(m.subject), tostring(inv.item), tostring(inv.count),
                         tostring(inv.bid), tostring(inv.buyout), tostring(inv.deposit), tostring(inv.cut)}, '|')
end
local function bookedSaved()
    local s = M:charSaved()
    if type(s.booked) ~= 'table' then s.booked = {} end
    return s.booked
end
-- What expired an hour ago is let go.
function M.pruneBooked()
    local all = bookedSaved()
    local t = FS.game.time()
    for k, list in pairs(all) do
        local keep = {}
        for _, e in ipairs(type(list) == 'table' and list or {}) do
            if type(e) == 'table' and (tonumber(e.exp) or 0) > t - 3600 then keep[#keep + 1] = e end
        end
        all[k] = #keep > 0 and keep or nil
    end
end
local function book(list)
    local all, t, used = bookedSaved(), FS.game.time(), {}
    for _, m in ipairs(list) do
        local inv = m.invoice
        if inv and inv.kind == 'seller' then
            local key = bookKey(m)
            local exp = t + (tonumber(m.daysLeft) or 0) * 86400
            local kept = all[key] or {}
            used[key] = used[key] or {}
            local best, gap
            for i, e in ipairs(kept) do
                local d = math.abs((tonumber(e.exp) or 0) - exp)
                if not used[key][i] and d <= M.BOOK_SLACK and (not gap or d < gap) then best, gap = i, d end
            end
            if best then
                used[key][best] = true
            else
                kept[#kept + 1] = {exp = math.floor(exp + 0.5), at = t}
                all[key] = kept
                used[key][#kept] = true
                local gross = inv.bid > 0 and inv.bid or inv.buyout
                local e = {ev = 'sold', name = inv.item, count = inv.count, gross = gross, net = m.money, fee = inv.cut,
                           deposit = inv.deposit, sender = m.sender, at = t, char = FS.game.me()}
                M:log('sales', e)
                M:announce('sale', e)
            end
        end
    end
end

-- BAG-33d (12-10, Brightwell's potions bought by hand went unbinned: he took their letters by hand): every "Auction won"
-- letter the mailbox shows is told once an opening, however it is taken after; Bags keeps the ones the addon did not buy
local wonTold = {}
local function tellWon(list)
    for i, m in ipairs(list) do
        local won = (m.invoice and m.invoice.kind == 'buyer')
            or (FS.game.isHouseSender(m.sender) and FS.game.houseMailKind(m.subject) == 'won')
        if won then
            for _, a in ipairs(m.items or {}) do
                local k = FS.game.inboxItemKey(i, a.slot) or tostring(a.id)
                if not wonTold[k] then wonTold[k] = true; M:announce('won', k) end
            end
        end
    end
end
function M.read()
    if not (open and FS.game.mailShown()) then return end
    local list, shown, total = FS.game.inbox()
    inbox = list
    inboxReadAt = FS.game.time()
    M.pruneBooked()
    book(list)                                                               -- AH-72
    tellWon(list)                                                            -- BAG-33d
    -- Q-MAIL-11, MAIL-23: the inbox seen whole with nothing to take is believed over the game's flag for 3 minutes
    local any = false
    for _, m in ipairs(list) do if takeable(m) then any = true end end
    if not any and (not total or (shown or 0) >= total) then M:charSaved().emptyAt = FS.game.time() end
    M.show(shown, total)
end

function M.show(shown, total)
    if not open then M:drop('mail'); M.away(); return end
    local n, gold, items, blocked = 0, 0, 0, 0
    for _, m in ipairs(inbox) do
        if canTake(m) then n, gold, items = n + 1, gold + m.money, items + #m.items
        elseif takeable(m) then blocked = blocked + 1 end
    end
    if n == 0 then
        -- BAG-31a: what waits for bag room stays on the list, greyed; the letters can still go (they free room)
        if blocked > 0 then
            M:need('mail', {words = 'Mail: ' .. blocked .. (blocked == 1 and ' letter waits' or ' letters wait') .. ' for bag room',
                            urgency = 'now', wait = M.FULL, why = 'Your bags are full: the mail\'s things wait (BAG-31a)'})
        else
            M:drop('mail')
        end
        local L = running and {} or M.plan()
        if shownLetters then M:announce('shown', L) end                          -- MAIL-20: the window follows the plan
        if #L == 0 then
            if shownLetters and next(M.skipped()) then                          -- MAIL-20a: kept back, greyed in place
                M:need('send', {words = 'Mail: everything kept back', urgency = 'now', wait = 'kept back this visit',
                                why = 'You took every stack out of the mail for this town visit; a click on it in the mail list puts it back (MAIL-20a)'})
            else
                M:drop('send')
            end
            return
        end
        local lines = {}
        for _, l in ipairs(L) do
            local names = {}
            for _, p in ipairs(l.parts) do names[#names + 1] = p.count .. ' ' .. nameOfItem(p.item) end
            if l.money then names[#names + 1] = money(l.money) end
            lines[#lines + 1] = 'To ' .. tostring(l.name) .. ': ' .. table.concat(names, ', ')
        end
        if #L == 1 and #L[1].parts == 0 and L[1].money then                  -- MAIL-24: a gold mail says how much
            M:need('send', {words = 'Mail: send ' .. money(L[1].money) .. ' to ' .. tostring(L[1].name), urgency = 'now',
                            why = table.concat(lines, '\n') .. '\nThe stamp: 30c', wait = sending and 'sending' or nil})
            shownLetters = true
            return
        end
        local word = shownLetters and ('Mail: send ' .. #L .. (#L == 1 and ' letter' or ' letters'))
            or ('Mail: ' .. #L .. (#L == 1 and ' letter' or ' letters') .. ' to send')
        M:need('send', {words = word, urgency = 'now', why = table.concat(lines, '\n'),
                        wait = sending and 'sending, one at a time' or nil})
        return
    end
    M:drop('send')
    local parts = {}
    if gold > 0 then parts[#parts + 1] = money(gold) end
    if items > 0 then parts[#parts + 1] = items .. (items == 1 and ' item' or ' items') end
    local why = {}
    if shown and total and shown < total then why[#why + 1] = 'More waits than the mailbox shows at once' end
    if blocked > 0 or (items > 0 and not room()) then why[#why + 1] = 'Your bags are full: the items wait, the gold is taken (BAG-31a)' end
    M:need('mail', {words = 'Mail: take ' .. n .. (n == 1 and ' letter' or ' letters') .. ' (' .. table.concat(parts, ', ') .. ')',
                    urgency = 'now', why = #why > 0 and table.concat(why, '\n') or nil,
                    fillsBags = (items > 0 and room()) or nil,                              -- BAG-09a
                    wait = running and 'taking them, one a step' or nil})
end

-- One mail a step, last to first, the inbox read again each step (Q-MAIL-10); attachments only while the general bags
-- have room (Q-MAIL-13), the gold always.
local function step()
    if not (open and FS.game.mailShown()) then running = false; return end
    local list = FS.game.inbox()
    inbox = list
    for i = #list, 1, -1 do
        local m = list[i]
        if canTake(m) then
            local k = sig(m)
            tries[k] = (tries[k] or 0) + 1
            book({m})                                                        -- AH-72: booked already at its read
            local own = FS.ask('Characters', 'all') or {}
            local fromOwn = false
            for _, c in pairs(own) do if c.name and c.name == m.sender then fromOwn = true end end
            M:announce('taking', (m.invoice and m.invoice.kind == 'seller') and 'sale' or (fromOwn and 'own' or 'other'))
            local goldOnly = #m.items > 0 and not room()                    -- BAG-31a, 31b: its gold alone
            if m.invoice and m.invoice.kind == 'buyer' and not goldOnly then   -- BAG-33: an auction won; Bags bins his own
                for _, a in ipairs(m.items or {}) do M:announce('won', tostring(a.id)) end
            end
            FS.game.takeMail(i, goldOnly)
            M:after(M.STEP, step, 'mail')
            return
        end
    end
    running = false
    M.show()
end
function M.collect()
    if running or not open then return end                  -- MAIL-22: away from a mailbox the row only points the way
    running = true
    M.show()
    step()
end

------------------------------------------------------------------------------------------------------ sending
-- MAIL-01..03, 06, 08, 12, 27, 30: another character's stock that comes by mail, short after what it holds and what is
-- already on its way, sent from this character's spare bag stacks (never bound, never what its own needs keep). Whole
-- stacks only for now; a part of one waits (MAIL-14). A vendor's unlimited goods are never mailed: each buys its own
-- (MAIL-06), but for trickle-down, whose own stamp check decides (FIGHT-41).
M.SEND_WAIT = 10              -- Q-MAIL-06: a send nobody answers is let go after this many seconds
M.REPLAN = 0.4                -- Q-MAIL-08
-- MAIL-07: a recipe's subclass names its profession (Q-ITEM-24: recipes are class 9); bind on pickup and quest items
-- (Enum.ItemBind 1 and 4, Q-MAIL-03) never go.
M.RECIPE_CLASS = 9
M.RECIPE_PROF = {[1] = 'Leatherworking', [2] = 'Tailoring', [3] = 'Engineering', [4] = 'Blacksmithing',
    [5] = 'Cooking', [6] = 'Alchemy', [7] = 'First Aid', [8] = 'Enchanting', [9] = 'Fishing', [10] = 'Jewelcrafting'}
M.NEVER_BINDS = {[1] = true, [4] = true}

local function transit()
    local s = M:saved()
    s.transit = s.transit or {}
    return s.transit
end
local function onTheWay(to, item)
    local n = 0
    for _, t in ipairs(transit()[to] or {}) do if tostring(t.item) == tostring(item) then n = n + t.count end end
    return n
end
local function vendorSells(item)
    local v = FS.ask('World', 'vendorsOf', FS.game.itemId(item))
    return v ~= nil and #v > 0
end
local function nameOf(key)
    local c = FS.ask('Characters', 'char', key)
    return (c and c.name) or tostring(key):match('^(.-)%-') or key         -- Forever's mail goes to "First Last" (Q-OTHER-02)
end
-- MONEY-13d: gold already on its way to a character (ours and the job board's letters, not yet collected).
local function moneyOnTheWay(to)
    local n = 0
    for _, t in ipairs(transit()[to] or {}) do n = n + (tonumber(t.money) or 0) end
    for _, t in ipairs(FS.ask('Job board', 'transit', to) or {}) do n = n + (tonumber(t.money) or 0) end
    for _, t in ipairs(FS.ask('Tailoring', 'transit', to) or {}) do n = n + (tonumber(t.money) or 0) end   -- MONEY-13e
    return n
end
-- FARM-58 (11-29: "mailed to whoever needs it by whatever standard we use whether its training, regents, gear, saving
-- money for mounts, whatever"): farming on the switch's Leveling side, the gold above what he keeps for himself goes to
-- whoever is short (Gold's `shortOf`, less what is on its way), the lowest level first; a stamp's worth stays back for
-- each letter. {[key] = {give, all}}.
M.GOLD_MIN = 10000            -- MAIL-26, FARM-58: a letter of gold alone carries 1g or more, or all it is short (ours)
function M.goldFor(chars, me, myName, myside)
    if FS.ask('Director', 'mode') ~= 'Farming' or FS.ask('Director', 'goal') ~= 'Leveling' then return {} end
    local spare = FS.ask('Gold', 'spareForOthers') or 0
    if spare <= 0 then return {} end
    local list = {}
    for key, c in pairs(chars or {}) do
        if key ~= me and nameOf(key) ~= myName and not c.resting and c.side == myside then
            local short = (FS.ask('Gold', 'shortOf', key) or 0) - moneyOnTheWay(key)
            if short > 0 then list[#list + 1] = {key = key, short = short, level = tonumber(c.level) or 0} end
        end
    end
    table.sort(list, function(a, b) if a.level ~= b.level then return a.level < b.level end return a.key < b.key end)
    local out = {}
    for _, e in ipairs(list) do
        spare = spare - FS.game.STAMP
        if spare <= 0 then break end
        local give = math.min(e.short, spare)
        out[e.key] = {give = give, all = give >= e.short}
        spare = spare - give
    end
    return out
end

-- FIGHT-41 (11-16: "calculate if its cheaper to to just sell them or send them"; ArthasForever2's FIGHT-41 mailable): an
-- outgrown stack goes only when what the receiver would pay for it (a vendor's price, else the house's usual) beats what
-- the stack sells for plus the stamp; otherwise it is sold and the receiver buys its own.
function M.worthSending(item, n)
    local id = FS.game.itemId(item)
    local vp = id and FS.ask('World', 'vendorPrice', tostring(id))
    local unit = (vp and vp.unit) or FS.ask('House prices', 'usual', tostring(item))
    if not unit or unit <= 0 then return false end                            -- it would not buy it: sold
    local sale = FS.ask('House prices', 'worth', tostring(item), n) or 0
    return unit * n > sale + FS.game.STAMP
end

-- MAIL-07, MAIL-11 (ArthasForever2's M.knows): whether a character knows a recipe, from its profession window's read:
-- true, false, or nil when that window was never read (never a send on a doubt).
function M.knows(char, prof, r, id, teaches)
    local book = FS.ask('Professions', 'book', prof, char)
    if type(book) ~= 'table' then return nil end
    if r and r.s and type(book[r.s]) == 'table' then return book[r.s].learned and true or false end
    for k, e in pairs(book) do
        if type(k) == 'number' and type(e) == 'table' and ((e.recipe and tostring(e.recipe) == tostring(id))
                or (e.name and teaches ~= '' and e.name == teaches)) then
            return e.learned and true or false
        end
    end
    return false
end
-- MAIL-07 (11-11: "why aren't we sending patterns, recipes, etc, to the crafters that can learn it?"; ArthasForever2's
-- M.recipeHome): who a spare recipe goes to: the profession's leveler when one is set (MAIL-11), else the character with
-- the profession that does not know it, the highest rank first (on a tie the key). Never a Resting character (MAIL-30),
-- never the other side, never bound (MAIL-08). MAIL-07a (11-16, Blood Sausage at 4s: "why not send this to my cook
-- instead right?"): one a vendor also sells still goes while the stamp is cheaper than the vendor's price. Its key, the
-- profession and what it teaches, or nothing.
function M.recipeHome(item)
    local id = FS.game.itemId(item)
    local it = id and FS.ask('Item data', 'item', id)
    if not it or it.classId ~= M.RECIPE_CLASS or M.NEVER_BINDS[it.bind or 0] then return nil end
    local r = FS.ask('Recipe data', 'taughtBy', id)
    local prof = (r and r.prof) or M.RECIPE_PROF[it.subclassId or -1]
    if not prof then return nil end
    local vp = FS.ask('World', 'vendorPrice', tostring(id))
    if vp and (vp.unit or 0) <= FS.game.STAMP then return nil end           -- MAIL-06, 07a
    local teaches = (tostring(it.name or ''):gsub('^[^:]+:%s*', ''))
    local all = FS.ask('Characters', 'all') or {}
    local myside = (FS.ask('Characters', 'me') or {}).side
    local lead = FS.ask('Craft routes', 'leveler', prof)
    local cands = {}
    if lead then cands = {lead} else for k in pairs(all) do cands[#cands + 1] = k end end
    table.sort(cands)
    local best, bestRank
    for _, c in ipairs(cands) do
        local ch = all[c]
        local rank = FS.ask('Professions', 'skill', prof, c)
        if ch and not ch.resting and ch.side == myside and rank and rank > 0 and M.knows(c, prof, r, id, teaches) == false then
            if not bestRank or rank > bestRank then best, bestRank = c, rank end
        end
    end
    return best, prof, teaches
end
-- SELL-04a (12-04, the AH audit: "recipes no character can use go to the house"): whether a character of his could still
-- use a recipe: one on his side, not resting, with its profession, that does not know it (or whose profession window
-- was never read: never a sale on a doubt). False only when none can; nothing for what is no recipe or names no
-- profession (the crafters keep it then, SELL-04).
function M.canLearn(item)
    local id = FS.game.itemId(item)
    local it = id and FS.ask('Item data', 'item', id)
    if not it or it.classId ~= M.RECIPE_CLASS then return nil end
    local r = FS.ask('Recipe data', 'taughtBy', id)
    local prof = (r and r.prof) or M.RECIPE_PROF[it.subclassId or -1]
    if not prof then return nil end
    local teaches = (tostring(it.name or ''):gsub('^[^:]+:%s*', ''))
    local myside = (FS.ask('Characters', 'me') or {}).side
    for c, ch in pairs(FS.ask('Characters', 'all') or {}) do
        local rank = FS.ask('Professions', 'skill', prof, c)
        if type(ch) == 'table' and not ch.resting and ch.side == myside and rank and rank > 0
                and M.knows(c, prof, r, id, teaches) ~= true then
            return true
        end
    end
    return false
end
-- The recipes in this character's bags that go to another (MAIL-07): {[bag:slot] = {to, prof, teaches}}.
local function recipeSends(me)
    local out = {}
    for bag, c in pairs(FS.ask('Characters', 'bags') or {}) do
        for slot, e in pairs(type(c) == 'table' and c.items or {}) do
            if not e.bound then
                local to, prof, teaches = M.recipeHome(e.item)
                if to and to ~= me then out[bag .. ':' .. slot] = {to = to, prof = prof, teaches = teaches, item = e.item} end
            end
        end
    end
    return out
end

-- BANK-13 (11-13), MAIL-29a: what this character's own claims keep in the bank (the routes' materials, PROF-64; a supply
-- to use soon, FIGHT-42) stays its own: the bags' stacks of it are kept as far as the bank does not hold it already.
local function bankKeeps(me)
    local out = {}
    local claims = (FS.ask('Bags', 'lists', me) or {}).claims or {}  -- 11-29: Bags' own pass, not every module again
    for _, name in ipairs(FS.answering('claims')) do
        for _, c in ipairs(claims[name] or {}) do
            if c.where == 'bank' then
                local k = tostring(c.item)
                out[k] = (out[k] or 0) + (c.count or math.huge)
            end
        end
    end
    return out
end

-- MAIL-20, MAIL-20a (11-29: "what happened to the mail send window for each mail we mail out to different
-- characters?"): what he took out of the mail stays out for the town visit (CITY-08g), by item; a second click puts it back.
function M.skipped()
    local s = M:charSaved()
    local v = FS.ask('Errands', 'visit')
    local key = v and v.key or 'none'
    if not s.skip or s.skip.visit ~= key then s.skip = {visit = key, items = {}} end
    return s.skip.items
end
function M.toggleSkip(item)
    local k = tostring(item)
    local sk = M.skipped()
    if sk[k] then sk[k] = nil else sk[k] = true end
    M:announce('skip', k, sk[k] == true)
end

-- MAIL-32 (11-30: "at this level its too expensive to be mailing s*** all the time, only full stacks until like level
-- 15"): under level 15 a stack goes only when it is full (one that stacks to 1 is full; a size not known: it stays)
M.FULL_UNTIL = 15
function M.stackGoes(st)
    if ((FS.ask('Characters', 'me') or {}).level or 1) >= M.FULL_UNTIL then return true end
    local it = FS.ask('Item data', 'item', FS.game.itemId(st.item))
    local size = it and tonumber(it.stack)
    return size ~= nil and (st.count or 1) >= size
end
-- UI-65 (11-30 later: "when it finally does send it stays up what it just did for a while"): a stack just sent is out of
-- the plan at once, while the bag read catches up (M.SENT_HOLD seconds at most)
M.SENT_HOLD = 15
local justSent = {}
local function wasSent(bag, slot, item)
    local t = justSent[tostring(bag) .. ':' .. tostring(slot) .. ':' .. tostring(item)]
    return t ~= nil and FS.game.now() - t < M.SENT_HOLD
end
-- OTHER-18c (12-09, "why is he not sending his gear and scrolls to the characters that need them": the app plans the
-- other characters' wants (OTHER-18a) with no game client, so a piece's stats (MAIL-09) and a Forever scroll's name
-- (BAG-37) were unknown to it and its lists never asked for either): what the others want of what this character holds
-- is asked here, at the letters, from the game's own answers; the rest of their lists stay the app's.
M.LIVE = {Gear = 'liveStock', Library = 'stock'}
function M.plan()
    local me = FS.game.me()
    local skip = M.skipped()
    local mine = FS.ask('Bags', 'wants', me) or {}
    local banked = bankKeeps(me)
    local stacks = {}
    for bag, c in pairs(FS.ask('Characters', 'bags') or {}) do
        for slot, e in pairs(type(c) == 'table' and c.items or {}) do
            if not e.bound and not wasSent(bag, slot, e.item) then
                stacks[#stacks + 1] = {bag = bag, slot = slot, item = e.item, count = e.count or 1}
            end
        end
    end
    table.sort(stacks, function(a, b) return a.count > b.count end)
    local spare = {}
    for _, st in ipairs(stacks) do
        local idKey = tostring(FS.game.itemId(st.item))
        if skip[tostring(st.item)] or skip[idKey] then st.skipped = true end
        if not spare[st.item] then
            local w = mine[st.item] or mine[idKey]
            local keep = w and (w.bags == 'all' and math.huge or (w.bags or 0)) or 0
            if w and w.mail and keep ~= math.huge then keep = math.max(0, keep - w.mail) end   -- FARM-55: held to be mailed
            if w and (w.never.mail or w.any) then keep = math.huge end
            local bk = banked[st.item] or banked[idKey]
            if bk then keep = keep + math.max(0, bk - (FS.ask('Characters', 'count', st.item, 'bank') or 0)) end   -- BANK-13
            spare[st.item] = {keep = keep, list = {}}
        end
        local sp = spare[st.item]
        if st.skipped then                                               -- MAIL-20a: taken out this visit
        elseif sp.keep >= st.count then sp.keep = sp.keep - st.count else sp.list[#sp.list + 1] = st end
    end
    local recipes = recipeSends(me)
    local myside = (FS.ask('Characters', 'me') or {}).side
    local out = {}
    local myName = nameOf(me)
    local gold = M.goldFor(FS.ask('Characters', 'all') or {}, me, myName, myside)        -- FARM-58
    for key, c in pairs(FS.ask('Characters', 'all') or {}) do
        -- 11-28 (OTHER-15): never a letter to his own name, whatever realm a record is filed under
        if key ~= me and nameOf(key) ~= myName and not c.resting and c.side == myside then
            local parts = {}
            local stock = (FS.ask('Bags', 'lists', key) or {}).stock or {}
            for _, name in ipairs(FS.answering('stock')) do
                local list = stock[name] or {}
                if M.LIVE[name] then                                                                 -- OTHER-18c
                    local kept = {}
                    for _, st in ipairs(list) do if name ~= 'Library' and not st.from then kept[#kept + 1] = st end end
                    for _, st in ipairs(FS.ask(name, M.LIVE[name], key) or {}) do kept[#kept + 1] = st end
                    list = kept
                end
                for _, st in ipairs(list) do
                    local viaMail = false
                    for _, w in ipairs(st.get or {}) do if w == 'mail' then viaMail = true end end
                    if viaMail and (st.trickle or not vendorSells(st.item)) then
                        local held = (FS.ask('Characters', 'count', st.item, nil, key) or 0) + onTheWay(key, st.item)
                        local short = (st.bags or 0) + (st.bank or 0) - held
                        local sp = spare[tostring(st.item)]
                        for _, s2 in ipairs(sp and sp.list or {}) do
                            if short <= 0 then break end
                            if s2.count <= short and not s2.taken and (not st.trickle or M.worthSending(s2.item, s2.count))
                                    and M.stackGoes(s2) then                                                  -- MAIL-32
                                s2.taken = true
                                short = short - s2.count
                                parts[#parts + 1] = {bag = s2.bag, slot = s2.slot, item = s2.item, count = s2.count, why = st.why}
                            end
                        end
                    end
                end
            end
            -- MAIL-07, MAIL-03: a recipe for whoever can learn it fills a need, so it goes whatever its sale value
            for _, st in ipairs(stacks) do
                local r = recipes[st.bag .. ':' .. st.slot]
                local sp = spare[st.item]
                if r and r.to == key and sp then
                    for _, s2 in ipairs(sp.list) do
                        if s2.bag == st.bag and s2.slot == st.slot and not s2.taken then
                            s2.taken = true
                            parts[#parts + 1] = {bag = s2.bag, slot = s2.slot, item = s2.item, count = s2.count,
                                                 why = string.format('%s can learn %s (%s, MAIL-07)', tostring(c.name or key), r.teaches, r.prof)}
                        end
                    end
                end
            end
            -- BAG-37d: a letter to the mage going anyway takes this character's scrolls along (no stamp of their own)
            if #parts > 0 then
                local taken = {}
                for _, p in ipairs(parts) do taken[p.bag .. ':' .. p.slot] = true end
                for _, r in ipairs(FS.ask('Library', 'rideAlong', key) or {}) do
                    if not taken[r.bag .. ':' .. r.slot] and not skip[tostring(r.item)] then
                        taken[r.bag .. ':' .. r.slot] = true
                        parts[#parts + 1] = {bag = r.bag, slot = r.slot, item = r.item, count = r.count, why = r.why}
                    end
                end
            end
            local max = FS.game.maxAttachments()
            -- FARM-58: the gold rides on the first letter to it; alone, 1g or more or all it is short (MAIL-26)
            local g = gold[key]
            local give = g and (#parts > 0 or g.give >= M.GOLD_MIN or g.all) and g.give or nil
            for i = 1, #parts, max do
                local L = {to = key, name = nameOf(key), parts = {}}
                for j = i, math.min(i + max - 1, #parts) do L.parts[#L.parts + 1] = parts[j] end
                if i == 1 and give then L.money = give end
                out[#out + 1] = L
            end
            if #parts == 0 and give then out[#out + 1] = {to = key, name = nameOf(key), parts = {}, money = give} end
        end
    end
    table.sort(out, function(a, b) return a.to < b.to end)
    letters = out
    return out
end

local sentCount = 0                -- UI-65: letters sent this mailbox visit
local function sendNext()
    if not (open and FS.game.mailShown()) then sending = nil; return end          -- Q-MAIL-07
    local L = M.plan()[1]
    if not L then sending = nil; M.show(); return end
    for _, p in ipairs(L.parts) do                                               -- MAIL-15: still where the plan saw it
        local s = FS.game.slotItem(p.bag, p.slot)
        if not s or s.item ~= p.item or s.count ~= p.count or s.locked then
            sending = nil
            M:after(M.REPLAN, sendNext, 'mail')
            return
        end
    end
    if FS.game.money() < FS.game.STAMP * math.max(1, #L.parts) + (L.money or 0) then
        FS.game.say('Not enough gold for the stamps to mail ' .. tostring(L.name) .. '.')
        sending = nil
        return
    end
    local subject = 'From ' .. tostring((FS.ask('Characters', 'me') or {}).name or 'your character')
    if not FS.game.sendLetter(L.name, subject, L.parts, L.money) then
        FS.game.say('A stack would not attach for ' .. tostring(L.name) .. ': the letter waits.')
        sending = nil
        return
    end
    sending = {letter = L, at = FS.game.now()}
    local seq = sending
    M:after(M.SEND_WAIT, function() if sending == seq then sending = nil; FS.game.clearLetter(); M.show() end end, 'send wait')
end

M:listen('MAIL_SEND_SUCCESS', function()
    local s = sending
    if not s then return end
    sending = nil
    local t = transit()
    t[s.letter.to] = t[s.letter.to] or {}
    for _, p in ipairs(s.letter.parts) do                                        -- MAIL-27: the receiver's at once
        table.insert(t[s.letter.to], {item = p.item, count = p.count, at = FS.game.time(), from = FS.game.me()})
    end
    if s.letter.money then
        table.insert(t[s.letter.to], {money = s.letter.money, at = FS.game.time(), from = FS.game.me()})
    end
    local what = {}
    if #s.letter.parts > 0 then what[#what + 1] = #s.letter.parts .. (#s.letter.parts == 1 and ' stack' or ' stacks') end
    if s.letter.money then what[#what + 1] = money(s.letter.money) end
    FS.game.say('Sent ' .. table.concat(what, ' and ') .. ' to ' .. tostring(s.letter.name) .. '.')
    -- UI-65: what went is off the list and the row at once; the window shows it go, and closes once all are sent
    for _, p in ipairs(s.letter.parts) do
        justSent[tostring(p.bag) .. ':' .. tostring(p.slot) .. ':' .. tostring(p.item)] = FS.game.now()
    end
    sentCount = sentCount + 1
    M:announce('sent', s.letter)
    if #M.plan() == 0 then M:announce('allSent', sentCount) end
    M.show()
    M:after(M.REPLAN, sendNext, 'mail')
end)
M:listen('MAIL_FAILED', function() if sending then sending = nil; FS.game.clearLetter(); M.show() end end)

------------------------------------------------------------------------------------------------ away from the box
-- MAIL-23 (Q-MAIL-11, Q-MAIL-15, Q-MAIL-21; ArthasForever2's MAIL-23 rule and R.mailFlag): "Collect your mail" while
-- mail waits for the character being played: what his characters sent and the house sold him (on its way, counted his at
-- once), what the last inbox read left in it, and the game's new-mail flag; for 3 minutes after the inbox was seen with
-- nothing to take, the inbox is believed over the flag. MAIL-23a (11-27: "yes if its just money coming in - if i can wear
-- an upgrade go get it if its sitting in the mail"): out of a city (a town with a bank, or a capital, PROF-01a) what simply
-- waits (the flag, gold) is no stop; what a plan collects (an item bought or sent for it) and an upgrade to wear still
-- are. BAG-31a: with the bags full the items wait, greyed; gold alone is still collected. MAIL-22: the row points at the
-- nearest mailbox and sends nothing.
local flagAgain = false
local function nearestMailbox()
    local side = FS.game.side()
    local best, bestYd
    for _, p in ipairs(FS.ask('World', 'places', 'mailbox') or {}) do
        if p.map and (not p.side or p.side == 'AH' or tostring(p.side):find(side, 1, true)) then
            local yd = FS.ask('Travel', 'yards', p)
            if yd and (not bestYd or yd < bestYd) then best, bestYd = p, yd end
        end
    end
    return best and {map = best.map, x = best.x, y = best.y, name = 'Mailbox'} or nil
end
function M.waiting()
    local me = FS.game.me()
    local w = {names = {}, gold = 0, items = 0, plan = false, upgrade = nil, flag = false, from = nil}
    local seen = {}
    local function item(it, n)
        local name = nameOfItem(it)
        w.items = w.items + (n or 1)
        if not seen[name] then seen[name] = true; w.names[#w.names + 1] = name end
        if not w.upgrade then
            local g = FS.ask('Gear', 'rewardGain', tostring(it))
            if g and g > 0 then w.upgrade = name end
        end
    end
    for _, t in ipairs(me and transit()[me] or {}) do
        if t.item then item(t.item, t.count); w.plan = true
        elseif (t.money or 0) > 0 then w.gold = w.gold + t.money end
    end
    for _, t in ipairs(FS.ask('Bought', 'onTheWay') or {}) do
        if t.item then item(t.item, t.count); w.plan = true end
    end
    for _, m in ipairs(inbox) do
        if takeable(m) then
            w.gold = w.gold + (m.money or 0)
            for _, a in ipairs(m.items) do item(tostring(a.id), a.count) end
        end
    end
    local s = M:charSaved() or {}
    local quiet = s.emptyAt and FS.game.time() - s.emptyAt < M.MAIL_LAG
    if FS.game.hasNewMail() then
        if quiet then
            if not flagAgain then                                                -- read again once the 3 minutes are up
                flagAgain = true
                M:after(M.MAIL_LAG - (FS.game.time() - s.emptyAt) + 1, function() flagAgain = false; M.away() end, 'mail flag')
            end
        else
            w.flag = true
            local from = FS.game.latestSenders()
            if #from > 0 then w.from = table.concat(from, ', ') end
        end
    end
    return w
end
-- FARM-55: farming, in a town, the letters to the crafters are a stop at the nearest mailbox (sent there in one press)
local lettersShown                     -- UI-65: the row as last worked out, so walking up to the box only rewords it
local function lettersNeed(e)
    local d = FS.ask('Travel', 'yards', e.place)
    local at = d and d <= M.AT_BOX
    e.at = at and true or false
    M:need('letters', {words = (at and 'Open the mailbox: ' or '') .. 'Mail ' .. e.n .. ' things to ' .. table.concat(e.names, ', '),
                       urgency = 'soon', place = e.place,
                       why = table.concat(e.lines, '\n') .. '\nTheir crafts use them: crafters first, then the house (FARM-55)'
                           .. (at and '\nRight-click the mailbox: one press then sends every letter.' or '')})
end
function M.lettersAway()
    local mode = FS.ask('Director', 'mode')
    if open or not (mode == 'Farming' or mode == 'Leveling') or FS.ask('Travel', 'inTown') ~= true then   -- FARM-55a
        lettersShown = nil
        M:drop('letters')
        return
    end
    local L = M.plan()
    local names, lines, n, seen = {}, {}, 0, {}
    for _, l in ipairs(L) do
        if #l.parts > 0 then
            local who = tostring(l.name)
            if not seen[who] then seen[who] = true; names[#names + 1] = who end
            local what = {}
            for _, p in ipairs(l.parts) do n = n + p.count; what[#what + 1] = p.count .. ' ' .. nameOfItem(p.item) end
            lines[#lines + 1] = 'To ' .. tostring(l.name) .. ': ' .. table.concat(what, ', ')
        end
    end
    local place = n > 0 and nearestMailbox() or nil
    if not place then lettersShown = nil; M:drop('letters'); return end
    -- UI-65 (11-30 later: "the 2nd todo button for mailing doesn't do anything when i click it, i have to spam it"): at the
    -- mailbox the row says to open it (the game lets no addon open one); a press says so too
    lettersShown = {n = n, names = names, lines = lines, place = place}
    lettersNeed(lettersShown)
end
-- UI-65: the row says "Open the mailbox" once he stands at it, as he walks up (the letters are not planned again for it)
M:listen('Travel.moved', function()
    local e = lettersShown
    if open or not e then return end
    local d = FS.ask('Travel', 'yards', e.place)
    if (d ~= nil and d <= M.AT_BOX) ~= e.at then lettersNeed(e) end
end)

function M.away()
    if open then return end
    M.lettersAway()
    if not FS.game.me() then M:drop('mail'); return end
    local w = M.waiting()
    if #w.names == 0 and w.gold <= 0 and not w.flag then M:drop('mail'); return end
    local city = FS.ask('Professions', 'inCity') == true
    if not city and not (w.plan or w.upgrade) then M:drop('mail'); return end        -- MAIL-23a: the next city
    local place = nearestMailbox()
    if not place then M:drop('mail'); return end
    local why
    if not city then
        why = w.upgrade and ('An upgrade to wear waits in your mailbox: ' .. w.upgrade)
            or ('Bought or sent for your plans and waiting in your mailbox: ' .. table.concat(w.names, ', '))
    elseif #w.names > 0 or w.gold > 0 then
        local what = {}
        if #w.names > 0 then
            what[1] = #w.names <= 3 and table.concat(w.names, ', ') or (w.names[1] .. ', ' .. w.names[2] .. ' and ' .. (#w.names - 2) .. ' more')
        end
        if w.gold > 0 then what[#what + 1] = money(w.gold) end
        why = 'Waiting in your mailbox: ' .. table.concat(what, ', ')
    else
        why = 'New mail waits in your mailbox' .. (w.from and (' (from ' .. w.from .. ')') or '')
    end
    local wait
    if w.items > 0 and free() <= 0 then
        if w.gold > 0 and city then why = why .. '\nYour bags are full: the items wait, the gold is collected (BAG-31a)'
        else wait = M.FULL end
    end
    M:need('mail', {words = 'Collect your mail', urgency = 'soon', place = place, why = why .. ' (MAIL-23)', wait = wait,
                    fillsBags = (w.items > 0 and free() > 0) or nil})                       -- BAG-09a
end

-- BAG-31a: the general bag slots what waits in the mail and on its way takes when collected (whole stacks; an unknown
-- stack size counts one slot). A house buy made before the last inbox read is in that read already.
local function slotsFor(item, n)
    local it = FS.ask('Item data', 'item', FS.game.itemId(item))
    local size = it and tonumber(it.stack)
    if not size or size < 1 then return 1 end
    return math.max(1, math.ceil(math.max(0, n or 1) / size))
end
function M.waitingSlots()
    local me = FS.game.me()
    local n = 0
    for _, t in ipairs(me and transit()[me] or {}) do if t.item then n = n + slotsFor(t.item, t.count) end end
    for _, t in ipairs(FS.ask('Bought', 'onTheWay') or {}) do
        if t.item and not (inboxReadAt and (t.at or 0) <= inboxReadAt) then n = n + slotsFor(t.item, t.count) end
    end
    for _, m in ipairs(inbox) do
        if takeable(m) then for _, a in ipairs(m.items) do n = n + slotsFor(tostring(a.id), a.count) end end
    end
    return n
end

M:listen('MAIL_SHOW', function()
    open, tries, shownLetters = true, {}, false
    wonTold = {}                                                             -- BAG-33d: told once an opening
    -- 12-01 ("getting stuck mailing, the last mail gets stuck": "Mail 1 things to Corwin Idlewood" stayed after "Sent 1
    -- stack to Corwin Idlewood"): the walk's row ends at the open mailbox, where the send row takes over (FARM-55, MAIL-20);
    -- the mailbox closed, it is worked out anew
    lettersShown = nil
    M:drop('letters')
    transit()[FS.game.me()] = nil                       -- Q-MAIL-15: what was on its way here is in this inbox now
    FS.game.watchMailFrame()
    M:after(M.READ_AFTER, M.read, 'inbox')
end)
M:listen('MAIL_INBOX_UPDATE', function() if open then M:after(M.READ_AFTER, M.read, 'inbox') end end)
local function closed()
    open, running, sending = false, false, nil
    sentCount = 0
    M:drop('mail'); M:drop('send')
    M:announce('closed')
    M.away()
end
M:listen('Mail panel.skip', function(item) M.toggleSkip(item); M.show() end)
M:listen('Director.mode', function() if not open then M.away() end end)
M:listen('MAIL_CLOSED', closed)
M:listen('Game.mailHidden', closed)                         -- Q-MAIL-07b
M:listen('UPDATE_PENDING_MAIL', function() M:after(M.FLAG_AFTER, M.away, 'mail flag') end)          -- MAIL-23
for _, e in ipairs({'Core.ready', 'Bought.changed', 'Travel.town', 'Characters.bags', 'Bags.wants'}) do
    M:listen(e, function()
        if e == 'Characters.bags' and roomGone then                                  -- BAG-31b: the bags read again
            roomGone = false
            if open then M.show() end
        end
        if not open then M.away() end
    end)
end
-- BAG-31b: the game's "Inventory is full." at the open mailbox (our take or his own): the things wait for a fresh read
M:listen('UI_ERROR_MESSAGE', function(a, b)
    local text = type(b) == 'string' and b or a
    if open and text == FS.game.invFullText() and not roomGone then
        roomGone = true
        M.show()
    end
end)
-- 11-29: a character's wants worked out anew in the background (another's first, or after a change): at the open
-- mailbox the letters are planned again
local replanQueued = false
M:listen('Bags.wants', function()
    if not open or running or replanQueued then return end
    replanQueued = true
    M:task(function() replanQueued = false; if open and not running then M.read() end; return nil end, {label = 'replan'})
end)
-- Q-MAIL-12: a unique item already held: that mail stays first; after two asks it is left, and said.
M:listen('UI_ERROR_MESSAGE', function(_, msg)
    if msg == FS.game.cantCarryText() and open then FS.game.say('A mail holds something you cannot carry more of: it waits in the mailbox.') end
end)
M.AT_BOX = 15                       -- yd: standing at the mailbox (ours)
M:listen('Director.pressed', function(owner, key)
    if owner ~= 'Mail' then return end
    if key == 'letters' and not open then
        FS.game.say('Right-click the mailbox to open it: then one press sends every letter.')   -- UI-65
        return
    end
    if key == 'mail' then M.collect()
    elseif key == 'send' then
        if not shownLetters then shownLetters = true; M.show()                  -- MAIL-20: the letters first
        elseif not sending then sendNext() end
    end
end)

-- MAIL-07: a recipe that goes to another character rides in the bags for the letter (a claim of none: Mail sends what
-- nothing keeps), never banked or sold on the way.
M:answer('claims', function(key)
    local me = FS.game.me()
    if key and key ~= me then return {} end
    local out, seen = {}, {}
    for _, r in pairs(recipeSends(me)) do
        if not seen[r.item] then
            seen[r.item] = true
            out[#out + 1] = {item = r.item, count = 0, where = 'bags', never = {'bank', 'sell'},
                             why = string.format('For %s: %s can learn it (%s, MAIL-07)', nameOf(r.to), r.teaches, r.prof)}
        end
    end
    return out
end)
M:answer('inbox', function() return inbox end)
M:answer('isSkipped', function(item)
    local sk = M.skipped()
    return sk[tostring(item)] == true or sk[tostring(FS.game.itemId(item) or '')] == true
end)
M:answer('letters', function() return M.plan() end)
-- The letters as last planned (at the mailbox), never planned again for the asking: the item tooltip's "Mail to" (UI-33,
-- UI-35) reads it on every hover, and a plan asks every module's stock for every character (~15 ms on his data).
M:answer('planned', function() return letters end)
M:answer('transit', function(key) return transit()[key] end)
M:answer('waiting', function() return M.waiting() end)
M:answer('waitingSlots', function() return M.waitingSlots() end)
-- BAG-09a: the bags are tight: no free general slot, or the mail holds more than they take (BAG-28a's words)
M:answer('bagsTight', function()
    local f = free()
    return f <= 0 or M.waitingSlots() > f
end)
M:answer('recipeHome', function(item) return M.recipeHome(item) end)
M:answer('canLearn', function(item) return M.canLearn(item) end)               -- SELL-04a
M:answer('sales', function() return M.section and M.section.logs and M.section.logs.sales end)
M:answer('debug', function()
    local s = M:charSaved() or {}
    return {open = open, mails = #inbox, running = running, emptyAt = s.emptyAt, waitingSlots = M.waitingSlots()}
end)
