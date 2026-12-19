-- ForeverSquire foundation: the game adapter, what a character holds and knows (squire/spec/characters.md).
-- Bags, the bank while it is open, worn gear, skills, spells and the pet, read the way ArthasForever2's Game/Readers.lua
-- read them, with its quirk ids. Like Game.lua, this file touches WoW.
local _, FS = ...
local Game = FS.game
local call = Game.call
local num, str = Game.num, Game.str

-- An item's key: its id, or "id:suffix" for a random-suffix item ("of the Bear"), from a link, an id or a key.
function Game.itemKey(x)
    if type(x) == 'number' then return tostring(x) end
    if type(x) ~= 'string' then return nil end
    local s = x:match('item:([%-%d:]+)')
    if not s then
        if x:match('^%d+$') or x:match('^%d+:%-?%d+$') then return x end
        return nil
    end
    local f, i = {}, 0
    for part in (s .. ':'):gmatch('([^:]*):') do i = i + 1; f[i] = tonumber(part) or 0 end
    local id = f[1]
    if not id or id == 0 then return nil end
    if (f[7] or 0) ~= 0 then return id .. ':' .. f[7] end
    if (f[13] or 0) > 0 and (f[14] or 0) ~= 0 then return id .. ':' .. f[14] end
    return tostring(id)
end
function Game.itemId(key) return tonumber(tostring(key or ''):match('^(%d+)')) end

