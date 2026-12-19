-- ForeverSquire service: First Aid (squire/spec/professions.md; ArthasForever2's Rules/Fight.lua FIGHT-03, 03b, 03c,
-- F.makeable, and Rules/Prof.lua's P.SPECIAL_RANKS for PROF-09, 09a, 28c).
-- Each character's five bandages are made where he stands from the cloth he carries, never bought at the house (FIGHT-03,
-- 03b, MONEY-23; Supplies stocks them with get 'make'); the cloth for them is kept (FIGHT-03c). The ranks no trainer gives
-- (Expert First Aid's book, Artisan's quest) say where they are got, and a held book is learned where he stands.
local _, FS = ...
local F = FS.module('First Aid', {
    job = "Bandages: each character's five made from the cloth it carries; the First Aid ranks no trainer gives.",
})
F.PROF, F.NOUN = 'First Aid', 'First Aid'
-- PROF-09, 09a: Classic's book and quest, not yet seen on Forever (said so in the row's why). npcs by side.
F.RANKS = {
    [150] = {word = 'Expert', level = 20, skill = 125, text = 'Expert First Aid: a book', npcs = {A = 2805, H = 13476},
             item = '16084',
             why = 'No trainer teaches Expert First Aid: in Classic the book "Expert First Aid - Under Wraps" (Deneb Walker '
                 .. 'in Arathi Highlands, Balai Lok\'Wein in Dustwallow Marsh); not yet seen on Forever (PROF-09a)'},
    [225] = {word = 'Artisan', level = 35, skill = 225, text = 'Artisan First Aid: a quest', npcs = {A = 12939, H = 12920},
             why = 'No trainer teaches Artisan First Aid: in Classic the quest "Triage" (Theramore, or Hammerfall in Arathi '
                 .. 'Highlands); not yet seen on Forever (PROF-09a)'},
}

local function me() return FS.game.me() end
local function nameOf(item) return FS.ask('Item data', 'name', FS.game.itemId(item)) or tostring(item) end
local function count(item, where, key) return FS.ask('Characters', 'count', tostring(item), where, key) or 0 end

-- His First Aid window's learned recipe for a bandage: spell, entry.
local function recipeOf(item, key)
    local book = FS.ask('Professions', 'book', F.PROF, key)
    for k, r in pairs(type(book) == 'table' and book or {}) do
        if type(k) == 'number' and type(r) == 'table' and r.learned and tostring(r.item) == tostring(item) then return k, r end
    end
