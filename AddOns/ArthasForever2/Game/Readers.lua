-- Readers: the game into facts. One reader per kind; each applies its quirks (QUIRKS.md) and writes
-- the whole fact, so the store's change check decides whether a new plan is needed.
local _, NS = ...
local G, U = NS.Game, NS.U
local R = {}
NS.Readers = R

local function store() return NS.store end
local function me() return G.charKey() end

-- Who: name, class, race, faction, level, gold.
-- MONEY-30 (11-27: "5 yes"; 58 of 255 builds were his gold alone): a change of gold alone is written (and the plan built
-- again) only when it crosses a line the last plan drew, at a counter's window, or once R.MONEY_CATCHUP s old.
R.MONEY_CATCHUP = 300
function R.goldMatters(old, new)
    local Sd = NS.Sched
    if Sd and Sd.openWindow then
        local ok, w = pcall(Sd.openWindow)
        if ok and w then return true end
    end
    local plan = NS.plan
    local band = type(plan) == 'table' and type(plan.goldBand) == 'table' and plan.goldBand[me()] or nil
    if not band then return true end
    local d = (new or 0) - (old or 0)
    if band.low and d < -band.low then return true end
    if band.high and d >= band.high then return true end
    return false
end
function R.identity()
    local _, class = G.call('UnitClass', 'player')
    local _, race = G.call('UnitRace', 'player')
    local v = {
        name = G.name(), realm = G.realm(), market = G.market(), class = class, race = race,
        faction = G.call('UnitFactionGroup', 'player'), level = G.call('UnitLevel', 'player'),
        money = G.call('GetMoney') or 0,
    }
    local old = store():get('identity', me())
    if type(old) == 'table' and old.money ~= v.money then
        local only = true
        for _, k in ipairs({'name', 'realm', 'market', 'class', 'race', 'faction', 'level'}) do
            if old[k] ~= v[k] then only = false end
        end
        if only and not R.goldMatters(old.money, v.money) then
            R.goldHeldAt = R.goldHeldAt or G.clock()
            if G.clock() - R.goldHeldAt < R.MONEY_CATCHUP then
                if not R.goldTimer and C_Timer and C_Timer.After then                     -- caught up at the latest then
                    R.goldTimer = true
                    C_Timer.After(R.MONEY_CATCHUP - (G.clock() - R.goldHeldAt) + 1, function()
                        R.goldTimer = nil
                        pcall(R.identity)
                    end)
                end
                return true
            end
        end
    end
    R.goldHeldAt = nil
    store():set('identity', me(), v)
end

---------------------------------------------------------------------------------------------------
-- Item info (Q-ITEM-01..03, 25): read once an item is seen; an item not loaded is asked for and read
-- when the client sends it, a burst settling 3 s first. Nothing is stored for an item not loaded.
local asked, pendingInfo = {}, {}
function R.readInfo(id)
    id = tonumber(id)
    if not id then return false end
    local name, _, quality, ilvl, req, _, _, stack, equip, _, sell, class, sub, bind = G.call('C_Item.GetItemInfo', id)
    if not name then
        if not asked[id] then
            asked[id] = true
            G.call('C_Item.RequestLoadItemDataByID', id)
        end
        return false
    end
    asked[id] = nil
    local spellName, spell = G.call('C_Item.GetItemSpell', id)
    local read = store():get('item', tostring(id))
    store():set('iteminfo', tostring(id), {name = name, quality = quality, ilvl = ilvl, req = req, stack = stack,
        equip = equip ~= '' and equip or nil, sell = sell, class = class, sub = sub, bind = bind,
        use = (spell or spellName) and true or nil, spell = spellName,
        classes = type(read) == 'table' and read.classes or nil,               -- GEAR-05b: the last tooltip read's
        reqProf = type(read) == 'table' and read.reqProf or nil,               -- GEAR-05c: "Requires Engineering (100)"
        reqSkill = type(read) == 'table' and read.reqSkill or nil})
    R.readFlags(id)
    return true
end

