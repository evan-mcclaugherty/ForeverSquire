-- ForeverSquire class module: Rogue (squire/spec/characters.md; ArthasForever2's Rules/Fight.lua, Rules/Field.lua,
-- Rules/Skill.lua and Rules/Bag.lua's BAG-32).
-- Poisons, Flash Powder, Thieves' Tools, and the poison reminder. Poisons are made, never bought on Forever (FIGHT-27).
-- Locked boxes go to the rogue, who picks and opens them (BAG-32); Lockpicking (SKILL-11) and Poisons (SKILL-04) are
-- leveled here (SKILL-01).
local _, FS = ...
local R = FS.module('Rogue', {
    job = 'Poisons, Flash Powder, Thieves\' Tools, locked boxes, Lockpicking and Poisons skill, and the poison reminder.',
    saved = {version = 1, limit = 20000},
})
-- Every poison line, its ranks and the level each is used from (VMaNGOS, ArthasForever2's F.POISON_LINES).
R.LINES = {
    {name = 'Instant Poison', ranks = {{6947, 20}, {6949, 28}, {6950, 36}, {8926, 44}, {8927, 52}, {8928, 60}}},
    {name = 'Deadly Poison', ranks = {{2892, 30}, {2893, 38}, {8984, 46}, {8985, 54}, {20844, 60}}},
    {name = 'Crippling Poison', ranks = {{3775, 20}, {3776, 50}}},
    {name = 'Mind-numbing Poison', ranks = {{5237, 24}, {6951, 38}, {9186, 52}}},
    {name = 'Wound Poison', ranks = {{10918, 32}, {10920, 40}, {10921, 48}, {10922, 56}}},
}
R.FIRST = {[6947] = true, [3775] = true}      -- known with the skill at 20, before the Poisons window is read
R.LEVEL = 20                                  -- FIGHT-23, SKILL-05
R.THIEVES_TOOLS, R.FLASH_POWDER = 5060, 5140
R.STACK = 20                                  -- when the item's own stack size is not loaded yet (ours)
R.HANDS = {16, 17}
R.HAND_WORDS = {[16] = 'main hand', [17] = 'off hand'}
R.POISON = {}
for _, line in ipairs(R.LINES) do for _, r in ipairs(line.ranks) do R.POISON[r[1]] = line.name end end

local armed = false                           -- FIELD-05: a fight out of town has happened since the last town

local function myKey() return FS.game.me() end
local function me(key) return FS.ask('Characters', 'char', key) or {} end
local function isRogue(key) return me(key).class == 'ROGUE' end
local function short(key) return me(key).name or tostring(key or ''):match('^(.-)%-') or tostring(key) end
local function stackOf(id)
    local it = FS.ask('Item data', 'item', id)
    return it and it.stack and it.stack > 0 and it.stack or R.STACK
end
local function held(id, key) return (FS.ask('Characters', 'count', id, nil, key) or 0) > 0 end
local function knows(id, key)
    local known = FS.ask('Craft routes', 'knowsRecipeFor', id, key)  -- the Poisons window's read, once Crafting has it
    if known ~= nil then return known end
    return R.FIRST[id] == true or held(id, key)
end
local function nameOf(item) return FS.ask('Item data', 'name', FS.game.itemId(item)) or tostring(item) end

-- FIGHT-23: the best rank of every line he can use now.
function R.poisons(key)
    local lvl = me(key).level or 0
    local out = {}
    if lvl < R.LEVEL then return out end
    for _, line in ipairs(R.LINES) do
        local best
        for _, r in ipairs(line.ranks) do
            if r[2] <= lvl and knows(r[1], key) then best = r[1] end
        end
        if best then out[#out + 1] = {item = best, name = line.name} end
    end
    return out
end

-- FIGHT-27, 28, Q-CRAFT-21 (step 11, the profession extras): what each rank is made of (VMaNGOS; ArthasForever2's
-- F.POISON_RECIPES: Crippling takes Essence of Pain) and the craft spell that makes it; his Poisons window's own reagents
-- win once it is read. Reagents: 2928 Dust of Decay, 2930 Essence of Pain, 5173 Deathweed, 8923 Essence of Agony, 8924
-- Dust of Deterioration; vials 3371 Empty, 3372 Leaded, 8925 Crystal.
R.RECIPES = {
    [6947] = {{2928, 1}, {3371, 1}}, [6949] = {{2928, 3}, {3372, 1}}, [6950] = {{8924, 1}, {3372, 1}},
    [8926] = {{8924, 2}, {8925, 1}}, [8927] = {{8924, 3}, {8925, 1}}, [8928] = {{8924, 4}, {8925, 1}},
    [2892] = {{5173, 1}, {3372, 1}}, [2893] = {{5173, 2}, {3372, 1}}, [8984] = {{5173, 3}, {8925, 1}},
    [8985] = {{5173, 5}, {8925, 1}}, [20844] = {{5173, 7}, {8925, 1}},
    [3775] = {{2930, 1}, {3371, 1}}, [3776] = {{8923, 3}, {8925, 1}},
    [5237] = {{2928, 1}, {2930, 1}, {3371, 1}}, [6951] = {{2928, 4}, {2930, 4}, {3372, 1}}, [9186] = {{8924, 2}, {8923, 2}, {8925, 1}},
    [10918] = {{2930, 1}, {5173, 1}, {3372, 1}}, [10920] = {{2930, 1}, {5173, 2}, {3372, 1}},
    [10921] = {{8923, 1}, {5173, 2}, {8925, 1}}, [10922] = {{8923, 2}, {5173, 2}, {8925, 1}},
}
R.SPELL = {[6947] = 8681, [6949] = 8687, [6950] = 8691, [8926] = 11341, [8927] = 11342, [8928] = 11343,
    [2892] = 2835, [2893] = 2837, [8984] = 11357, [8985] = 11358, [20844] = 25347, [3775] = 3420, [3776] = 3421,
    [5237] = 5763, [6951] = 8694, [9186] = 11400, [10918] = 13220, [10920] = 13228, [10921] = 13229, [10922] = 13230}

local function heldN(id, key)
    return (FS.ask('Characters', 'count', id, 'bags', key) or 0) + (FS.ask('Characters', 'count', id, 'bank', key) or 0)
end
local function recipeOf(id, key)
    local book = FS.ask('Professions', 'book', 'Poisons', key)
    for k, r in pairs(type(book) == 'table' and book or {}) do
        if type(k) == 'number' and type(r) == 'table' and r.learned ~= false and tostring(r.item) == tostring(id) then return k, r end
    end
end
-- FIGHT-24 (11-15: "when the bank is out, we make poison to refill the bank"): made again once the bags and bank are down
-- to one stack, back to two; its stack read from the client (Q-ITEM-25: no stack, no make). {{item, name, spell, make,
-- crafts, have, stack, parts = {{item, count}}}}.
function R.makes(key)
    local out = {}
    if not isRogue(key) then return out end
    for _, p in ipairs(R.poisons(key)) do
        local it = FS.ask('Item data', 'item', p.item)
        local stack = it and it.stack and it.stack > 0 and it.stack or nil
        local have = heldN(p.item, key)
        if stack and have <= stack then
            local spell, r = recipeOf(p.item, key)
            local parts = {}
            if r and type(r.reagents) == 'table' and #r.reagents > 0 then
                for _, g in ipairs(r.reagents) do parts[#parts + 1] = {item = tostring(g.item), count = g.count or 1} end
            else
                for _, g in ipairs(R.RECIPES[p.item] or {}) do parts[#parts + 1] = {item = tostring(g[1]), count = g[2]} end
            end
            local make = 2 * stack - have
            out[#out + 1] = {item = p.item, name = (it and it.name) or p.name, spell = spell or R.SPELL[p.item], make = make,
                             have = have, stack = stack, crafts = math.ceil(make / math.max(1, r and r.qty or 1)), parts = parts}
        end
    end
    return out
end

------------------------------------------------------------------------------------------- the Poisons skill
-- SKILL-04 (11-15: "yes build the poisons skill leveling"): Poisons is raised by making, kept ahead of the trainer's
-- lessons due within 2 levels (ours), never past the cap, at the least gold a point; from level 20, once learned (SKILL-05).
-- The point is the cheapest of the recipes his Poisons window says are learned and still orange or yellow (PROF-01, 14,
-- 15, 17: never green for skill), at most 20 makes a visit (PROF-07), whole makes the bags, bank and gold above the
-- reserve cover (MONEY-24's rule); a part with no price counts as 5g a unit and is never bought on a guess (PROF-19).
-- ArthasForever2's Rules/Skill.lua S.levelBy, S.POISON_LESSONS.
R.POISON_AHEAD = 2
R.POISON_LESSONS = {                          -- {level, Poisons skill, name} (VMaNGOS 1.12 npc_trainer; Q-CRAFT-21)
    {20, 1, 'Crippling Poison'}, {24, 100, 'Mind-numbing Poison'}, {28, 120, 'Instant Poison II'},
    {30, 130, 'Deadly Poison'}, {32, 140, 'Wound Poison'}, {34, 150, 'Blinding Powder'},
    {36, 160, 'Instant Poison III'}, {38, 170, 'Deadly Poison II'}, {38, 170, 'Mind-numbing Poison II'},
    {40, 180, 'Wound Poison II'}, {44, 200, 'Instant Poison IV'}, {46, 210, 'Deadly Poison III'},
    {48, 220, 'Wound Poison III'}, {50, 230, 'Crippling Poison II'}, {52, 240, 'Instant Poison V'},
    {52, 240, 'Mind-numbing Poison III'}, {54, 250, 'Deadly Poison IV'}, {56, 260, 'Wound Poison IV'},
    {60, 280, 'Instant Poison VI'},
}
R.CHANCE = {orange = 1, yellow = 0.75}        -- PROF-17 (ours); green never for skill (PROF-14)
R.BATCH = 20                                  -- PROF-07: at most 20 makes a visit for a skill (ours)
R.NO_PRICE = 50000                            -- PROF-19: a part with no price counts as 5g a unit

function R.poisonTarget(level, max)
    local need, lesson = 0, nil
    for _, l in ipairs(R.POISON_LESSONS) do
        if l[1] <= level + R.POISON_AHEAD and l[2] > need then need, lesson = l[2], l end
    end
    return math.min(need, max or need), lesson
end
-- A part's price to buy a unit: the cheapest unlimited vendor, else the house's usual; nothing when neither.
local function buyPrice(item)
    local v = FS.ask('World', 'vendorPrice', item)
    if v and (v.unit or 0) > 0 then return v.unit end
    return FS.ask('House prices', 'usual', tostring(item))
end
-- PROF-15: a part held counts at what a vendor pays for it; one to buy at its price; no price, 5g.
local function partCost(item, key)
    if heldN(item, key) > 0 then return FS.ask('House prices', 'vendorPrice', tostring(item)) or 0 end
    return buyPrice(item) or R.NO_PRICE
end
function R.cheapestPoint(key)
    local book = FS.ask('Professions', 'book', 'Poisons', key)
    if type(book) ~= 'table' then return nil end
    local best
    for spell, r in pairs(book) do
        local chance = type(spell) == 'number' and type(r) == 'table' and r.learned and R.CHANCE[r.diff or '']
        if chance and r.item and type(r.reagents) == 'table' and #r.reagents > 0 then
            local cost = 0
            for _, p in ipairs(r.reagents) do cost = cost + partCost(p.item, key) * (p.count or 1) end
            local per = cost / chance
            if not best or per < best.per or (per == best.per and spell < best.spell) then
                best = {spell = spell, r = r, per = per, chance = chance}
            end
        end
    end
    return best
end
-- Whole makes the bags, bank and spare gold cover, up to `crafts`; `used` is what the kit's makes already take.
local function affordable(r, crafts, key, used)
    local spare = FS.ask('Gold', 'spendable') or FS.game.money() or 0
    local n = 0
    while n < crafts do
        local cost = 0
        for _, p in ipairs(r.reagents) do
            local item, each = tostring(p.item), p.count or 1
            local have = math.max(0, heldN(item, key) - (used[item] or 0))
            local lack = math.min(each, (n + 1) * each - have)
            if lack > 0 then
                local price = buyPrice(item)
                if not price then return n end
                cost = cost + lack * price
            end
        end
        if cost > spare then return n end
        spare = spare - cost
        n = n + 1
    end
    return n
end
-- {item, name, spell, crafts, parts, why, colour} or nothing. Only for the character being played (his gold).
function R.skillPlan(key, used)
    if key and key ~= myKey() then return nil end
    if not isRogue(key) or (me(key).level or 0) < R.LEVEL then return nil end
    local rank, max = FS.ask('Professions', 'skill', 'Poisons', key)
    if not rank or rank <= 0 then return nil end
    local target, lesson = R.poisonTarget(me(key).level or 1, max)
    if rank >= target or not lesson then return nil end
    local pick = R.cheapestPoint(key)
    if not pick then return nil end
    local crafts = math.min(R.BATCH, math.ceil((target - rank) / pick.chance))
    crafts = affordable(pick.r, crafts, key, used or {})
    if crafts <= 0 then return nil end
    local parts = {}
    for _, p in ipairs(pick.r.reagents) do parts[#parts + 1] = {item = tostring(p.item), count = (p.count or 1)} end
    return {item = tonumber(pick.r.item) or pick.r.item, name = pick.r.name or nameOf(pick.r.item), spell = pick.spell,
            crafts = crafts, parts = parts, colour = pick.r.diff,
            why = string.format('Poisons %d of %d, for %s at level %d (SKILL-04)', rank, target, lesson[3], lesson[1])}
end

-- The kit's makes and the skill's, with the parts they take: {makes, skill, need = {[item] = n}, order, words}.
function R.plan(key)
    local makes = R.makes(key)
    local need, order, words = {}, {}, {}
    local function add(item, n, word)
        if not need[item] then need[item] = 0; order[#order + 1] = item; words[item] = {} end
        need[item] = need[item] + n
        table.insert(words[item], word)
    end
    for _, m in ipairs(makes) do
        for _, g in ipairs(m.parts) do add(g.item, m.crafts * (g.count or 1), m.make .. ' ' .. tostring(m.name)) end
    end
    local skill = R.skillPlan(key, need)
    if skill then
        for _, g in ipairs(skill.parts) do add(g.item, skill.crafts * g.count, skill.crafts .. ' ' .. tostring(skill.name) .. ' for skill') end
    end
    return {makes = makes, skill = skill, need = need, order = order, words = words}
end

-- FIGHT-27, 28: made in the Poisons window through the crafting core's executor (its row waits until the reagents are in
-- the bags; the window opens by its spell, Q-SEC-18). SKILL-04's makes ride on the kit's row when they are the same
-- poison, else are a row of their own that stops when the recipe turns green (PROF-14a, skillOnly).
R:answer('crafts', function(key)
    local out = {}
    local p = R.plan(key)
    local skill = p.skill
    for _, m in ipairs(p.makes) do
        local why = string.format('%s: a stack in your bags and one in the bank (%d of %d, FIGHT-24, 27)', tostring(m.name),
            m.have, 2 * m.stack)
        local count = m.crafts
        if skill and tonumber(skill.item) == tonumber(m.item) then
            count = count + skill.crafts
            why = why .. '; ' .. skill.crafts .. ' more for ' .. skill.why
            skill = nil
        end
        out[#out + 1] = {key = 'poison:' .. m.item, item = tostring(m.item), spell = m.spell, prof = 'Poisons', count = count,
                         urgency = 'soon', why = why}
    end
    if skill then
        out[#out + 1] = {key = 'poisonSkill', item = tostring(skill.item), spell = skill.spell, prof = 'Poisons',
                         count = skill.crafts, skillOnly = true, colour = skill.colour, urgency = 'soon', why = skill.why}
    end
    return out
end)

------------------------------------------------------------------------------------------------- locked boxes
-- BAG-32 (11-16: "anything that says Locked Requires Pick Lock, should be sent to my rogue"; "the correct thing to do is
-- immediately unlock them and open them"): a locked box goes to the rogue (the one whose Lockpicking opens it, else the
-- highest; never a Resting one); the rogue picks every one at once, anywhere, with "Pick the lock: X" on the Quick button
-- (practice for SKILL-11, UI-61's 'pick'), and a picked box opens (BAG-08). Only a box the game refused (its skill too
-- low) or one his Lockpicking shows is too hard waits in the bank, tried again at the next level. Bags leaves every box
-- that can be locked to this module: each of his slots is read, so a picked box is never held with the locked ones of its
-- kind (BAG-32a), and the slots are read again after a Pick Lock and a loot window (BAG-32b).
R.PICK_LOCK = 1804
R.PICK_SPAN = 1.5             -- ArthasForever2's: the cast's failure and its red error within this many seconds are one
R.PICK_READS = {0.5, 2}       -- BAG-32b: read again this long after a Pick Lock went through (the server's word can lag)
R.LOOT_READ = 0.3             -- BAG-32b: and after a loot window closes
R.NEED_WORDS = {'Requires Pick Lock %((%d+)%)', 'Requires Lockpicking %((%d+)%)'}

local slots = {}              -- this session: his boxes, {{bag, slot, item, locked}} in bag and slot order
local pickTarget, pickFailAt, pickError

local function pickName() return FS.game.spellName(R.PICK_LOCK) or 'Pick Lock' end
local function isPick(spell)
    if tonumber(spell) == R.PICK_LOCK then return true end
    local n = spell and FS.game.spellName(spell)
    return n ~= nil and n == pickName()
end
local function boxBook()
    local s = R:saved()
    s.boxes = s.boxes or {}
    return s.boxes
end
-- An item that can be locked: Bags' look of its slot said Locked once (Q-OTHER-21), or this module read it so. A "no" is
-- kept until the bags change (Bags may have read a new look then); a "yes" stays.
local notLockable = {}
function R.lockable(item)
    local k = tostring(item)
    if notLockable[k] then return false end
    local s = R:saved()
    if s and s.boxes and s.boxes[k] then return true end
    local l = FS.ask('Bags', 'looks', k)
    if l and (l.lockable or l.locked) then return true end
    notLockable[k] = true
    return false
end
-- The Lockpicking a box needs: its slot's "Requires Pick Lock (N)", else what ArthasForever2 learned of it; else 0.
function R.lockNeed(item)
    local s = R:saved()
    local e = s and s.boxes and s.boxes[tostring(item)]
    if e and e.need then return e.need end
    local l = FS.ask('Item data', 'learned', tostring(item))
    return l and tonumber(l.lockSkill) or 0
end

-- His bags' boxes, each slot's own tooltip read (a box can be picked, so it is read every time).
function R.readBoxes()
    notLockable = {}
    local found = {}
    local lockedWord = FS.game.lockedText()
    local was = {}
    for _, b in ipairs(slots) do was[b.bag .. ':' .. b.slot] = b end
    for bag, c in pairs(FS.ask('Characters', 'bags') or {}) do
        for slot, e in pairs(type(c) == 'table' and c.items or {}) do
            local k = tostring(e.item)
            if R.lockable(k) then
                local lines = FS.game.slotLines(bag, slot)
                local locked
                if lines then
                    locked = false
                    local need
                    for _, t in ipairs(lines) do
                        if t == lockedWord then locked = true end
                        for _, p in ipairs(R.NEED_WORDS) do local n = t:match(p); if n then need = tonumber(n) end end
                    end
                    local book = boxBook()
                    book[k] = book[k] or {}
                    if need then book[k].need = need end
                else
                    local w = was[bag .. ':' .. slot]                          -- not loaded: as last read, else locked
                    locked = not (w and w.item == k and w.locked == false)
                end
                found[#found + 1] = {bag = bag, slot = slot, item = k, locked = locked, noLoot = e.noLoot}
            end
        end
    end
    table.sort(found, function(a, b) return a.bag * 100 + a.slot < b.bag * 100 + b.slot end)
    slots = found
end

local function refusedOf(key)
    local c
    if not key or key == myKey() then c = R:charSaved() else c = (R:charsSaved() or {})[key] end
    return c and c.refused
end
-- Whether he can pick it now, else why it waits (ArthasForever2's B.canPick).
function R.canPick(item, key)
    if not FS.ask('Characters', 'knows', 'Pick Lock', key) then return false, 'waits for Pick Lock' end
    local need = R.lockNeed(item)
    local rank = FS.ask('Characters', 'skill', 'Lockpicking', key)
    if rank and rank > 0 and rank < need then return false, 'waits for Lockpicking ' .. need end
    local r = refusedOf(key)
    local refused = r and r[tostring(item)]
    if refused and (refused.level or 0) >= (me(key).level or 0) then
        return false, 'too hard for now: tried again at level ' .. ((refused.level or 0) + 1)
    end
    return true
end

-- The rogue a box goes to: one whose Lockpicking already opens it, the highest first, else the one with the most
-- Lockpicking (he gets there by picking); never a Resting one; of the holder's side (mail crosses no faction).
function R.rogueFor(item, from)
    local need = R.lockNeed(item)
    local side = me(from).side
    local best, bestRank, bestCan
    for key, c in pairs(FS.ask('Characters', 'all') or {}) do
        if c.class == 'ROGUE' and not c.resting and (not side or not c.side or c.side == side) then
            local rank = FS.ask('Characters', 'skill', 'Lockpicking', key) or 0
            local can = rank >= need
            if not best or (can and not bestCan) or (can == bestCan and (rank > bestRank or (rank == bestRank and key < best))) then
                best, bestRank, bestCan = key, rank, can
            end
        end
    end
    return best
end

-- The boxes a character holds: {[item] = {bags = n, bank = n, picked = true (one of his slots is picked; his own only)}}.
function R.boxesHeld(key)
    local out = {}
    for _, part in ipairs({'bags', 'bank'}) do
        for _, c in pairs(FS.ask('Characters', part, key) or {}) do
            for _, e in pairs(type(c) == 'table' and type(c.items) == 'table' and c.items or {}) do
                local k = tostring(e.item)
                if R.lockable(k) then
                    out[k] = out[k] or {bags = 0, bank = 0}
                    out[k][part] = out[k][part] + (e.count or 1)
                end
            end
        end
    end
    if not key or key == myKey() then
        for _, b in ipairs(slots) do if not b.locked and out[b.item] then out[b.item].picked = true end end
    end
    return out
end

-- The Quick button's rows: the first box he can pick ("Pick the lock: X", Pick Lock cast on that slot), and the first
-- picked one ("Open X", that slot used).
function R.boxes()
    R.readBoxes()
    local rogue = isRogue()
    local pick, open
    for _, b in ipairs(slots) do
        if b.locked then
            if not pick and rogue and R.canPick(b.item) then pick = b end
        elseif not open and not b.noLoot then
            open = b
        end
    end
    if pick then
        local need = R.lockNeed(pick.item)
        local rank = FS.ask('Characters', 'skill', 'Lockpicking')
        R:need('pick', {words = 'Pick the lock: ' .. nameOf(pick.item), quick = true, urgency = 'now',
                        wait = FS.game.casting() and 'Casting' or nil,
                        why = 'Pick Lock opens it' .. (need > 0 and (' (needs Lockpicking ' .. need ..
                            ((rank and rank > 0) and ('; you have ' .. rank) or '') .. ')') or '') .. ' (BAG-32, SKILL-11)',
                        act = {type = 'spell', spell = pickName(), bag = pick.bag, slot = pick.slot}})
        R.pickRow = pick
    else
        R:drop('pick')
        R.pickRow = nil
    end
    if open then
        R:need('openBox', {words = 'Open ' .. nameOf(open.item), quick = true, urgency = 'now',
                           why = 'Picked: opened by whoever holds it (BAG-08, 32a)',
                           act = {type = 'item', item = open.bag .. ' ' .. open.slot,                  -- OTHER-19: that very box
                                  itemId = FS.game.itemId(open.item)}})
    else
        R:drop('openBox')
    end
end

-- The game refused Pick Lock on the box (its skill too low: a red error naming the skill, with the cast failing):
-- remembered at this level, so the box waits in the bank until the next level. Any other failure only says what the game
-- said. (ArthasForever2's Game/ExecItems.lua pickRefused.)
local function refused(text)
    local t = pickTarget
    if not t then return end
    local low = tostring(text or ''):lower()
    if low:find('skill', 1, true) or low:find('not high enough', 1, true) then
        local c = R:charSaved()
        c.refused = c.refused or {}
        c.refused[t.item] = {level = me().level or 0, at = FS.game.time(), text = tostring(text)}
        FS.game.say('Pick Lock: ' .. tostring(text) .. '. The box waits in the bank; it is tried again at your next level.')
    end
    pickTarget, pickFailAt, pickError = nil, nil, nil
    R.boxes()
end
R:listen('UNIT_SPELLCAST_FAILED', function(unit, _, spell)
    if unit ~= 'player' or not pickTarget or not isPick(spell) then return end
    local e = pickError
    if e and FS.game.now() - e.at <= R.PICK_SPAN then refused(e.text) else pickFailAt = FS.game.now() end
end)
R:listen('UI_ERROR_MESSAGE', function(_, text)
    if not pickTarget then return end
    if pickFailAt and FS.game.now() - pickFailAt <= R.PICK_SPAN then refused(text)
    else pickError = {at = FS.game.now(), text = text} end
end)
-- BAG-32b (11-17, Bumblewit: "it kept having me re open the box in my bags that was already unlocked"): a picked lock
-- changes only the slot's tooltip, so the slots are read again at once and a moment later, and when a loot window closes.
R:listen('UNIT_SPELLCAST_SUCCEEDED', function(unit, _, spell)
    if unit ~= 'player' or not isPick(spell) then return end
    pickTarget, pickFailAt, pickError = nil, nil, nil
    for _, s in ipairs(R.PICK_READS) do R:after(s, R.boxes, 'picked') end
end)
R:listen('LOOT_CLOSED', function() R:after(R.LOOT_READ, R.boxes, 'loot closed') end)
for _, e in ipairs({'UNIT_SPELLCAST_START', 'UNIT_SPELLCAST_STOP'}) do
    R:listen(e, function(unit) if unit == 'player' and R.pickRow then R.boxes() end end)
end
for _, e in ipairs({'Characters.skills', 'Characters.spells', 'Characters.levelUp', 'Core.ready'}) do
    R:listen(e, R.boxes)
end
-- OTHER-11n (12-02: every bag change, an arrow shot on his hunter too, read every stack's box looks again, ~17 KB a time):
-- the boxes are read again when what moved holds a box, an item whose looks are not read yet, or while a box is held
local function boxMoved(id)
    local k = tostring(id)
    local s = R:saved()
    if s and s.boxes and s.boxes[k] then return true end
    local l = FS.ask('Bags', 'looks', k)
    return l == nil or ((l.lockable or l.locked) and true or false)
end
R:listen('Characters.bags', function()
    if #slots == 0 and not FS.bagsTouched(boxMoved) then return end
    R.boxes()
end)

----------------------------------------------------------------------------------------------- Lockpicking
-- SKILL-11 (built with SKILL-01): Lockpicking is raised only for what it opens, when his level allows it (5 x level,
-- SKILL-11c): at the level a target opens, under its skill, the line names the spot of his list for his skill (SKILL-11a)
-- and how far to pick there (SKILL-11b); between targets there is no line, and none ahead of time; at a spot of his list
-- with nothing due: "Lockpicking done for now". A line out in the world: in a town only at a spot of his list. Away from
-- the spot it waits until nothing else does (Someday, pointing at the spot); at the spot it is on the way while he picks
-- there. (ArthasForever2's Rules/Skill.lua SKILL-11 and Data/NodeData.lua's lockpicking list.)
-- SKILL-11c: what he picks locks for, by the skill it needs (his lists of 11-20, the doors verified).
R.LOCK_TARGETS = {
    {25, 'Heavy Bronze Lockboxes'}, {70, 'Iron Lockboxes'}, {125, 'Strong Iron Lockboxes'},
    {150, "Gnomeregan's Back Workshop Door"},
    {175, "Steel Lockboxes and Scarlet Monastery's Armory and Cathedral doors"},
    {225, 'Reinforced Steel, Mithril, Thorium and Eternium Lockboxes'},
    {250, "Blackrock Depths' Garrison, Prison and Mechanism"},
    {280, "Scholomance's Front Gate"},
    {300, "Stratholme's Service Entrance Gates and Dire Maul's doors"},
}
-- SKILL-11, 11a (his list of 11-16, 11-18, 11-20; positions the middle of each spot's boxes in pfQuest's data): {from
-- skill, to skill, side ('A', 'H' or false), the place, {{spot, zone, map, x, y (percent), level (its own, else the
-- zone's)}}}.
R.LOCK_PLACES = {
    {1, 100, 'A', "Alther's Mill practice lockboxes, NE Redridge Mountains", {{"Alther's Mill", 'Redridge Mountains', 1433, 47, 45.4, 16}}},
    {1, 100, 'H', "Buccaneer's Strongboxes on the pirate ship SE of Ratchet, The Barrens",
        {{'the pirate ship SE of Ratchet', 'The Barrens', 1413, 65, 45.5, 16}}},
    {100, 150, false, 'Waterlogged Footlockers in Lake Everstill, Redridge Mountains, at Zoram Strand, Ashenvale, or Durnholde Keep, Hillsbrad Foothills',
        {{'Lake Everstill', 'Redridge Mountains', 1433, 40.7, 60.4}, {'Zoram Strand', 'Ashenvale', 1440, 11.8, 22.6},
         {'Durnholde Keep', 'Hillsbrad Foothills', 1424, 79, 42.8}}},
    {150, 175, false, 'Battered Footlockers upstairs in Angor Fortress, Badlands', {{'Angor Fortress', 'Badlands', 1418, 41.3, 27.9}}},
    {175, 200, false, 'Dented Footlockers downstairs in Angor Fortress, Badlands', {{'Angor Fortress', 'Badlands', 1418, 41.8, 28.1}}},
    {200, 250, false, 'The Slag Pit, Searing Gorge: footlockers (the upper Dented ones to 275 on Forever), and Sturdy Junkboxes from Dark Iron pickpockets',
        {{'the Slag Pit', 'Searing Gorge', 1427, 41.3, 36.3}}},
    {250, 300, false, "Blackrock Depths: the Shadowforge Gate and the next two Garrison doors with Pick Lock cast on them (right-clicking uses the Shadowforge Key: no skill), then step outside and reset (up to 5 an hour), all the way to 300; or Tyr's Hand, Eastern Plaguelands: Scarlet Footlockers (250, to 300), and Heavy Junkboxes from its Scarlets' pockets",
        {{'Blackrock Depths', 'Blackrock Depths', nil, nil, nil, 52}, {"Tyr's Hand", 'Eastern Plaguelands', 1423, 82.8, 82.2}}},
}
-- The spots' zones' level bands (his roadmap of 11-16, ArthasForever2's NodeData zones).
R.LOCK_ZONES = {['Redridge Mountains'] = {20, 30}, ['The Barrens'] = {12, 20}, Ashenvale = {20, 30},
    ['Hillsbrad Foothills'] = {20, 30}, Badlands = {35, 45}, ['Searing Gorge'] = {40, 50}, ['Eastern Plaguelands'] = {50, 60}}
-- SKILL-11b: the Lockpicking a spot's boxes need, {lowest, highest}, where it is not its row's start (11-20 research: the
-- client's Lock table with VMaNGOS's box-to-lock links). A box gives no skill from 100 over its need.
R.LOCK_BOXES = {['Lake Everstill'] = {70, 70}, ['Zoram Strand'] = {70, 110}, ['Durnholde Keep'] = {70, 110},
    ['the Slag Pit'] = {200, 225}, ['Blackrock Depths'] = {250, 250}, ["Tyr's Hand"] = {250, 250}}
R.LOCK_GREY = 100
R.LOCK_STOP = {['the Slag Pit'] = 275}        -- 11-20 (his notes): on Forever its upper Dented Footlockers give skill to 275

-- The target his level allows (the highest at or under 5 x level) and the next one: {skill, what, level}.
function R.lockTarget(level)
    local cap = math.min(300, 5 * (level or 1))
    local due, nxt
    for _, t in ipairs(R.LOCK_TARGETS) do
        if t[1] <= cap then due = t elseif not nxt then nxt = t end
    end
    local function wrap(t) return t and {skill = t[1], what = t[2], level = math.ceil(t[1] / 5)} or nil end
    return wrap(due), wrap(nxt)
end
function R.lockPlace(rank)
    local side = me().side
    for _, p in ipairs(R.LOCK_PLACES) do
        if rank >= p[1] and rank < p[2] and (not p[3] or p[3] == side) then return p[4], p end
    end
end
-- SKILL-11a: the row's spots, the one on his continent first (his list's order kept within each): {name, zone, map, x,
-- y, level, own, band, cont, low, high}.
function R.lockSpots(row)
    local here = FS.ask('Travel', 'here') or {}
    local out = {}
    for i, s in ipairs(row and row[5] or {}) do
        local band = R.LOCK_ZONES[s[2]]
        local need = R.LOCK_BOXES[s[1]] or {row[1], row[1]}
        local cont = s[3] and (FS.game.toWorld(s[3], s[4], s[5]))
        out[#out + 1] = {name = s[1], zone = s[2], map = s[3], x = s[4], y = s[5], level = s[6] or (band and band[1]) or nil,
                         own = s[6] and true or nil, band = band, cont = cont, i = i, low = need[1], high = need[2]}
    end
    if here.continent then
        table.sort(out, function(a, b)
            local ca, cb = a.cont == here.continent, b.cont == here.continent
            if ca ~= cb then return ca end
            return a.i < b.i
        end)
    end
    return out
end
local function spotName(s) return s.name == s.zone and s.name or (s.name .. ', ' .. s.zone) end
-- SKILL-11b (11-20, Bumblewit at 26, Lockpicking 130 in Lake Everstill: "say something like 'up to lockpicking 150' ... based
-- NOT on levels based on the max lockpicking skill i can get from that area"; "you CANNOT go past 5X your level"): of the
-- row's spots on his continent the one whose best boxes he can open, else the first, picked "up to N": the goal, the
-- boxes' grey point, where a better spot of the row opens, or the row's end, whichever comes first. {spot, n, why}.
function R.lockStop(rank, row, spots, cap, capWhy)
    local home = spots[1] and spots[1].cont
    local best
    for _, s in ipairs(spots) do
        if s.cont == home and s.high <= rank and (not best or s.high > best.high) then best = s end
    end
    best = best or spots[1]
    if not best then return nil end
    local n, why = cap, capWhy
    local function less(v, w) if v < n then n, why = v, w end end
    less(math.min(300, R.LOCK_STOP[best.name] or (best.high + R.LOCK_GREY)), 'where its boxes stop giving skill')
    for _, s in ipairs(spots) do
        if s.cont == home and s.high > best.high and s.high > rank then
            less(s.high, string.format("where %s's boxes (%d) open: more skill a pick", s.name, s.high))
        end
    end
    if row and row[2] and row[2] < 300 then less(row[2], 'where the next place on your list starts') end
    return {spot = best, n = n, why = why}
end

-- The line, or nothing: {words, why, urgency, place, near}.
function R.lockLine()
    if not isRogue() then return nil end
    local rank = FS.ask('Characters', 'skill', 'Lockpicking')
    if not rank or rank <= 0 then return nil end                                   -- Pick Lock not learned yet
    local level = me().level or 1
    local cap = math.min(300, 5 * level)
    local due, nxt = R.lockTarget(level)
    local goal = due and rank < due.skill and due or nil
    local nextText = nxt and string.format(' Next: %d at level %d for %s.', nxt.skill, nxt.level, nxt.what) or ''
    local place, row = R.lockPlace(math.min(rank, 299))
    local spots = R.lockSpots(row)
    local here = FS.ask('Travel', 'here') or {}
    local zone = here.zone or me().zone
    local atSpot = false
    for _, s in ipairs(spots) do if s.zone == zone then atSpot = true end end
    if not goal then
        -- SKILL-11c: at a spot of his list, picking there gives him nothing he needs now: it says to stop
        if atSpot and nxt then
            return {words = string.format('Lockpicking done for now: next %d at level %d', nxt.skill, nxt.level), urgency = 'way',
                    near = true,
                    why = string.format('Lockpicking %d opens everything your level allows (%s at %d).%s%s (SKILL-11c)', rank,
                        due and due.what or 'nothing yet', due and due.skill or 0, nextText,
                        rank >= cap and string.format(' It cannot go past 5 x your level: %d at level %d.', cap, level) or '')}
        end
        return nil
    end
    if not atSpot and FS.ask('Travel', 'inTown') == true then return nil end     -- a line out in the world
    local stop = R.lockStop(rank, row, spots, goal.skill, string.format('%s (%d)', goal.what, goal.skill))
    local text, at = string.format('Lockpicking to %d', goal.skill), nil
    local best = stop and stop.spot
    if best then
        if best.level and level < best.level then
            text = string.format('Lockpicking to %d: %s from level %d', goal.skill, best.name, best.level)   -- points nowhere
        else
            text = stop.n >= goal.skill and string.format('Lockpicking to %d at %s', goal.skill, spotName(best))
                or string.format('Lockpicking to %d: %s up to %d', goal.skill, spotName(best), stop.n)
            if best.map and best.x then at = {map = best.map, x = best.x, y = best.y, name = best.name} end
        end
    end
    -- SKILL-11a: the why gives every spot of the row with its map position and its zone's levels
    local lines = {}
    for _, s in ipairs(spots) do
        local pos = s.x and string.format(' (%d, %d)', math.floor(s.x + 0.5), math.floor(s.y + 0.5)) or ''
        local lv = (s.own and string.format('from level %d', s.level))
            or (s.band and string.format('a level %d-%d zone', s.band[1], s.band[2])) or nil
        lines[#lines + 1] = spotName(s) .. pos .. (lv and (', ' .. lv) or '')
    end
    return {words = text, urgency = atSpot and 'way' or 'someday', near = atSpot or nil, place = at,
            why = string.format('For %s: Lockpicking %d of %d.%s%s%s%s (SKILL-11)', goal.what, rank, goal.skill,
                stop and string.format(' Up to %d at %s: %s.', stop.n, stop.spot.name, stop.why) or '',
                place and (' ' .. place .. '.') or '', #lines > 0 and (' ' .. table.concat(lines, '; ') .. '.') or '', nextText)}
end
function R.lockpicking()
    local line = R.lockLine()
    if line then R:need('lockpicking', line) else R:drop('lockpicking') end
end
for _, e in ipairs({'Characters.skills', 'Characters.levelUp', 'Travel.changed', 'Core.ready'}) do
    R:listen(e, R.lockpicking)
end

-------------------------------------------------------------------------------------------------- the contract
R:answer('claims', function(key)
    local out = {}
    for id, name in pairs(R.POISON) do                                   -- FIGHT-26: any rank, any amount
        out[#out + 1] = {item = id, where = 'any', never = {'sell', 'mail', 'destroy'}, why = name .. ': a poison, never sold'}
    end
    out[#out + 1] = {item = R.FLASH_POWDER, where = 'any', never = {'sell', 'mail', 'destroy'}, why = 'Flash Powder (FIGHT-26)'}
    out[#out + 1] = {item = R.THIEVES_TOOLS, count = 1, where = 'bags', never = {'sell', 'mail', 'destroy', 'bank'},
                     why = "Thieves' Tools: always in the bags (FIGHT-22)"}
    -- BAG-32: a rogue's boxes ride in the bags to be picked (the bank's come out), a too hard one waits in the bank; another
    -- character's go to the rogue by mail (kept in the bags until the letter goes), a picked one is opened where it is
    local rogue = isRogue(key)
    for item, h in pairs(R.boxesHeld(key)) do
        local name = nameOf(item)
        if h.picked then
            out[#out + 1] = {item = item, where = 'bags', never = {'sell', 'bank', 'mail', 'destroy'},
                             why = name .. ': picked, opened by whoever holds it (BAG-08, 32a)'}
        elseif rogue then
            local can, wait = R.canPick(item, key)
            out[#out + 1] = {item = item, where = can and 'bags' or 'bank', never = {'sell', 'mail', 'destroy'},
                             why = name .. (can and ': locked, picked and opened (BAG-32)' or (': locked, ' .. wait .. ' (BAG-32)'))}
        else
            local to = R.rogueFor(item, key)
            if to then
                out[#out + 1] = {item = item, count = 0, where = 'bags', never = {'sell', 'bank', 'destroy'},
                                 why = name .. ': locked, ' .. short(to) .. ' picks it: mailed to it (BAG-32)'}
            end
        end
    end
    return out
end)

R:answer('stock', function(key)
    local out = {}
    -- BAG-32: the locked boxes this character holds, for the rogue they go to (asked by this character's Mail), and its
    -- banked ones taken out to be mailed
    local mine = myKey()
    if not isRogue(mine) then
        for item, h in pairs(R.boxesHeld(mine)) do
            local to = not h.picked and R.rogueFor(item, mine)
            if to and to ~= mine then
                if key and key ~= mine and key == to and h.bags > 0 then
                    out[#out + 1] = {item = item, bags = (FS.ask('Characters', 'count', item, nil, key) or 0) + h.bags, bank = 0,
                                     get = {'mail'}, urgency = 'soon', why = 'A locked box for ' .. short(key) .. ' to pick (BAG-32)'}
                elseif (not key or key == mine) and h.bank > 0 then
                    out[#out + 1] = {item = item, bags = h.bags + h.bank, get = {'bank'}, urgency = 'soon',
                                     why = 'Locked: out of the bank, to be mailed to ' .. short(to) .. ' (BAG-32)'}
                end
            end
        end
    end
    if not isRogue(key) then return out end
    for _, p in ipairs(R.poisons(key)) do
        local n = stackOf(p.item)
        out[#out + 1] = {item = p.item, bags = n, bank = n, get = {'bank', 'make'}, urgency = 'soon',
                         why = 'A stack of ' .. p.name .. ' in the bags and one in the bank (FIGHT-23, 24)'}
    end
    if FS.ask('Characters', 'knows', 'Pick Lock', key) then
        out[#out + 1] = {item = R.THIEVES_TOOLS, bags = 1, get = {'bank', 'vendor'}, urgency = 'soon',
                         why = "Thieves' Tools, to pick locks (FIGHT-22)"}
    end
    if FS.ask('Characters', 'knows', 'Vanish', key) then
        local n = stackOf(R.FLASH_POWDER)
        out[#out + 1] = {item = R.FLASH_POWDER, bags = n, bank = n, get = {'bank', 'vendor'}, urgency = 'soon',
                         why = 'Flash Powder for Vanish: a stack in the bags, one in the bank (FIGHT-25)'}
    end
    -- FIGHT-27, 28 (and SKILL-04): the reagents of the poisons to make ride in the bags: out of the bank first, else bought
    -- from the rogue suppliers (vials and other vendor parts, at any vendor that sells them)
    local p = R.plan(key)
    for _, item in ipairs(p.order) do
        out[#out + 1] = {item = item, bags = p.need[item], get = {'bank', 'vendor'}, urgency = 'soon',
                         why = 'For ' .. table.concat(p.words[item], ' and ') .. ', made in your Poisons window (FIGHT-27, 28'
                             .. (p.skill and ', SKILL-04' or '') .. ')'}
    end
    return out
end)

--------------------------------------------------------------------------------------- the reminder and chooser
-- FIELD-05, 06, 07, 10: from the first fight out of a town (an attack or a kill), or at once in a dungeon, a hand with a
-- weapon and no poison puts "Poison your main hand" on the Quick button; each hand is tracked, so it comes back when one
-- falls off; any town resets it, and the hands skipped with it. No poison in the bags: a greyed "next town" row.
-- FIELD-08 (11-15: "maybe a pop up window can happen when i hit apply poisons first main hand and i get to choose which
-- poison goes on my main hand"; built 11-29 at his pick, in place of a one-press row a hand), FIELD-09 (ours): the row's
-- press opens the chooser, hand by hand, main hand then off hand, every poison he holds that his level uses (each line's
-- best rank first), last time's pick marked. Each choice is a secure macro button ("/use <poison>" then "/use 16" or 17,
-- Q-SEC-18), so the poison goes on inside his click. Skip leaves that hand bare until the next town; Later closes it;
-- pressed in a fight it opens after the fight (Q-SEC-13). After a pick the next hand is asked half a second after the
-- cast ends, else 5 s later (Q-SPELL-11: the cast takes about 3 s). (ArthasForever2's UI/Poisons.lua, Game/Field.lua.)
R.CHOICES = 8
R.NEXT_HAND = 5               -- FIELD-09 (ours): seconds before the next hand, longer than the 3 s cast
R.AFTER_CAST = 0.5            -- Q-SPELL-11: the cast's end, then this
R.FISHING_POLE = 20           -- a weapon subclass never poisoned
local chooser = {hand = nil, choices = {}, wait = nil, afterCombat = false, open = false}
R.chooserState = chooser

local function weaponIn(hand)
    local eq = FS.ask('Characters', 'equipped') or {}
    local e = eq[hand]
    if not e then return false end
    local it = FS.ask('Item data', 'item', FS.game.itemId(e.item))
    if it and it.classId == 2 and it.subclassId == R.FISHING_POLE then return false end
    return it == nil or it.classId == nil or it.classId == 2                   -- a weapon (class 2); unloaded counts
end
local function skipped(hand)
    local s = R:charSaved()
    return s ~= nil and s.skip ~= nil and s.skip[hand] == true
end
-- The hands to poison now, main hand first: a weapon in it, nothing on it, not skipped. {{slot, word}}
function R.bare(withSkipped)
    local ench = FS.game.weaponEnchants()
    local out = {}
    for _, h in ipairs(R.HANDS) do
        local has = (h == 16 and ench.main) or (h == 17 and ench.off)
        if not has and weaponIn(h) and (withSkipped or not skipped(h)) then out[#out + 1] = {slot = h, word = R.HAND_WORDS[h]} end
    end
    return out
end
-- The poisons in his bags his level uses, each line's best rank first: {{item, name, count, line}}.
function R.held()
    local lvl = me().level or 0
    local out = {}
    for _, line in ipairs(R.LINES) do
        for i = #line.ranks, 1, -1 do
            local id, from = line.ranks[i][1], line.ranks[i][2]
            local n = from <= lvl and (FS.ask('Characters', 'count', id, 'bags') or 0) or 0
            if n > 0 then
                local it = FS.ask('Item data', 'item', id)
                out[#out + 1] = {item = id, name = it and it.name, count = n, line = line.name}
            end
        end
    end
    return out
end

function R.update()
    if not isRogue() or (me().level or 0) < R.LEVEL or not armed then
        R:drop('poison')
        R:drop('noPoison')
        return
    end
    local bare = R.bare()
    local any = #R.held() > 0
    if #bare > 0 and any then
        local hands = {}
        for _, h in ipairs(bare) do hands[#hands + 1] = h.word end
        R:need('poison', {words = 'Poison your ' .. table.concat(hands, ' and '), quick = true, urgency = 'now',
                          why = 'A fight out of town and ' .. (#bare > 1 and 'these hands have' or 'this hand has') ..
                              ' no poison: press to choose one, hand by hand (FIELD-05, 07, 08)'})
    else
        R:drop('poison')
    end
    if #R.bare(true) > 0 and not any then
        R:need('noPoison', {words = 'Poisons: none in the bags', wait = 'next town', urgency = 'soon',
                            why = 'Your weapons have no poison and the bags hold none (FIELD-10)'})
    else
        R:drop('noPoison')
    end
end

-- The chooser's buttons are the game adapter's secure buttons 'Poison 1'..'Poison 8'; the Poison chooser UI places and
-- dresses them and shows what `Rogue.chooser` says (nothing: closed).
function R.button(i) return 'Poison ' .. i end
local function view()
    if not chooser.open or not chooser.hand then return nil end
    local h = chooser.hand
    local last = (R:charSaved().pick or {})[h.slot]
    local v = {hand = h.slot, word = h.word, putting = chooser.wait and chooser.wait.name or nil, choices = {}}
    for i, c in ipairs(chooser.choices) do
        v.choices[i] = {item = c.item, name = c.name or R.POISON[c.item], count = c.count, last = c.item == last or nil,
                        button = R.button(i)}
    end
    return v
end
local function show() R:announce('chooser', view()) end
R:answer('chooser', function() return view() end)
local function disarmFrom(i)
    for j = i, R.CHOICES do FS.game.disarm(R.button(j)) end
end
local function close()
    chooser.open, chooser.hand, chooser.choices, chooser.wait = false, nil, {}, nil
    disarmFrom(1)
    show()
end
R.closeChooser = close

-- The next hand: the first bare one (main hand first) not skipped; none left closes it.
function R.step()
    if FS.game.inCombat() then chooser.afterCombat = true; return end                      -- Q-SEC-13
    chooser.wait = nil
    local hand = R.bare()[1]
    if not hand then close(); R.update(); return 'Your weapons carry poison.' end
    local held = R.held()
    if #held == 0 then close(); R.update(); return 'No poison in your bags: made on your next visit to a town.' end   -- FIELD-10
    chooser.hand, chooser.choices, chooser.open = hand, {}, true
    for i = 1, math.min(#held, R.CHOICES) do
        local p = held[i]
        chooser.choices[i] = p
        FS.game.arm(R.button(i), {id = 'Rogue:poisonChoice:' .. i, type = 'macro',
                                   macrotext = string.format('/use %s\n/use %d', p.name or ('item:' .. p.item), hand.slot)})
    end
    disarmFrom(#chooser.choices + 1)
    show()
end
-- The row's press: in a fight nothing on screen may change, so it asks after (FIELD-08).
function R.openChooser()
    if FS.game.inCombat() then
        chooser.afterCombat = true
        FS.game.say('Poisons go on after this fight: the game does not let them be chosen during one.')
        return
    end
    local said = R.step()
    if said then FS.game.say(said) end
end
-- A poison picked: its macro has run (the secure click acts before the press is reported). Remembered for the hand; the
-- next hand once the cast ends, else after R.NEXT_HAND (FIELD-09).
function R.chosen(i)
    local c, h = chooser.choices[i], chooser.hand
    if not (c and h and chooser.open) then return end
    local s = R:charSaved()
    s.pick = s.pick or {}
    s.pick[h.slot] = c.item
    local w = {hand = h.slot, at = FS.game.now(), name = c.name or R.POISON[c.item]}
    chooser.wait = w
    show()
    R:after(R.NEXT_HAND, function() if chooser.wait == w then R.step() end end, 'next hand')
end
-- Skip: this hand stays bare until the next town, and the next hand is asked.
function R.skipHand()
    local h = chooser.hand
    if not h then return end
    local s = R:charSaved()
    s.skip = s.skip or {}
    s.skip[h.slot] = true
    R.step()
    R.update()
end

-- His presses: the reminder row opens the chooser; "Pick the lock" names the box a refusal is for (BAG-32).
R:listen('Director.pressed', function(owner, key)
    if owner ~= 'Rogue' then return end
    if key == 'pick' then
        if R.pickRow then pickTarget, pickFailAt, pickError = {item = R.pickRow.item, at = FS.game.now()}, nil, nil end
    elseif key == 'poison' then
        R.openChooser()
    end
end)
-- A chooser button the adapter reports pressed (its macro ran in his click).
R:listen('Game.pressed', function(id)
    local i = tonumber(tostring(id or ''):match('^Rogue:poisonChoice:(%d+)$'))
    if i then R.chosen(i) end
end)
R:listen('Poison chooser.skip', R.skipHand)
R:listen('Poison chooser.later', function() chooser.afterCombat = false; close() end)
for _, e in ipairs({'UNIT_SPELLCAST_SUCCEEDED', 'UNIT_SPELLCAST_FAILED', 'UNIT_SPELLCAST_INTERRUPTED'}) do
    R:listen(e, function(unit)
        local w = chooser.wait
        if unit ~= 'player' or not w then return end
        R:after(R.AFTER_CAST, function() if chooser.wait == w then R.step() end end, 'cast ended')
    end)
end
R:listen('PLAYER_REGEN_DISABLED', function()
    if FS.ask('Travel', 'inTown') == false or FS.game.inInstance() then armed = true end
end)
R:listen('PLAYER_REGEN_ENABLED', function()
    R.update()
    if chooser.afterCombat then chooser.afterCombat = false; R.openChooser() end    -- pressed in the fight: asked now
end)
-- FIELD-06: a dungeon arms it at once; a town resets it, and the hands skipped with it.
R:listen('Travel.changed', function(inTown)
    if FS.game.inInstance() then armed = true
    elseif inTown then
        armed = false
        local s = R:charSaved()
        if s then s.skip = nil end
        if chooser.open then close() end
    end
    R.update()
end)
-- OTHER-11r (12-02: every inventory change of his hunter's fight, an arrow each, read his record to learn he is no rogue):
-- his class is read once
local rogueAs
R:listen('UNIT_INVENTORY_CHANGED', function(unit)                                           -- FIELD-07
    if unit ~= 'player' then return end
    local key = FS.game.me()
    if not rogueAs or rogueAs.key ~= key then
        local cls = me(key).class
        if not cls then R.update(); return end                         -- not read yet: as before, and asked again next time
        rogueAs = {key = key, rogue = cls == 'ROGUE'}
    end
    if rogueAs.rogue then R.update() end
end)
for _, e in ipairs({'Characters.bags', 'Characters.equipped', 'Characters.levelUp'}) do R:listen(e, R.update) end
R:answer('debug', function()
    local boxes = {}
    for _, b in ipairs(slots) do boxes[#boxes + 1] = b.bag .. ':' .. b.slot .. ' ' .. b.item .. (b.locked and ' locked' or ' picked') end
    local line = R.lockLine()
    local skill = R.skillPlan()
    local s = R:charSaved() or {}
    local skips = {}
    for h in pairs(s.skip or {}) do skips[#skips + 1] = R.HAND_WORDS[h] or tostring(h) end
    table.sort(skips)
    return {armed = armed, poisons = R.poisons(), boxes = boxes, lockpicking = line and line.words,
            chooser = chooser.open and (chooser.hand and chooser.hand.word) or 'closed', skipped = skips,
            afterFight = chooser.afterCombat or nil,
            poisonSkill = skill and (skill.crafts .. ' ' .. tostring(skill.name) .. ': ' .. skill.why)}
end)
