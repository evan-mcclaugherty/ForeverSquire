-- ForeverSquire service: Relisting (squire/spec/gold.md, "Selling at the house"; ArthasForever2's Game/House.lua and
-- Rules/House.lua stuck listings: AH-26 with AH-15's limits, never loosened unasked; Q-AH-27, Q-SEC-01..03). A listing
-- sells once buyers have bought everything priced under it; with more cheaper stock ahead than sells in the time it has
-- left, it comes back unsold, its deposit lost either way (Q-AH-03). Our own auctions are read when the house opens;
-- each one past its first 6 h is searched live behind any press (AH-41); one the house's check finds stuck is a "Cancel"
-- row once nothing else waits to sell, cancelled only inside his press (Q-SEC-01). It comes back by mail and the next
-- visit relists it at the price that clears in 8 h (Selling's price rule reads the record this leaves).
local _, FS = ...
local R = FS.module('Relisting', {
    job = 'Our listings stuck behind cheaper ones: cancelled on his press, to be relisted at a price that sells.',
    saved = {version = 1, limit = 20000},
})
-- AH-26 (ArthasForever2's rules.stuck; ours where RULES.md does not name them)
R.CLEAR = 8                   -- relisted at the highest price that clears in 8 h
R.GRACE = 6                   -- not in its first 6 h (its first ask is a premium on purpose)
R.DEPOSIT = 0.20              -- not when the deposit is over 20% of its worth (11-17: "Up to 20%")
R.AGAIN = 24                  -- never twice in 24 h
R.CHASE = 0.15                -- never more than 15% under the first price
R.CANCELS = 2                 -- never after 2 cancels in a row
R.MARGIN, R.MARGIN_DEAR, R.DEAR = 1.25, 1.5, 0.01   -- stuck: more ahead than sells in its time left x 1.25 (x 1.5 dear)
R.CHECKS = 10                 -- our listings searched a visit, the most worth first (ours)
R.CANCEL_WAIT = 8             -- a cancel unanswered for 8 s is let go (ours, as a post's AH-21)
R.OWNED_WAIT = 1              -- Q-SEC-02: a block during the own-auctions ask, or this soon after it, is that ask's
R.ERROR_SPAN = 3              -- Q-AH-23
R.SHOW_DELAY = 1              -- the house is read a beat after it opens
R.HOURS = {[1] = 2, [2] = 8, [3] = 24}
R.REUSE = 15 * 60             -- AH-30
R.DAY = 24 * 3600

local open = false
local owned                   -- Q-AH-27: our auctions here {at (session clock), stamp, list = {{auction, key, qty, buyout, status, left}}}
local left, cancelled, queued = {}, {}, {}      -- this visit: listings he left to run, cancelled, searched
local cancelling              -- the cancel in flight
local askedAt, asking = nil, false

local function now() return FS.game.now() end
local function stamp() return FS.game.time() end
local function say(t) FS.game.say(t) end
local function money(c) return FS.ask('House prices', 'money', c) or tostring(c) end
local function nameOf(item) return FS.ask('Item data', 'name', FS.game.itemId(item)) or tostring(item) end
local function up(v) return math.ceil(v - 1e-6) end
local function record(item) return FS.ask('Selling', 'record', item) or {} end

------------------------------------------------------------------------------------------------- our listings
function R.ownedOff() return R:saved().ownedOff == true end

function R.askOwned()
    if not open or R.ownedOff() then return end
    askedAt, asking = now(), true
    FS.game.houseAskOwned()                                        -- Q-AH-27, Q-SEC-03: from the event, no press
    asking = false
end

-- One of our auctions as the stuck rule reads it, or nothing when the addon did not post it (left to run).
function R.listing(o)
    local l = FS.ask('Selling', 'listingOf', o)
    if not l then return nil end
    local t = stamp()
    local age = math.max(0, (t - (l.at or t)) / 3600)
    local hours
    if o.left then hours = math.max(0, o.left - (t - (owned and owned.stamp or t)) / 3600)
    else hours = math.max(0, R.HOURS[l.duration or 3] - age) end
    return {item = o.key, qty = o.qty, unit = l.unit, age = age, left = hours, deposit = l.deposit, auction = o.auction}
end

local function levelsOf(check)
    local levels = {}
    for _, x in ipairs(check and check.levels or {}) do
        if x.price and x.price > 0 and (x.qty or 0) > 0 then levels[#levels + 1] = {price = x.price, qty = x.qty} end
    end
    table.sort(levels, function(a, b) return a.price < b.price end)
    return levels
end

-- AH-26: never under the floor (AH-06), never more than 15% under the price the chain of cancels started from.
function R.floor(item, unit, levels)
    local usual = FS.ask('House prices', 'usual', item)
    if not usual then
        local seen = 0
        for _, l in ipairs(levels or {}) do usual = l.price; seen = seen + l.qty; if seen >= 5 then break end end
    end
    local floor = up((FS.ask('House prices', 'vendorPrice', item) or 0) / 0.95)
    if usual then floor = math.max(floor, up(usual * 0.80)) end
    local first = record(item).chainFirst or unit
    if first then floor = math.max(floor, up(first * (1 - R.CHASE))) end
    return floor
end

-- One of our listings on the house's check (nil: none fresh): {action = 'cancel', target, ahead, floor, clears, why} or
-- {action = 'run', code, why}. The codes before 'unchecked' need no search.
function R.stuck(l, check)
    local out = {action = 'run', item = l.item}
    local function run(code, why) out.code, out.why = code, why; return out end
    local item = l.item
    if not l.age then return run('unknown', 'not posted by the addon: left to run') end
    if l.age < R.GRACE then return run('young', 'under 6 hours old') end
    local rec = record(item)
    if rec.cancelAt and stamp() - rec.cancelAt < R.AGAIN * 3600 then return run('again', 'cancelled once in the last 24 hours') end
    if (rec.cancels or 0) >= R.CANCELS then return run('chased', 'cancelled twice in a row already') end
    if FS.ask('Prices', 'reset', item) then return run('reset', 'someone bought it up and relisted it higher: it settles first') end
    if not FS.ask('Item data', 'item', FS.game.itemId(item)) then return run('unloaded', 'not loaded yet') end
    local rate = FS.ask('House prices', 'rate', item)
    if not rate then return run('unknown', 'how fast it sells is not known') end
    local unit, qty = l.unit, math.max(1, l.qty or 1)
    if not unit or unit <= 0 then return run('unknown', 'its price is not known') end
    local worth = unit * qty
    local deposit = l.deposit or math.max(FS.ask('House checks', 'floor') or 100, FS.ask('House checks', 'formula', item, qty, 3) or 0)
    if deposit > worth * R.DEPOSIT then
        return run('deposit', string.format('its deposit (%s) is over %d%% of its worth: it runs its time', money(deposit),
            math.floor(R.DEPOSIT * 100 + 0.5)))
    end
    if not check then return run('unchecked', 'not checked at the house yet') end
    local levels = levelsOf(check)
    local ahead = 0
    for _, x in ipairs(levels) do if x.price < unit then ahead = ahead + x.qty end end
    out.ahead = ahead
    local margin = deposit > worth * R.DEAR and R.MARGIN_DEAR or R.MARGIN
    local hours = math.max(0, l.left or 0)
    if ahead + qty <= rate * hours * margin then return run('sells', 'it sells in the time it has left') end
    local target, clears = FS.ask('House prices', 'clearPrice', levels, rate, qty, unit)
    if not target or not (target < unit or (target == unit and clears)) then
        return run('nohelp', 'nothing cheaper sells within 8 hours: a relist would only pay the deposit again')
    end
    local floor = R.floor(item, unit, levels)
    if target < floor then return run('floor', string.format('it would go under its floor (%s)', money(floor))) end
    out.action, out.code, out.target, out.floor, out.clears = 'cancel', 'stuck', target, floor, clears
    out.why = string.format('stuck behind %d cheaper with %s left: relisted at %s, which sells within %d hours (AH-26)',
        ahead, hours >= 1 and (math.floor(hours + 0.5) .. ' h') or 'under an hour', money(target), R.CLEAR)
    return out
end

-- Each listing past its first 6 h and inside AH-26's other limits gets a live search behind any press (AH-41): at most
-- 10 a visit, the most worth first. One the last day's check already saw selling in time is left to run (ours).
function R.queueStuck()
    if not (open and owned) then return end
    local cands, seen = {}, {}
    local n = 0
    for _ in pairs(queued) do n = n + 1 end
    for _, o in ipairs(owned.list) do
        if (o.status or 0) == 0 and not left[o.auction] and not queued[o.key] and not seen[o.key] then
            local l = R.listing(o)
            if l and not FS.ask('House checks', 'check', o.key, R.REUSE) and R.stuck(l, nil).code == 'unchecked' then
                local old = FS.ask('House checks', 'check', o.key, R.DAY)
                if not (old and R.stuck(l, old).code == 'sells') then
                    seen[o.key] = true
                    cands[#cands + 1] = {key = o.key, worth = (l.unit or 0) * (l.qty or 1)}
                end
            end
        end
    end
    table.sort(cands, function(a, b) if a.worth ~= b.worth then return a.worth > b.worth end return a.key < b.key end)
    for _, c in ipairs(cands) do
        if n >= R.CHECKS then break end
        n = n + 1
        queued[c.key] = true
        R:announce('checkLater', c.key, 'Your listing: stuck behind cheaper ones?')
    end
end

-- AH-26: the cancels the house's own checks call for, the most worth first, only when nothing else waits to sell and
-- the visit's checks are done. all: the ones he left to run too.
function R.rows(all)
    if not (open and owned) then return {} end
    if (FS.ask('House checks', 'left') or 0) > 0 then return {} end
    if FS.ask('Selling', 'houseWork') then return {} end
    local out = {}
    for _, o in ipairs(owned.list) do
        if (o.status or 0) == 0 and not cancelled[o.auction] and (all or not left[o.auction]) then
            local l = R.listing(o)
            local check = l and FS.ask('House checks', 'check', o.key, R.REUSE)
            local d = check and R.stuck(l, check)
            if d and d.action == 'cancel' then
                out[#out + 1] = {auction = o.auction, item = o.key, name = nameOf(o.key), qty = l.qty, unit = l.unit,
                                 target = d.target, ahead = d.ahead, why = d.why, worth = l.unit * l.qty, left = left[o.auction]}
            end
        end
    end
    table.sort(out, function(a, b) if a.worth ~= b.worth then return a.worth > b.worth end return tostring(a.auction) < tostring(b.auction) end)
    return out
end

function R.show()
    if not open then R:drop('cancel'); return end
    if cancelling then
        R:need('cancel', {words = 'Cancelling ' .. cancelling.name .. '...', urgency = 'now', wait = 'the house is answering the cancel',
                          working = {words = 'Cancelling ' .. cancelling.name .. '...'}})                -- UI-28b
        return
    end
    local rows = R.rows()
    local r = rows[1]
    if not r then R:drop('cancel'); return end
    if FS.ask('Auction', 'scanning') then
        R:need('cancel', {words = 'Scanning the house...', urgency = 'now', wait = 'Stay to finish it, or go: it scans on a later visit',
                          working = {words = 'Scanning the house...'}})                                  -- UI-28b
        return
    end
    local more = {}
    for i = 2, #rows do more[#more + 1] = 'Then: cancel ' .. rows[i].qty .. ' ' .. rows[i].name end
    R:need('cancel', {words = string.format('Cancel %d %s: stuck, relists at %s each', r.qty, r.name, money(r.target)),
                      urgency = 'now', why = r.why .. (#more > 0 and ('\n' .. table.concat(more, '\n')) or '')})
end

------------------------------------------------------------------------------------------------------- the cancel
function R.done(c, result, why)
    if cancelling ~= c then return end
    cancelling = nil
    c.over = true
    if result == 'done' then
        cancelled[c.auction] = true
        if owned then
            for i, o in ipairs(owned.list) do if o.auction == c.auction then table.remove(owned.list, i) break end end
        end
        R:announce('cancelled', {item = c.item, unit = c.unit, target = c.target, auction = c.auction, qty = c.qty, done = true})
        say(string.format('Cancelled %d %s: it comes back by mail, and the next visit relists it at about %s each.',
            c.qty, c.name, money(c.target or c.unit)))
    else
        left[c.auction] = true
        if result == 'gave up' then
            -- no answer: it may have gone through, so it counts as a cancel for the 24 h and the 2 in a row
            R:announce('cancelled', {item = c.item, unit = c.unit, auction = c.auction, qty = c.qty, done = false})
        end
        R:announce('note', string.format('%s: not cancelled (%s); left to run.', c.name, tostring(why or 'no answer from the house')),
            c.name .. ' (not cancelled)')
    end
    R.show()
end

-- Q-SEC-01: only inside his press. Never tried again on no answer: a late cancel plus a second one would cancel the
-- relist.
function R.press()
    if not open then say('Go to the auction house first: the arrow points to it.'); return end
    if FS.ask('Auction', 'scanning') then say('Stay to finish it, or go: it scans on a later visit.'); return end   -- AH-34
    if cancelling or (FS.ask('House checks', 'left') or 0) > 0 then return end
    local r = R.rows()[1]
    if not r then R.show(); return end
    local c = {auction = r.auction, item = r.item, name = r.name, qty = r.qty, unit = r.unit, target = r.target, actedAt = now()}
    cancelling = c
    R:after(R.CANCEL_WAIT, function() if cancelling == c then R.done(c, 'gave up') end end, 'cancel wait')
    local ok = FS.game.houseCancel(c.auction)
    if c.over then return end
    if not ok then R.done(c, 'failed', 'the house refused the cancel'); return end
    -- our auctions asked again, so their update shows the cancel (no press needed, Q-SEC-03)
    R:after(1, function() if cancelling == c and open then FS.game.houseAskOwned() end end, 'cancel look')
    R.show()
end

---------------------------------------------------------------------------------------------------------- events
R:listen('AUCTION_HOUSE_SHOW', function()
    open = FS.ask('Auction', 'houseOpen') == true                                -- AH-63
    owned, cancelling = nil, nil
    if not open then return end
    R:after(R.SHOW_DELAY, function() if open then R.askOwned() end end, 'own auctions')
end)
R:listen('AUCTION_HOUSE_CLOSED', function()
    if cancelling then cancelling.over = true end
    open, owned, cancelling = false, nil, nil
    R:drop('cancel')
end)
-- CITY-08g: leaving the town ends the visit: what he left to run and what was searched are forgotten.
R:listen('Travel.changed', function(inTown) if inTown == false then left, cancelled, queued = {}, {}, {} end end)
R:listen('OWNED_AUCTIONS_UPDATED', function()                                     -- Q-AH-27
    if not open then return end
    local list = FS.game.ownedAuctions()
    if not list then return end
    owned = {at = now(), stamp = stamp(), list = list}
    local c = cancelling
    if c then
        local still = false
        for _, o in ipairs(list) do if o.auction == c.auction then still = true end end
        if not still then R.done(c, 'done') end                                   -- gone from our auctions: cancelled
    end
    R.queueStuck()
    R.show()
end)
R:listen('AUCTION_CANCELED', function(id)
    local c = cancelling
    if c and (id == nil or tonumber(id) == c.auction) then R.done(c, 'done') end
end)
R:listen('CHAT_MSG_SYSTEM', function(msg)
    local c = cancelling
    if c and tostring(msg) == FS.game.auctionRemovedText() then R.done(c, 'done') end
end)
R:listen('UI_ERROR_MESSAGE', function(_, msg)
    local c = cancelling
    if c and now() - c.actedAt <= R.ERROR_SPAN then R.done(c, 'failed', tostring(msg)) end
end)
R:listen('AUCTION_HOUSE_SHOW_ERROR', function(code)
    local c = cancelling
    if c then R.done(c, 'failed', 'the house refused it: ' .. tostring(FS.game.houseErrorName(code))) end
end)
-- Q-SEC-02: the own-auctions ask refused without a press (the game names it, or "UNKNOWN()" during the ask or a second
-- after it, with no full scan just asked): never asked again, and stuck listings are left to run.
R:listen('ADDON_ACTION_BLOCKED', function(addon, fn)
    if tostring(addon) ~= FS.name or R.ownedOff() then return end
    local f = tostring(fn)
    local soon = asking or (askedAt and now() - askedAt <= R.OWNED_WAIT and not FS.ask('Auction', 'scanning'))
    if f:find('OwnedAuctions', 1, true) or (f:find('UNKNOWN', 1, true) and soon) then
        R:saved().ownedOff = true
        say('The game refused the look at your own auctions: stuck listings are left to run their time.')
    end
end)
for _, e in ipairs({'House checks.checked', 'House checks.stopped', 'Selling.posted', 'Characters.bags', 'Auction.scanned'}) do
    R:listen(e, function() R.show() end)
end
R:listen('Director.pressed', function(owner, key) if owner == 'Relisting' and key == 'cancel' then R.press() end end)
-- A click on a cancel row leaves that listing to run this visit; a second click brings it back (rows never vanish).
R:listen('Relisting panel.leave', function(auction)
    if left[auction] then left[auction] = nil else left[auction] = true end
    R.show()
end)

------------------------------------------------------------------------------------------------------------ asks
R:answer('houseChecks', function() return {} end)          -- its checks are asked as our listings come (checkLater)
R:answer('rows', R.rows)
R:answer('stuck', R.stuck)
R:answer('houseWork', function()
    if not open then return nil end
    if cancelling then return 'busy' end
    if #R.rows() > 0 then return 'waiting' end
    return nil
end)
R:answer('debug', function()
    return {open = open, owned = owned and #owned.list, ownedOff = R.ownedOff(), cancelling = cancelling and cancelling.auction,
            rows = #R.rows()}
end)
R.def.off = function()
    if cancelling then cancelling.over = true end
    open, owned, cancelling = false, nil, nil
    R:drop('cancel')
end