-- Tooltip flags (Q-ITEM-06, 13, 14, 16): read through C_TooltipInfo; "Retrieving..." is unknown.
local FLAG_LINES = {
    {'open', function(t) return t == (ITEM_OPENABLE or '<Right Click to Open>') end},
    {'camp', function(t) return t:lower():find('campfire', 1, true) ~= nil end},
    {'questStart', function(t) return t == (ITEM_STARTS_QUEST or 'This Item Begins a Quest') end},
    {'scarce', function(t) return t:lower():find('scarce', 1, true) ~= nil end},
    {'unique', function(t) return t == (ITEM_UNIQUE or 'Unique') end},
    {'locked', function(t) return t == (LOCKED or 'Locked') end},
    {'wellFed', function(t) return t:find('Well Fed', 1, true) ~= nil end},
}
function R.readFlags(id)
    local data = G.call('C_TooltipInfo.GetItemByID', id)
    local lines = data and data.lines
    if not lines or #lines < 2 then return false end
    local first = lines[1] and lines[1].leftText
    if not first or first:find('Retrieving', 1, true) then return false end
    local flags = {tooltip = true, v = R.FLAGS_V}
    local all = {}
    for _, l in ipairs(lines) do
        local t = (l.leftText or ''):gsub('|c%x%x%x%x%x%x%x%x', ''):gsub('|r', '')
        all[#all + 1] = t
        for _, f in ipairs(FLAG_LINES) do if f[2](t) then flags[f[1]] = true end end
        local slots = t:match('^(%d+) Slot')
        if slots then flags.bagSlots = tonumber(slots) end
        local lock = t:match('Requires Pick Lock %((%d+)%)')              -- BAG-32: the skill the lock needs
        if lock then flags.lockSkill = tonumber(lock) end
        local lure = t:match('increases Fishing by (%d+)')                 -- FIGHT-43: a fishing lure
        if lure then flags.lure = tonumber(lure) end
        local fishReq = t:match('^Requires Fishing %((%d+)%)')
        if fishReq then flags.reqFishing = tonumber(fishReq) end
        -- PROF-28a: the skill a recipe (or anything) asks, "Requires Cooking (60)" (11-16: Blood Sausage)
        local reqProf, reqSkill = t:match('^Requires (.-) %((%d+)%)$')
        if reqProf and reqProf ~= 'Pick Lock' then flags.reqProf, flags.reqSkill = reqProf, tonumber(reqSkill) end
        local cl = R.classesOf(t)                                        -- GEAR-05b: "Classes: Rogue"
        if cl then flags.classes = cl end
    end
    -- A Waylaid Crate's bundles (Q-ITEM-15): "... the following list: - 2 Cured Light Hide - 20 Bolt of
    -- Linen Cloth". A name resolves only once the item is cached; a miss is read again later.
    -- CRATE-10 (11-17): one bundle a line after "following list:" (or several on its own line), up to the first
    -- line that is not one: joined, the next line ran into the last name ("Bronze Bar Requires Level 10").
    local function addBundle(qty, name)
        name = tostring(name):gsub('%s+$', '')
        local _, link = G.call('C_Item.GetItemInfo', name)
        flags.bundles[#flags.bundles + 1] = {qty = tonumber(qty), name = name, item = link and U.itemKey(link) or nil}
    end
    for i, t in ipairs(all) do
        local rest = t:match('following list:%s*(.*)$')
        if rest then
            flags.bundles = {}
            for qty, name in (' ' .. rest):gmatch('%-%s*(%d+)%s+(.-)%s*%f[%-%z]') do addBundle(qty, name) end
            for j = i + 1, #all do
                local qty, name = all[j]:match('^%s*%-%s*(%d+)%s+(.-)%s*$')
                if not qty then break end
                addBundle(qty, name)
            end
            if #flags.bundles == 0 then flags.bundles = nil end
            break
        end
    end
    -- CRATE-02b (11-26: "3. yes"): a writ's tooltip kept whole: its order, read before its filling is built
    if tostring(first):find('Writ', 1, true) then flags.writText = all end
    local old = store():get('item', tostring(id))
    local KEEP = {refuse = true, campProf = true, campSkill = true, commodity = true, gearLevel = true, crate = true,
        open = true, locked = true, slotRead = true,                     -- the slot's read (Q-ITEM-16a)
        noDisenchant = true,                                             -- PROF-47a: the game refused it
        bundles = true}                                                  -- CRATE-10: a read without the list keeps it
    if old then for k, v in pairs(old) do if flags[k] == nil and KEEP[k] then flags[k] = v end end end
    store():set('item', tostring(id), flags)
    -- GEAR-05b: the classes go on the item's info too, where every gear check reads it (Gear.canWear)
    local ii = store():get('iteminfo', tostring(id))
    if ii and (R.classSig(ii.classes) ~= R.classSig(flags.classes) or ii.reqProf ~= flags.reqProf
            or ii.reqSkill ~= flags.reqSkill) then                                -- GEAR-05c: and a skill it asks
        local n = U.copy(ii)
        n.classes = flags.classes
        n.reqProf, n.reqSkill = flags.reqProf, flags.reqSkill
        store():set('iteminfo', tostring(id), n)
    end
    return true
end

-- GEAR-05b (11-23, Ashgrove, a shaman, told to put on a Red Defias Mask whose tooltip says "Classes: Rogue" in red;
-- three "Could not put on" lines): the classes a piece is for, as the game's tooltip line names them ("Classes:
-- Warrior, Paladin"), read into class tokens {ROGUE = true}; nil for a line that is not one.
function R.classesOf(t)
    local pre = tostring(ITEM_CLASSES_ALLOWED or 'Classes: %s'):gsub('%%s.*$', '')
    if pre == '' or t:sub(1, #pre) ~= pre then return nil end
    local byName = {}
    for _, names in ipairs({LOCALIZED_CLASS_NAMES_MALE or {}, LOCALIZED_CLASS_NAMES_FEMALE or {}}) do
        for token, name in pairs(names) do byName[name] = token end
    end
    local out, any = {}, false
    for name in t:sub(#pre + 1):gmatch('[^,]+') do
        name = name:gsub('^%s+', ''):gsub('%s+$', '')
        if name ~= '' then
            out[byName[name] or name:upper():gsub('%s', '')] = true
            any = true
        end
    end
    return any and out or nil
end
function R.classSig(c)
    if type(c) ~= 'table' then return '' end
    local list = {}
    for k in pairs(c) do list[#list + 1] = tostring(k) end
    table.sort(list)
    return table.concat(list, ',')
end

-- What a tooltip read knows; a read from an older version is read again once (a lure's bonus, a
-- lock's skill came later, 11-16; a recipe's skill, PROF-28a, 11-16; the classes a piece is for, GEAR-05b, 11-23).
R.FLAGS_V = 4

-- GEAR-05c (11-27: "still asking me to put on the goggles i can't wear": their tooltip, read before 0.7.281, had
-- "Requires Engineering (100)" in the item's flags but never on its info, where the gear checks read it): what the
-- tooltip read says of the classes and the skill a piece asks goes on its info whenever they differ.
function R.syncInfo(id, f)
    local ii = store():get('iteminfo', tostring(id))
    if not (ii and type(f) == 'table') then return false end
    if ii.reqProf == f.reqProf and ii.reqSkill == f.reqSkill and R.classSig(ii.classes) == R.classSig(f.classes) then
        return false
    end
    local n = U.copy(ii)
    n.reqProf, n.reqSkill, n.classes = f.reqProf, f.reqSkill, f.classes
    store():set('iteminfo', tostring(id), n)
    return true
end

-- Every item id a fact holds gets its info, and its tooltip read at the current version.
-- CRATE-10a (11-17: "4 item 4382" for Bumblewit's Journeyman Parts crate, its name never asked): a crate's bundle
-- items get their info too, so the plan can name, price and buy them (Q-ITEM-02: asked, answered later).
function R.askBundles(id)
    local f = store():get('item', tostring(id))
    for _, b in ipairs(type(f) == 'table' and f.bundles or {}) do
        local bid = b.item and U.itemId(b.item)
        if bid and not store():get('iteminfo', tostring(bid)) then pcall(R.readInfo, bid) end
    end
end
function R.ensureInfo(ids)
    for id in pairs(ids) do
        if not store():get('iteminfo', tostring(id)) then
            R.readInfo(id)
        else
            local f = store():get('item', tostring(id))
            if not f or not f.tooltip or (f.v or 1) < R.FLAGS_V then R.readFlags(id)       -- a slot's read is no tooltip read
            else R.syncInfo(id, f) end                                                       -- GEAR-05c: read before the copy
        end
        R.askBundles(id)
    end
end
local function idsOf(containers, out)
    out = out or {}
    for _, c in pairs(containers or {}) do
        if type(c) == 'table' then
            for _, it in pairs(c.items or {}) do local id = U.itemId(it.item); if id then out[id] = true end end
            if c.bag then local id = U.itemId(c.bag); if id then out[id] = true end end
        end
    end
    return out
end

---------------------------------------------------------------------------------------------------
-- Bags: 0 to NUM_TOTAL_EQUIPPED_BAG_SLOTS (the reagent bag is 5), never a negative id such as the
-- keyring, whose key-only slots read as room (Q-BAG-01, Q-BAG-04).
function R.bagIds()
    local n = NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4
    local ids = {}
    for b = 0, n do ids[#ids + 1] = b end
    local reagent = Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag
    if reagent and reagent > n then ids[#ids + 1] = reagent end
    return ids
end

local function reagentBag(bag)
    local reagent = Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag or 5
    return bag == reagent and (NUM_TOTAL_EQUIPPED_BAG_SLOTS or 0) >= reagent
end

-- The slot's own tooltip (Q-ITEM-16a): "<Right Click to Open>" shows only there on Forever, not in
-- the item's tooltip by id (11-16: the Small Barnacled Clams were read without it and went to the
-- vendor; the old addon read the slot). Read once per item id when the slot may hold loot (hasLoot
-- not false), and every time for an item that can be locked: BAG-32, Q-OTHER-21, whether this very
-- box is still locked (a locked box reads "has loot" too).
function R.slotLines(bag, slot)
    local data = G.call('C_TooltipInfo.GetBagItem', bag, slot)
    local lines = data and data.lines
    if not lines or #lines < 2 then return nil end
    local first = lines[1] and lines[1].leftText
    if not first or first:find('Retrieving', 1, true) then return nil end
    local out = {}
    for _, l in ipairs(lines) do
        out[#out + 1] = (l.leftText or ''):gsub('|c%x%x%x%x%x%x%x%x', ''):gsub('|r', '')
    end
    return out
end
function R.readSlot(bag, slot, info, entry)
    local key = tostring(info.itemID)
    local f = store():get('item', key)
    local lockable = f and f.locked
    if not lockable and (info.hasLoot == false or (f and f.slotRead)) then return end
    local lines = R.slotLines(bag, slot)
    if not lines then return end                                   -- not loaded: asked again next read
    local open, locked = false, false
    for _, t in ipairs(lines) do
        if t == (ITEM_OPENABLE or '<Right Click to Open>') or t:find('Right Click to Open', 1, true) then open = true end
        if t == (LOCKED or 'Locked') then locked = true end
    end
    if lockable or locked then entry.lockedBox = locked end
    local nf = U.copy(f or {})
    local changed = not nf.slotRead
    nf.slotRead = true
    if open and not nf.open then nf.open, changed = true, true end
    if locked and not nf.locked then nf.locked, changed = true, true end
    if changed then store():set('item', key, nf) end
end

-- One container: size, family (0 a plain bag, Q-BAG-05), the bag item worn in it, and its stacks.
local function readContainer(bag, worn)
    local size = G.call('C_Container.GetContainerNumSlots', bag) or 0
    if size <= 0 then return nil end
    local _, family = G.call('C_Container.GetContainerNumFreeSlots', bag)
    local items = {}
    for slot = 1, size do
        local info = G.call('C_Container.GetContainerItemInfo', bag, slot)
        if type(info) == 'table' and info.itemID then
            items[slot] = {item = U.itemKey(info.hyperlink) or tostring(info.itemID),
                count = info.stackCount or 1, bound = info.isBound or nil, link = info.hyperlink}
            -- AH-21b: a damaged piece the house refuses until it is repaired (11-17: error 13 each visit)
            local cur, max = G.call('C_Container.GetContainerItemDurability', bag, slot)
            if type(cur) == 'number' and type(max) == 'number' and max > 0 and cur < max then items[slot].damaged = true end
            R.readSlot(bag, slot, info, items[slot])
        end
    end
    local c = {size = size, family = family or 0, reagent = reagentBag(bag) or nil, items = items}
    if worn and bag > 0 then
        local inv = G.call('C_Container.ContainerIDToInventoryID', bag)
        local id = inv and G.call('GetInventoryItemID', 'player', inv)
        if id then c.bag = tostring(id) end
    end
    return c
end
R.readContainer = readContainer

-- The backpack reads 0 slots until the client is ready (Q-BAG-14): then nothing is written.
function R.bags()
    if (G.call('C_Container.GetContainerNumSlots', 0) or 0) == 0 then return false end
    local out = {}
    for _, bag in ipairs(R.bagIds()) do out[bag] = readContainer(bag, true) end
    store():set('bags', me(), out)
    R.ensureInfo(idsOf(out))
    return true
end

-- Worn gear, its durability (Q-ITEM-26) and the ammo slot (Q-ITEM-23).
R.SLOTS = 19
function R.equipped()
    local out, ids = {}, {}
    for slot = 0, R.SLOTS do
        local id = G.call('GetInventoryItemID', 'player', slot)
        if id then
            local link = G.call('GetInventoryItemLink', 'player', slot)
            local e = {item = U.itemKey(link) or tostring(id), link = link}
            local cur, max = G.call('GetInventoryItemDurability', slot)
            if max and max > 0 then e.dur, e.durMax = cur, max end
            if slot == 0 then e.count = G.call('GetInventoryItemCount', 'player', 0) end
            out[slot] = e
            ids[id] = true
        end
    end
    store():set('equipped', me(), out)
    R.ensureInfo(ids)
end

---------------------------------------------------------------------------------------------------
-- The bank, only while it is open (Q-BANK-02..04): tabs when the client sells tabs (Q-BANK-01), else
-- the main bank and the bank bag slots after the equipped bags.
R.bankOpen = false
function R.bankIds()
    local ids = {}
    local tabs = C_Bank and C_Bank.FetchPurchasedBankTabData and Enum and Enum.BankType
        and G.call('C_Bank.FetchPurchasedBankTabData', Enum.BankType.Character)
    if type(tabs) == 'table' and #tabs > 0 then
        for _, t in ipairs(tabs) do ids[#ids + 1] = t.ID end
        return ids, true
    end
    ids[1] = (Enum and Enum.BagIndex and Enum.BagIndex.Bank) or BANK_CONTAINER or -1
    local first = (NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4) + 1
    for b = first, first + (NUM_BANKBAGSLOTS or 6) - 1 do ids[#ids + 1] = b end
    return ids, false
end
function R.bank()
    if not R.bankOpen then return false end
    local out = {}
    local ids, tabs = R.bankIds()
    -- BANK-18c (11-25: "it wouldn't auto manage and equip the bigger bank bags"): on Forever's tab bank too, the bag in
    -- each tab's own equipment slot is read (as Bagnon reads it); a tab with no slots is an empty bank bag slot
    local empty = {}
    for _, bag in ipairs(ids) do
        out[bag] = readContainer(bag, bag >= 0)
        if tabs and not out[bag] then empty[#empty + 1] = bag end
    end
    local owned, full = G.call('GetNumBankSlots')
    local cost = owned and G.call('GetBankSlotCost', owned)
    out.slots = {owned = owned, full = full, nextCost = cost, tabs = tabs or nil, emptyTabs = #empty > 0 and empty or nil}
    store():set('bank', me(), out)
    R.ensureInfo(idsOf(out))
    return true
end

---------------------------------------------------------------------------------------------------
-- The mailbox, while open (Q-MAIL-14, 20): each mail's sender, money, COD, days and items.
R.mailOpen = false
function R.mailbox()
    if not R.mailOpen then return false end
    local n, total = G.call('GetInboxNumItems')
    n = n or 0
    local mails, ids, takeable = {}, {}, 0
    local X = NS.ExecMail
    for i = 1, n do
        local _, _, sender, subject, money, cod, days, count = G.call('GetInboxHeaderInfo', i)
        local m = {sender = sender, subject = subject, money = money or 0, cod = cod or 0, days = days, items = {}}
        -- what the collect button takes (ExecMail's takeable): never COD, never a lone carried totem
        if m.cod <= 0 and (m.money > 0 or ((count or 0) > 0
                and not (X and X.onlyCarriedTotems and X.onlyCarriedTotems(i, count)))) then
            takeable = takeable + 1
        end
        if (count or 0) > 0 then
            for a = 1, (ATTACHMENTS_MAX_RECEIVE or 16) do
                local _, id, _, num = G.call('GetInboxItem', i, a)
                if id then
                    local link = G.call('GetInboxItemLink', i, a)
                    m.items[#m.items + 1] = {item = U.itemKey(link) or tostring(id), count = num or 1, link = link, slot = a}
                    ids[id] = true
                end
            end
        end
        mails[i] = m
    end
    store():set('mailbox', me(), {mails = mails})
    R.ensureInfo(ids)
    -- Q-MAIL-11: the inbox seen whole with nothing to take; the game's flag lags it
    if takeable == 0 and (not total or n >= total) then
        R.inboxEmptyAt = G.now()
        R.soon('mailFlag', 0)
    end
    return true
end

-- MAIL-23, Q-MAIL-11: the game's new-mail flag (the minimap letter), for the character logged in: mail
-- from the house or a stranger has no transit (11-17: "logged in and didn't check my mail on purpose
-- to see where it would land... and todo never had me go get my mail"). The flag lags an inbox just
-- emptied, so for 3 minutes after the inbox was seen with nothing to take the inbox is believed.
R.MAIL_LAG = 180
function R.mailFlag()
    local old = store():get('mailFlag', me())
    local emptyAt = R.inboxEmptyAt or (type(old) == 'table' and old.emptyAt) or nil
    local new = G.call('HasNewMail') and true or false
    local quiet = emptyAt and G.now() - emptyAt < R.MAIL_LAG
    if new and quiet then
        new = false
        if not R.flagAgain then                      -- read again when the 3 minutes are up
            R.flagAgain = true
            C_Timer.After(R.MAIL_LAG - (G.now() - emptyAt) + 1, function() R.flagAgain = false; R.soon('mailFlag', 0) end)
        end
    end
    local v = {new = new, emptyAt = quiet and emptyAt or nil}
    if new then
        local from, seen = {}, {}
        for _, s in ipairs({G.call('GetLatestThreeSenders')}) do
            if type(s) == 'string' and s ~= '' and not seen[s] then seen[s] = true; from[#from + 1] = s end
        end
        if #from > 0 then v.from = from end
    end
    store():set('mailFlag', me(), v)
    return true
end

---------------------------------------------------------------------------------------------------
-- Quests in the log and the items they ask for (Q-ITEM-19). The objective's text comes as
-- "Goretusk Liver: 3/8", "3/8 Goretusk Liver" or "Goretusk Liver:"; a quest whose objectives come back
-- empty is read from the leaderboard instead. The old addon's reader, which worked in his client
-- (11-16: Corwin's 24 quests had been read with no items at all, and his quest items were in the sale).
function R.parseObjective(text)
    if type(text) ~= 'string' then return nil end
    local have, need
    local name, h, n = text:match('^(.-):%s*(%d+)%s*/%s*(%d+)')
    if not name then h, n, name = text:match('^(%d+)%s*/%s*(%d+)%s+(.+)$') end
    if not name then name = text:match('^(.-):') end
    if not name then return nil end
    name = name:gsub('^%s+', ''):gsub('%s+$', '')
    if name == '' then return nil end
    have, need = tonumber(h), tonumber(n)
    return name, have, need
end
local function addItem(q, text, numRequired, numFulfilled)
    local name, have, need = R.parseObjective(text)
    if not name then return end
    q.items[#q.items + 1] = {name = name, have = numFulfilled or have, need = numRequired or need or 1, raw = text}
end
-- QUEST-06a: every objective, of any kind (monster, item, object, event, ...), with its progress, so each can be found.
local function addObj(q, kind, text, numRequired, numFulfilled, finished)
    local name, have, need = R.parseObjective(text)
    have, need = numFulfilled or have, numRequired or need
    -- QUEST-06h (11-24, "Camping 101: First Aid" read 1/1 while the game said not finished): the game's own word wins
    local done
    if finished == true or finished == 1 then done = true
    elseif finished == false or finished == 0 then done = false
    else done = have ~= nil and need ~= nil and need > 0 and have >= need end
    q.objs[#q.objs + 1] = {kind = kind, name = name or text, have = have, need = need, done = done or nil, raw = text}
end
-- QUEST-25 ("timed quests must display the timer"): the game's quest timers, {[log index] = seconds left}, and the call
-- that answered (kept for Send debug: which of the client's calls Forever answers is learned, never assumed).
function R.questTimers()
    local out, via = {}, nil
    local list = {G.call('GetQuestTimers')}
    for i = 1, table.maxn(list) do
        local left = tonumber(list[i])
        local idx = tonumber((G.call('GetQuestIndexForTimer', i)))
        if left and idx then out[idx] = left; via = 'GetQuestTimers' end
    end
    return out, via
end
R.timerVia = nil
-- QUEST-25a: each quest's fails, counted once as it turns failed in his log ({[id] = {n, at, failedNow, giveUp}}).
function R.countFails(quests)
    local f = store():get('questFails', me())
    f = type(f) == 'table' and NS.U.copy(f) or {}
    local changed, seen = false, {}
    for _, q in ipairs(quests) do
        local id = tonumber(q.id)
        if id then
            seen[id] = true
            local e = f[id]
            if q.failed and not (type(e) == 'table' and e.failedNow) then
                e = type(e) == 'table' and e or {n = 0}
                e.n, e.at, e.failedNow = (e.n or 0) + 1, G.now(), true
                f[id], changed = e, true
            elseif not q.failed and type(e) == 'table' and e.failedNow then
                e.failedNow, changed = nil, true                                     -- taken again
            end
        end
    end
    for id, e in pairs(f) do
        if not seen[id] and type(e) == 'table' and e.failedNow then e.failedNow, changed = nil, true end   -- abandoned
    end
    if changed then store():set('questFails', me(), f) end
end
function R.quests()
    local quests = {}
    local timers, via = R.questTimers()
    local old = store():get('quests', me())
    local oldById = {}
    for _, e in ipairs(type(old) == 'table' and old.quests or {}) do oldById[e.id] = e end
    local zone                                                     -- FARM-34: the header a quest sits under is its zone
    local n = G.call('C_QuestLog.GetNumQuestLogEntries') or G.call('GetNumQuestLogEntries') or 0
    for i = 1, (type(n) == 'number' and n or 0) do
        local info = G.call('C_QuestLog.GetInfo', i)
        local title, header, id, level, comp
        if type(info) == 'table' then
            title, header, id, level = info.title, info.isHeader, info.questID, info.level
            local _, _, _, _, _, c = G.call('GetQuestLogTitle', i)                 -- QUEST-25a: -1 when it failed
            comp = c
        else
            local t, l, _, hd, _, c, _, qid = G.call('GetQuestLogTitle', i)
            title, header, id, level, comp = t, hd, qid, l, c
        end
        if title and header then zone = title end
        if title and not header then
            local q = {id = id or title, title = title, items = {}, objs = {}, zone = zone, level = level}
            local done = id and G.call('C_QuestLog.IsComplete', id)
            if done == nil then done = comp == 1 or comp == true end
            q.complete = done and true or nil                     -- QUEST-06a: every objective done, ready to turn in
            q.failed = (comp == -1 or (id and G.call('C_QuestLog.IsFailed', id) == true)) or nil
            local objs = id and G.call('C_QuestLog.GetQuestObjectives', id)
            if type(objs) == 'table' and #objs > 0 then
                q.from = 'objectives'
                for _, o in ipairs(objs) do
                    if type(o) == 'table' then
                        if o.type == 'item' then addItem(q, o.text, o.numRequired, o.numFulfilled) end
                        addObj(q, o.type, o.text, o.numRequired, o.numFulfilled, o.finished)
                    end
                end
            else
                q.from = 'leaderboard'
                for j = 1, (G.call('GetNumQuestLeaderBoards', i) or 0) do
                    local text, kind, finished = G.call('GetQuestLogLeaderBoard', j, i)
                    if kind == 'item' then addItem(q, text) end
                    if text then addObj(q, kind, text, nil, nil, finished) end
                end
            end
            -- QUEST-06e: the item the quest gives him to use (the game's own button for it), its id
            local link = G.call('GetQuestLogSpecialItemInfo', i)
            local useId = type(link) == 'string' and tonumber(link:match('item:(%d+)')) or nil
            if useId then q.useItem = useId end
            -- QUEST-25: its timer: when it runs out (server time), from the log's timers, else C_QuestLog's time allowed;
            -- the end read before is kept while it is within 5 s (a read every log update never moves the plan)
            local left, total, how = timers[i], nil, timers[i] and via or nil
            if not left and id then
                local t, el = G.call('C_QuestLog.GetTimeAllowed', id)
                t, el = tonumber(t), tonumber(el)
                if t and t > 0 and el then left, total, how = t - el, t, 'C_QuestLog.GetTimeAllowed' end
            end
            if left and left > 0 then
                local ends = math.floor(G.now() + left + 0.5)
                local prev = oldById[q.id] and oldById[q.id].timer
                if type(prev) == 'table' and prev.ends and math.abs(prev.ends - ends) <= 5 then ends = prev.ends end
                q.timer = {ends = ends, total = total or (type(prev) == 'table' and prev.total) or nil, via = how}
                R.timerVia = how
            end
            quests[#quests + 1] = q
        end
    end
    local known = R.questItems(quests)
    store():set('quests', me(), {quests = quests, itemsKnown = known})
    R.countFails(quests)
end

-- 11-17 ("can we tell when the quest the quest item is attached to is NOT in our quest log? ... the items you had
-- me destory were for quests that say complete, meaning i STILL have to turn them in with the quest item"): the
-- items each quest in the log uses, from Questie's database when it is loaded (LibQuestieDB): the item it hands
-- you (sourceItemId), the items it needs brought (requiredSourceItems), the items it asks for (objectives) and
-- the item that started it. q.itemIds = {[item id] = true}. Returns true only when every quest in the log was
-- known to it: otherwise nothing may say a quest item is unused (BANK-23a).
-- QUEST-16 (11-24: "its going to also be in charge of items that maybe i got from quests ... that are NOT needed anymore"):
-- without Questie's database loaded (his partner's game has none), the addon's own copy of it (Data/QuestieData.lua) says
-- the same, so a quest item no quest in the log uses is found there too (BANK-23a).
function R.questItemsFromData(quests)
    local QD = NS.QData
    if not (QD and QD.loaded()) then return false end
    local all = true
    for _, q in ipairs(quests) do
        local d = QD.quest(q.id)
        if not d then
            all = false
        else
            local ids = {}
            for _, list in ipairs({{d.src}, d.rs or {}, d.i or {}, d.si or {}}) do
                for _, v in ipairs(list) do v = tonumber(v); if v and v > 0 then ids[v] = true end end
            end
            q.itemIds = ids
        end
    end
    return all
end
function R.questItems(quests)
    local Q = rawget(_G, 'LibQuestieDB')
    local QQ = type(Q) == 'table' and type(Q.Quest) == 'table' and Q.Quest or nil
    if not (QQ and type(QQ.Get) == 'function') then return R.questItemsFromData(quests) end
    local all = true
    for _, q in ipairs(quests) do
        local id = tonumber(q.id)
        local ok, name = pcall(QQ.Get, id or 0, 'name')
        if not (id and ok and name) then
            all = false
        else
            local ids = {}
            local function add(v) v = tonumber(v); if v and v > 0 then ids[v] = true end end
            local okS, src = pcall(QQ.Get, id, 'sourceItemId')
            if okS then add(src) end
            local okR, req = pcall(QQ.Get, id, 'requiredSourceItems')
            if okR and type(req) == 'table' then for _, v in pairs(req) do add(v) end end
            local okO, obj = pcall(QQ.Get, id, 'objectives')
            if okO and type(obj) == 'table' and type(obj[3]) == 'table' then
                for _, o in pairs(obj[3]) do add(type(o) == 'table' and o[1] or o) end
            end
            local okB, by = pcall(QQ.Get, id, 'startedBy')
            if okB and type(by) == 'table' and type(by[3]) == 'table' then for _, v in pairs(by[3]) do add(v) end end
            q.itemIds = ids
        end
    end
    return all
end

-- Skill lines: professions, secondary skills, Lockpicking, Poisons ({[name] = {rank, max}}).
-- Q-OTHER-23: Forever has no GetNumSkillLines / GetSkillLineInfo (the probe lists them missing), so
-- v2 never read a skill live until 11-16 and every character kept the import's ranks. Read, in order:
--   * the skill lines, where a client has them (then they are the whole list);
--   * GetProfessions + GetProfessionInfo, every return, holes included (Q-CRAFT-17; a slot at 0 is empty);
--   * the trade-skill API by skill line, only a skill above 0 (Q-CRAFT-18: 0 while the window is shut;
--     Q-CRAFT-20: Poisons is line 40; Lockpicking 633 is tried the same way).
-- Without the skill lines a read only adds or raises: an empty answer never empties the list (Q-CRAFT-19).
R.SKILL_LINES = {
    {171, 'Alchemy'}, {164, 'Blacksmithing'}, {333, 'Enchanting'}, {202, 'Engineering'}, {182, 'Herbalism'},
    {165, 'Leatherworking'}, {186, 'Mining'}, {393, 'Skinning'}, {197, 'Tailoring'},
    {185, 'Cooking'}, {129, 'First Aid'}, {356, 'Fishing'}, {40, 'Poisons'}, {633, 'Lockpicking'},
}
local function pack(...) return {n = select('#', ...), ...} end
function R.skills()
    local read, whole = {}, false
    local n = G.call('GetNumSkillLines') or 0
    for i = 1, n do
        local name, header, _, rank, _, _, max = G.call('GetSkillLineInfo', i)
        if name and not header then read[name] = {rank = rank or 0, max = max or 0}; whole = true end
    end
    local slots = pack(G.call('GetProfessions'))
    for i = 1, slots.n do
        local idx = slots[i]
        if idx then
            local name, _, rank, max = G.call('GetProfessionInfo', idx)
            if type(name) == 'string' and name ~= '' and (tonumber(rank) or 0) > 0 then
                read[name] = {rank = tonumber(rank), max = tonumber(max) or 0}
            end
        end
    end
    for _, line in ipairs(R.SKILL_LINES) do
        local info = G.call('C_TradeSkillUI.GetProfessionInfoBySkillLineID', line[1])
        local rank = type(info) == 'table' and tonumber(info.skillLevel) or 0
        if rank > 0 and not read[line[2]] then
            read[line[2]] = {rank = rank, max = tonumber(info.maxSkillLevel) or 0}
        end
    end
    if not next(read) then return false end
    local out = whole and {} or U.copy(store():get('skills', me()) or {})
    for name, v in pairs(read) do out[name] = v end
    store():set('skills', me(), out)
    return true
end

-- A profession window's own read (Game/Professions.lua): its skill goes into the skills fact, so the
-- window's live number is never overruled by an older one (the import's, 11-16).
function R.noteSkill(name, rank, max)
    if type(name) ~= 'string' or name == '' or (tonumber(rank) or 0) <= 0 then return end
    local out = U.copy(store():get('skills', me()) or {})
    local was = out[name]
    if was and was.rank == rank and was.max == (max or was.max) then return end
    out[name] = {rank = rank, max = max or (was and was.max) or 0}
    store():set('skills', me(), out)
end

-- Spells known, by name (the kit's Pick Lock and Vanish, training), and (FIGHT-07e) the highest rank known of a
-- spell its book entry names ("Rank 2"), the conjures checked by their ranks' own spell ids too.
R.CONJURE_IDS = {['Conjure Water'] = {5504, 5505, 5506, 6127, 10138, 10139, 10140},
    ['Conjure Food'] = {587, 597, 990, 6129, 10144, 10145, 28612}}
local function rankOf(sub)
    local n = type(sub) == 'string' and sub:find('Rank') and tonumber(sub:match('(%d+)'))
    return n
end
-- FIGHT-36a (11-27: "he now needs reagents to teleport so why do we already not have this"): the reagents a spell
-- asks, as its own tooltip says ("Reagents: Rune of Teleportation"); read once a spell a session.
R.reagentCache = {}
function R.reagentText()
    local pre = tostring(SPELL_REAGENTS or 'Reagents: %s'):gsub('%%s.*$', '')
    return pre ~= '' and pre or 'Reagents: '
end
function R.reagentsOf(id)
    id = tonumber(id)
    if not id then return nil end
    local c = R.reagentCache[id]
    if c ~= nil then return c or nil end
    local data = G.call('C_TooltipInfo.GetSpellByID', id)
    local lines = type(data) == 'table' and data.lines
    if type(lines) ~= 'table' then return nil end                       -- not answered: asked again next time
    local pre = R.reagentText()
    local out = {}
    for _, l in ipairs(lines) do
        local t = tostring(l.leftText or ''):gsub('|c%x%x%x%x%x%x%x%x', ''):gsub('|r', '')
        if t:sub(1, #pre) == pre then
            for part in (t:sub(#pre + 1) .. ','):gmatch('%s*([^,]+),') do
                local name = part:gsub('%s*%(%d+%)%s*$', ''):gsub('^%d+%s+', ''):gsub('%s+$', '')
                if name ~= '' then out[#out + 1] = name end
            end
        end
    end
    R.reagentCache[id] = #out > 0 and out or false
    return #out > 0 and out or nil
end
function R.spells()
    local known, ranks, specs = {}, {}, {}
    local reagents = {}                                                    -- FIGHT-36a: {[spell name] = {reagent names}}
    local function reagentsFor(name, id)
        local list = id and R.reagentsOf(id)
        if list then reagents[name] = list end
    end
    local function note(name, sub)
        known[name] = true
        local r = rankOf(sub)
        if r and r > (ranks[name] or 0) then ranks[name] = r end
    end
    if C_SpellBook and C_SpellBook.GetNumSpellBookSkillLines then
        local bank = Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player or 0
        for t = 1, (G.call('C_SpellBook.GetNumSpellBookSkillLines') or 0) do
            local line = G.call('C_SpellBook.GetSpellBookSkillLineInfo', t)
            if line then
                for i = line.itemIndexOffset + 1, line.itemIndexOffset + line.numSpellBookItems do
                    local name, sub = G.call('C_SpellBook.GetSpellBookItemName', i, bank)
                    if name then
                        note(name, sub)
                        local info = G.call('C_SpellBook.GetSpellBookItemInfo', i, bank)
                        reagentsFor(name, type(info) == 'table' and (info.spellID or info.actionID) or nil)
                    end
                end
            end
        end
    else
        for t = 1, (G.call('GetNumSpellTabs') or 0) do
            local _, _, offset, num = G.call('GetSpellTabInfo', t)
            for i = (offset or 0) + 1, (offset or 0) + (num or 0) do
                local name, sub = G.call('GetSpellBookItemName', i, BOOKTYPE_SPELL or 'spell')
                if name then
                    note(name, sub)
                    local _, sid = G.call('GetSpellBookItemInfo', i, BOOKTYPE_SPELL or 'spell')
                    reagentsFor(name, sid)
                end
            end
        end
    end
    local ask = (type(_G.IsPlayerSpell) == 'function' and 'IsPlayerSpell') or (type(_G.IsSpellKnown) == 'function' and 'IsSpellKnown')
    if ask then
        for name, ids in pairs(R.CONJURE_IDS) do
            for r, id in ipairs(ids) do
                if G.call(ask, id) and r > (ranks[name] or 0) then ranks[name] = r; known[name] = true end
            end
        end
        -- PROF-60a: the specializations a trainer may need (the guide's trainers' spells: Gnomish Engineer, Armorsmith
        -- ...), asked of the game by their ids
        local seen = {}
        for _, t in pairs(NS.GuideData and NS.GuideData.trainers or {}) do
            local sid = type(t) == 'table' and tonumber(t[3])
            if sid and not seen[sid] then
                seen[sid] = true
                if G.call(ask, sid) then specs[tostring(sid)] = true end
            end
        end
    end
    -- TRAIN-16, TRAIN-17: his class's lessons for one side (a mage's teleports and portals, Forever's trainer data):
    -- their names and whether he knows them, asked of the game by their ids
    local sideLessons = {}
    -- TRAIN-10 (11-27: "5. yes"): his class trainer's lessons he does not know yet ({[id] = name}), and the spells the
    -- lessons need first that he knows ({[id] = true}), asked of the game by their ids
    local lessons, lessonsHave = {}, {}
    local cls = select(2, G.call('UnitClass', 'player'))
    for id, row in pairs(NS.TrainingData and cls and NS.TrainingData[cls] or {}) do
        if type(row) == 'table' and row[3] then
            local nm = G.call('C_Spell.GetSpellName', id) or G.call('GetSpellInfo', id)
            if nm then
                sideLessons[id] = {name = nm, known = (known[nm] or (ask and G.call(ask, id))) and true or nil}
            end
        elseif type(row) == 'table' and ask then
            if not G.call(ask, id) then
                local nm = G.call('C_Spell.GetSpellName', id) or G.call('GetSpellInfo', id)
                if nm then lessons[id] = nm end
            end
            for _, need in ipairs(type(row[4]) == 'table' and row[4] or {}) do
                if lessonsHave[need] == nil then lessonsHave[need] = G.call(ask, need) and true or false end
            end
        end
    end
    for id, v in pairs(lessonsHave) do if not v then lessonsHave[id] = nil end end
    store():set('spells', me(), {known = known, ranks = next(ranks) and ranks or nil, specs = next(specs) and specs or nil,
        specsRead = ask and true or nil, reagents = next(reagents) and reagents or nil,                  -- FIGHT-36a
        sideLessons = next(sideLessons) and sideLessons or nil,                                           -- TRAIN-16
        lessons = (ask and NS.TrainingData and cls and NS.TrainingData[cls]) and lessons or nil,          -- TRAIN-10
        lessonsHave = next(lessonsHave) and lessonsHave or nil})
    -- FIGHT-36a: the reagents' item info asked of the game (its stack size for the stack)
    for _, list in pairs(reagents) do
        for _, nm in ipairs(list) do
            local id = NS.U.idByName(nm)
            if id and not store():get('iteminfo', tostring(id)) then pcall(R.readInfo, id) end
        end
    end
end

-- The hunter's pet and what it eats (Q-SPELL-12); the last pet seen is kept while none is out.
function R.pet()
    if not G.call('UnitExists', 'pet') then return false end
    local diet = {G.call('GetPetFoodTypes')}
    store():set('pet', me(), {name = G.call('UnitName', 'pet'), level = G.call('UnitLevel', 'pet'), diet = diet,
        family = G.call('UnitCreatureFamily', 'pet')})
    return true
end

---------------------------------------------------------------------------------------------------
-- NPCs and places.
-- An NPC's id and kind from UnitGUID (Q-VEND-16).
function R.npc()
    local guid = G.call('UnitGUID', 'npc')
    if not guid then return nil end
    local kind, id = guid:match('^(%a+)%-%d+%-%d+%-%d+%-%d+%-(%d+)%-')
    return tonumber(id), kind, G.call('UnitName', 'npc')
end

-- A place seen (mailbox, bank, house): kept once per spot (25 yd, Q-MAP-10). Every vendor, trainer,
-- mailbox, bank and house opened is recorded with its place (DATA-06); an NPC's mail window is never
-- a mailbox (DATA-08).
function R.place(kind)
    local here = NS.Pos.here()
    if not here.wx then return end
    local K, now = NS.Know, G.now()
    local list = U.copy(store():get('place', kind) or {})
    for i, p in ipairs(list) do
        if NS.Pos.distance(p, here) and NS.Pos.distance(p, here) < 25 then
            -- DATA-08b: at a trade camp every sighting counts (the spot changes): the last one, and a log of
            -- them for its schedule; a shared one he opens becomes his own
            if K.campPlace(p) or K.campPlace(here) then
                p.first = p.first or p.at
                p.at, p.shared = now, nil
                p.seen = R.sighting(p.seen, now)
                list[i] = p
                store():set('place', kind, list)
            end
            return
        end
    end
    here.at = now
    if K.campPlace(here) then here.first, here.seen = now, {now} end
    list[#list + 1] = here
    store():set('place', kind, list)
end

-- DATA-08b: a camp place's sightings, one per half hour, the newest K.CAMP_SEEN_MAX.
function R.sighting(seen, now)
    local K = NS.Know
    local out = type(seen) == 'table' and U.copy(seen) or {}
    local last = out[#out]
    if not last or now - last >= K.CAMP_SEEN_GAP then out[#out + 1] = now end
    while #out > K.CAMP_SEEN_MAX do table.remove(out, 1) end
    return out
end

-- A vendor (Q-VEND-01..05): unit prices, lots, limited stock, Favor-only items, and repair.
function R.merchant()
    local npc, kind, name = R.npc()
    if not npc or kind == 'Player' then return false end
    local n = G.call('GetMerchantNumItems') or 0
    local items, ids = {}, {}
    for i = 1, n do
        local info = G.call('C_MerchantFrame.GetItemInfo', i)
        local price, lot, avail, ext
        if type(info) == 'table' then
            price, lot, avail, ext = info.price, info.stackCount, info.numAvailable, info.hasExtendedCost
        else
            local _, _, p, q, a, _, _, e = G.call('GetMerchantItemInfo', i)
            price, lot, avail, ext = p, q, a, e
        end
        local link = G.call('GetMerchantItemLink', i)
        local key = U.itemKey(link)
        if key then
            lot = math.max(1, lot or 1)
            items[key] = {price = math.floor((price or 0) / lot + 0.5), lotPrice = price or 0, lot = lot,
                limited = (avail or -1) >= 0 or nil, favor = ((price or 0) == 0 and ext) and true or nil, index = i}
            local id = U.itemId(key)
            if id then ids[id] = true end
        end
    end
    local placed = NS.Know.PLACED[name or '']
    R.lastMerchant = {npc = npc, name = name, items = items, repair = G.call('CanMerchantRepair') and true or nil}
    if placed then return true end                      -- never recorded (DATA-07)
    local place = NS.Pos.here()
    store():set('vendor', npc, {name = name, place = place, repair = R.lastMerchant.repair, items = items})
    if place.zone then
        local list = U.copy(store():get('vendorsIn', place.zone) or {})
        local known = false
        for _, v in ipairs(list) do if v == npc then known = true end end
        if not known then list[#list + 1] = npc; table.sort(list); store():set('vendorsIn', place.zone, list) end
    end
    for key in pairs(items) do
        local list = U.copy(store():get('sells', key) or {})
        local has = false
        for _, v in ipairs(list) do if v == npc then has = true end end
        if not has then list[#list + 1] = npc; table.sort(list); store():set('sells', key, list) end
    end
    R.ensureInfo(ids)
    return true
end

-- The guide's profession for a trainer (nil for a class or pet trainer, or one the guide lacks).
function R.guideProfession(npc)
    local g = npc and NS.GuideData and NS.GuideData.trainers and NS.GuideData.trainers[npc]
    return type(g) == 'table' and type(g[1]) == 'string' and g[1] ~= 'pet' and not g[1]:find('^class:') and g[1] or nil
end

-- DATA-13a: a profession trainer that shows nothing will not teach this character at its cap (11-17:
-- Georgio Bolero, "You'll need more training before I can share my knowledge with you"); one that shows
-- a list again is used again. From the trainer read and from the press (Game/ExecTrainer.lua): his
-- refusal on 11-17 left no trainer read in the saved file, but the press ran.
function R.trainerShown(npc, name, n)
    local prof = R.guideProfession(npc)
    if not (npc and prof and store()) then return end
    local old = store():get('trainerRefused', me()) or {}
    local refused = U.copy(old)
    if (n or 0) == 0 then
        local sk = store():get('skills', me())
        local r = sk and sk[prof]
        refused[npc] = {prof = prof, max = r and r.max or 0, at = G.now()}
        if not old[npc] then G.say(tostring(name or 'This trainer') .. ' will not teach you ' .. prof .. ' yet: the list moves on to another trainer.') end
    else
        refused[npc] = nil
    end
    if old[npc] ~= nil or refused[npc] ~= nil then store():set('trainerRefused', me(), refused) end
end

-- A trainer's list (Q-SPELL-01, 03..05): the category found by its value; read 0.5 s after the show.
local CATEGORIES = {available = true, unavailable = true, used = true}
-- TRAIN-15 (11-19, Ashgrove's window hid what was not learnable yet, so the record stopped at 18 and level 19 was
-- guessed: "i just thought you could have read the trainer for what could be trained at what level and for what
-- price"): a class or pet trainer is read whole, every filter turned on for the read and put back after (Q-SPELL-02,
-- the old addon's Savings.lua); a profession trainer as shown (DATA-13a: its empty window is a refusal).
local FILTERS = {'available', 'unavailable', 'used'}
local function filtersOn()
    if type(rawget(_G, 'GetTrainerServiceTypeFilter')) ~= 'function' or type(rawget(_G, 'SetTrainerServiceTypeFilter')) ~= 'function' then
        return nil
    end
    local was = {}
    for _, kind in ipairs(FILTERS) do
        local ok, on = pcall(GetTrainerServiceTypeFilter, kind)
        if not ok then return nil end
        was[kind] = on and on ~= 0 and true or false
    end
    for _, kind in ipairs(FILTERS) do
        if not was[kind] then pcall(SetTrainerServiceTypeFilter, kind, 1) end
    end
    return was
end
local function filtersBack(was)
    for _, kind in ipairs(FILTERS) do
        if was and not was[kind] then pcall(SetTrainerServiceTypeFilter, kind, 0) end
    end
end
local function listed()
    local n = G.call('GetNumTrainerServices') or 0
    local services = {}
    for i = 1, n do
        local sname, a2, a3 = G.call('GetTrainerServiceInfo', i)
        local cat = CATEGORIES[a2 or ''] and a2 or (CATEGORIES[a3 or ''] and a3) or nil
        local learned = NS.ExecTrainer and NS.ExecTrainer.recent and NS.ExecTrainer.recent[sname or '']
        if learned and G.now() - learned < 60 then cat = 'used' end
        if sname then
            services[#services + 1] = {name = sname, category = cat, cost = G.call('GetTrainerServiceCost', i) or 0,
                level = G.call('GetTrainerServiceLevelReq', i) or 0, index = i}
        end
    end
    return services
end
-- TRAIN-15a (11-20, Sparkwright, a gnome mage: every mage trainer he trained at read an empty list (Marryk Nurribit,
-- Magis Sparkmantle, Zaldimar Wefhellt), so his level 12 spells were guessed at 7g 20s and held all his gold): the
-- window is read as shown too, before the filters turn on; a list that comes back shorter with them on (or empty) is
-- read again R.TRAINER_RETRY s later while the window stays open, up to R.TRAINER_TRIES reads, then the filters go back
-- and the longer list is kept. The last R.TRAINER_KEEP reads are kept in `trainerReads` for Send debug (what each saw).
R.TRAINER_RETRY = 0.5       -- s between reads of a short list (ours)
R.TRAINER_TRIES = 4         -- reads at most (ours)
R.TRAINER_KEEP = 8          -- reads kept for Send debug (ours)
local function noteRead(e)
    local list = U.copy(store():get('trainerReads', me()) or {})
    list[#list + 1] = e
    while #list > R.TRAINER_KEEP do table.remove(list, 1) end
    store():set('trainerReads', me(), list)
end
local function filterWord(was)
    if not was then return 'none read' end
    local out = {}
    for _, k in ipairs(FILTERS) do out[#out + 1] = k .. (was[k] and ' on' or ' off') end
    return table.concat(out, ', ')
end
function R.trainer(again)
    local st = again and R.trainerTry or nil
    if not st then
        local npc, _, name = R.npc()
        if G.call('IsTradeskillTrainer') or R.guideProfession(npc) then
            R.trainerTry = nil
            return R.trainerRead(npc, name, listed())
        end
        st = {npc = npc, name = name, shown = listed(), tries = 0}
        st.was = filtersOn()
        R.trainerTry = st
    end
    local npc, name = st.npc, st.name
    st.tries = st.tries + 1
    local ok, all = pcall(listed)
    all = ok and all or {}
    if #all < math.max(1, #st.shown) and st.tries < R.TRAINER_TRIES and R.trainerOpen then
        C_Timer.After(R.TRAINER_RETRY, function()
            local ok2, err = pcall(R.trainer, true)
            if not ok2 then filtersBack(st.was); R.trainerTry = nil; G.say('reading trainer failed: ' .. tostring(err)) end
        end)
        return true
    end
    R.trainerTry = nil
    filtersBack(st.was)
    local list = (#all >= #st.shown) and all or st.shown
    pcall(noteRead, {at = G.now(), npc = npc, name = name, level = G.call('UnitLevel', 'player'), shown = #st.shown,
        all = #all, tries = st.tries, filters = filterWord(st.was), kept = #list, open = R.trainerOpen and true or false})
    return R.trainerRead(npc, name, list)
end
function R.trainerRead(npc, name, services)
    services = services or listed()
    local tradeskill = G.call('IsTradeskillTrainer') and true or nil
    -- DATA-13a: an empty window from a profession trainer is never the class record
    local gprof = R.guideProfession(npc)
    if gprof and #services == 0 then tradeskill = true end
    if npc then
        store():set('trainer', npc, {name = name, place = NS.Pos.here(), tradeskill = tradeskill, services = services})
    end
    R.trainerShown(npc, name, #services)
    if not tradeskill then
        store():set('training', me(), {npc = npc, name = name, level = G.call('UnitLevel', 'player'), services = services})
    end
    return true
end

-- BAG-35: which of Forever's library books (Rules/Lib.lua L.BOOKS) this character has turned in: each one's quest
-- flagged completed, {[quest id] = true}.
function R.books()
    local done = {}
    for _, q in pairs(NS.Lib.BOOKS or {}) do
        if G.call('C_QuestLog.IsQuestFlaggedCompleted', q) then done[q] = true end
    end
    if not U.deepEqual(store():get('booksDone', me()) or {}, done) then store():set('booksDone', me(), done) end
    return true
end

-- BAG-36: talking to the books' turn-in records where he stands ('place' 'books').
function R.bookTurnIn()
    local who = G.call('UnitName', 'npc')
    for _, s in pairs(NS.Lib.BOOK_TURN_IN or {}) do
        if who and who == s.who then R.place('books'); return true end
    end
    return false
end

---------------------------------------------------------------------------------------------------
-- A reader runs once a burst of events has settled.
local pending = {}
-- PROF-60b: the standing with each faction the guide's vendors ask a reputation of, by its id (GetFactionInfoByID:
-- name, description, standing 1 hated .. 8 exalted); a faction not met reads nothing.
function R.reps()
    if type(_G.GetFactionInfoByID) ~= 'function' then return end
    local out, seen = {}, {}
    for _, p in pairs(NS.GuideData and NS.GuideData.prices or {}) do
        local f = type(p) == 'table' and tonumber(p[3])
        if f and not seen[f] then
            seen[f] = true
            local name, _, st = G.call('GetFactionInfoByID', f)
            if name and tonumber(st) then out[tostring(f)] = tonumber(st) end
        end
    end
    store():set('reps', me(), out)
end

-- SKILL-08a, Q-OTHER-11 (11-22: "the fishing tournament is 2PM server time, do we have this in place in the code": this
-- addon never read the realm clock or the calendar, so the tournament was put at 2 pm on the server's own clock, 7 am
-- his): the realm clock's lead on the server's (C_DateAndTime.GetCurrentCalendarTime, else GetGameTime; to 15 min) and
-- the calendar's holidays this month and next (their times are realm times), account-wide.
R.CAL_MONTHS = 2
local function realmSecs(t)
    if type(t) ~= 'table' or not (t.year and t.month and t.monthDay) then return nil end
    return U.civil(t.year, t.month, t.monthDay) * 86400 + (t.hour or 0) * 3600 + (t.minute or 0) * 60
end
function R.calendar()
    local now = G.now()
    if not now then return end
    local off
    local realm = realmSecs(G.call('C_DateAndTime.GetCurrentCalendarTime'))
    if realm then
        off = realm - now
    else
        local h, m = G.call('GetGameTime')
        if not h then return end
        off = (h * 3600 + (m or 0) * 60 - now % 86400 + 43200) % 86400 - 43200    -- within half a day
    end
    off = math.floor(off / 900 + 0.5) * 900
    local events, seen = {}, {}
    local C = _G.C_Calendar
    if type(C) == 'table' and C.GetMonthInfo and C.GetNumDayEvents and C.GetDayEvent then
        for mo = 0, R.CAL_MONTHS - 1 do
            local okI, info = pcall(C.GetMonthInfo, mo)
            for day = 1, (okI and type(info) == 'table' and tonumber(info.numDays) or 0) do
                local okN, n = pcall(C.GetNumDayEvents, mo, day)
                for i = 1, (okN and tonumber(n) or 0) do
                    local okE, e = pcall(C.GetDayEvent, mo, day, i)
                    local s = okE and type(e) == 'table' and e.calendarType == 'HOLIDAY' and realmSecs(e.startTime)
                    local f = s and realmSecs(e.endTime)
                    local key = s and f and (tostring(e.title) .. '|' .. s)
                    if key and not seen[key] then                     -- a holiday of several days is listed on each
                        seen[key] = true
                        events[#events + 1] = {title = tostring(e.title), start = s - off, finish = f - off}
                    end
                end
            end
        end
        table.sort(events, function(a, b) if a.start ~= b.start then return a.start < b.start end return a.title < b.title end)
    end
    store():set('calendar', 'account', {offset = off, events = events})
end

-- BAG-38a: when Study is ready again ({readyAt}, server time): its cast starts an hour (his find), the game's own
-- cooldown read when it answers; written only when it moves by more than half a minute, so the plan is not rebuilt
-- each second.
R.STUDY_HOURS = 1
local function knowsStudy()
    local sp = store() and store():get('spells', me())
    return type(sp) == 'table' and type(sp.known) == 'table' and sp.known.Study == true
end
function R.study(castNow)
    if not knowsStudy() then return end
    local now = G.now()
    local readyAt = castNow and (now + R.STUDY_HOURS * 3600) or nil
    local cd = G.call('C_Spell.GetSpellCooldown', 'Study')
    local start, dur
    if type(cd) == 'table' then start, dur = cd.startTime, cd.duration else start, dur = G.call('GetSpellCooldown', 'Study') end
    if G.secret(start, dur) then return end                                 -- OTHER-14n: read again later
    if start and dur and start > 0 and dur > 2 then
        readyAt = now + math.max(0, math.floor(start + dur - G.clock()))
    elseif start ~= nil and not castNow then
        readyAt = now                                                        -- the game says: ready
    end
    if not readyAt then return end
    local old = store():get('study', me())
    if type(old) == 'table' and math.abs((old.readyAt or 0) - readyAt) <= 30 then return end
    -- OTHER-14 (11-27: 22 of his 96 plan builds in 16 minutes): ready stays ready; "ready now" is not news every 30 s
    if type(old) == 'table' and readyAt <= now and (old.readyAt or 0) <= now then return end
    store():set('study', me(), {readyAt = readyAt})
end

-- BAG-38b (11-25: "i don't know if you can get a list of places a mage can study in all of Wow forever"): no addon lists
-- them, so each spot Study is cast in is kept for the account (one within R.STUDY_SAME of a kept one is that one).
R.STUDY_SAME = 0.02
function R.studySpot()
    local h = NS.Pos and NS.Pos.here and NS.Pos.here() or {}
    if not (h.map and h.x and h.y and h.zone) then return end
    local list = U.copy(store():get('studySpots', 'account') or {})
    for _, s in ipairs(list) do
        if s.map == h.map and math.abs((s.x or 0) - h.x) <= R.STUDY_SAME and math.abs((s.y or 0) - h.y) <= R.STUDY_SAME then return end
    end
    list[#list + 1] = {map = h.map, x = math.floor(h.x * 1000 + 0.5) / 1000, y = math.floor(h.y * 1000 + 0.5) / 1000,
        zone = h.zone, sub = h.sub}
    store():set('studySpots', 'account', list)
end

-- SKILL-08: a chat line for the fisherman 15 minutes before the tournament starts, once a tournament.
R.TOURNEY_NOTE = 15 * 60
function R.tourneyNote()
    local S, s = NS.Skill, store()
    if not (S and S.tourney and s and NS.Rules and NS.Rules.context) then return end
    local view = s:view(G.now())
    local ctx = NS.Rules.context(view, me(), me(), {id = 'SKILL-08'}, {holdingsOf = function() return {} end})
    if ctx:setting('fisherman') ~= me() then return end
    local start = S.tourney(ctx)
    local left = start and start - G.now()
    if left and left > 0 and left <= R.TOURNEY_NOTE and R.tourneyNoted ~= start then
        R.tourneyNoted = start
        G.say(string.format('The fishing tournament starts in %d min: be on the Stranglethorn coast; '
            .. 'Riggle Bassbait in Booty Bay takes the Speckled Tastyfish.', math.max(1, math.floor(left / 60 + 0.5))))
    end
end

local function soon(name, delay)
    if pending[name] then return end
    pending[name] = true
    C_Timer.After(delay or 0.3, function()
        pending[name] = nil
        local fn = name == 'where' and NS.Pos.update or R[name]
        local ok, err = pcall(fn)
        if not ok then G.say('reading ' .. name .. ' failed: ' .. tostring(err)) end
    end)
end
R.soon = soon
-- Whether a read is queued (Game/Sched.lua waits for it before a build).
function R.busy() return next(pending) ~= nil end

function R.register()
    G.on('PLAYER_ENTERING_WORLD', function()
        soon('identity', 0)
        soon('equipped', 0.5)
        soon('bags', 3)          -- Q-BAG-14: first read 3 s after entering the world
        soon('quests', 2)
        soon('skills', 2)
        soon('spells', 2)
        soon('pet', 2)
        soon('mailFlag', 2)
        soon('books', 4)                                                     -- BAG-35
        soon('reps', 3)                                                      -- PROF-60b
        pcall(G.call, 'C_Calendar.OpenCalendar')                            -- SKILL-08a: the holidays, asked for
        soon('calendar', 6)
    end)
    G.on('CALENDAR_UPDATE_EVENT_LIST', function() soon('calendar', 2) end)
    -- BAG-38a: Study's cooldown, from its cast and the game's own answer
    G.on('PLAYER_ENTERING_WORLD', function() soon('study', 5) end)
    G.on('SPELL_UPDATE_COOLDOWN', function() soon('study', 1) end)
    G.on('UNIT_SPELLCAST_SUCCEEDED', function(_, unit, _, spellID)
        if unit ~= 'player' then return end
        local name = G.call('C_Spell.GetSpellName', spellID) or G.call('GetSpellInfo', spellID)
        if name == 'Study' then pcall(R.study, true); pcall(R.studySpot) end
    end)
    G.on('PLAYER_ENTERING_WORLD', function()
        if R.tourneyTicker then return end
        R.tourneyTicker = C_Timer.NewTicker(60, function() pcall(R.tourneyNote) end)   -- SKILL-08's chat line
    end)
    G.on('UPDATE_FACTION', function() soon('reps', 2) end)
    G.on('QUEST_TURNED_IN', function() soon('books', 1) end)
    for _, e in ipairs({'GOSSIP_SHOW', 'QUEST_GREETING', 'QUEST_DETAIL', 'QUEST_PROGRESS', 'QUEST_COMPLETE'}) do
        G.on(e, function() pcall(R.bookTurnIn) end)                         -- BAG-36
    end
    G.on('UPDATE_PENDING_MAIL', function() soon('mailFlag', 0.5) end)       -- MAIL-23
    G.on('PLAYER_LEVEL_UP', function() soon('identity', 0.5) end)
    G.on('PLAYER_MONEY', function() soon('identity') end)
    G.on('BAG_UPDATE_DELAYED', function() soon('bags'); if R.bankOpen then soon('bank', 0.5) end end)
    G.on('PLAYER_EQUIPMENT_CHANGED', function() soon('equipped') end)
    G.on('UPDATE_INVENTORY_DURABILITY', function() soon('equipped', 1) end)
    -- OTHER-08a: a kit or enchant landing on a worn piece changes its link (no equipment change)
    G.on('UNIT_INVENTORY_CHANGED', function(_, unit) if unit == 'player' then soon('equipped', 0.3) end end)
    G.on('QUEST_LOG_UPDATE', function() soon('quests', 1) end)
    G.on('SKILL_LINES_CHANGED', function() soon('skills', 1) end)
    G.on('SPELLS_CHANGED', function()
        soon('spells', 1)
        -- TRAIN-07b (11-25: "you missed when i learned those last two spells"): learned in the trainer's window by his own
        -- click: the trainer is read again, as the button's learning does
        if R.trainerOpen and not R.trainerTry then soon('trainer', 0.5) end
    end)
    G.on('LEARNED_SPELL_IN_TAB', function() soon('spells', 0.5) end)
    G.on('UNIT_PET', function() soon('pet', 1) end)
    G.on('PET_UI_UPDATE', function() soon('pet', 1) end)
    G.on('BANKFRAME_OPENED', function() R.bankOpen = true; soon('bank', 0.5); R.place('bank') end)
    G.on('BANKFRAME_CLOSED', function() R.bankOpen = false end)
    for _, e in ipairs({'PLAYERBANKSLOTS_CHANGED', 'PLAYERBANKBAGSLOTS_CHANGED', 'BANK_TABS_CHANGED'}) do
        G.on(e, function() if R.bankOpen then soon('bank', 0.5) end end)
    end
    G.on('MAIL_SHOW', function()
        R.mailOpen = true
        -- Q-MAIL-07b (11-24, his Stormwind visit: no MAIL_CLOSED came, the visit never had the mailbox done and the bag
        -- sort waited on a "counter" for the rest of it): the mail window hiding is the close, when the game said none
        if not R.mailHideHooked and rawget(_G, 'MailFrame') and MailFrame.HookScript then
            R.mailHideHooked = true
            MailFrame:HookScript('OnHide', function()
                if R.mailOpen then
                    for _, fn in ipairs(G.handlers.MAIL_CLOSED or {}) do pcall(fn, 'MAIL_CLOSED') end
                end
            end)
        end
        local _, kind = R.npc()
        if kind ~= 'Creature' and kind ~= 'Vehicle' then R.place('mailbox') end    -- Q-MAIL-16
        soon('mailbox', 0.3)
    end)
    G.on('MAIL_INBOX_UPDATE', function() if R.mailOpen then soon('mailbox', 0.3) end end)
    G.on('MAIL_CLOSED', function() R.mailOpen = false; soon('mailFlag', 1) end)
    G.on('MERCHANT_SHOW', function() soon('merchant', 0.4) end)
    G.on('TRAINER_SHOW', function() R.trainerOpen = true; soon('trainer', 0.5) end)
    G.on('TRAINER_CLOSED', function() R.trainerOpen = false end)
    G.on('AUCTION_HOUSE_SHOW', function()
        if NS.House and NS.House.isNeutral and NS.House.isNeutral() then return end    -- AH-63
        R.place('house')
    end)
    G.on('GET_ITEM_INFO_RECEIVED', function(_, id)
        id = tonumber(id)
        if id and asked[id] then
            pendingInfo[id] = true
            C_Timer.After(3, function()
                for i in pairs(pendingInfo) do pendingInfo[i] = nil; R.readInfo(i) end
            end)
        end
    end)
    G.on('PLAYER_ENTERING_WORLD', function()
        if R.preloaded or not (NS.Fight and NS.Fight.preloadIds) then return end
        R.preloaded = true
        local list = {}
        for id in pairs(NS.Fight.preloadIds(NS.GuideData) or {}) do list[#list + 1] = id end
        table.sort(list)
        local i = 0
        local function batch()
            for _ = 1, 10 do
                i = i + 1
                local id = list[i]
                if not id then return end
                if not store():get('iteminfo', tostring(id)) then R.readInfo(id) end
            end
            C_Timer.After(1, batch)
        end
        C_Timer.After(15, batch)
    end)
    -- Forever's crates are not cached until asked for (Q-ITEM-15): ask for the crate ids 8 s after
    -- login, twenty a second, so their tooltips (and bundles) can be read.
    G.on('PLAYER_ENTERING_WORLD', function()
        if R.cratesAsked then return end
        R.cratesAsked = true
        local lo, hi = NS.Lib.CRATE_RANGE[1], NS.Lib.CRATE_RANGE[2]
        local id = lo
        local function batch()
            for _ = 1, 20 do
                if id > hi then return end
                if not store():get('iteminfo', tostring(id)) then R.readInfo(id) end
                id = id + 1
            end
            C_Timer.After(1, batch)
        end
        C_Timer.After(8, batch)
    end)
    NS.Pos.register()
end


---------------------------------------------------------------------------------------------------
-- MONEY-28 (11-19: "should we listen to trade chat and find out what people are wanting for enchants?"; "yes"): what the
-- channels ask of an enchanter, and what other enchanters offer, counted per enchant per day. Kept 14 days in the saved
-- file outside the facts (no plan is rebuilt for it); no name or message is kept. Never posts: the ad goes in his chat
-- box and he presses Enter.
R.ASK_DAYS = 14
R.ASK_REPEAT = 30 * 60                  -- one sender's same ask within 30 min counts once (ours)
R.askSeen = {}
-- Effects that name a stat any slot can take: matched only with a slot word beside them.
R.ASK_GENERIC = {agility = true, strength = true, stamina = true, intellect = true, spirit = true, health = true,
    mana = true, defense = true, deflection = true, deflect = true, protection = true, speed = true, stats = true,
    absorption = true, resistance = true, impact = true, striking = true, versatility = true, power = true}
R.ASK_SLOTS = {Bracer = {'bracer', 'wrist'}, Chest = {'chest'}, Boots = {'boots', 'boot', 'feet'},
    Gloves = {'gloves', 'glove', 'hands'}, Cloak = {'cloak', 'back'}, Shield = {'shield'},
    ['2H Weapon'] = {'2h', 'two hand', 'two-hand', '2 hand', 'staff'}, Weapon = {'weapon', 'wep'},
    Necklace = {'necklace', 'neck'}, ['Off Hand'] = {'off hand', 'offhand'}}
R.ASK_OFFER = {'lfw', 'wts', 'your mats', 'ur mats', 'tips', 'tip ', 'services', 'offering', 'can do ', 'cheap'}
R.ASK_WANT = {'wtb', 'looking for', 'need ', 'anyone', 'anybody', 'who can', 'can someone', 'lfe', 'buying'}

local function askDb()
    local s = store()
    if not (s and s.db) then return nil end
    s.db.enchantAsk = s.db.enchantAsk or {}
    return s.db.enchantAsk
end

-- Every enchant his characters know or can buy for Favor: {{name, slot, effect, generic}}; built once a session.
function R.askIndex()
    if R.askList then return R.askList end
    local s = store()
    if not s then return {} end
    local names = {}
    for _, char in ipairs(s:view():keys('recipes')) do
        local book = (s:get('recipes', char) or {}).Enchanting
        for _, r in pairs(type(book) == 'table' and book or {}) do
            if type(r) == 'table' and type(r.name) == 'string' and r.name:find('^Enchant ') then names[r.name] = true end
        end
    end
    for _, npc in ipairs(s:view():keys('favorCost')) do
        for item in pairs(s:get('favorCost', npc) or {}) do
            local info = s:get('iteminfo', tostring(U.itemId(item) or item))
            local n = info and type(info.name) == 'string' and info.name:match('^Formula: (Enchant .+)$')
            if n then names[n] = true end
        end
    end
    local list = {}
    for name in pairs(names) do
        local slot, effect = name:match('^Enchant (.-) %- (.+)$')
        if slot and effect then
            local eff = effect:lower()
            local generic = false
            for w in eff:gmatch('%a+') do if R.ASK_GENERIC[w] then generic = true end end
            list[#list + 1] = {name = name, slot = slot, effect = eff, generic = generic}
        end
    end
    table.sort(list, function(a, b) return a.name < b.name end)
    R.askList = list
    return list
end
G.on('NEW_RECIPE_LEARNED', function() R.askList = nil end)

-- The enchants one message names: a link's or bracket's exact name, a distinctive effect ("revelation"), or a
-- stat effect with its slot ("lesser agility" with "boots").
function R.askMatches(text)
    local low = ' ' .. tostring(text or ''):lower() .. ' '
    local out, seen = {}, {}
    for name in tostring(text or ''):gmatch('%[([^%]]+)%]') do
        local n = name:gsub('^Formula: ', '')
        for _, e in ipairs(R.askIndex()) do
            if e.name == n and not seen[e.name] then seen[e.name] = true; out[#out + 1] = e.name end
        end
    end
    for _, e in ipairs(R.askIndex()) do
        if not seen[e.name] and low:find(e.effect, 1, true) then
            local ok = not e.generic
            if not ok then
                for _, w in ipairs(R.ASK_SLOTS[e.slot] or {}) do if low:find(w, 1, true) then ok = true end end
            end
            if ok then seen[e.name] = true; out[#out + 1] = e.name end
        end
    end
    return out
end

-- An ask ('r'), an offer ('o'), or nil.
function R.askKind(text)
    local low = ' ' .. tostring(text or ''):lower() .. ' '
    for _, w in ipairs(R.ASK_OFFER) do if low:find(w, 1, true) then return 'o' end end
    if low:find(' lf ', 1, true) or low:find('^%s*lf') then return 'r' end
    for _, w in ipairs(R.ASK_WANT) do if low:find(w, 1, true) then return 'r' end end
    return nil
end

function R.askHeard(text, sender)
    local kind = R.askKind(text)
    if not kind then return 0 end
    local mine = G.call('UnitName', 'player')
    if sender and mine and tostring(sender):find('^' .. tostring(mine)) then return 0 end
    local db = askDb()
    if not db then return 0 end
    local now = G.now()
    local day = math.floor(now / 86400)
    local n = 0
    for _, name in ipairs(R.askMatches(text)) do
        local key = tostring(sender) .. '|' .. name .. '|' .. kind
        if not (R.askSeen[key] and now - R.askSeen[key] < R.ASK_REPEAT) then
            R.askSeen[key] = now
            local e = db[name] or {}
            db[name] = e
            local d = e[day] or {r = 0, o = 0}
            e[day] = d
            d[kind] = (d[kind] or 0) + 1
            n = n + 1
        end
    end
    for name, e in pairs(db) do
        for d in pairs(e) do if d < day - R.ASK_DAYS then e[d] = nil end end
        if next(e) == nil then db[name] = nil end
    end
    return n
end
G.on('CHAT_MSG_CHANNEL', function(_, text, sender) pcall(R.askHeard, text, sender) end)

-- Asks and offers over the last `days` (7): r, o.
function R.askSummary(name, days)
    local db = askDb()
    local e = db and db[name]
    if not e then return 0, 0 end
    local today = math.floor(G.now() / 86400)
    local r, o = 0, 0
    for d, x in pairs(e) do
        if d > today - (days or 7) then r, o = r + (x.r or 0), o + (x.o or 0) end
    end
    return r, o
end

-- His ad: the enchants this character knows that were asked for this week, most asked first (at most 6).
function R.adText(char)
    local book = (store() and store():get('recipes', char or me()) or {}).Enchanting
    local list = {}
    for _, r in pairs(type(book) == 'table' and book or {}) do
        if type(r) == 'table' and r.learned and type(r.name) == 'string' then
            local asked = R.askSummary(r.name)
            if asked > 0 then list[#list + 1] = {name = r.name, asked = asked} end
        end
    end
    if #list == 0 then return nil end
    table.sort(list, function(a, b) if a.asked ~= b.asked then return a.asked > b.asked end return a.name < b.name end)
    local parts = {}
    for i, x in ipairs(list) do
        if i > 6 then break end
        local slot, effect = x.name:match('^Enchant (.-) %- (.+)$')
        parts[#parts + 1] = effect and (effect .. ' (' .. slot:lower() .. ')') or x.name
    end
    return 'LFW Enchanting: ' .. table.concat(parts, ', ') .. ' - your mats, tips welcome. PST'
end