-------------------------------------------------------------------------------------------------------- bags
-- Q-BAG-01, Q-BAG-04: bags 0 to NUM_TOTAL_EQUIPPED_BAG_SLOTS (the reagent bag is 5), never a negative id such as the
-- keyring, whose key-only slots read as room.
function Game.bagIds()
    local n = rawget(_G, 'NUM_TOTAL_EQUIPPED_BAG_SLOTS') or rawget(_G, 'NUM_BAG_SLOTS') or 4
    local ids = {}
    for b = 0, n do ids[#ids + 1] = b end
    local E = rawget(_G, 'Enum')
    local reagent = E and E.BagIndex and E.BagIndex.ReagentBag
    if reagent and reagent > n then ids[#ids + 1] = reagent end
    return ids
end
local function isReagentBag(bag)
    local E = rawget(_G, 'Enum')
    local reagent = E and E.BagIndex and E.BagIndex.ReagentBag or 5
    return bag == reagent and (rawget(_G, 'NUM_TOTAL_EQUIPPED_BAG_SLOTS') or 0) >= reagent
end

-- One container: {size, family (0 a plain bag, Q-BAG-05), reagent, bag (the bag item worn in it), items = {[slot] =
-- {item, count, bound, link, damaged}}}; nothing when it has no slots.
-- OTHER-11n (12-02, "continue on": each bag change read every slot of every bag anew, an item's whole link taken apart
-- for its key, a new record a stack, ~54 KB of throwaway a read): a link's key is worked out once; a slot holding what it
-- held at the last read keeps that read's record, and a bag where nothing changed is the last read's bag itself.
local keyOfLink, keysKept = {}, 0
local function keyOf(link, id)
    if type(link) ~= 'string' then return tostring(id) end
    local k = keyOfLink[link]
    if k == nil then
        k = Game.itemKey(link) or tostring(id)
        if keysKept >= 4000 then keyOfLink, keysKept = {}, 0 end
        keyOfLink[link] = k
        keysKept = keysKept + 1
    end
    return k
end
function Game.container(bag, worn, prev)
    local size = num((call('C_Container.GetContainerNumSlots', bag))) or 0
    if size <= 0 then return nil end
    local _, family = call('C_Container.GetContainerNumFreeSlots', bag)
    family = family or 0
    local was = type(prev) == 'table' and type(prev.items) == 'table' and prev.items or nil
    local same = was ~= nil and prev.size == size and prev.family == family
    local items = {}
    for slot = 1, size do
        local info = call('C_Container.GetContainerItemInfo', bag, slot)
        local p = was and was[slot]
        if type(info) == 'table' and info.itemID then
            local link, count = info.hyperlink, info.stackCount or 1
            local bound, noLoot = info.isBound or nil, info.hasLoot == false or nil
            local cur, max = call('C_Container.GetContainerItemDurability', bag, slot)     -- AH-21b: damaged
            local damaged = (type(cur) == 'number' and type(max) == 'number' and max > 0 and cur < max) or nil
            if p and p.link == link and p.count == count and p.bound == bound and p.noLoot == noLoot
                    and p.damaged == damaged then
                items[slot] = p
            else
                items[slot] = {item = keyOf(link, info.itemID), count = count, bound = bound, link = link, noLoot = noLoot,
                               damaged = damaged}
                same = false
            end
        elseif p then
            same = false
        end
    end
    local bagItem
    if worn and bag > 0 then
        local inv = call('C_Container.ContainerIDToInventoryID', bag)
        local id = inv and call('GetInventoryItemID', 'player', inv)
        if id then bagItem = tostring(id) end
    end
    local reagent = isReagentBag(bag) or nil
    if same and prev.bag == bagItem and prev.reagent == reagent then return prev end
    return {size = size, family = family, reagent = reagent, items = items, bag = bagItem}
end

-- Q-BAG-14: the backpack reads 0 slots until the client is ready: then nothing. `prev`: the last read (OTHER-11n).
function Game.bags(prev)
    if (num((call('C_Container.GetContainerNumSlots', 0))) or 0) == 0 then return nil end
    local out = {}
    for _, bag in ipairs(Game.bagIds()) do out[bag] = Game.container(bag, true, type(prev) == 'table' and prev[bag] or nil) end
    return out
end

-- Worn gear (slots 0..19), its durability (Q-ITEM-26) and the ammo slot's count (Q-ITEM-23).
Game.SLOTS = 19
function Game.equipped()
    local out = {}
    for slot = 0, Game.SLOTS do
        local id = call('GetInventoryItemID', 'player', slot)
        if id then
            local link = call('GetInventoryItemLink', 'player', slot)
            local e = {item = Game.itemKey(link) or tostring(id), link = link}
            local cur, max = call('GetInventoryItemDurability', slot)
            if max and max > 0 then e.dur, e.durMax = cur, max end
            if slot == 0 then e.count = call('GetInventoryItemCount', 'player', 0) end
            out[slot] = e
        end
    end
    return out
end

-- QUEST-40s: a wand worn: the game's own answer (HasWandEquipped) when it has one, else anything in the ranged slot
-- (asked only for a priest, whose one ranged weapon is a wand).
function Game.hasWand()
    local f = rawget(_G, 'HasWandEquipped')
    if type(f) == 'function' then
        local ok, v = pcall(f)
        if ok then return v and true or false end
    end
    return call('GetInventoryItemID', 'player', 18) ~= nil
end

-- The bank, only while it is open (Q-BANK-02..04): Forever's bank tabs when the client has them (Q-BANK-01; BANK-17a,
-- 18c: each tab's bag read as Bagnon reads it), else the main bank and the bank bag slots after the equipped bags.
function Game.bankIds()
    local ids = {}
    local E = rawget(_G, 'Enum')
    local B = rawget(_G, 'C_Bank')
    local tabs = B and B.FetchPurchasedBankTabData and E and E.BankType and call('C_Bank.FetchPurchasedBankTabData', E.BankType.Character)
    if type(tabs) == 'table' and #tabs > 0 then
        for _, t in ipairs(tabs) do ids[#ids + 1] = t.ID end
        return ids, true
    end
    ids[1] = (E and E.BagIndex and E.BagIndex.Bank) or rawget(_G, 'BANK_CONTAINER') or -1
    local first = (rawget(_G, 'NUM_TOTAL_EQUIPPED_BAG_SLOTS') or rawget(_G, 'NUM_BAG_SLOTS') or 4) + 1
    for b = first, first + (rawget(_G, 'NUM_BANKBAGSLOTS') or 6) - 1 do ids[#ids + 1] = b end
    return ids, false
end
function Game.bank()
    local out, empty = {}, {}
    local ids, tabs = Game.bankIds()
    for _, bag in ipairs(ids) do
        out[bag] = Game.container(bag, bag >= 0)
        if tabs and not out[bag] then empty[#empty + 1] = bag end
    end
    local owned, full = call('GetNumBankSlots')
    out.slots = {owned = owned, full = full, nextCost = owned and call('GetBankSlotCost', owned), tabs = tabs or nil,
                 emptyTabs = #empty > 0 and empty or nil}
    return out
end

------------------------------------------------------------------------------------------------- skills, spells
Game.SKILL_LINES = {
    {171, 'Alchemy'}, {164, 'Blacksmithing'}, {333, 'Enchanting'}, {202, 'Engineering'}, {182, 'Herbalism'},
    {165, 'Leatherworking'}, {186, 'Mining'}, {393, 'Skinning'}, {197, 'Tailoring'},
    {185, 'Cooking'}, {129, 'First Aid'}, {356, 'Fishing'}, {40, 'Poisons'}, {633, 'Lockpicking'},
}
-- 11-30 (his stutter: every weapon skill point while fighting made the craft plans again): the skills that are a
-- profession's (the trade skill lines above: the professions, Cooking, First Aid, Fishing, Poisons, Lockpicking)
Game.PROFESSION_SKILLS = {}
for _, line in ipairs(Game.SKILL_LINES) do Game.PROFESSION_SKILLS[line[2]] = true end
function Game.isProfession(name) return Game.PROFESSION_SKILLS[name] == true end
-- {[name] = {rank, max}} and whether the whole list was read (the skill lines), else only what the profession calls
-- answered.
function Game.skills()
    local read, whole = {}, false
    -- 11-30 ("you should not be even looking at my weapon and defense skills, like at all"): only a profession's line is
    -- read; weapons, defence, languages and armour are never kept
    for i = 1, (num((call('GetNumSkillLines'))) or 0) do
        local name, header, _, rank, _, _, max, abandon = call('GetSkillLineInfo', i)
        if name and not header then
            whole = true
            -- OTHER-22 (12-05: "you can't unlearn cooking and fishing ever? there's no way at all?"): whether the game
            -- lets this profession be unlearned, as its skill list says (nil when it does not say)
            local unlearn = nil
            if abandon ~= nil then unlearn = abandon == true or abandon == 1 end
            if Game.isProfession(name) then read[name] = {rank = rank or 0, max = max or 0, unlearn = unlearn} end
        end
    end
    local slots = {call('GetProfessions')}
    for i = 1, table.maxn(slots) do
        local idx = slots[i]
        if idx then
            local name, _, rank, max = call('GetProfessionInfo', idx)
            if type(name) == 'string' and name ~= '' and (tonumber(rank) or 0) > 0 then
                read[name] = {rank = tonumber(rank), max = tonumber(max) or 0, unlearn = read[name] and read[name].unlearn}
            end
        end
    end
    for _, line in ipairs(Game.SKILL_LINES) do
        local info = call('C_TradeSkillUI.GetProfessionInfoBySkillLineID', line[1])
        local rank = type(info) == 'table' and tonumber(info.skillLevel) or 0
        if rank > 0 and not read[line[2]] then read[line[2]] = {rank = rank, max = tonumber(info.maxSkillLevel) or 0} end
    end
    if not next(read) and not whole then return nil end
    return read, whole
end

-- The spell book: {known = {[name] = true}, ranks = {[name] = highest rank}, ids = {[name] = spell id}}.
local function rankOf(sub) return type(sub) == 'string' and sub:find('Rank') and tonumber(sub:match('(%d+)')) or nil end
function Game.spellBook()
    local known, ranks, ids = {}, {}, {}
    local function note(name, sub, id)
        known[name] = true
        local r = rankOf(sub)
        if r and r > (ranks[name] or 0) then ranks[name] = r end
        if id then ids[name] = id end
    end
    local SB = rawget(_G, 'C_SpellBook')
    if SB and SB.GetNumSpellBookSkillLines then
        local E = rawget(_G, 'Enum')
        local bank = E and E.SpellBookSpellBank and E.SpellBookSpellBank.Player or 0
        for t = 1, (num((call('C_SpellBook.GetNumSpellBookSkillLines'))) or 0) do
            local line = call('C_SpellBook.GetSpellBookSkillLineInfo', t)
            if line then
                for i = line.itemIndexOffset + 1, line.itemIndexOffset + line.numSpellBookItems do
                    local name, sub = call('C_SpellBook.GetSpellBookItemName', i, bank)
                    if name then
                        local info = call('C_SpellBook.GetSpellBookItemInfo', i, bank)
                        note(name, sub, type(info) == 'table' and (info.spellID or info.actionID) or nil)
                    end
                end
            end
        end
    else
        local book = rawget(_G, 'BOOKTYPE_SPELL') or 'spell'
        for t = 1, (num((call('GetNumSpellTabs'))) or 0) do
            local _, _, offset, n = call('GetSpellTabInfo', t)
            for i = (offset or 0) + 1, (offset or 0) + (n or 0) do
                local name, sub = call('GetSpellBookItemName', i, book)
                if name then
                    local _, sid = call('GetSpellBookItemInfo', i, book)
                    note(name, sub, sid)
                end
            end
        end
    end
    return {known = known, ranks = ranks, ids = ids}
end
-- Whether he knows a spell by its id (IsPlayerSpell, else IsSpellKnown); nil when the client cannot say.
-- 11-29 (a paladin's auras read as unlearned): in his spellbook counts first, as WhatsTraining reads it (Utils.lua
-- isAbilityKnown: C_SpellBook.IsSpellInSpellBook, then IsSpellKnown)
-- BANK-17: the game's own red "bank is full" (ERR_BANK_FULL; the English as the fallback)
function Game.isBankFull(msg)
    local t = tostring(msg or '')
    local g = rawget(_G, 'ERR_BANK_FULL')
    return (type(g) == 'string' and t == g) or t:lower():find('bank is full', 1, true) ~= nil
end
function Game.knowsSpell(id)
    local sb = rawget(_G, 'C_SpellBook')
    local bank = rawget(_G, 'Enum') and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player
    if type(sb) == 'table' and bank ~= nil then
        for _, fn in ipairs({'IsSpellInSpellBook', 'IsSpellKnown'}) do
            if type(sb[fn]) == 'function' then
                local ok, yes = pcall(sb[fn], id, bank, false)
                if ok and yes then return true end
            end
        end
    end
    local f = rawget(_G, 'IsPlayerSpell') or rawget(_G, 'IsSpellKnown')
    if type(f) ~= 'function' then return nil end
    return f(id) and true or false
end
function Game.spellName(id) return str((call('C_Spell.GetSpellName', id))) or str((call('GetSpellInfo', id))) end

-- The hunter's pet and what it eats (Q-SPELL-12).
function Game.pet()
    if not call('UnitExists', 'pet') then return nil end
    return {name = str((call('UnitName', 'pet'))), level = num(call('UnitLevel', 'pet')), diet = {call('GetPetFoodTypes')},
            family = str((call('UnitCreatureFamily', 'pet')))}
end

----------------------------------------------------------------------------------------------------- moving stacks
-- One slot as it is now: {item, count, locked}; nothing when empty.
function Game.slotItem(bag, slot)
    local info = call('C_Container.GetContainerItemInfo', bag, slot)
    if type(info) ~= 'table' or not info.itemID then return nil end
    return {item = Game.itemKey(info.hyperlink) or tostring(info.itemID), count = info.stackCount or 1,
            locked = info.isLocked or nil}
end
function Game.slots(bag) return num((call('C_Container.GetContainerNumSlots', bag))) or 0 end
function Game.family(bag) local _, f = call('C_Container.GetContainerNumFreeSlots', bag); return f or 0 end
-- Q-BANK-04: the bank is open right now (its frame up), not a moment ago.
-- 11-29 (his bank press moved nothing: Bagnon hides the game's BankFrame and shows its own, so "BankFrame shown" was
-- false with the bank open): true when the game's own bank window shows; otherwise nothing (unknown), and the bank's
-- BANKFRAME_OPENED / BANKFRAME_CLOSED events decide, as ArthasForever2 did (A.up('bank'), Q-BANK-04). Never false here.
function Game.bankShown()
    local f = rawget(_G, 'BankFrame')
    if type(f) ~= 'table' or type(f.IsShown) ~= 'function' then return nil end
    local ok, v = pcall(f.IsShown, f)
    if ok and v == true then return true end
    return nil
end
function Game.cursorHas() return call('GetCursorInfo') ~= nil end
function Game.clearCursor() call('ClearCursor') end
local function noteMove(what) if FS.recorder then FS.recorder.note('action', what) end end
-- Q-BANK-05: with the bank open a use moves the whole stack across.
function Game.useSlot(bag, slot) noteMove('use ' .. bag .. ':' .. slot); call('C_Container.UseContainerItem', bag, slot) end
-- Part of a stack split onto the cursor and laid in a slot (a free one, or a stack of the same item with room).
function Game.splitTo(bag, slot, n, tb, ts)
    noteMove('split ' .. bag .. ':' .. slot .. ' x' .. n .. ' to ' .. tb .. ':' .. ts)
    call('ClearCursor')
    call('C_Container.SplitContainerItem', bag, slot, n)
    call('C_Container.PickupContainerItem', tb, ts)
    if Game.cursorHas() then call('ClearCursor'); return false end
    return true
end
-- BANK-10d: a whole stack laid on a stack of the same item with room: the game merges them.
function Game.pickTo(bag, slot, tb, ts)
    noteMove('pick ' .. bag .. ':' .. slot .. ' to ' .. tb .. ':' .. ts)
    call('ClearCursor')
    call('C_Container.PickupContainerItem', bag, slot)
    call('C_Container.PickupContainerItem', tb, ts)
    if Game.cursorHas() then call('ClearCursor'); return false end
    return true
end

------------------------------------------------------------------------------------------------------------ loot
-- Q-LOOT-05: the loot window's item slots (not coin or currency), with their link, count (0 or nil is 1), whether
-- locked, and whether the game marks them quest loot.
function Game.lootItems()
    local out = {}
    for i = 1, (num((call('GetNumLootItems'))) or 0) do
        local kind = call('GetLootSlotType', i)
        if kind == nil or kind == 1 then
            local _, name, qty, _, quality, locked, quest = call('GetLootSlotInfo', i)
            local link = call('GetLootSlotLink', i)
            if link and not locked then
                out[#out + 1] = {slot = i, link = link, item = Game.itemKey(link), name = str(name), quality = quality,
                                 count = (num(qty) or 0) > 0 and qty or 1, quest = quest and true or nil}
            end
        end
    end
    return out
end
function Game.lootSlot(i) noteMove('loot ' .. i); call('LootSlot', i) end
-- BAG-19c: whether the loot window holds anything in a slot not listed (coin, a currency, a locked or other piece).
function Game.lootHasOther(listed)
    for i = 1, (num((call('GetNumLootItems'))) or 0) do
        if not listed[i] then
            local has = call('LootSlotHasItem', i)
            if has == nil then has = call('GetLootSlotLink', i) ~= nil or call('GetLootSlotType', i) == 2 end
            if has then return true end
        end
    end
    return false
end
-- BAG-19c: whether a master looter hands out this loot (the old clients' 'master', the new ones' Enum value).
-- OTHER-23 (12-18, Brightwell alone in Stranglethorn, two "You aren't in a party." as a corpse closed): outside a group
-- there is no master looter, and the game is not asked (its loot rule questions say that line when he is alone)
function Game.masterLoot()
    if not Game.groupKind() then return false end
    local m = call('GetLootMethod')
    if m == nil then m = call('C_PartyInfo.GetLootMethod') end
    if m == 'master' then return true end
    local e = Enum and Enum.LootMethod
    return e ~= nil and e.Masterlooter ~= nil and m == e.Masterlooter
end
function Game.closeLoot() noteMove('close loot'); call('CloseLoot') end
-- Q-SEC-08, BAG-19: a stack destroyed, only ever inside his own click (a button of ours he pressed).
function Game.destroySlot(bag, slot)
    noteMove('destroy ' .. bag .. ':' .. slot)
    call('ClearCursor')
    call('C_Container.PickupContainerItem', bag, slot)
    if not Game.cursorHas() then return false end
    call('DeleteCursorItem')
    return not Game.cursorHas()
end
function Game.bagsFullText() return str(rawget(_G, 'ERR_INV_FULL')) or 'Inventory is full.' end

-- Q-ITEM-16a: the bag slot's own tooltip lines, colour codes stripped (Forever shows "<Right Click to Open>" only there);
-- nothing while the client is still retrieving it.
function Game.slotLines(bag, slot)
    local data = call('C_TooltipInfo.GetBagItem', bag, slot)
    local lines = data and data.lines
    if type(lines) ~= 'table' or #lines < 2 then return nil end
    local first = lines[1] and lines[1].leftText
    if not first or tostring(first):find('Retrieving', 1, true) then return nil end
    local out = {}
    for _, l in ipairs(lines) do out[#out + 1] = (tostring(l.leftText or '')):gsub('|c%x%x%x%x%x%x%x%x', ''):gsub('|r', '') end
    return out
end
function Game.openableText() return str(rawget(_G, 'ITEM_OPENABLE')) or '<Right Click to Open>' end
-- BAG-06d, Q-ITEM-17: the quest a bag slot's item starts, as the client names it: its questID, and whether the client
-- says it is taken (isActive, or the log has it: the questID comes even when it is). Nothing when the client cannot say.
function Game.slotQuest(bag, slot)
    local info = call('C_Container.GetContainerItemQuestInfo', bag, slot)
    if type(info) ~= 'table' then return nil end
    local id = tonumber(info.questID or info.questId)
    if not id or id <= 0 then return nil, info.isActive == true end
    local idx = tonumber((call('C_QuestLog.GetLogIndexForQuestID', id)))
    return id, info.isActive == true or (idx ~= nil and idx > 0)
end
function Game.lockedText() return str(rawget(_G, 'LOCKED')) or 'Locked' end

------------------------------------------------------------------------------------------------------- Clean Up
-- Q-BAG-12: the game's Clean Up (C_Container.SortBags, else SortBags) may be missing; whether it exists, and one sort.
local function sortFn()
    local C = rawget(_G, 'C_Container')
    return (C and type(C.SortBags) == 'function' and C.SortBags) or (type(rawget(_G, 'SortBags')) == 'function' and rawget(_G, 'SortBags')) or nil
end
function Game.canSort() return sortFn() ~= nil end
function Game.sortBags()
    local f = sortFn()
    if not f then return false end
    noteMove('clean up')
    return pcall(f)
end
-- Q-BAG-12: a slot locked in the bags (a move in flight) blocks a sort.
function Game.bagsLocked()
    for _, bag in ipairs(Game.bagIds()) do
        for slot = 1, Game.slots(bag) do
            local s = Game.slotItem(bag, slot)
            if s and s.locked then return true end
        end
    end
    return false
end
-- Q-BAG-13: no event covers the bags opening; the game's bag functions do (the B key, counters, bag addons such as
-- Bagnon): post-hooked once (call it at PLAYER_LOGIN, after every addon has loaded).
Game.BAG_OPENERS = {'OpenAllBags', 'ToggleAllBags', 'OpenBackpack', 'ToggleBackpack', 'OpenBag', 'ToggleBag'}
local hookedOpeners = false
function Game.onBagsOpened(fn)
    if hookedOpeners or type(rawget(_G, 'hooksecurefunc')) ~= 'function' then return false end
    hookedOpeners = true
    for _, name in ipairs(Game.BAG_OPENERS) do
        if type(rawget(_G, name)) == 'function' then hooksecurefunc(name, function() fn(name) end) end
    end
    return true
end

----------------------------------------------------------------------------------------------- bank bag slots
-- BANK-18, BANK-18c: the first bought bank bag slot that holds no bag, at the open bank: on Forever's tab bank an empty
-- tab, else the Classic bank bag slots after the equipped bags (GetNumBankSlots says how many are bought). Nothing
-- when the client cannot say.
function Game.emptyBankBagSlot()
    if Game.bankShown() == false then return nil end
    local ids, tabs = Game.bankIds()
    if tabs then
        for _, id in ipairs(ids) do if Game.slots(id) == 0 then return id end end
        return nil
    end
    local owned = call('GetNumBankSlots')
    if type(owned) ~= 'number' then return nil end
    local first = (rawget(_G, 'NUM_TOTAL_EQUIPPED_BAG_SLOTS') or rawget(_G, 'NUM_BAG_SLOTS') or 4) + 1
    for bag = first, first + owned - 1 do if Game.slots(bag) == 0 then return bag end end
    return nil
end
-- BANK-18: a bank bag slot is bought through the game's own confirmation, so his click there spends the gold
-- (Q-UNSURE-11). Not on the gamepad style (OTHER-14f: a game popup from addon code there blocks). Shown or not.
function Game.confirmBankSlot()
    if Game.gamepad() then return false end
    local dialogs, show = rawget(_G, 'StaticPopupDialogs'), rawget(_G, 'StaticPopup_Show')
    if type(dialogs) ~= 'table' or not dialogs.CONFIRM_BUY_BANK_SLOT or type(show) ~= 'function' then return false end
    noteMove('confirm bank slot')
    return pcall(show, 'CONFIRM_BUY_BANK_SLOT') and true or false
end

----------------------------------------------------------------------------------------------------- the UI kit
-- UI-28d (12-07, "is there any way to be able to view the look of items from vendors and auction house? like ctrl +
-- click to view it in the dressing room?"): the game's own modified click on one of our item lines: its dressing-room
-- key (Ctrl unless he changed it) tries the item on, its chat-link key (Shift) puts the item's link in the chat box. The
-- item's full link when the client holds it (nothing is loaded for it), else its item string. True when the click was
-- one of those, so the line's own click does not run.
local function modifiedKey(action, fallback)
    local f = rawget(_G, 'IsModifiedClick')
    if type(f) == 'function' then
        local ok, v = pcall(f, action)
        if ok then return v and true or false end
    end
    local k = rawget(_G, fallback)
    return type(k) == 'function' and k() and true or false
end
function Game.ui.itemModifiedClick(item)
    local id = tonumber(tostring(item or ''):match('(%d+)'))
    if not id then return false end
    local dress, chat = modifiedKey('DRESSUP', 'IsControlKeyDown'), modifiedKey('CHATLINK', 'IsShiftKeyDown')
    if not (dress or chat) then return false end
    local info = Game.itemCached(id) and Game.itemInfo(id) or nil
    local link = info and info.link or nil
    if dress then
        local f = rawget(_G, 'DressUpItemLink')
        if type(f) == 'function' then pcall(f, link or ('item:' .. id)) end
        return true
    end
    local insert = rawget(_G, 'ChatEdit_InsertLink')
    if link and type(insert) == 'function' then pcall(insert, link) end
    return true
end

-- BANK-23a (11-17: "can you give me a tooltip when i hover over these items at the bank?"): the game's own tooltip of an
-- item, as in the bags, and under it why it is listed.
function Game.ui.itemTooltip(owner, link, lines)
    local tt = rawget(_G, 'GameTooltip')
    if not tt then return end
    tt:SetOwner(owner, 'ANCHOR_RIGHT')
    local ok = link and type(tt.SetHyperlink) == 'function' and pcall(tt.SetHyperlink, tt, link)
    if not ok then tt:SetText(tostring(link or ''), 1, 1, 1) else tt:AddLine(' ') end
    for _, l in ipairs(lines or {}) do tt:AddLine(l, 0.85, 0.85, 0.85, true) end
    tt:Show()
end
