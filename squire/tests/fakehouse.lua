-- A fake auction house for ForeverSquire's tests (Foundation/GameHouse.lua), run right after fakegame.lua and steered
-- through `fake.house`:
--   rows      the house's list, {{id, name, count, minBid, buyout, bid, owner, left, link}}, read from index 0
--   listed    the count GetNumReplicateItems gives (fake.house.send sets it and fires the list event)
--   asked     ReplicateItems calls; block = true fires ADDON_ACTION_BLOCKED inside the call and sends nothing;
--             fail = true makes the call raise
--   rowMs     milliseconds each row read takes (debugprofilestop moves on), so a slice a frame can be seen
--   stack     what debugstack gives (a call from outside the addon: his own use of the house window)
--   calls     the house's other calls (searches, posts), by name
-- The house is open while fake.windows.auction is true: rows read after it closes raise, as an unready list might.
fake.house = {rows = {}, listed = 0, asked = 0, rowMs = 0, calls = {}}

local function row(i, timed)
    if not fake.windows.auction then error('the house is closed') end
    if timed then fake.ms = fake.ms + (fake.house.rowMs or 0) end
    return fake.house.rows[i + 1]
end

C_AuctionHouse = C_AuctionHouse or {}
function C_AuctionHouse.ReplicateItems()
    local H = fake.house
    H.asked = H.asked + 1
    if H.fail then error('the house refused the request') end
    if H.block then fake.fire('ADDON_ACTION_BLOCKED', 'ForeverSquire', 'UNKNOWN()') end
end
function C_AuctionHouse.GetNumReplicateItems() return fake.house.listed end
-- Q-AH-09: name 1, count 3, quality 4, level 6, minBid 8, buyout 10, bidAmount 11, owner 14, itemID 17
function C_AuctionHouse.GetReplicateItemInfo(i)
    local r = row(i, true)
    if not r then return nil end
    return r.name, 134400, r.count or 1, r.quality or 1, true, 1, 0, r.minBid or 0, 0, r.buyout or 0, r.bid or 0, false,
        nil, r.owner, nil, 0, r.id
