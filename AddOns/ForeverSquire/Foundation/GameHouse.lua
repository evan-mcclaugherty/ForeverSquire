-- ForeverSquire foundation: the game adapter, the auction house (squire/spec/gold.md).
-- Asking for the house's whole list, reading it back, what the house window is used for, and ArthasForever2's quirks
-- about them (its Game/Scan.lua and Game/House.lua; Q-AH-04..12, Q-AH-36, Q-AH-40, Q-SEC-02); and, for selling, the
-- item searches, deposits, posts, our own auctions, cancels and the house's mail (Q-AH-01, 02, 14..27, 39, Q-SEC-01, 03,
-- Q-MAIL-17). Like Game.lua, this file touches WoW.
local ADDON, FS = ...
local Game = FS.game
local call = Game.call
local num, str = Game.num, Game.str

local function note(what, detail)
    if FS.recorder then FS.recorder.note('action', what .. (detail ~= nil and (' ' .. tostring(detail)) or '')) end
end

-- The realm's clock (ArthasForever2's G.now: GetServerTime, else the computer's): what a scan's `at` and the 15 minutes
-- between full scans are counted in (Q-AH-05), the same clock the price server and the app compare.
function Game.serverTime() return num((call('GetServerTime'))) or Game.time() end

-- Where the auctioneer stands, for AH-63's neutral houses: his name, the subzone and the zone.
function Game.houseWhere()
    return str((call('UnitName', 'npc'))), str((call('GetSubZoneText'))) or '',
        str((call('GetZoneText'))) or str((call('GetRealZoneText'))) or ''
end

-- A name without its realm ("Name-Realm" -> "Name"), as the game's own Ambiguate gives it.
function Game.plainName(name)
    if type(name) ~= 'string' then return nil end
    local amb = rawget(_G, 'Ambiguate')
    if type(amb) == 'function' then
        local ok, n = pcall(amb, name, 'none')
        if ok and type(n) == 'string' then return n end
    end
    return (name:gsub('%-.*$', ''))
