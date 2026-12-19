-- ForeverSquire foundation: the game adapter, the mailbox (squire/spec/gold.md; ArthasForever2's Q-MAIL quirks).
-- Reading the inbox and taking from it. Like Game.lua, this file touches WoW.
local _, FS = ...
local Game = FS.game
local call = Game.call
local num, str = Game.num, Game.str

local function note(what) if FS.recorder then FS.recorder.note('action', what) end end

-- Q-MAIL-07: act only while the mailbox is open now.
function Game.mailShown()
    local f = rawget(_G, 'MailFrame')
    if type(f) ~= 'table' or type(f.IsShown) ~= 'function' then return false end
    local ok, v = pcall(f.IsShown, f)
    return ok and v == true
end

-- Q-MAIL-14, 20: the inbox, every mail by its header's positions (sender 3rd, then subject, money, COD, days left, the
-- attachment count 8th) and its attachments (id 2nd, count 4th); shown and total, as the game answers them.
function Game.inbox()
    local shown, total = call('GetInboxNumItems')
    shown, total = num(shown) or 0, num(total) or num(shown) or 0
    local out = {}
    for i = 1, shown do
        local _, _, sender, subject, money, cod, daysLeft, count = call('GetInboxHeaderInfo', i)
        local m = {index = i, sender = str(sender), subject = str(subject), money = num(money) or 0, cod = num(cod) or 0,
                   daysLeft = num(daysLeft), items = {}}
        for a = 1, (num(count) or 0) > 0 and 16 or 0 do
            local _, id, _, n = call('GetInboxItem', i, a)
            if id then m.items[#m.items + 1] = {slot = a, id = id, count = num(n) or 1} end
        end
        local kind, itemName, player, bid, buyout, deposit, cut = call('GetInboxInvoiceInfo', i)
        if kind then
            m.invoice = {kind = kind, item = str(itemName), player = str(player), bid = num(bid) or 0,
                         buyout = num(buyout) or 0, deposit = num(deposit) or 0, cut = num(cut) or 0,
                         count = num((select(11, call('GetInboxInvoiceInfo', i))))}
        end
        out[i] = m
    end
    return out, shown, total
end

-- Q-MAIL-11: a mail is opened (its text read) before its items and money are taken, and the inbox asked after.
-- BAG-31b: `goldOnly` takes its money alone, its things left in it (the bags have no room for them).
function Game.takeMail(i, goldOnly)
    note('take mail ' .. i .. (goldOnly and ' (gold only)' or ''))
    call('GetInboxText', i)
    if rawget(_G, 'AutoLootMailItem') and not goldOnly then call('AutoLootMailItem', i) else call('TakeInboxMoney', i) end
    call('CheckInbox')
end
-- BAG-31b: the game's red error for a take with no bag room.
function Game.invFullText() return str(rawget(_G, 'ERR_INV_FULL')) or 'Inventory is full.' end
function Game.cantCarryText() return str(rawget(_G, 'ERR_ITEM_MAX_COUNT')) or "You can't carry any more of those items." end
function Game.auctionSender() return str(rawget(_G, 'AUCTION_HOUSE_MAIL_SENDER')) or 'Auction House' end

-- Q-MAIL-07b: the mail window can close with no MAIL_CLOSED: its hiding is told too.
local hooked = false
function Game.watchMailFrame()
    local f = rawget(_G, 'MailFrame')
    if hooked or type(f) ~= 'table' or type(f.HookScript) ~= 'function' then return end
    hooked = true
    f:HookScript('OnHide', function() FS.bus.publish('Game.mailHidden') end)
end

-- Q-MAIL-05, 09: a letter: each stack picked up and laid in the next send slot (one that does not attach stops it and
-- clears the letter), never cash on delivery, then sent. Answered by MAIL_SEND_SUCCESS or MAIL_FAILED, or by nothing
-- (Q-MAIL-06). Returns false when a stack would not attach.
function Game.sendLetter(name, subject, parts, money)
    note('send to ' .. tostring(name) .. ': ' .. #parts .. ' stacks')
    call('ClearCursor')
    for i, p in ipairs(parts) do
        call('C_Container.PickupContainerItem', p.bag, p.slot)
        call('ClickSendMailItemButton', i)
        if Game.cursorHas() then
            call('ClearCursor')
            call('ClearSendMail')
            return false
        end
    end
    if (money or 0) > 0 then call('SetSendMailMoney', money) end
    call('SetSendMailCOD', 0)
    call('SendMail', name, subject, '')
    return true
end
function Game.clearLetter() call('ClearSendMail') end
-- Q-MAIL-01: 30c a stack, a gold-only mail one stamp.
Game.STAMP = 30
function Game.maxAttachments() return num(rawget(_G, 'ATTACHMENTS_MAX_SEND')) or 12 end

-- MAIL-23, Q-MAIL-11: the game's new-mail flag (the minimap letter), for the character logged in only; it lags an inbox
-- just emptied (Mail believes the inbox for 3 minutes). Who sent the latest mail (GetLatestThreeSenders), names only.
function Game.hasNewMail() return call('HasNewMail') and true or false end
function Game.latestSenders()
    local out, seen = {}, {}
    for _, s in ipairs({call('GetLatestThreeSenders')}) do
        if type(s) == 'string' and s ~= '' and not seen[s] then seen[s] = true; out[#out + 1] = s end
    end
    return out
end
