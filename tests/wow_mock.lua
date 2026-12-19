-- A small WoW client for Lua 5.1 tests. Enough API for the addon's data core: frames, events,
-- hooks, timers, bags, money, merchant, mail, trade skill marks, auction replicate scan, map.
M = {}
M.clock = 1000.0            -- GetTime
M.server = 1762300000       -- GetServerTime
M.money = 50000
M.frames = {}
M.timers = {}
M.printed = {}
M.name = 'Corwin Idlewood'
M.npcName, M.npcGUID = 'Innkeeper Firebrew', 'Creature-0-1-2-3-295-4'
M.bags = {[0] = {}}         -- bag -> slot -> {itemID=, count=}
M.bankOpen = false
M.bank = {[-1] = {}}
M.merchant = {}             -- index -> {name, price, qty, avail, itemID, stack}
M.inbox = {}                -- index -> {sender, subject, money, days, attachments, invoice={...}, items={{id,count}}}
M.sendItems = {}
M.sendMoney = 0
M.owned = {}
M.replicate = {}            -- list of {itemID, count, buyout, minBid, bid, owner, left}
M.items = {
    [2589] = {name = 'Linen Cloth', sell = 13, class = 7}, [159] = {name = 'Refreshing Spring Water', sell = 6, class = 0},
    [2770] = {name = 'Copper Ore', sell = 10, class = 7, sub = 7}, [2840] = {name = 'Copper Bar', sell = 20, class = 7, sub = 7}, [2835] = {name = 'Rough Stone', sell = 2, class = 7, sub = 7}, [2862] = {name = 'Rough Sharpening Stone', sell = 5, class = 7},
    [6948] = {name = 'Hearthstone', sell = 0, class = 15}, [4306] = {name = 'Silk Cloth', sell = 30, class = 7},
    [1179] = {name = 'Ice Cold Milk', sell = 31, class = 0}, [6256] = {name = 'Fishing Pole', sell = 1, class = 2},
    [14047] = {name = 'Runecloth', sell = 40, class = 7}, [12360] = {name = 'Arcanite Bar', sell = 500, class = 7}, [6889] = {name = 'Small Egg', sell = 5, class = 7},
    -- Gear with a random suffix: the replicate link and the item string carry suffix -17 ("of the Bear").
    [1234] = {name = 'Cutlass', sell = 150, class = 2, cls = 2, sub = 7, lvl = 17, ilvl = 22, q = 2, bind = 2, suffix = -17, suffixName = 'of the Bear'},
}
M.uncached = {}             -- itemID -> true while the client has not loaded the item (GetItemInfo returns nil); a load request clears it
M.loadRequests = {}
-- A link as the client writes it: item:id:enchant:gem1:gem2:gem3:gem4:suffix:unique:level.
function M.link(id, suffix)
    local it = M.items[id]
    local name = it and it.name or ('item ' .. tostring(id))
    -- Forever's rolls: an item with `rolls` (bonus -> name) links the roll as a bonus, the suffix field empty.
    if suffix and suffix ~= 0 and it and it.rolls and it.rolls[suffix] then
        return '|cff1eff00|Hitem:' .. id .. '::::::::14:1486:::1:' .. suffix .. '::::::|h[' .. name .. ' ' .. it.rolls[suffix] .. ']|h|r'
    end
    if suffix and suffix ~= 0 then
        if it and it.suffixName then name = name .. ' ' .. it.suffixName end
        return '|cff1eff00|Hitem:' .. id .. ':0:0:0:0:0:' .. suffix .. ':0:60|h[' .. name .. ']|h|r'
    end
    return '|cffffffff|Hitem:' .. id .. ':0:0:0:0:0:0:0:60|h[' .. name .. ']|h|r'