end
-- His first name alone (Forever's UnitName gives a first and a last).
function Game.firstName() return str((call('UnitName', 'player'))) end

-- What the app keeps of an item: {lvl, ilvl, q, cls, sub, bind}; nothing while the client has not loaded it (Q-ITEM-02).
-- C_Item first, the global only as a fallback (Q-ITEM-01).
function Game.itemMeta(x)
    local C = rawget(_G, 'C_Item')
    local f = (C and C.GetItemInfo) or rawget(_G, 'GetItemInfo')
    if type(f) ~= 'function' or x == nil then return nil end
    local ok, name, _, q, ilvl, lvl, _, _, _, _, _, _, cls, sub, bind = pcall(f, x)
    if not ok or not name then return nil end
    return {lvl = lvl, ilvl = ilvl, q = q, cls = cls, sub = sub, bind = bind}
end

------------------------------------------------------------------------------------------------------ the full scan
function Game.canReplicate()
    local AH = rawget(_G, 'C_AuctionHouse')
    return type(AH) == 'table' and type(AH.ReplicateItems) == 'function'
end

-- Q-SEC-02, Q-AH-40: ReplicateItems is not protected on Forever (asked from a timer for weeks), but should the game ever
-- refuse it, ADDON_ACTION_BLOCKED fires during the call (naming it, or "UNKNOWN()"). That is watched here, during the
-- call only. Returns called (the call ran without an error) and blocked.
local blockWatch, calling, blocked
local function watchBlocks()
    if blockWatch then return end
    blockWatch = CreateFrame('Frame')
    pcall(blockWatch.RegisterEvent, blockWatch, 'ADDON_ACTION_BLOCKED')              -- Q-EVT-01
    blockWatch:SetScript('OnEvent', function(_, _, addon)
        if calling and tostring(addon) == ADDON then blocked = true end
    end)
end
function Game.replicateItems()
    if not Game.canReplicate() then return false, false end
    watchBlocks()
    note('full scan')
    calling, blocked = true, false
    local ok = pcall(C_AuctionHouse.ReplicateItems)
    calling = false
    return ok, blocked
end

-- Q-AH-09: the list's rows, 0 to GetNumReplicateItems() - 1.
function Game.replicateCount() return num((call('C_AuctionHouse.GetNumReplicateItems'))) or 0 end

-- A reader of the list, its functions looked up once (Q-AH-08: one call a row): read(i) gives
-- itemID, name, count, minBid, buyout, bidAmount, owner, timeLeft, link; nothing for a row with no item id. Every call is
-- guarded (Q-AH-09: a row is read by position, and its name is nil while the item is not cached); the link carries the
-- roll, the id alone does not (Q-ITEM-04). Nothing when this client cannot read the list.
function Game.replicateReader()
    local AH = rawget(_G, 'C_AuctionHouse')
    local info = type(AH) == 'table' and AH.GetReplicateItemInfo
    if type(info) ~= 'function' then return nil end
    local left = type(AH.GetReplicateItemTimeLeft) == 'function' and AH.GetReplicateItemTimeLeft or nil
    local link = type(AH.GetReplicateItemLink) == 'function' and AH.GetReplicateItemLink or nil
    return function(i)
        local ok, name, _, count, _, _, _, _, minBid, _, buyout, bidAmount, _, _, owner, _, _, itemID = pcall(info, i)
        if not ok or not itemID then return nil end
        local t = 0
        if left then
            local okL, l = pcall(left, i)
            if okL and l then t = l end
        end
        local lk
        if link then
            local okK, k = pcall(link, i)
            if okK then lk = k end
        end
        return itemID, name, count, minBid, buyout, bidAmount, owner, t, lk
    end
end

-- Q-AH-07: past 500,000 rows a scan is a loop gone wrong; the saved file shrinks once its tables are let go.
function Game.freeMemory() collectgarbage('collect') end

------------------------------------------------------------------------------------------ what the house is used for
-- AH-33, AH-40 (Q-AH-36): every search, price, post or buy at the house, his or ours, is told as
-- 'Game.houseUsed (fromAddon)'. A call is ours when the addon's name is in the stack (debugstack); his own use of the
-- house window is told with fromAddon false.
Game.HOUSE_CALLS = {'SendSearchQuery', 'SendBrowseQuery', 'StartCommoditiesPurchase', 'ConfirmCommoditiesPurchase',
    'PlaceBid', 'PostItem', 'PostCommodity', 'ConfirmPostItem', 'ConfirmPostCommodity', 'CancelAuction'}
local function fromAddon()
    local ds = rawget(_G, 'debugstack')
    if type(ds) ~= 'function' then return true end
    local ok, st = pcall(ds, 2, 12, 0)
    return not ok or type(st) ~= 'string' or st:find(ADDON, 1, true) ~= nil
end
local houseWatched
function Game.watchHouse()
    if houseWatched then return true end
    local hook, AH = rawget(_G, 'hooksecurefunc'), rawget(_G, 'C_AuctionHouse')
    if type(hook) ~= 'function' or type(AH) ~= 'table' then return false end
    houseWatched = true
    for _, name in ipairs(Game.HOUSE_CALLS) do
        if type(AH[name]) == 'function' then
            pcall(hook, AH, name, function() FS.bus.publish('Game.houseUsed', fromAddon()) end)
        end
    end
    return true
end

------------------------------------------------------------------------------------------------- item searches
-- ArthasForever2's Game/House.lua: the searches, posts and cancels selling makes (squire/spec/gold.md, "Selling at the
-- house"). A client call that says whether it ran: a call the client refuses is an answer, never an error that stops a
-- module.
local function safe(path, ...)
    local f = _G
    for part in path:gmatch('[^%.]+') do
        if type(f) ~= 'table' then return false, 'missing' end
        f = f[part]
    end
    if type(f) ~= 'function' then return false, 'missing' end
    return pcall(f, ...)
end

-- Q-AH-14: whether the house takes a message now; nothing where this client has no throttle.
function Game.houseThrottleReady()
    local ok, r = safe('C_AuctionHouse.IsThrottledMessageSystemReady')
    if not ok then return nil end
    return r ~= false
end

-- A bag slot as the house's calls take it (an ItemLocation).
function Game.itemLocation(bag, slot)
    local IL = rawget(_G, 'ItemLocation')
    if type(IL) == 'table' and type(IL.CreateFromBagAndSlot) == 'function' then
        local ok, loc = pcall(IL.CreateFromBagAndSlot, IL, bag, slot)
        if ok and loc then return loc end
    end
    return {bagID = bag, slotIndex = slot}
end

-- Q-AH-18: the key a search asks with: the bag item's own (GetItemKeyFromItem), else MakeItemKey(id, 0, suffix) for a
-- Classic suffix, else MakeItemKey(id). Forever's roll is a bonus no key can name, so the reading drops other rolls.
function Game.houseItemKey(key, bag, slot)
    local id = Game.itemId(key)
    if not id then return nil end
    if bag and slot then
        local ok, ik = safe('C_AuctionHouse.GetItemKeyFromItem', Game.itemLocation(bag, slot))
        if ok and type(ik) == 'table' then return ik end
    end
    local suffix = tonumber(tostring(key):match('^%d+:(%-%d+)$'))
    local ok, ik
    if suffix then ok, ik = safe('C_AuctionHouse.MakeItemKey', id, 0, suffix) else ok, ik = safe('C_AuctionHouse.MakeItemKey', id) end
    if ok and type(ik) == 'table' then return ik end
    return {itemID = id}
end

-- Q-AH-15: SendSearchQuery(itemKey, {{sortOrder = 0, reverseSort = false}}, true); Q-AH-16: only a search the call
-- took counts as sent.
function Game.houseSearch(ik)
    note('house search', type(ik) == 'table' and ik.itemID or nil)
    return (safe('C_AuctionHouse.SendSearchQuery', ik, {{sortOrder = 0, reverseSort = false}}, true))
end

-- The lists the house filled for a search (Q-AH-15..19, Q-AH-26): {rows = {{price, qty, each, total, auction, mine}},
-- commodity (true, false, or nil when neither list says), sellers (nil: unknown, Q-AH-10), filled}. Rows of another roll
-- are dropped (Q-AH-18); one row of several like auctions of what never stacks is each one's price (Q-AH-19), only when
-- the item's stack size is known.
function Game.houseResults(id, ik, key)
    local rows, owners, anyOwner = {}, {}, false
    local _, cnv = safe('C_AuctionHouse.GetCommoditySearchResultsQuantity', id)
    local cn = num(cnv) or 0
    local inn = 0
    if ik then local _, v = safe('C_AuctionHouse.GetItemSearchResultsQuantity', ik); inn = num(v) or 0 end
    local commodity
    if cn > 0 and inn == 0 then commodity = true elseif inn > 0 and cn == 0 then commodity = false end
    if cn > 0 and commodity ~= false then
        for i = 1, cn do
            local ok, r = safe('C_AuctionHouse.GetCommoditySearchResultInfo', id, i)
            if ok and type(r) == 'table' and (num(r.unitPrice) or 0) > 0 then
                rows[#rows + 1] = {price = r.unitPrice, qty = num(r.quantity) or 0, auction = r.auctionID,
                                   mine = (r.containsOwnerItem or r.containsAccountItem) and true or false}
            end
        end
    elseif inn > 0 then
        local info = Game.itemInfo(id)
        local stack = info and tonumber(info.stack)
        for i = 1, inn do
            local ok, r = safe('C_AuctionHouse.GetItemSearchResultInfo', ik, i)
            if ok and type(r) == 'table' and type(r.itemLink) == 'string' then
                local rk = Game.itemKey(r.itemLink)
                if rk and key and rk ~= tostring(key) then r = nil end                       -- Q-AH-18: another roll
            end
            if ok and type(r) == 'table' and (num(r.buyoutAmount) or 0) > 0 then
                local qty = num(r.quantity) or 1
                local owner = (type(r.owners) == 'table' and r.owners[1]) or r.owner
                if type(owner) == 'string' and owner ~= '' then owners[owner] = true; anyOwner = true end
                local mine = (r.containsOwnerItem or r.containsAccountItem) and true or false
                local bid = {minBid = num(r.minBid), bidAmount = num(r.bidAmount), buyout = num(r.buyoutAmount)}  -- 11-29: read-out
                if qty > 1 and stack ~= nil and (stack <= 1 or qty > stack) then                -- Q-AH-19
                    rows[#rows + 1] = {price = r.buyoutAmount, qty = qty, each = true, total = r.buyoutAmount,
                                       auction = r.auctionID, mine = mine, listed = bid}
                else
                    rows[#rows + 1] = {price = math.floor(r.buyoutAmount / qty), qty = qty, total = r.buyoutAmount,
                                       auction = r.auctionID, mine = mine, listed = bid}
                end
            end
        end
    end
    table.sort(rows, function(a, b) return a.price < b.price end)
    local sellers
    if anyOwner then sellers = 0; for _ in pairs(owners) do sellers = sellers + 1 end end          -- Q-AH-10
    return {rows = rows, commodity = commodity, sellers = sellers, filled = cn > 0 or inn > 0}
end

-- Q-AH-02: the house's own deposit with the item in the bags: CalculateCommodityDeposit(itemID, duration, qty) or
-- CalculateItemDeposit(itemLocation, duration, 1) (Q-AH-01: duration 1, 2, 3 is 2, 8, 24 h). Nil or 0 means "use the
-- formula": nothing.
function Game.houseDeposit(id, bag, slot, commodity, n, duration)
    local ok, v
    if commodity then ok, v = safe('C_AuctionHouse.CalculateCommodityDeposit', id, duration, n)
    else ok, v = safe('C_AuctionHouse.CalculateItemDeposit', Game.itemLocation(bag, slot), duration, 1) end
    v = ok and num(v) or nil
    if not v or v <= 0 then return nil end
    return v
end

-- Q-SEC-01: a post only ever inside his press. PostCommodity(location, duration, qty, unitPrice); PostItem(location,
-- duration, 1, bid, buyout) (Q-AH-36's signatures). Returns whether the call ran and its answer (Q-AH-24: true wants a
-- confirm, made with confirm = true in the same press).
function Game.housePost(p, confirm)
    local fn = 'C_AuctionHouse.' .. (confirm and 'Confirm' or '') .. (p.commodity and 'PostCommodity' or 'PostItem')
    note(confirm and 'confirm post' or 'post', tostring(p.item) .. ' x' .. tostring(p.n) .. ' at ' .. tostring(p.unit))
    local loc = Game.itemLocation(p.bag, p.slot)
    if p.commodity then return safe(fn, loc, p.duration, p.n, p.unit) end
    return safe(fn, loc, p.duration, 1, p.bid, p.unit)
end

-- AH-21a: the house's own name for a refusal (Enum.AuctionHouseError), in plain words where they say more.
Game.HOUSE_PLAIN = {RepairItem = 'it must be repaired first', BoundItem = 'it is bound', QuestItem = 'a quest item',
                    UsedCharges = 'its charges are used', NotEnoughMoney = 'the purse'}
function Game.houseErrorName(code)
    if code == nil then return 'refused' end
    local E = rawget(_G, 'Enum')
    E = type(E) == 'table' and E.AuctionHouseError
    if type(E) == 'table' then
        for name, v in pairs(E) do if v == code then return Game.HOUSE_PLAIN[name] or name end end
    end
    return 'error ' .. tostring(code)
end

------------------------------------------------------------------------------------------------------ our auctions
-- Q-AH-27, Q-SEC-03: our own auctions are asked for from the event, no press: QueryOwnedAuctions({}), answered by
-- OWNED_AUCTIONS_UPDATED; GetOwnedAuctions() then lists them. A time left over 4 is seconds at the reading, else a
-- band: 0.25, 1, 6 or 18 h.
Game.BANDS = {[1] = 0.25, [2] = 1, [3] = 6, [4] = 18}
function Game.houseAskOwned()
    note('own auctions')
    return (safe('C_AuctionHouse.QueryOwnedAuctions', {}))
end
function Game.ownedAuctions()
    local ok, list = safe('C_AuctionHouse.GetOwnedAuctions')
    if not ok or type(list) ~= 'table' then return nil end
    local out = {}
    for _, a in ipairs(list) do
        local id = type(a) == 'table' and type(a.itemKey) == 'table' and a.itemKey.itemID
        if id and a.auctionID then
            local key = (type(a.itemLink) == 'string' and Game.itemKey(a.itemLink)) or tostring(id)
            local left
            local secs = tonumber(a.timeLeftSeconds)
            if secs then left = secs / 3600
            else
                local t = tonumber(a.timeLeft)
                if t then left = t > 4 and t / 3600 or Game.BANDS[t] end
            end
            out[#out + 1] = {auction = a.auctionID, key = key, qty = num(a.quantity) or 1, buyout = num(a.buyoutAmount),
                             status = num(a.status) or 0, left = left}
        end
    end
    return out
end
-- Q-SEC-01: a cancel only ever inside his press.
function Game.houseCancel(auction)
    note('cancel auction', auction)
    return (safe('C_AuctionHouse.CancelAuction', auction))
end
-- ERR_AUCTION_REMOVED: "Auction cancelled."
function Game.auctionRemovedText() return str(rawget(_G, 'ERR_AUCTION_REMOVED')) or 'Auction cancelled.' end

------------------------------------------------------------------------------------------------------------ buying
-- ArthasForever2's Game/House.lua buying (squire/spec/gold.md, "Buying at the house"). Q-SEC-02: every one of these only
-- inside his press (Forever refuses a price asked from a timer). Each says whether the call ran.
-- Q-AH-28: a commodity is bought in two steps: StartCommoditiesPurchase(itemID, qty), answered by COMMODITY_PRICE_UPDATED
-- (unitPrice, totalPrice) or COMMODITY_PRICE_UNAVAILABLE, then ConfirmCommoditiesPurchase(itemID, qty), answered by
-- COMMODITY_PURCHASE_SUCCEEDED or _FAILED.
function Game.houseAskPrice(id, n)
    note('price', tostring(id) .. ' x' .. tostring(n))
    return (safe('C_AuctionHouse.StartCommoditiesPurchase', id, n))
end
function Game.houseConfirmBuy(id, n)
    note('buy', tostring(id) .. ' x' .. tostring(n))
    return (safe('C_AuctionHouse.ConfirmCommoditiesPurchase', id, n))
end
-- Q-AH-29: the house holds one price request at a time; a held one is cancelled before a new one, never while a confirm
-- is in flight (a Cancel then cancels the purchase).
function Game.houseCancelPrice()
    note('cancel price')
    return (safe('C_AuctionHouse.CancelCommoditiesPurchase'))
end
-- Q-AH-28: a quote over the limit is cancelled and the house's own buy dialog hidden (guarded); Q-SEC-22: in gamepad
-- interface style the addon closes no game window.
function Game.houseHideBuyDialog()
    if not Game.mayOpenWindows() then return false end
    local f = rawget(_G, 'AuctionHouseFrame')
    local d = type(f) == 'table' and f.BuyDialog
    if type(d) ~= 'table' or type(d.Hide) ~= 'function' then return false end
    return (pcall(d.Hide, d))
end
-- Q-AH-31: PlaceBid(auctionID, amount) at the buyout takes the whole auction, every unit in it.
function Game.houseBid(auction, amount)
    note('bid', tostring(auction) .. ' for ' .. tostring(amount))
    return (safe('C_AuctionHouse.PlaceBid', auction, amount))
end
-- Q-AH-34: "You won an auction for %s" (ERR_AUCTION_WON_S, English as the fallback): the item's name, or nothing.
function Game.auctionWonName(msg)
    local s = str(rawget(_G, 'ERR_AUCTION_WON_S')) or 'You won an auction for %s'
    local pat = '^' .. s:gsub('([%(%)%.%+%-%*%?%[%]%^%$])', '%%%1'):gsub('%%s', '(.+)') .. '$'
    return tostring(msg or ''):match(pat)
end
-- 11-29 (he saw bids, not buyouts, on crafting items): the house's "Bid accepted." (ERR_AUCTION_BID_PLACED)
function Game.auctionBidPlacedText() return str(rawget(_G, 'ERR_AUCTION_BID_PLACED')) or 'Bid accepted.' end
-- Q-AH-35: a bid's refusal is a red line naming no auction: ERR_ITEM_NOT_FOUND, ERR_AUCTION_DATABASE_ERROR, or a text
-- with "auction" or "not found" in it.
function Game.isBidError(text)
    local s = tostring(text or '')
    local low = s:lower()
    local nf, db = str(rawget(_G, 'ERR_ITEM_NOT_FOUND')), str(rawget(_G, 'ERR_AUCTION_DATABASE_ERROR'))
    return (nf ~= nil and s == nf) or (db ~= nil and s == db) or low:find('auction', 1, true) ~= nil
        or low:find('not found', 1, true) ~= nil
end

------------------------------------------------------------------------------------------------------ the house's mail
-- Q-MAIL-17: Forever's house signs its mail "Alliance Auction House"; expired, sold, cancelled and won are told apart by
-- the subjects' own prefixes (AUCTION_*_MAIL_SUBJECT with %s removed), English as the fallback. Returns the kind and the
-- item's name, or nothing.
local function prefixOf(fmt, fallback)
    local s = type(fmt) == 'string' and fmt or fallback
    return (s:gsub('%%s', ''))
end
function Game.houseMailKind(subject)
    subject = tostring(subject or '')
    for _, k in ipairs({{'expired', 'AUCTION_EXPIRED_MAIL_SUBJECT', 'Auction expired: %s'},
                        {'sold', 'AUCTION_SOLD_MAIL_SUBJECT', 'Auction successful: %s'},
                        {'cancelled', 'AUCTION_REMOVED_MAIL_SUBJECT', 'Auction cancelled: %s'},
                        {'won', 'AUCTION_WON_MAIL_SUBJECT', 'Auction won: %s'}}) do
        local p = prefixOf(rawget(_G, k[2]), k[3])
        if p ~= '' and subject:sub(1, #p) == p then return k[1], subject:sub(#p + 1) end
    end
    return nil
end
function Game.isHouseSender(sender)
    sender = tostring(sender or '')
    local official = rawget(_G, 'AUCTION_HOUSE_MAIL_SENDER')
    return sender:find('Auction House', 1, true) ~= nil or (type(official) == 'string' and sender == official)
end
-- An attachment's key (its link carries the roll, Q-ITEM-04).
function Game.inboxItemKey(i, a)
    local ok, link = safe('GetInboxItemLink', i, a)
    return ok and Game.itemKey(link) or nil
end

-- Q-AH-39: the hour on this computer's clock (his busy hours are his own time); nothing where the client has no date.
function Game.localHour(t)
    local d = rawget(_G, 'date')
    if type(d) ~= 'function' then return nil end
    local ok, x = pcall(d, '*t', t)
    return ok and type(x) == 'table' and tonumber(x.hour) or nil
end