end
function C_AuctionHouse.GetReplicateItemTimeLeft(i) local r = row(i); return r and (r.left or 4) end
function C_AuctionHouse.GetReplicateItemLink(i) local r = row(i); return r and r.link end
for _, name in ipairs({'SendSearchQuery', 'SendBrowseQuery', 'PostItem', 'PostCommodity', 'PlaceBid'}) do
    C_AuctionHouse[name] = function() fake.house.calls[#fake.house.calls + 1] = name end
end

-- The house sends its list: the first n rows (all by default), with the list event.
function fake.house.send(n)
    fake.house.listed = n or #fake.house.rows
    fake.fire('REPLICATE_ITEM_LIST_UPDATE')
end
-- n plain rows of item 2589 (Linen Cloth), 20 a stack at 1s each, for a list of a size
function fake.house.fill(n)
    local rows = {}
    for i = 1, n do rows[i] = {id = 2589, count = 20, buyout = 2000, minBid = 1500, left = 3} end
    fake.house.rows = rows
end

function fake.openHouse(npcName)
    fake.windows.auction = true
    fake.npc(8719, npcName or 'Auctioneer Fitch')
    fake.fire('AUCTION_HOUSE_SHOW')
end
function fake.closeHouse()
    fake.windows.auction = false
    fake.fire('AUCTION_HOUSE_CLOSED')
end

-- The game's post-hook, and the call stack it is told apart by (Q-AH-36), unless fakegame.lua has its own.
if not hooksecurefunc then
    function hooksecurefunc(t, name, fn)
        if type(t) == 'string' then t, name, fn = _G, t, name end
        local orig = t[name]
        t[name] = function(...)
            local out = {orig(...)}
            fn(...)
            return unpack(out)
        end
    end
end
if not debugstack then
    function debugstack() return fake.house.stack or '[string "@Interface/AddOns/ForeverSquire/Services/Auction.lua"]' end
end

------------------------------------------------------------------------------------------------- selling's calls
-- Item searches (Q-AH-15..19): fake.house.search[id] = {commodity = true|false, rows = {{price, qty, mine, link,
-- owner}}} is what the house holds for an item; each SendSearchQuery is kept in fake.house.searches (its item id);
-- fake.house.answer(id) fires the list's own event; fake.house.autoAnswer answers each search 0.1 s later.
-- Deposits: fake.house.deposits[id] = function(duration, n) or nil (Forever's formula: 5/20/60% of the vendor price x n,
-- at least fake.house.floor, 1s by default). Posts go to fake.house.posts ({kind, id, bag, slot, duration, n, bid, unit,
-- confirm}); fake.house.postAnswer: 'created' (AUCTION_HOUSE_AUCTION_CREATED, during the call, the default), 'silent'
-- (nothing), 'confirm' (the call answers true: a confirm is wanted), 'warning' (AUCTION_HOUSE_POST_WARNING), 'error'
-- (a red UI_ERROR_MESSAGE during the call), 'refused' (AUCTION_HOUSE_SHOW_ERROR with fake.house.errorCode). A post takes
-- its items out of the bags. Our auctions: fake.house.owned = {{auction, id, link, qty, buyout, status, timeLeftSeconds,
-- timeLeft}}; cancels go to fake.house.cancels and fire AUCTION_CANCELED.
fake.house.search, fake.house.searches, fake.house.deposits, fake.house.posts = {}, {}, {}, {}
fake.house.owned, fake.house.cancels, fake.house.ownedAsks, fake.house.nextAuction = {}, {}, 0, 500
fake.house.postAnswer = 'created'
Enum.AuctionHouseError = {NotEnoughMoney = 1, RepairItem = 13, BoundItem = 7, QuestItem = 9, IsBusy = 20}
AUCTION_EXPIRED_MAIL_SUBJECT, AUCTION_SOLD_MAIL_SUBJECT = 'Auction expired: %s', 'Auction successful: %s'
AUCTION_REMOVED_MAIL_SUBJECT, AUCTION_WON_MAIL_SUBJECT = 'Auction cancelled: %s', 'Auction won: %s'
ERR_AUCTION_REMOVED = 'Auction cancelled.'
ItemLocation = ItemLocation or {CreateFromBagAndSlot = function(_, bag, slot) return {bagID = bag, slotIndex = slot} end}
-- Q-AH-39: the hour on his clock; fake.house.hour fixes it (else the computer's own)
if not date then function date(fmt, t) if fake.house.hour then return {hour = fake.house.hour} end return os.date(fmt, t) end end

local function note(name) fake.house.calls[#fake.house.calls + 1] = name end
local function slotOf(loc)
    local b = loc and (loc.bagID or loc.bag)
    local c = b and fake.bags[b]
    return c, loc and loc.slotIndex
end

function C_AuctionHouse.MakeItemKey(id, level, suffix) return {itemID = id, itemLevel = level or 0, itemSuffix = suffix or 0} end
function C_AuctionHouse.GetItemKeyFromItem(loc)
    local c, slot = slotOf(loc)
    local e = c and c.items[slot]
    return e and {itemID = e.id, itemLevel = 0, itemSuffix = 0} or nil
end
function C_AuctionHouse.IsThrottledMessageSystemReady() return not fake.house.notReady end
function C_AuctionHouse.SendSearchQuery(ik)
    note('SendSearchQuery')
    local id = type(ik) == 'table' and ik.itemID or nil
    if id then fake.house.searches[#fake.house.searches + 1] = id end
    if id and fake.house.autoAnswer then C_Timer.After(fake.house.answerDelay or 0.1, function() fake.house.answer(id) end) end
end
local function result(id) return fake.house.search[id] end
function C_AuctionHouse.GetCommoditySearchResultsQuantity(id)
    local r = result(id)
    if not (r and r.commodity and r.sent) then return 0 end
    local n = 0
    for _ in ipairs(r.rows or {}) do n = n + 1 end
    return n
end
function C_AuctionHouse.GetCommoditySearchResultInfo(id, i)
    local x = result(id).rows[i]
    return x and {unitPrice = x.price, quantity = x.qty or 1, auctionID = x.auction or i, containsOwnerItem = x.mine or false}
end
function C_AuctionHouse.GetItemSearchResultsQuantity(ik)
    local r = result(ik.itemID)
    if not (r and r.commodity == false and r.sent) then return 0 end
    return #(r.rows or {})
end
function C_AuctionHouse.GetItemSearchResultInfo(ik, i)
    local x = result(ik.itemID).rows[i]
    return x and {itemLink = x.link or ('item:' .. ik.itemID), quantity = x.qty or 1, buyoutAmount = x.price * (x.qty or 1),
                  auctionID = x.auction or i, owners = x.owner and {x.owner} or {}, containsOwnerItem = x.mine or false}
end
-- The house answers a search: the list's own event (an itemKey table for the item list, Q-AH-15).
function fake.house.answer(id)
    local r = result(id)
    if r then r.sent = true end
    if r and r.commodity == false then fake.fire('ITEM_SEARCH_RESULTS_UPDATED', {itemID = id})
    else fake.fire('COMMODITY_SEARCH_RESULTS_UPDATED', id) end
end

local function formula(id, duration, n)
    local i = fake.items[id]
    local vendor = i and i[11] or 0
    local rate = ({[1] = 0.05, [2] = 0.20, [3] = 0.60})[duration]
    return math.max(fake.house.floor or 100, math.floor(vendor * n * rate + 0.5))
end
function C_AuctionHouse.CalculateCommodityDeposit(id, duration, n)
    local d = fake.house.deposits[id]
    if type(d) == 'function' then return d(duration, n) end
    return formula(id, duration, n)
end
function C_AuctionHouse.CalculateItemDeposit(loc, duration)
    local c, slot = slotOf(loc)
    local e = c and c.items[slot]
    if not e then return 0 end
    local d = fake.house.deposits[e.id]
    if type(d) == 'function' then return d(duration, 1) end
    return formula(e.id, duration, 1)
end

-- A post takes n of the item out of the bags: from its own slot first, then the item's other stacks.
local function take(id, n, c0, s0)
    local function from(c, slot)
        local e = c.items[slot]
        if not e or e.id ~= id or n <= 0 then return end
        local k = math.min(n, e.count or 1)
        e.count = (e.count or 1) - k
        n = n - k
        if e.count <= 0 then c.items[slot] = nil end
    end
    if c0 then from(c0, s0) end
    for _, c in pairs(fake.bags) do for slot in pairs(c.items or {}) do from(c, slot) end end
end
local function post(kind, loc, duration, n, bid, unit, confirm)
    note(kind)
    local c, slot = slotOf(loc)
    local e = c and c.items[slot]
    local p = {kind = kind, id = e and e.id, bag = loc and loc.bagID, slot = slot, duration = duration, n = n, bid = bid,
               unit = unit, confirm = confirm or nil}
    fake.house.posts[#fake.house.posts + 1] = p
    local answer = fake.house.postAnswer
    if answer == 'confirm' and not confirm then return true end
    if answer == 'warning' and not confirm then fake.fire('AUCTION_HOUSE_POST_WARNING'); return false end
    if answer == 'error' then fake.fire('UI_ERROR_MESSAGE', 50, fake.house.errorText or 'Not enough money'); return false end
    if answer == 'refused' then fake.fire('AUCTION_HOUSE_SHOW_ERROR', fake.house.errorCode or 13); return false end
    if answer == 'silent' then return false end
    -- fake.house.bagsAfter = s: the live house answers first and the bags lose the post s later (AH-65a)
    local later = fake.house.bagsAfter
    if p.id and not later then take(p.id, n, c, slot) end
    fake.house.nextAuction = fake.house.nextAuction + 1
    p.auction = fake.house.nextAuction
    fake.fire('AUCTION_HOUSE_AUCTION_CREATED', p.auction)
    if later then
        C_Timer.After(later, function() if p.id then take(p.id, n, c, slot) end; fake.fire('BAG_UPDATE_DELAYED') end)
    else
        fake.fire('BAG_UPDATE_DELAYED')
    end
    return false
end
function C_AuctionHouse.PostCommodity(loc, duration, n, unit) return post('PostCommodity', loc, duration, n, nil, unit) end
function C_AuctionHouse.PostItem(loc, duration, n, bid, buyout) return post('PostItem', loc, duration, n, bid, buyout) end
function C_AuctionHouse.ConfirmPostCommodity(loc, duration, n, unit) return post('ConfirmPostCommodity', loc, duration, n, nil, unit, true) end
function C_AuctionHouse.ConfirmPostItem(loc, duration, n, bid, buyout) return post('ConfirmPostItem', loc, duration, n, bid, buyout, true) end

function C_AuctionHouse.QueryOwnedAuctions()
    note('QueryOwnedAuctions')
    fake.house.ownedAsks = fake.house.ownedAsks + 1
    if fake.house.ownedBlock then fake.fire('ADDON_ACTION_BLOCKED', 'ForeverSquire', 'UNKNOWN()') end
end
function C_AuctionHouse.GetOwnedAuctions()
    local out = {}
    for _, a in ipairs(fake.house.owned) do
        out[#out + 1] = {auctionID = a.auction, itemKey = {itemID = a.id}, itemLink = a.link, quantity = a.qty or 1,
                         buyoutAmount = a.buyout, status = a.status or 0, timeLeftSeconds = a.timeLeftSeconds, timeLeft = a.timeLeft}
    end
    return out
end
-- The house lists our auctions.
function fake.house.sendOwned() fake.fire('OWNED_AUCTIONS_UPDATED') end
function C_AuctionHouse.CancelAuction(auction)
    note('CancelAuction')
    fake.house.cancels[#fake.house.cancels + 1] = auction
    if fake.house.cancelSilent then return end
    for i, a in ipairs(fake.house.owned) do if a.auction == auction then table.remove(fake.house.owned, i) break end end
    fake.fire('AUCTION_CANCELED', auction)
end
if not GetInboxItemLink then function GetInboxItemLink(i, a)
    local m = fake.inbox[i]
    local it = m and m.items and m.items[a]
    return it and (it.link or ('item:' .. it.id)) or nil
end end

------------------------------------------------------------------------------------------------- buying's calls
-- Every buying call is kept in fake.house.buys ({kind, id, n, auction, amount}), in order.
-- Q-AH-28: StartCommoditiesPurchase(id, n) is answered fake.house.quoteDelay (0.1 s) later by COMMODITY_PRICE_UPDATED
-- (unit, total): fake.house.quotes[id] is the unit price, else the search's cheapest n units (others' only) priced;
-- fake.house.quoteAnswer: 'price' (the default), 'unavailable' (COMMODITY_PRICE_UNAVAILABLE), 'silent', 'block'
-- (ADDON_ACTION_BLOCKED 'UNKNOWN()' during the call, nothing more). ConfirmCommoditiesPurchase(id, n):
-- fake.house.buyAnswer 'succeeded' (the default: COMMODITY_PURCHASE_SUCCEEDED 0.1 s later, the gold paid, an "Auction won"
-- mail with the items in fake.inbox), 'failed', 'silent'. PlaceBid(auction, amount): fake.house.bidAnswer 'completed' (the
-- default: AUCTION_HOUSE_PURCHASE_COMPLETED), 'won' (only the chat line), 'error' (a red "Item not found."), 'refused'
-- (AUCTION_HOUSE_SHOW_ERROR), 'silent'; a bid that goes pays and mails like a purchase.
fake.house.buys, fake.house.quotes, fake.house.quoteAnswer, fake.house.buyAnswer, fake.house.bidAnswer = {}, {}, 'price', 'succeeded', 'completed'
ERR_AUCTION_WON_S, ERR_ITEM_NOT_FOUND = 'You won an auction for %s', 'Item not found.'
AuctionHouseFrame = AuctionHouseFrame or {BuyDialog = {Hide = function() fake.house.dialogHidden = (fake.house.dialogHidden or 0) + 1 end}}

local function buyNote(kind, t)
    note(kind)
    t.kind = kind
    fake.house.buys[#fake.house.buys + 1] = t
end
local function priced(id, n)
    local u = fake.house.quotes[id]
    if u then return u, u * n end
    local r = result(id)
    local units, total = 0, 0
    for _, x in ipairs(r and r.rows or {}) do
        if not x.mine and units < n then
            local take = math.min(x.qty or 1, n - units)
            units, total = units + take, total + take * x.price
        end
    end
    if units == 0 then return nil end
    return math.floor(total / units + 0.5), total
end
local function won(id, n, total)
    fake.me.money = fake.me.money - total
    local i = fake.items[id]
    fake.inbox[#fake.inbox + 1] = {sender = 'Alliance Auction House', subject = 'Auction won: ' .. tostring(i and i[1] or id),
                                   items = {{id = id, count = n}}}
    fake.fire('PLAYER_MONEY')
end
function C_AuctionHouse.StartCommoditiesPurchase(id, n)
    buyNote('StartCommoditiesPurchase', {id = id, n = n})
    local a = fake.house.quoteAnswer
    if a == 'block' then fake.fire('ADDON_ACTION_BLOCKED', 'ForeverSquire', 'UNKNOWN()'); return end
    if a == 'silent' then return end
    C_Timer.After(fake.house.quoteDelay or 0.1, function()
        if a == 'unavailable' then fake.fire('COMMODITY_PRICE_UNAVAILABLE'); return end
        local unit, total = priced(id, n)
        if unit then fake.fire('COMMODITY_PRICE_UPDATED', unit, total) else fake.fire('COMMODITY_PRICE_UNAVAILABLE') end
    end)
end
function C_AuctionHouse.CancelCommoditiesPurchase() buyNote('CancelCommoditiesPurchase', {}) end
function C_AuctionHouse.ConfirmCommoditiesPurchase(id, n)
    buyNote('ConfirmCommoditiesPurchase', {id = id, n = n})
    local a = fake.house.buyAnswer
    if a == 'silent' then return end
    C_Timer.After(fake.house.buyDelay or 0.1, function()
        if a == 'failed' then fake.fire('COMMODITY_PURCHASE_FAILED'); return end
        local _, total = priced(id, n)
        won(id, n, total or 0)
        fake.fire('COMMODITY_PURCHASE_SUCCEEDED')
    end)
end
function C_AuctionHouse.PlaceBid(auction, amount)
    buyNote('PlaceBid', {auction = auction, amount = amount})
    local a = fake.house.bidAnswer
    if a == 'silent' then return end
    local id, qty
    for item, r in pairs(fake.house.search) do
        for _, x in ipairs(r.rows or {}) do if x.auction == auction then id, qty = item, x.qty or 1 end end
    end
    C_Timer.After(fake.house.bidDelay or 0.1, function()
        if a == 'error' then fake.fire('UI_ERROR_MESSAGE', 50, ERR_ITEM_NOT_FOUND); return end
        if a == 'refused' then fake.fire('AUCTION_HOUSE_SHOW_ERROR', 13); return end
        if id then won(id, qty, amount) end
        if a == 'won' then
            local i = id and fake.items[id]
            fake.fire('CHAT_MSG_SYSTEM', string.format(ERR_AUCTION_WON_S, tostring(i and i[1] or id)))
        else
            fake.fire('AUCTION_HOUSE_PURCHASE_COMPLETED', auction)
        end
    end)
end