end
-- id and suffix from a number, an item string, a link or a key.
function M.parseItem(x)
    if type(x) == 'number' then return x, 0 end
    x = tostring(x)
    local str = x:match('item:[^|%s]+')
    if str then
        local f = {}
        for part in (str:sub(6) .. ':'):gmatch('([^:]*):') do f[#f + 1] = tonumber(part) or 0 end
        if (f[7] or 0) == 0 and (f[13] or 0) > 0 then return f[1], f[14] or 0 end   -- Forever: the roll is a bonus
        return f[1], f[7] or 0
    end
    local id, suffix = x:match('^(%d+):(%-?%d+)$')
    if id then return tonumber(id), tonumber(suffix) end
    return tonumber(x), 0
end
M.spells = {[159] = 430, [1179] = 433}

function print(...) local t = {} for i = 1, select('#', ...) do t[i] = tostring((select(i, ...))) end M.printed[#M.printed + 1] = table.concat(t, ' ') end
date = os.date; time = function() return M.server end
function GetTime() return M.clock end
function GetServerTime() return M.server end
function debugprofilestop() return 0 end
function GetBuildInfo() return '1.60.1', '70450', 'Oct 20 2026', 16001 end
function GetRealmName() return 'Normal' end
function GetCurrentRegionName() return 'US' end
function GetCurrentRegion() return 1 end
function UnitFactionGroup() return 'Alliance' end
function UnitName(unit) if unit == 'player' then return M.name elseif unit == 'npc' or unit == 'NPC' then return M.npcName end end
-- Each character name gets its own GUID, as in the game; the first name keeps the old fixed one.
M.defaultName = M.name
function UnitGUID(unit)
    if unit == 'player' then
        if M.name == M.defaultName then return 'Player-1-00000001' end
        local h = 0
        for i = 1, #M.name do h = (h * 31 + M.name:byte(i)) % 0x7fffffff end
        return string.format('Player-1-%08X', h)
    elseif unit == 'npc' then return M.npcGUID end
end
function UnitClass() return 'Druid', 'DRUID' end
function UnitRace() return 'Night Elf', 'NightElf' end
function UnitLevel() return 12 end
M.equipped = {}             -- inventory slot -> itemID worn
function GetInventoryItemID(unit, slot) if unit == 'player' then return M.equipped[slot] end end
function GetMoney() return M.money end
function GetSubZoneText() return 'Coldridge Valley' end
NUM_BAG_SLOTS = 4; NUM_BANKBAGSLOTS = 6; BANK_CONTAINER = -1; ATTACHMENTS_MAX_SEND = 12; ATTACHMENTS_MAX_RECEIVE = 16
ERR_TRADE_COMPLETE = 'Trade complete.'
AUCTION_EXPIRED_MAIL_SUBJECT = 'Auction expired: %s'
AUCTION_REMOVED_MAIL_SUBJECT = 'Auction cancelled: %s'
Enum = {BagIndex = {Bank = -1}, BankType = {Character = 0, Account = 1, Guild = 2}}
INVTYPE_HEAD, INVTYPE_CHEST = 'Head', 'Chest'
C_SuperTrack = {SetSuperTrackedUserWaypoint = function(on) M.supertrack = on end}
function GetSendMailPrice() return 30 end     -- 30 copper a mail on the live client, 2026-11-04
SlashCmdList = {}

C_Timer = {
    After = function(s, fn) M.timers[#M.timers + 1] = {at = M.clock + s, fn = fn} end,
    NewTicker = function(s, fn) local t = {at = M.clock + s, fn = fn, every = s}; M.timers[#M.timers + 1] = t; t.Cancel = function() t.dead = true end; return t end,
}
-- Fires every timer and ticker that comes due, in order, however far the clock jumps; the game
-- clock and the server clock move together while a timer runs, so tickers see the right 'now'.
function M.advance(seconds)
    local target = M.clock + seconds
    while true do
        local nextT
        for _, t in ipairs(M.timers) do if not t.dead and t.at <= target and (not nextT or t.at < nextT.at) then nextT = t end end
        if not nextT then break end
        local step = nextT.at - M.clock
        M.clock = nextT.at; M.server = M.server + step
        if nextT.every then nextT.at = nextT.at + nextT.every else nextT.dead = true end
        nextT.fn()
    end
    local step = target - M.clock
    M.clock = target; M.server = M.server + step
    local keep = {}
    for _, t in ipairs(M.timers) do if not t.dead then keep[#keep + 1] = t end end
    M.timers = keep
    for _, f in ipairs(M.frames) do if f.shown and f.scripts.OnUpdate then f.scripts.OnUpdate(f, seconds) end end
end
function M.settle() for i = 1, 10 do M.advance(0.5) end end

-- Frames answer every widget method with a no-op, and keep the few bits of state the addon reads.
local widget = {}
widget.__index = function(t, k)
    local v = rawget(widget, k)
    if v ~= nil then return v end
    return function() end
end
function widget:RegisterEvent(e) if M.badEvents and M.badEvents[e] then error('unknown event ' .. e) end self.events[e] = true end
function widget:UnregisterEvent(e) self.events[e] = nil end
function widget:SetScript(n, fn) self.scripts[n] = fn end
function widget:GetScript(n) return self.scripts[n] end
function widget:Show() self.shown = true end
function widget:Hide() self.shown = false end
function widget:IsShown() return self.shown end
function widget:IsEnabled() return self.enabled ~= false end
function widget:SetEnabled(on) self.enabled = on end
function widget:SetHeight(h) self.height = h end
function widget:SetSize(w, h) self.width, self.height = w, h end
function widget:GetHeight() return self.height or 400 end
function widget:GetWidth() return self.width or 600 end
function widget:SetText(t) self.text = t end
function widget:GetText() return self.text or '' end
function widget:GetPoint() return 'CENTER', nil, 'CENTER', 0, 0 end
function widget:GetFont() return 'Fonts\\FRIZQT__.TTF', 12, '' end
function widget:GetObjectType() return self.kind end
function widget:CreateTexture() return setmetatable({kind = 'Texture', events = {}, scripts = {}, shown = true}, widget) end
function widget:CreateFontString() return setmetatable({kind = 'FontString', events = {}, scripts = {}, shown = true}, widget) end
function widget:CreateMaskTexture() return setmetatable({kind = 'MaskTexture', events = {}, scripts = {}, shown = true}, widget) end
function widget:SetAttribute(k, v) local a = rawget(self, 'attrs') or {}; rawset(self, 'attrs', a); a[k] = v end
function widget:GetAttribute(k) local a = rawget(self, 'attrs'); return a and a[k] end
function CreateFrame(kind, name, parent, template)
    local f = setmetatable({kind = kind or 'Frame', events = {}, scripts = {}, shown = true, name = name, template = template}, widget)
    M.frames[#M.frames + 1] = f
    return f
end
UIParent = CreateFrame('Frame')
GameTooltip = CreateFrame('GameTooltip')
UISpecialFrames = {}
GameFontNormal, GameFontHighlight, GameFontNormalLarge, ChatFontNormal = {}, {}, {}, {}
function M.click(button) local fn = button.scripts.OnClick; if fn then fn(button) end end
function M.fire(event, ...)
    for _, f in ipairs(M.frames) do
        if f.events[event] and f.scripts.OnEvent then f.scripts.OnEvent(f, event, ...) end
    end
end

function hooksecurefunc(a, b, c)
    local t, name, fn
    if type(a) == 'table' then t, name, fn = a, b, c else t, name, fn = _G, a, b end
    local orig = t[name]
    t[name] = function(...) local r = {orig(...)}; fn(...); return unpack(r) end
end

-- Items
C_Item = {
    GetItemInfo = function(x)
        local id, suffix = M.parseItem(x)
        local it = id and M.items[id]; if not it or M.uncached[id] then return nil end
        local name = it.name
        if suffix ~= 0 and it.rolls and it.rolls[suffix] then name = name .. ' ' .. it.rolls[suffix]
        elseif suffix ~= 0 and it.suffixName then name = name .. ' ' .. it.suffixName end
        local link = suffix ~= 0 and M.link(id, suffix) or ('|Hitem:' .. id .. '|h[' .. it.name .. ']|h')
        return name, link, it.q or 1, it.ilvl or 5, it.lvl or 1, 'Class', 'Sub', it.stack or 20, '', 133, it.sell, it.cls or it.class, it.sub or 0, it.bind or 0
    end,
    GetItemInfoInstant = function(x) local id = M.parseItem(x); local it = id and M.items[id]; if not it then return nil end; return id, 'Class', 'Sub', it.equip or '', 133, it.cls or it.class, it.sub or 0 end,
    GetItemNameByID = function(id) local it = M.items[id]; return it and it.name end,
    GetItemClassInfo = function(c) return ({[0] = 'Consumable', [2] = 'Weapon', [4] = 'Armor', [7] = 'Trade Goods', [9] = 'Recipe', [15] = 'Miscellaneous'})[c] end,
    GetItemSubClassInfo = function(c, s) local t = {[0] = {[5] = 'Food & Drink', [0] = 'Explosives and Devices'}, [7] = {[5] = 'Cloth', [7] = 'Metal & Stone', [8] = 'Cooking'}, [4] = {[1] = 'Cloth', [2] = 'Leather'}}; return t[c] and t[c][s] end,
    GetItemSellPrice = function(id) local it = M.items[id]; return it and it.sell end,
    GetItemSpell = function(id) local s = M.spells[id]; if s then return 'Use', s end end,
    GetItemID = function(loc) local s = loc and M.bags[loc.bagID] and M.bags[loc.bagID][loc.slotIndex]; return s and s.itemID end,
    RequestLoadItemDataByID = function(id) M.loadRequests[#M.loadRequests + 1] = id; M.uncached[id] = nil end,
}
-- Containers
C_Container = {
    GetContainerNumSlots = function(bag)
        if bag == -1 or bag >= 5 then return M.bankOpen and 24 or 0 end
        if bag == 0 then return M.worldDown and 0 or 16 end
        return 0
    end,
    GetContainerItemInfo = function(bag, slot)
        local store = (bag == -1 or bag >= 5) and M.bank or M.bags
        local s = store[bag] and store[bag][slot]
        if not s then return nil end
        local link = s.suffix and M.link(s.itemID, s.suffix) or ('|Hitem:' .. s.itemID .. '|h[x]|h')
        return {itemID = s.itemID, stackCount = s.count, hyperlink = link, isLocked = s.locked or false, quality = 1, isBound = s.bound}
    end,
    UseContainerItem = function(bag, slot) M.sold[#M.sold + 1] = slot end,
    PickupContainerItem = function() end,
}
function M.give(id, n, bag, suffix)
    bag = bag or 0
    M.bags[bag] = M.bags[bag] or {}
    for slot = 1, 16 do
        local s = M.bags[bag][slot]
        if s and s.itemID == id and (s.suffix or 0) == (suffix or 0) then s.count = s.count + n; if s.count <= 0 then M.bags[bag][slot] = nil end; return end
    end
    if n > 0 then for slot = 1, 16 do if not M.bags[bag][slot] then M.bags[bag][slot] = {itemID = id, count = n, suffix = suffix}; return end end end
    error('no such item to remove: ' .. id)
end
function M.bagChanged() M.fire('BAG_UPDATE_DELAYED') end
function M.setMoney(m) M.money = m; M.fire('PLAYER_MONEY') end

-- Merchant
function GetMerchantNumItems() return #M.merchant end
-- The live client has no GetMerchantItemInfo global; C_MerchantFrame.GetItemInfo answers with a table.
C_MerchantFrame = {
    GetItemInfo = function(i) local m = M.merchant[i]; if not m then return end; return {name = m.name, texture = 'tex', price = m.price, stackCount = m.qty or 1, numAvailable = m.avail or -1, isPurchasable = true, isUsable = true, hasExtendedCost = m.extended or false} end,
}
function GetMerchantItemLink(i) local m = M.merchant[i]; return m and ('|Hitem:' .. m.itemID .. '|h[' .. m.name .. ']|h') end
function GetMerchantItemID(i) local m = M.merchant[i]; return m and m.itemID end
function GetMerchantItemMaxStack(i) local m = M.merchant[i]; return m and (m.stack or 5) end
function GetMerchantItemCostInfo(i) return 0 end
function CanMerchantRepair() return M.canRepair or false end
function BuyMerchantItem(i, qty) M.bought[#M.bought + 1] = {i, qty} end
function RepairAllItems() end
function PurchaseSlot() end
C_Map = {
    GetBestMapForUnit = function() return M.mapID or 27 end,
    GetPlayerMapPosition = function() return {x = M.px or 0.5, y = M.py or 0.4} end,
    GetMapInfo = function(id) return {name = M.zone or 'Dun Morogh', mapType = 3, parentMapID = 13} end,
    GetWorldPosFromMapPos = function(map, pos) return M.continent or 0, {x = (pos.x or 0) * 10000, y = (pos.y or 0) * 10000} end,
    CanSetUserWaypointOnMap = function() return true end,
    SetUserWaypoint = function(point) M.waypoint = point end,
    ClearUserWaypoint = function() M.waypoint = nil end,
}
-- Trainer
M.trainer = {}
function GetNumTrainerServices() return #M.trainer end
function GetTrainerServiceInfo(i) local t = M.trainer[i]; return t.name, t.rank, t.category or 'available' end
function GetTrainerServiceCost(i) return M.trainer[i].cost end
function GetTrainerServiceSkillReq(i) return M.trainer[i].skill, M.trainer[i].req, true end
function GetTrainerServiceLevelReq(i) return M.trainer[i].level end
function GetTrainerServiceItemLink(i) return nil end
function IsTradeskillTrainer() return M.tradeskillTrainer or false end
M.trainerFilters = {available = true, unavailable = false, used = false}
function GetTrainerServiceTypeFilter(kind) return M.trainerFilters[kind] end
function SetTrainerServiceTypeFilter(kind, on) M.trainerFilters[kind] = on == 1 or on == true end
-- Mail sending
M.picked, M.attached, M.sent = nil, {}, {}
M.sendMoneySet = 0
function ClearCursor() M.picked = nil end
C_Container.PickupContainerItem = function(bag, slot) M.picked = {bag, slot} end
function ClickSendMailItemButton(i) if M.picked then M.attached[i] = M.picked; M.picked = nil end end
function SetSendMailMoney(c) M.sendMoneySet = c end
function SendMail(to, subject, body) M.sent[#M.sent + 1] = {to = to, subject = subject, items = M.attached, money = M.sendMoneySet}; M.money = M.money - (M.sendMoneySet or 0) - 30; M.attached = {}; M.sendMoneySet = 0 end
function AutoLootMailItem(i) local m = M.inbox[i]; if m then M.looted = (M.looted or 0) + 1; for _, it in ipairs(m.items or {}) do M.give(it[1], it[2]) end; M.money = M.money + (m.money or 0); table.remove(M.inbox, i) end end
function TakeInboxMoney(i) local m = M.inbox[i]; if m then M.money = M.money + (m.money or 0); m.money = 0; if not (m.items and #m.items > 0) then table.remove(M.inbox, i) end end end
C_Container.GetContainerNumFreeSlots = function(bag) if bag ~= 0 then return 0, 0 end; local used = 0; for _ in pairs(M.bags[0] or {}) do used = used + 1 end; return 16 - used, 0 end
-- Mail
function GetInboxNumItems() return #M.inbox, #M.inbox end
function UnitClass() return 'Druid', 'DRUID' end
function GetInboxHeaderInfo(i) local m = M.inbox[i]; if not m then return end; return nil, nil, m.sender, m.subject, m.money or 0, m.cod or 0, m.days or 29, m.items and #m.items or 0 end
function GetInboxInvoiceInfo(i) local m = M.inbox[i]; local v = m and m.invoice; if not v then return nil end; return v.type, v.name, nil, v.bid, v.buyout, v.deposit, v.fee, nil, nil, nil, v.count end
function GetInboxItemLink(i, a) local m = M.inbox[i]; local it = m and m.items and m.items[a]; return it and ('|Hitem:' .. it[1] .. '|h[x]|h') end
function GetInboxItem(i, a) local m = M.inbox[i]; local it = m and m.items and m.items[a]; if it then return M.items[it[1]].name, it[1], 'tex', it[2] end end
function TakeInboxItem(i, a) end
function GetSendMailItem(i) local it = M.sendItems[i]; if it then return M.items[it[1]].name, it[1], 'tex', it[2] end end
function GetSendMailMoney() return M.sendMoney end
function GetSendMailCOD() return 0 end
-- Auction house
M.searches, M.posts, M.bids, M.commodityResults, M.itemResults = {}, {}, {}, {}, {}
M.commodities = setmetatable({}, {__index = function() return true end})   -- itemID -> is commodity
C_AuctionHouse = {
    QueryOwnedAuctions = function() end,
    GetOwnedAuctions = function() return M.owned end,
    ReplicateItems = function() M.replicateCalled = (M.replicateCalled or 0) + 1 end,
    GetNumReplicateItems = function() return #M.replicate end,
    GetReplicateItemInfo = function(i) local r = M.replicate[i + 1]; if not r then return end; return M.items[r[1]] and M.items[r[1]].name, 'tex', r[2], 1, true, 1, 1, r[4] or 0, 1, r[3] or 0, r[5] or 0, nil, nil, r[6], nil, nil, r[1], true end,
    GetReplicateItemTimeLeft = function(i) local r = M.replicate[i + 1]; return r and r[7] or 3 end,
    GetReplicateItemLink = function(i) local r = M.replicate[i + 1]; if not r then return nil end; local it = M.items[r[1]]; return M.link(r[1], r[8] or (it and it.suffix) or 0) end,
    GetItemCommodityStatus = function(id) return M.commodities[id] and 2 or 1 end,
    MakeItemKey = function(id) return {itemID = id} end,
    SendSellSearchQuery = function(key) M.searches[#M.searches + 1] = key.itemID end,
    SendSearchQuery = function(key) M.searches[#M.searches + 1] = key.itemID end,
    GetCommoditySearchResultsQuantity = function(id) return #(M.commodityResults[id] or {}) end,
    GetCommoditySearchResultInfo = function(id, i) return (M.commodityResults[id] or {})[i] end,
    GetItemSearchResultsQuantity = function(key) return #(M.itemResults[key.itemID] or {}) end,
    GetItemSearchResultInfo = function(key, i) return (M.itemResults[key.itemID] or {})[i] end,
    PostItem = function(loc, d, q, bid, buyout) M.posts[#M.posts + 1] = {loc.bagID, loc.slotIndex, d, q, buyout, bid}; return true end,
    PostCommodity = function(loc, d, q, unit) M.posts[#M.posts + 1] = {loc.bagID, loc.slotIndex, d, q, unit}; return true end,
    StartCommoditiesPurchase = function(id, q) M.started = {id, q} end,
    ConfirmCommoditiesPurchase = function(id, q) M.confirmed = {id, q} end,
    CancelCommoditiesPurchase = function() M.cancelled = true end,
    PlaceBid = function(auction, amount) M.bids[#M.bids + 1] = {auction, amount} end,
    CalculateItemDeposit = function() return 15 end, CalculateCommodityDeposit = function() return 10 end,
}
ItemLocation = {CreateFromBagAndSlot = function(_, b, s) return {bagID = b, slotIndex = s} end}
M.sold, M.bought = {}, {}
-- Trade
function GetTradePlayerItemInfo() end
function GetTradeTargetItemInfo() end
function GetPlayerTradeMoney() return 0 end
function GetTargetTradeMoney() return 0 end
-- The live client's bank is tabs: no GetNumBankSlots or GetBankSlotCost, C_Bank instead.
M.bankTabCost = {[0]=1000, 10000, 100000, 250000, 250000, 250000}
C_Bank = {
    FetchNumPurchasedBankTabs = function() return M.bankSlots or 2 end,
    HasMaxBankTabs = function() return M.bankFull or false end,
    FetchNextPurchasableBankTabData = function() return {bankType = 0, tabCost = M.bankTabCost[M.bankSlots or 2]} end,
    FetchPurchasedBankTabData = function() local out = {}; for i = 1, (M.bankSlots or 2) do out[i] = {ID = 5 + i, bankType = 0, name = 'Tab ' .. i} end; return out end,
    PurchaseBankTab = function() end,
}

-- Load the addon in TOC order with a shared namespace, as the client would.
-- Files the tests leave out: the guide's data (GuideData.lua) would change every "nearest" and every
-- seller; the guide's tests give it small tables of their own, and one test loads the real file.
M.SKIP_FILES = {['GuideData.lua'] = true, [ [[Data\QuestieData.lua]] ] = true}   -- DATA-19: QuestieDB's NPCs too (the toc's line)
function M.loadAddon(dir, name)
    local toc = io.open(dir .. '/' .. name .. '.toc'):read('*a')
    local ns = {}
    for line in toc:gmatch('[^\r\n]+') do
        if line:match('%.lua$') and not M.SKIP_FILES[line] then
            local f = assert(loadfile(dir .. '/' .. line))
            f(name, ns)
        end
    end
    -- The visit planner (Visit.lua) stands aside unless a test asks for it (M.visits = true): the
    -- mock always has a position, out of any town, and the older tests are of the rows themselves.
    if ns.Visit and not M.visits then ns.Visit.off = true end
    return ns
end
function M.load(dir)
    M.ns = M.loadAddon(dir, 'ArthasForever')
    return M.ns
end
-- Profession window: M.tradeskill = {name=, skill=, max=, recipes={[spellID]={name=, learned=, diff=, item=, qty=, reagents={{itemID, qty}}}}}
M.tradeskill = nil
M.crafted = {}
M.addonMessages = {}
M.channels = {}
M.inGuild, M.inGroup, M.inRaid = false, false, false
function IsInGuild() return M.inGuild end
M.afk = false
M.sounds = {}
M.reloads = 0
function UnitIsAFK(unit) return M.afk end
function PlaySound(id, ch) M.sounds[#M.sounds + 1] = id; return true end
SOUNDKIT = {RAID_WARNING = 8959, ALARM_CLOCK_WARNING_3 = 12889}
function ReloadUI() M.reloads = M.reloads + 1 end
function IsInGroup() return M.inGroup end
function IsInRaid() return M.inRaid end
function GetChannelName(name) for i, n in ipairs(M.channels) do if n == name then return i, n end end; return 0 end
function JoinChannelByName(name) M.channels[#M.channels + 1] = name end
C_ChatInfo = {
    RegisterAddonMessagePrefix = function(prefix) M.prefix = prefix; M.prefixes = M.prefixes or {}; M.prefixes[prefix] = true; return true end,
    SendAddonMessage = function(prefix, text, channel, target) M.addonMessages[#M.addonMessages + 1] = {prefix, text, channel, target}; return 0 end,
}
C_TradeSkillUI = {
    GetBaseProfessionInfo = function() local t = M.tradeskill; return t and {professionName = t.name, skillLevel = t.skill, maxSkillLevel = t.max, professionID = 1} end,
    GetChildProfessionInfo = function() return nil end,
    OpenTradeSkill = function(id) M.openedSkillLine = id end,
    SetRecipeItemNameFilter = function(name) M.recipeFilter = name end,
    GetAllRecipeIDs = function() local out = {}; for id in pairs(M.tradeskill and M.tradeskill.recipes or {}) do out[#out + 1] = id end; table.sort(out); return out end,
    GetRecipeInfo = function(id) local r = M.tradeskill and M.tradeskill.recipes[id]; return r and {recipeID = id, name = r.name, learned = r.learned ~= false, relativeDifficulty = r.diff, icon = 'tex', numSkillUps = 1, categoryID = r.category} end,
    GetCategoryInfo = function(id) return M.categories and M.categories[id] end,         -- M.categories[id] = {name=, parentCategoryID=}
    GetRecipeSchematic = function(id)
        local r = M.tradeskill and M.tradeskill.recipes[id]; if not r then return end
        local slots = {}
        for _, g in ipairs(r.reagents or {}) do slots[#slots + 1] = {reagents = {{itemID = g[1]}}, quantityRequired = g[2], reagentType = 1} end
        return {recipeID = id, outputItemID = r.item, quantityMin = r.qty or 1, quantityMax = r.qty or 1, reagentSlotSchematics = slots}
    end,
    GetRecipeItemLink = function(id) local r = M.tradeskill and M.tradeskill.recipes[id]; return r and r.item and ('|Hitem:' .. r.item .. '|h[x]|h') end,
    -- What the window prints under "Requires:": {name, met, type} (type 1 a tool, 0 a place to stand).
    GetRecipeRequirements = function(id) local r = M.tradeskill and M.tradeskill.recipes[id]; return r and r.requires or {} end,
    CraftRecipe = function(id, n) M.crafted[#M.crafted + 1] = {id, n} end,
    GetRecipeCooldown = function(id) local r = M.tradeskill and M.tradeskill.recipes[id]; if not r or r.cooldown == nil then return nil end; return r.cooldown, r.isDay or false, r.charges, r.maxCharges end,
}
return M
