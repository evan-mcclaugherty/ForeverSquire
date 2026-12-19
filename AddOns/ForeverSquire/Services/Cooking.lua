-- ForeverSquire service: Cooking (squire/spec/professions.md; ArthasForever2's Rules/Prof.lua P.SPECIAL_RANKS and its
-- PROF-08 special-rank branch: PROF-09, 09a, 10, 28c).
-- One cook (PROF-10: every character knows Cooking, one is chosen: Craft routes' Cooking switch, carried over from
-- ArthasForever2's cook); its route levels on the craft routes (PROF-67). Here: the ranks no trainer gives (Expert
-- Cooking's book, Artisan's quest) say where they are got, and a held book is learned where he stands. The campfire
-- tier the cook places is Camping's (CAMP-07).
local _, FS = ...
local C = FS.module('Cooking', {
    job = 'The cook: the Cooking ranks no trainer gives, pointed at and learned.',
})
C.PROF, C.NOUN = 'Cooking', 'Cook'
-- PROF-09, 09a: Classic's book and quest, not yet seen on Forever (said so in the row's why). npcs by side.
C.RANKS = {
    [150] = {word = 'Expert', level = 20, skill = 125, text = 'Expert Cooking: a book', npcs = {A = 3955, H = 12033},
             item = '16072',
             why = 'No trainer teaches Expert Cooking: in Classic the "Expert Cookbook" (Shandrina in Ashenvale, Wulan in '
                 .. 'Desolace); not yet seen on Forever (PROF-09a)'},
    [225] = {word = 'Artisan', level = 35, skill = 225, text = 'Artisan Cooking: a quest', npcs = {A = 8125, H = 8125},
             why = 'No trainer teaches Artisan Cooking: in Classic the quest "Clamlette Surprise" from Dirge Quikcleave in '
                 .. 'Gadgetzan; not yet seen on Forever (PROF-09a)'},
}

local function me() return FS.game.me() end
local function count(item, where, key) return FS.ask('Characters', 'count', tostring(item), where, key) or 0 end

-- PROF-10: the cook is Craft routes' Cooking leveler.
function C.cook() return FS.ask('Craft routes', 'leveler', C.PROF) end

-- PROF-09, 09a, 28c: at the cap a rank no trainer of his side teaches is pointed at where it is got (a vendor seen selling
-- its book, else the guide's NPC for his side), and stays on the list however far; its book held is learned where he
-- stands (the Quick button), taken out of the bank first.
function C.rankOf(key)
    key = key or me()
    if not FS.ask('Craft routes', 'levels', key, C.PROF) then return nil end      -- leveled here (11-29: every character)
    -- 11-29 (his rule): a secondary never levels in Crafting Mode, so its rank rows wait (edited by the crafting worker)
    if FS.ask('Crafting', 'on') == true then return nil end
    local s, m = FS.ask('Professions', 'skill', C.PROF, key)
    local sp = s and m and m < 300 and C.RANKS[m]
    if not sp then return nil end
    local lessons = FS.ask('Craft routes', 'lessons', C.PROF, key)
    local byName = lessons and lessons.byName or {}
    if byName[(sp.word .. ' ' .. C.NOUN):lower()] or byName[(sp.word .. ' ' .. C.PROF):lower()] then return nil end
    local level = (FS.ask('Characters', 'char', key) or {}).level or 1
    if s < sp.skill or level < sp.level then return nil end
    return sp
end
local function placeOf(sp, key)
    if sp.item then
        for _, npc in ipairs(FS.ask('World', 'vendorsOf', sp.item) or {}) do
            local _, src = FS.ask('World', 'sells', npc)
            local n = src == 'met' and FS.ask('World', 'npc', npc)
            if n and n.map then return {map = n.map, x = n.x, y = n.y, name = n.name, npc = npc} end
        end
    end
    local side = (FS.ask('Characters', 'char', key) or {}).side == 'H' and 'H' or 'A'
    local npc = sp.npcs and sp.npcs[side]
    local n = npc and FS.ask('World', 'npc', npc)
    if n and n.map then return {map = n.map, x = n.x, y = n.y, name = n.name, npc = npc} end
    return sp.place
end
C:answer('claims', function(key)
    key = key or me()
    local sp = C.rankOf(key)
    if not (sp and sp.item) or count(sp.item, nil, key) <= 0 then return {} end
    return {{item = sp.item, count = 1, where = 'bags', never = {'sell', 'mail', 'destroy'},
             why = 'Learn ' .. sp.word .. ' ' .. C.PROF .. ' from the book (PROF-28c)'}}
end)
function C.update()
    local key = me()
    local sp = C.rankOf(key)
    if not sp then C:drop('rank'); C:drop('learn'); return end
    local bag, slot
    for b, c in pairs(sp.item and FS.ask('Characters', 'bags') or {}) do
        for sl, e in pairs(type(c) == 'table' and c.items or {}) do
            if FS.game.itemId(e.item) == tonumber(sp.item) then bag, slot = b, sl end
        end
    end
    if bag then
        C:drop('rank')
        C:need('learn', {words = 'Learn ' .. sp.word .. ' ' .. C.PROF, urgency = 'now', quick = true,
                         why = 'The book is in your bags: its use raises the cap (PROF-28c)', act = {type = 'item', item = 'item:' .. tostring(sp.item)}})   -- OTHER-19
    elseif sp.item and count(sp.item, 'bank') > 0 then
        C:drop('learn'); C:drop('rank')                                -- the Bank row takes it out (the claim rides in the bags)
    else
        C:drop('learn')
        C:need('rank', {words = sp.text, urgency = 'soon', place = placeOf(sp, key), why = sp.why})
    end
end
for _, ev in ipairs({'Characters.bags', 'Characters.bank', 'Characters.profSkills', 'Characters.levelUp', 'Professions.read',
                     'Professions.skillUp', 'Craft routes.built', 'Core.ready', 'Crafting.changed'}) do
    C:listen(ev, C.update)
end
C:answer('cook', C.cook)
C:answer('debug', function() local sp = C.rankOf(me()); return {cook = C.cook(), rank = sp and sp.text} end)

-- Find (UI-14c, the blueprint's "a profession trainer and its ranks: Training, and that profession's module"): a rank no
-- trainer gives, asked as "<rank> cooking": where it is got, the skill and level it waits for (PROF-09, 09a).
C:answer('find', function(words)
    for _, sp in pairs(C.RANKS) do
        if words == (sp.word .. ' Cooking'):lower() then
            return {{kind = 'rank', name = sp.text, words = sp.text, text = (tostring(sp.text):gsub('^[^:]*: ', '')),
                     skill = sp.skill, level = sp.level, why = sp.why, place = placeOf(sp, me())}}
        end
    end
end)
