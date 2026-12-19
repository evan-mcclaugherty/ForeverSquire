-- ForeverSquire service: Looting (squire/spec/items.md; ArthasForever2's BAG-19..28, Q-LOOT-01..05, Q-SEC-08).
-- Room for loot when the bags are full. When loot will not go in, a window in the middle of the screen offers to
-- destroy the cheapest stack nothing keeps: his click on "Destroy & loot" destroys it in that click and takes the loot
-- 0.3 s later; "Keep instead" spares that stack for this loot window only and offers the next-cheapest (or nothing);
-- "Move on" closes the loot. Only when the loot is worth more (BAG-20, the house's worth too, BAG-23), or is a quest's
-- (BAG-21) or a gear upgrade (BAG-19b); with nothing else in the loot, it closes by itself, a chat line saying what was
-- left and why (BAG-19c). Bags full out of town
-- with no loot window: the To do button destroys the cheapest such stack, one a press (BAG-28), once nothing to open or
-- read (BAG-09) could make the room first. A destroy is only ever inside his own click.
local _, FS = ...
local L = FS.module('Looting', {
    job = 'Room for loot when the bags are full.',
    saved = {version = 1, limit = 20000},
})
L.LOOT_AFTER = 0.3            -- Q-LOOT-03: the slot needs a moment before loot can land in it
L.ACT_AFTER = 0.1             -- Q-LOOT-01
L.MAX_DESTROYS = 4            -- Q-LOOT-03: at most this many a loot window
L.BLUE = 3                    -- BAG-24: blue or better is never destroyed
L.QUEST_CLASS, L.KEY_CLASS, L.BAG_CLASS = 12, 13, 1

local lootOpen, destroys, offer = false, 0, nil
-- BAG-19f: this loot found the bags full (they were at its opening, or the game said "Inventory is full" while it was up)
local fullHere = false
-- 11-29 ("when farming my bags were full, why didn't the loot destroy module work or at least come up?"): with auto loot
-- the game may say "Inventory is full" before the loot window opens; the window opening checks too, when that was
-- said within L.FULL_RECENT s or the bags are full. What each check decided is kept for Send debug (L.LOG_KEEP).
L.FULL_RECENT = 2
L.LOG_KEEP = 20
local fullAt, log = -1e9, {}
local function note(text)
    log[#log + 1] = string.format('%.1f %s', FS.game.now(), text)
    while #log > L.LOG_KEEP do table.remove(log, 1) end
end
local spared = {}             -- 11-29: the stacks "Keep instead" spared, for this loot window only ("bag:slot:item")

local function item(id) return FS.ask('Item data', 'item', FS.game.itemId(id)) end
-- BAG-23 (11-15; rebuilt 12-03, "invenotry full why doesn't looting work in party mode, its not destroying items": a
-- Waylaid Crate no vendor buys, about 28c at the house, was weighed at nothing, so never offered): the stack destroyed
-- at its best, a vendor's price or the house's usual after the cut (DATA-03); the loot only at its reliable worth, a
-- vendor's price or the house's net when it sells at least once a day (DATA-04), so a price guess never destroys.
L.CUT = 0.05                  -- Q-AH-04: a faction house keeps 5%
local function net(v) return math.floor((tonumber(v) or 0) * (1 - L.CUT)) end
local function worth(it, count, key)
    local each = it and it.sellPrice or 0
    if key then each = math.max(each, net(FS.ask('House prices', 'usual', tostring(key)))) end
    return each * (count or 1)
end
local function lootWorth(it, count, key)
    local each = it and it.sellPrice or 0
    if key then each = math.max(each, net(FS.ask('House prices', 'reliableWorth', tostring(key)))) end
    return each * (count or 1)
end
local function spareKey(bag, slot, key) return bag .. ':' .. slot .. ':' .. tostring(key) end

-- BAG-24: never destroyed for room: blue or better, what no vendor buys, bags, keys, quest items, gear, anything a module
-- claims or stocks (his holding bin among them, BAG-33), and anything not loaded (never on a guess).
function L.protected(e, it, wants)
    if not it then return true end
    if (it.quality or 0) >= L.BLUE or (it.sellPrice or 0) <= 0 then return true end
    if it.classId == L.QUEST_CLASS or it.classId == L.KEY_CLASS or it.classId == L.BAG_CLASS then return true end
    if (it.equipLoc and it.equipLoc ~= '') or (not it.equipLoc and (it.slot or 0) > 0) then return true end
    if wants[e.item] or wants[tostring(FS.game.itemId(e.item))] then return true end
    return FS.ask('Bags', 'binned', e.item) == true
end

-- The cheapest stack nothing keeps, in the general bags (BAG-25), but the ones spared for this loot window.
-- OTHER-11g (11-30 later, "worse than before ... i was out in the field": bags full, every "Inventory is full" of an auto
-- loot, the loot window's close and each bag change worked every module's claims out again at once, 200-250 ms each, four
-- in a second): the offer is weighed on the last whole claims; his click weighs the moment's own before anything goes.
function L.victim(fresh)
    local wants = (fresh and FS.ask('Bags', 'wants', nil, true) or FS.ask('Bags', 'wants')) or {}
    local best
    for bag, c in pairs(FS.ask('Characters', 'bags') or {}) do
        if type(c) == 'table' and (c.family or 0) == 0 and not c.reagent then
            for slot, e in pairs(c.items or {}) do
                local it = item(e.item)
                if not spared[spareKey(bag, slot, e.item)] and not L.protected(e, it, wants) then
                    local w = worth(it, e.count, e.item)
                    if not best or w < best.worth then
                        best = {bag = bag, slot = slot, item = e.item, count = e.count or 1, name = it.name, worth = w}
                    end
                end
            end
        end
    end
    return best
end

-- Q-LOOT-04: loot that stacks onto a held stack with room still goes in.
local function fits(loot)
    local it = item(loot.item)
    local max = it and it.stack or 1
    if max <= 1 then return false end
    for _, c in pairs(FS.ask('Characters', 'bags') or {}) do
        for _, e in pairs(type(c) == 'table' and c.items or {}) do
            if e.item == loot.item and (e.count or 1) + loot.count <= max then return true end
        end
    end
    return false
end

local function money(c)
    local g, s, cc = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
    if g > 0 then return string.format('%dg %ds', g, s) end
    if s > 0 then return string.format('%ds %dc', s, cc) end
    return cc .. 'c'
end

-- BAG-09: a Quick row that may make the room first, where he stands: an "Open X" (Bags) or a mage's "Comprehend
-- Scroll" (Library; the scroll goes). Its words, or nothing.
function L.opener()
    -- BAG-28d: a bag of his that goes on right here makes the room before anything is destroyed
    local bag = FS.ask('Tailoring', 'putOnHere')
    if bag then return 'Put on ' .. tostring(bag) end
    for _, e in ipairs(FS.needs.list()) do
        if ((e.owner == 'Bags' and e.key == 'open') or (e.owner == 'Library' and e.key == 'comprehend')) and not e.need.wait then
            return e.need.words
        end
    end
end

-- BAG-19c (11-19: "or just close the window and close the loot if i shouldln't loot it and just move on"; rebuilt
-- 12-03): the loot left behind (nothing worth taking, BAG-20) is all the loot holds (no coin, no other piece), none of
-- it for a quest or an upgrade, and no master looter hands it out: the loot closes by itself (never in gamepad style,
-- OTHER-14f) and a chat line names what was left and why. Once a corpse (L.CLOSED_FOR s): opened again, the window
-- says so with "Move on" only.
L.CLOSED_FOR = 600
local closed, saidHere = {}, false
local function countText(n) return (n or 1) > 1 and (' x' .. n) or '' end
local function leftWords(left, v)
    local names = {}
    for _, l in ipairs(left) do
        names[#names + 1] = string.format('%s%s (%s)', tostring(l.loot.name), countText(l.loot.count),
                                          l.worth > 0 and money(l.worth) or 'no price')
    end
    return 'Bags full: left ' .. table.concat(names, ', ') .. ', '
        .. (v and string.format('worth less than anything in your bags (the cheapest: %s%s, %s).', tostring(v.name),
                                countText(v.count), money(v.worth))
              or 'nothing else in your bags can go for it.')
end
function L.leftBehind(left, v)
    if #left == 0 then return false end
    if saidHere then return true end                                      -- decided for this window already
    local listed, names = {}, {}
    for _, l in ipairs(left) do
        if l.quest or l.upgrade then return false end
        listed[l.loot.slot] = true
        names[#names + 1] = tostring(l.loot.item)
    end
    if FS.game.lootHasOther(listed) or FS.game.masterLoot() then return false end
    local key, now = FS.game.lootSource() or table.concat(names, ','), FS.game.now()
    for k, at in pairs(closed) do if now - at > L.CLOSED_FOR then closed[k] = nil end end
    local words = leftWords(left, v)
    saidHere = true
    if closed[key] then                                                   -- opened again: the window, "Move on" only
        note('left behind again: ' .. words)
        L:announce('offer', {words = words .. ' Move on.', left = true})
        return true
    end
    closed[key] = now
    note('left behind, closed: ' .. words)
    FS.game.say(words)
    L:announce('clear')
    if not FS.game.gamepad() then FS.game.closeLoot() end
    return true
end

-- The offer at an open loot window whose loot will not go in.
function L.check()
    offer = nil
    if not lootOpen or destroys >= L.MAX_DESTROYS then
        note(lootOpen and 'check: 4 destroyed this loot already' or 'check: no loot window')
        L:announce('clear')
        return
    end
    -- BAG-19f (12-04, Idlewood with 33 slots free and a group roll's Emblazoned Bracers left in the loot: "told me i was
    -- full and to destroy loot"): a piece taken checks the rest, but a loot that never found the bags full has room
    local free = FS.ask('Characters', 'free') or 0
    if not fullHere and free > 0 then
        note(string.format('check: %d free, the loot fits', free))
        L:announce('clear')
        return
    end
    local v = L.victimNow()                                               -- OTHER-11g: the last whole claims
    local said
    local left = {}
    for _, loot in ipairs(FS.game.lootItems()) do
        if not fits(loot) then
            local lit = item(loot.item)
            local quest = loot.quest or (lit and lit.classId == L.QUEST_CLASS)
            -- BAG-19b: a gear upgrade, one he can put on now that beats what he wears there, is taken like a quest item
            local up = not quest and (tonumber(FS.ask('Gear', 'rewardGain', loot.link)) or 0) > 0
            local lw = lootWorth(lit, loot.count, loot.item)
            if not v then said = said or ('check: nothing in the bags may go for ' .. tostring(loot.name))
            elseif not (quest or up or lw > v.worth) then
                said = said or string.format('check: %s (%s) is worth less than %s (%s)', tostring(loot.name), money(lw),
                                             tostring(v.name), money(v.worth))
            end
            if v and (quest or up or lw > v.worth) then
                local first = L.opener()
                offer = {loot = loot, victim = v, quest = quest or nil, upgrade = up or nil,
                         words = string.format('Your bags are full. Destroy %s%s (%s) to loot %s%s (%s)?', tostring(v.name),
                                               v.count > 1 and (' x' .. v.count) or '', money(v.worth), tostring(loot.name),
                                               loot.count > 1 and (' x' .. loot.count) or '',
                                               quest and 'a quest item' or up and 'an upgrade' or money(lw))
                             .. (first and (' Or first: ' .. first .. ' on the Quick button (BAG-09).') or '')}
                break
            end
            left[#left + 1] = {loot = loot, worth = lw, quest = quest or nil, upgrade = up or nil}
        end
    end
    note(offer and ('offered: ' .. offer.words) or said or 'check: all the loot fits')
    if offer then L:announce('offer', offer) return end
    if L.leftBehind(left, v) then return end
    L:announce('clear')
end

-- His click on "Destroy & loot" (or the To do button's press): the stack goes in that click, the loot 0.3 s later.
function L.destroy()
    local o = offer
    if not o then return false end
    -- OTHER-11g: his click weighs the stack on the moment's own claims; one kept now is offered again, never destroyed
    local wants = FS.ask('Bags', 'wants', nil, true) or {}
    local c = (FS.ask('Characters', 'bags') or {})[o.victim.bag]
    local e = type(c) == 'table' and c.items and c.items[o.victim.slot]
    if not e or e.item ~= o.victim.item or L.protected(e, item(e.item), wants) then
        note('destroy: ' .. tostring(o.victim.name) .. ' is kept now: weighed again')
        offer = nil
        L.fresh()
        if lootOpen then L.check() end
        return false
    end
    if not FS.game.destroySlot(o.victim.bag, o.victim.slot) then
        FS.game.say('The game would not destroy ' .. tostring(o.victim.name) .. ' (BAG-27): try again with a click.')
        return false
    end
    destroys = destroys + 1
    offer = nil
    L:announce('clear')
    if o.loot then L:after(L.LOOT_AFTER, function() if lootOpen then FS.game.lootSlot(o.loot.slot) end end, 'loot') end
    return true
end

-- BAG-28: bags full out of town with no loot window: one stack a press, on the Quick button (UI-61's "destroy for room";
-- 12-01: "only quests and journey get the main todo button, destroying goes to the 2nd todo"). BAG-09: an Open or
-- Comprehend Scroll comes first; the destroy waits while one is up.
local roomSaid
function L.room()
    local free = FS.ask('Characters', 'free') or 1
    if lootOpen or free > 0 or FS.ask('Travel', 'inTown') ~= false then
        L:drop('room')
        return
    end
    local v = L.victimNow()
    local words = v and ('room row: ' .. tostring(v.name)) or 'room row: bags full, nothing in them may go'
    if words ~= roomSaid then roomSaid = words; note(words) end
    if not v then L:drop('room'); return end
    offer = {victim = v}
    local first = L.opener()
    L:need('room', {words = 'Bags full: destroy ' .. tostring(v.name) .. (v.count > 1 and (' x' .. v.count) or '') .. ' (' .. money(v.worth) .. ')',
                    urgency = 'now', quick = true,
                    why = 'The cheapest stack nothing keeps (BAG-28); in a town the vendor and the bank make room',
                    wait = first and (first .. ' first, on the Quick button: it may make the room (BAG-09)') or nil})
end

L:listen('LOOT_OPENED', function()
    lootOpen, destroys, spared, saidHere = true, 0, {}, false
    L.respared()
    L:drop('room')
    local recent = FS.game.now() - fullAt <= L.FULL_RECENT
    local free = FS.ask('Characters', 'free') or 1
    note(string.format('loot opened: %d free%s', free, recent and ', "Inventory is full" just said' or ''))
    fullHere = recent or free <= 0
    if fullHere then L:after(L.LOOT_AFTER, L.check, 'room for loot') end
end)
L:listen('LOOT_CLOSED', function() lootOpen, offer, spared, fullHere = false, nil, {}, false; L:announce('clear'); L.room() end)
L:listen('UI_ERROR_MESSAGE', function(_, msg)
    if msg ~= FS.game.bagsFullText() then return end
    fullAt = FS.game.now()
    note('"Inventory is full"' .. (lootOpen and '' or ' before the loot window'))
    if lootOpen then fullHere = true end
    if lootOpen then L:after(L.ACT_AFTER, L.check, 'room for loot') end
end)
L:listen('LOOT_SLOT_CLEARED', function() if lootOpen then L:after(L.LOOT_AFTER, L.check, 'room for loot') end end)
L:listen('Loot panel.destroy', L.destroy)
-- 11-29 (his decision): "Keep instead" means "don't destroy this stack for this loot": it is spared for this loot window
-- only and the next-cheapest stack nothing keeps is offered (or nothing); nothing is remembered once the loot closes.
L:listen('Loot panel.keep', function()
    if not offer then return end
    local v = offer.victim
    spared[spareKey(v.bag, v.slot, v.item)] = true
    L.respared()
    L.check()
end)
-- OTHER-14f: in gamepad style the addon closes no game window itself, his "Move on" only hides ours
L:listen('Loot panel.move', function()
    offer = nil
    L:announce('clear')
    if not FS.game.gamepad() then FS.game.closeLoot() end
end)
L:listen('Director.pressed', function(owner, key)
    if owner == 'Looting' and key == 'room' then
        if L.opener() then return end                                     -- BAG-09: open or read first
        if L.fresh then L.fresh() end                                     -- the stack weighed again at his press
        L.destroy()
        L.room()
    end
end)
-- 11-30 later (his "massive stutter unplayable": bags full out in the field, each arrow shot in a fight and each 25 yd
-- walked weighed the whole bags again, 220 ms a time): a bag change of ammo only moves nothing here, and the cheapest
-- stack is looked for again only when the bags' other contents changed (a walk reuses the last answer)
local bagGen, victimGen, victimWas = 0, -1, nil
for _, e in ipairs({'Characters.bags', 'Travel.changed'}) do
    L:listen(e, function()
        if e == 'Characters.bags' then
            if not FS.bagsTouched(FS.bagsIs.notAmmo) then return end
            bagGen = bagGen + 1
        end
        L.room()
    end)
end
function L.victimNow()
    if victimGen ~= bagGen then victimGen, victimWas = bagGen, L.victim() end
    return victimWas
end
function L.fresh() bagGen = bagGen + 1; L.room() end
function L.respared() bagGen = bagGen + 1 end                                 -- what is spared moved: weighed again
L:listen('Bags.wants', function() bagGen = bagGen + 1 end)                    -- what is kept moved: weighed again
-- BAG-09: an Open or Comprehend row came or went while the bags are full out of town: the destroy waits or comes back.
local wasFirst
L:listen('Needs.changed', function()
    if lootOpen or (FS.ask('Characters', 'free') or 1) > 0 then return end
    local first = L.opener() or false
    if first ~= wasFirst then wasFirst = first; L:task(L.room, {label = 'room'}) end
end)

L:answer('offer', function() return offer end)
L:answer('debug', function()
    local n = 0
    for _ in pairs(spared) do n = n + 1 end
    return {open = lootOpen, destroys = destroys, offer = offer and offer.words, spared = n, log = log}
end)

-- 11-29: every stack in the old saved bin came from "Keep instead", which no longer keeps anything for good: cleared.
-- His own holding bin (BAG-33: what he bought himself, the vendor sale boxes) is Bags', untouched.
L.def.init = function(m)
    local s = m:charSaved()
    if s then s.bin = nil end
    for _, c in pairs(m:charsSaved() or {}) do
        if type(c) == 'table' then c.bin = nil end
    end
end