end
-- FIGHT-03b (ArthasForever2's F.makeable): his First Aid makes it from what his bags hold now.
function F.makeable(item, key)
    local _, r = recipeOf(item, key)
    if not (r and r.reagents and #r.reagents > 0) then return false end
    for _, g in ipairs(r.reagents) do
        if count(g.item, 'bags', key) < math.max(1, g.count or 1) then return false end
    end
    return true
end

-- The bandage Supplies stocks for him (the best he can use and get, FIGHT-03a, 03b) and how many the bags lack of it,
-- the bank's counted (the Bank row takes those out first).
local function bandage(key)
    for _, e in ipairs(FS.ask('Supplies', 'stock', key) or {}) do
        if e.kind == 'bandage' then
            local held = count(e.item, 'bags', key) + count(e.item, 'bank', key)
            return e, math.max(0, (e.bags or 0) - held), held
        end
    end
end

-- MONEY-23, FIGHT-03b: made where he stands (no tool, no station), on his press. BAG-30: with the bags full out of town
-- it is not listed (in a town it shows greyed: Professions says so).
F:answer('crafts', function(key)
    key = key or me()
    local e, short, held = bandage(key)
    if not e or short <= 0 then return {} end
    local spell, r = recipeOf(e.item, key)
    if not r then return {} end
    if (FS.ask('Characters', 'free') or 0) <= 0 and FS.ask('Travel', 'inTown') ~= true then return {} end
    return {{key = 'bandage', item = tostring(e.item), spell = spell, prof = F.PROF, anywhere = true, urgency = 'soon',
             count = math.ceil(short / math.max(1, r.qty or 1)),
             why = string.format('Your %d %s: %d of %d (FIGHT-03, 03b: made, never bought at the house)', e.bags,
                 nameOf(e.item), held, e.bags)}}
end)

-- FIGHT-03c (11-27: "1. no" to buying cloth; "they only need 5 bandages per character"): the cloth for the bandages his
-- bags lack is kept in the bags, never sold. PROF-28c: a rank's book rides in the bags to be learned.
F:answer('claims', function(key)
    key = key or me()
    local out = {}
    local e, short = bandage(key)
    local r
    if e then r = select(2, recipeOf(e.item, key)) end
    if r and short > 0 then
        local n = math.ceil(short / math.max(1, r.qty or 1))
        for _, g in ipairs(r.reagents or {}) do
            local have = count(g.item, 'bags', key) + count(g.item, 'bank', key)
            if have > 0 then
                out[#out + 1] = {item = tostring(g.item), count = math.min(have, n * (g.count or 1)), where = 'bags',
                                 never = {'sell'}, why = 'Cloth for your ' .. tostring(e.bags) .. ' bandages (FIGHT-03c)'}
            end
        end
    end
    local book = F.rankBook(key)
    if book then out[#out + 1] = {item = book.item, count = 1, where = 'bags', never = {'sell', 'mail', 'destroy'}, why = book.why} end
    return out
end)
F:answer('makeable', function(item, key) return F.makeable(item, key or me()) end)

---------------------------------------------------------------------------------------- the ranks no trainer gives
-- PROF-09, 09a, 28c: at the cap a rank no trainer of his side teaches is pointed at where it is got (a vendor seen selling
-- its book, else the guide's NPC for his side), and stays on the list however far; its book held is learned where he
-- stands (the Quick button), taken out of the bank first.
function F.rankOf(key)
    key = key or me()
    if not FS.ask('Craft routes', 'levels', key, F.PROF) then return nil end      -- SKILL-06, PROF-03: switched on
    -- 11-29 (his rule): a secondary never levels in Crafting Mode, so its rank rows wait (edited by the crafting worker)
    if FS.ask('Crafting', 'on') == true then return nil end
    local s, m = FS.ask('Professions', 'skill', F.PROF, key)
    local sp = s and m and m < 300 and F.RANKS[m]
    if not sp then return nil end
    local lessons = FS.ask('Craft routes', 'lessons', F.PROF, key)
    local byName = lessons and lessons.byName or {}
    if byName[(sp.word .. ' ' .. F.NOUN):lower()] or byName[(sp.word .. ' ' .. F.PROF):lower()] then return nil end
    local level = (FS.ask('Characters', 'char', key) or {}).level or 1
    if s < sp.skill or level < sp.level then return nil end
    return sp
end
function F.rankBook(key)
    local sp = F.rankOf(key)
    if not (sp and sp.item) or count(sp.item, nil, key) <= 0 then return nil end
    return {item = sp.item, why = 'Learn ' .. sp.word .. ' ' .. F.PROF .. ' from the book (PROF-28c)', sp = sp}
end
local function placeOf(sp, key)
    if sp.item then                                                    -- PROF-09a: a vendor seen selling its book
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
function F.update()
    local key = me()
    local sp = F.rankOf(key)
    if not sp then F:drop('rank'); F:drop('learn'); return end
    local bag, slot
    for b, c in pairs(sp.item and FS.ask('Characters', 'bags') or {}) do
        for sl, e in pairs(type(c) == 'table' and c.items or {}) do
            if FS.game.itemId(e.item) == tonumber(sp.item) then bag, slot = b, sl end
        end
    end
    if bag then
        F:drop('rank')
        F:need('learn', {words = 'Learn ' .. sp.word .. ' ' .. F.PROF, urgency = 'now', quick = true,
                         why = 'The book is in your bags: its use raises the cap (PROF-28c)', act = {type = 'item', item = 'item:' .. tostring(sp.item)}})   -- OTHER-19
    elseif sp.item and count(sp.item, 'bank') > 0 then
        F:drop('learn')
        F:drop('rank')                                                 -- the Bank row takes it out (the claim rides in the bags)
    else
        F:drop('learn')
        F:need('rank', {words = sp.text, urgency = 'soon', place = placeOf(sp, key), why = sp.why})
    end
end
for _, ev in ipairs({'Characters.bags', 'Characters.bank', 'Characters.profSkills', 'Characters.levelUp', 'Professions.read',
                     'Professions.skillUp', 'Craft routes.built', 'Core.ready', 'Crafting.changed'}) do
    F:listen(ev, function()                -- 11-30 (his stutter): a loot that moved no cloth or bandage changes nothing here
        if ev == 'Characters.bags' and FS.inField() then
            if FS.bagsTouched(FS.bagsIs.crafted) then FS.calm(F, 'crafts', function() F.update(); F:announce('crafts') end) end
            return
        end
        F.update(); F:announce('crafts')
    end)
end
F:answer('debug', function()
    local e, short = bandage(me())
    local sp = F.rankOf(me())
    return {bandage = e and tostring(e.item), short = short, rank = sp and sp.text}
end)

-- Find (UI-14c, the blueprint's "a profession trainer and its ranks: Training, and that profession's module"): a rank no
-- trainer gives, asked as "<rank> first aid": where it is got, the skill and level it waits for (PROF-09, 09a).
F:answer('find', function(words)
    for _, sp in pairs(F.RANKS) do
        if words == (sp.word .. ' First Aid'):lower() then
            return {{kind = 'rank', name = sp.text, words = sp.text, text = (tostring(sp.text):gsub('^[^:]*: ', '')),
                     skill = sp.skill, level = sp.level, why = sp.why, place = placeOf(sp, me())}}
        end
    end
end)
