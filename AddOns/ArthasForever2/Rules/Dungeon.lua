-- Dungeon: getting ready for a dungeon (DUNGEON-01..05; 11-21: "i'm going to a dungeon me and my partner both have bags
-- full of stuff, can we add a 'going to dungeon' type button that puts everything or as much as it can in our bank,
-- sends us to the bank and just gets rid of everything it possibly can except for fighting so we can go to a dungeon
-- with as much bag space as possible?"; "1. keep gathering tools. 2. bank them all, ask which dungeon. 3. leave the
-- rest. 4. build").
--   * The fact: dungeonPrep for the character playing, {name, quests = {[quest id] = true}, at}, set by the companion's
--     picker (UI/Companion.lua) and forgotten as he leaves town or picks "Full list".
--   * DUNGEON-01: while it stands, what this character keeps in its bags goes in the bank, but the fight kit: food and
--     drink (buff and experience food too), potions, bandages, ammo and a quiver, the rogue's tools, poisons and Flash
--     Powder, pet food, totems, class reagents, keys, the Hearthstone, weapon stones and armor kits, bags to put on, an
--     upgrade to put on, his holding bin, and the Mining and Skinning tools of the professions it has (DUNGEON-02).
--   * DUNGEON-03: quest items go in the bank, but those of the quests in his log that belong to the dungeon he picked.
--   * DUNGEON-04: a spare stack in the bags waiting for the house, the mail, the enchanter or nothing goes in the bank
--     too; junk and what a vendor takes are sold; nothing is destroyed for it.
--   * DUNGEON-05: what the bank cannot take stays in the bags (the bank's own "full" stops the put-away).
--   * DUNGEON-06 (11-21: "i do need my sleeping bag and camp gear ... and anything for fight ready like my weapon
--     stones/buffs"): every consumable stays (the game's class 0: potions, elixirs, flasks, scrolls, food and drink,
--     armor kits, bandages, and its "other": sharpening stones, weightstones, oils, campfire kits, the Fish Bowl), what
--     keeps it or not; and the camp items, the sleeping bag and what experience food is cooked from.
-- Only the character playing, only its general bags (the reagent bag takes no general slot); the other characters'
-- plans are untouched.
local _, NS = ...
local U, L, K = NS.U, NS.Lib, NS.Know
local DG = {}
NS.Dungeon = DG

NS.Store.KINDS.dungeonPrep = 'char'      -- {name, quests = {[quest id] = true}, at}: DUNGEON-01

DG.HOURS = 4                             -- a prep older than this is forgotten (ours: a safety, he leaves town before)
DG.GATHER_TOOLS = {Mining = true, Skinning = true}                          -- DUNGEON-02: kept; the Fishing Pole goes

-- The rules whose bag keeps are the fight kit (DUNGEON-01); BANK-04 and BANK-05 by item (DG.keeps).
DG.FIGHT_KIT = {
    ['FIGHT-03'] = true, ['FIGHT-04'] = true, ['FIGHT-05'] = true, ['FIGHT-07'] = true, ['FIGHT-07b'] = true,
    ['FIGHT-07i'] = true, ['FIGHT-16'] = true, ['FIGHT-18a'] = true, ['FIGHT-20'] = true, ['FIGHT-22'] = true,
    ['FIGHT-23'] = true, ['FIGHT-25'] = true, ['FIGHT-31'] = true, ['FIGHT-35'] = true,
    ['FIELD-05'] = true, ['FIELD-11'] = true,
    ['OTHER-08'] = true, ['OTHER-08-kit'] = true, ['OTHER-08-stone'] = true, ['OTHER-08-spike'] = true,
    ['OTHER-08-enchant'] = true,
    ['GEAR-01'] = true, ['GEAR-03'] = true, ['BAG-10'] = true,
    -- DUNGEON-06: camp gear, the sleeping bag and the experience food's makings
    ['CAMP-04'] = true, ['FIELD-14'] = true, ['FIELD-13'] = true, ['FIGHT-05c'] = true, ['FIGHT-05d'] = true,
}
-- DUNGEON-06: a consumable (the game's class 0), any of it; but the fishing lures (the Fishing Pole goes, DUNGEON-02) and
-- what a profession keeps for its crafts.
DG.NOT_FIGHT = {['FIGHT-43'] = true, ['SKILL-08'] = true}
function DG.consumable(view, item)
    local info = view:get('iteminfo', tostring(U.itemId(item) or item))
    return info ~= nil and info.class == K.CLASS.consumable
end
DG.QUEST_RULES = {['BAG-05'] = true, ['BAG-34'] = true}                    -- DUNGEON-03

-- The prep standing for a character, or nil.
function DG.prep(view, char)
    local p = char and view:get('dungeonPrep', char)
    if type(p) ~= 'table' or not p.name then return nil end
    if p.at and view.now and view.now - p.at > DG.HOURS * 3600 then return nil end
    return p
end

-- DUNGEON-03: the items the picked dungeon's quests in his log use: {ids = {[item id] = true}, names = {[lower name]}}.
function DG.questItems(view, char, prep)
    local out = {ids = {}, names = {}}
    local q = view:get('quests', char)
    local want = type(prep.quests) == 'table' and prep.quests or {}
    for _, quest in ipairs(type(q) == 'table' and q.quests or {}) do
        if want[tonumber(quest.id) or quest.id] or want[tostring(quest.id)] then
            for id in pairs(type(quest.itemIds) == 'table' and quest.itemIds or {}) do out.ids[tonumber(id) or id] = true end
            for _, it in ipairs(type(quest.items) == 'table' and quest.items or {}) do
                if it.name then out.names[tostring(it.name):lower()] = true end
            end
        end
    end
    return out
end

-- Whether a keep in the bags stays there for the dungeon.
function DG.keeps(view, w, qitems)
    if w.first then return true end                                          -- BAG-33: his holding bin stays put
    local item = w.items and w.items[1]
    local id = U.itemId(item)
    if item and DG.consumable(view, item) and not DG.NOT_FIGHT[w.rule]            -- DUNGEON-06
            and not tostring(w.rule):find('^PROF%-') then return true end
    if w.rule == 'BANK-04' then return true end                              -- DUNGEON-06: the sleeping bag too
    if w.rule == 'BANK-05' then
        local prof = id and L.TOOLS[id]
        return prof ~= nil and DG.GATHER_TOOLS[prof] == true                 -- DUNGEON-02
    end
    if DG.QUEST_RULES[w.rule] then                                           -- DUNGEON-03
        for _, it in ipairs(w.items or {}) do
            local iid = U.itemId(it)
            if iid and qitems.ids[iid] then return true end
            local info = view:get('iteminfo', tostring(iid or it))
            if info and info.name and qitems.names[info.name:lower()] then return true end
        end
        return false
    end
    return DG.FIGHT_KIT[w.rule] == true
end

-- DUNGEON-01: before the wants claim, the playing character's bag keeps that are not the fight kit wait in the bank.
function DG.adjustWants(plan, view, current)
    local prep = DG.prep(view, current)
    if not prep then return end
    plan.dungeon = prep.name
    local qitems = DG.questItems(view, current, prep)
    for _, w in ipairs(plan.wants) do
        if w.char == current and (w.where == 'bags' or w.where == 'any') and not DG.keeps(view, w, qitems) then
            w.where = 'bank'
            w.why = 'In the bank for ' .. tostring(prep.name) .. ': ' .. tostring(w.why)
            w.dungeon = true
        end
    end
end

-- DUNGEON-04: after the fates, a spare stack in the playing character's general bags that waits for the house, the
-- mail, the enchanter or nothing goes in the bank; a vendor's, an opening and what is worn or destroyed stay as they are.
DG.TO_BANK = {sell = true, hold = true, mail = true, disenchant = true}
function DG.adjustFates(plan, view, current)
    local prep = DG.prep(view, current)
    if not prep then return end
    local bags = view:get('bags', current) or {}
    for _, s in pairs(plan.stacks) do
        local h = s.stack
        local c = h and h.place == 'bags' and h.char == current and bags[h.bag]
        if type(c) == 'table' and (c.family or 0) == 0 and not c.reagent and not h.reagentBag
                and not DG.consumable(view, h.item) then                       -- DUNGEON-06: buffs stay as they were
            for _, p in ipairs(s.parts) do
                if DG.TO_BANK[p.fate] then
                    p.fate, p.to, p.waiting = 'bank', nil, nil
                    p.rule = 'DUNGEON-04'
                    p.why = 'In the bank for ' .. tostring(prep.name)
                end
            end
        end
    end
end
