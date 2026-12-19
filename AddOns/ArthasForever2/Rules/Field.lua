-- Field: the poison reminder out in the world (RULES.md FIELD-05..10). Pure: it reads the 'field' fact
-- that Game/Field.lua writes for the character being played:
--   field[char] = {armed = true (a fight out of a town, or a dungeon entered, since the last town),
--                  hands = {main = {slot = 16, weapon = key, on = bool}, off = {...}} (a hand holding a weapon),
--                  skip = {main = true} (left bare until the next town), last = {main = key, off = key}}
-- The chooser the row's press opens is UI/Poisons.lua; the big button's orange border is the companion's.
local _, NS = ...
local U = NS.U
local F = {}
NS.FieldRule = F

F.HANDS = {{hand = 'main', slot = 16, word = 'main hand'}, {hand = 'off', slot = 17, word = 'off hand'}}
F.WORD = {main = 'main hand', off = 'off hand'}
F.LEVEL = 20            -- poisons are used from level 20 (SKILL-05, FIGHT-23): no reminder below it

-- Every poison rank this level can use, each line's best rank first: {{id, line, level}}. The ranks
-- are the supplies builder's table (Rules/Fight.lua); the chooser (UI/Poisons.lua) lists them in this order.
function F.usable(level)
    local out = {}
    local lines = NS.Fight and NS.Fight.POISON_LINES or {}
    for _, line in ipairs(lines) do
        for i = #line.ranks, 1, -1 do
            local r = line.ranks[i]
            if r[2] <= (level or 1) then out[#out + 1] = {id = r[1], line = line.name, level = r[2]} end
        end
    end
    return out
end

-- The poisons in the bags this character can use: {{item, count, line}} in F.usable's order. Only
-- the bags count: a poison in the bank cannot go on a weapon out in the field (FIELD-10).
function F.held(ctx)
    local by = {}
    for _, h in ipairs(ctx:stacks('bags')) do
        local id = U.itemId(h.item)
        if id then by[id] = (by[id] or 0) + (h.count or 1) end
    end
    local out = {}
    for _, p in ipairs(F.usable(ctx:level())) do
        if (by[p.id] or 0) > 0 then out[#out + 1] = {item = tostring(p.id), count = by[p.id], line = p.line} end
    end
    return out
end

-- What the reminder sees for the character being played, or nil when it has nothing to say:
-- {bare = {hand entries of F.HANDS}, held = F.held(ctx), field = the fact}.
function F.state(ctx)
    if not ctx.current then return nil end                     -- the field fact is the one playing's only
    if ctx:class() ~= 'ROGUE' or ctx:level() < F.LEVEL then return nil end
    -- FIELD-05: any town resets it; FIELD-03: a dungeon, raid or battleground is never a town
    if ctx:inTown() then return nil end
    local f = ctx:mine('field')
    if not (f and f.armed) then return nil end                 -- FIELD-05: waits for the first fight (FIELD-06: a dungeon)
    local bare = {}
    for _, h in ipairs(F.HANDS) do
        local st = f.hands and f.hands[h.hand]
        -- FIELD-07: each hand on its own; FIELD-08: a skipped hand stays bare until the next town
        if st and st.weapon and not st.on and not (f.skip and f.skip[h.hand]) then bare[#bare + 1] = h end
    end
    return {bare = bare, held = F.held(ctx), field = f}
end

local function words(bare)
    local w = {}
    for _, h in ipairs(bare) do w[#w + 1] = h.word end
    return table.concat(w, ' and ')
end
F.words = words

local function handList(bare)
    local out = {}
    for _, h in ipairs(bare) do out[#out + 1] = h.hand end
    return out
end

NS.Rules.add{id = 'FIELD-05', title = 'Poison on your weapons out in the field',
    -- FIELD-05: from the first fight out of a town, a weapon without poison is the first row (urgent),
    -- the big button's border pulsing orange (UI/Companion.lua); any town resets it (Game/Field.lua).
    -- FIELD-07: each hand is read on its own, so one falling off brings the row back. The press asks
    -- which poison, hand by hand (UI/Poisons.lua).
    wants = function(ctx)
        local s = F.state(ctx)
        if not s or #s.bare == 0 or #s.held == 0 then return end
        ctx:remind{kind = 'poison', text = 'Poison your ' .. words(s.bare), urgent = true, where = 'field',
            tier = 'fight', hands = handList(s.bare),
            why = 'Out in the field your weapons carry poison; it wears off by its charges or its time. '
                .. 'The press asks which poison, hand by hand.'}
    end,
}

-- FIELD-11/12 (11-17): experience food out in the field. The fact's fed/eating/dead are Game/Field.lua's
-- read of the buffs (nil: not read, and nothing is said). What it sees: {stack = the bag stack to eat, or nil}.
-- "can you have the todo button go red like the rogue as a reminder to sit and eat when the buff falls off?"
function F.foodState(ctx)
    if not ctx.current then return nil end
    local Fi = NS.Fight
    if not (Fi and Fi.leveling and Fi.leveling(ctx)) then return nil end      -- FIGHT-05a: no experience at the cap
    if ctx:inTown() then return nil end
    local f = ctx:mine('field')
    if not (f and f.armed) then return nil end                 -- like the poison: after the first fight (FIELD-05)
    if f.fed ~= false or f.eating or f.dead then return nil end
    local level, best = ctx:level(), nil
    local order = Fi.xpOrder and Fi.xpOrder(ctx)
    for _, h in ipairs(ctx:stacks('bags')) do
        if Fi.nutritious(ctx, h.item) then
            -- the best for the spec's stats (FIGHT-05b), then the smaller stack among equals
            local r, amount, lv = Fi.xpRank(ctx, h.item, order)
            local e = {h = h, r = r, amount = amount, lv = lv, cost = h.count or 1, id = tostring(h.id)}
            if lv <= level and (not best or Fi.xpBetter(e, best)) then best = e end
        end
    end
    return {stack = best and best.h}
end

NS.Rules.add{id = 'FIELD-11', title = 'Eat for the experience out in the field',
    -- FIELD-11: Well Fed gone after the first fight out of a town: a button in the missing-buffs bar under the
    -- companion (UI-43; 11-17: "instead of this big red line and big flashing red todo button ... a 'missing
    -- buff' section"); his click on it eats the food (Q-SEC-12: his own click uses a bag item).
    wants = function(ctx)
        local s = F.foodState(ctx)
        if not s or not s.stack then return end
        local h = s.stack
        ctx:remind{kind = 'eat', text = 'Eat ' .. tostring(ctx:name(h.item)), buff = 'Well Fed', where = 'field',
            tier = 'fight', item = h.item, stack = h.id,
            why = 'Your Well Fed has worn off. Nutritious food gives it back for 15 minutes, and with it 5% more '
                .. 'experience from every kill while you level. Sit and eat for 10 seconds.'}
    end,
}

-- FIELD-14 (11-17: "i also want to add the sleeping bag buff if the character has it in their bags"): a
-- sleeping bag in the bags (Cozy Sleeping Bag: "Resting inside for at least one minute will provide a bonus to
-- experience earned, stacking up to 3 times"), off its cooldown, while leveling: a button in the missing-buffs
-- bar (UI-43); his click unfurls it. The fact's `sleep` is Game/Field.lua's read: {item, stack, ready}.
NS.Rules.add{id = 'FIELD-14', title = 'Sleep in your sleeping bag for the experience',
    wants = function(ctx)
        if not ctx.current then return end
        local Fi = NS.Fight
        if not (Fi and Fi.leveling and Fi.leveling(ctx)) then return end
        local f = ctx:mine('field')
        local s = f and f.sleep
        if not (s and s.ready and s.item) then return end
        -- FIELD-14a: only while its buff, Well-Rested, is off, under its 3 stacks, or under 10 minutes from its end
        if (s.stacks or 0) >= 3 and not s.low then return end
        local stack
        for _, h in ipairs(ctx:stacks('bags')) do if h.item == s.item then stack = h; break end end
        if not stack then return end
        ctx:remind{kind = 'sleep', text = 'Sleep in your ' .. tostring(ctx:name(stack.item)), buff = 'Sleeping bag',
            where = 'any', tier = 'fight', item = stack.item, stack = stack.id,
            why = ((s.stacks or 0) > 0 and string.format('Well-Rested is at %d of 3. ', s.stacks) or 'Well-Rested is off. ')
                .. 'Rest inside it for a minute: a bonus to the experience you earn, stacking up to 3 times. '
                .. 'It is ready again about an hour later.'}
    end,
}

-- FIELD-13 (11-17): none to eat, but a learned Cooking recipe makes experience food from what the bags hold
-- (never a quest's objectives), with a fire to hand: a campfire kit in the bags (PROF-33a places it), or a recipe
-- that needs none. The best for the spec (FIGHT-05b), then the most it makes. {spell, r, n} or nil.
-- 11-17, Tidwell in Redridge looting Chunks of Boar Meat: "i'm out in the field questing and this is all i see"
function F.cookable(ctx)
    local Fi = NS.Fight
    local book = (ctx:mine('recipes') or {}).Cooking
    if type(book) ~= 'table' or not Fi then return nil end
    if Fi.isCook and not Fi.isCook(ctx) then return nil end                    -- FIGHT-05e: only the cook cooks
    local kit = false
    for _, h in ipairs(ctx:stacks('bags')) do
        if NS.Camp and NS.Camp.CAMPFIRE and NS.Camp.CAMPFIRE[tostring(U.itemId(h.item) or '')] then kit = true end
    end
    local level, order = ctx:level(), Fi.xpOrder(ctx)
    local best
    for _, spell in ipairs(U.keys(book)) do
        local r = book[spell]
        if type(r) == 'table' and r.learned ~= false and r.item and type(r.reagents) == 'table' and #r.reagents > 0
            and Fi.nutritious(ctx, r.item) and (Fi.level(ctx, r.item, 1) or 1) <= level
            and (kit or not r.station) then
            local n
            for _, g in ipairs(r.reagents) do
                local free = ctx:held(tostring(g.item), 'bags') - ctx:questNeed(tostring(g.item))
                local can = math.floor(math.max(0, free) / math.max(1, tonumber(g.count) or 1))
                if not n or can < n then n = can end
            end
            if n and n > 0 then
                local rk, amount, lv = Fi.xpRank(ctx, r.item, order)
                local e = {spell = spell, r = r, n = n, r_ = rk, amount = amount, lv = lv}
                local better = not best or rk < best.r_ or (rk == best.r_ and (amount > best.amount
                    or (amount == best.amount and (lv > best.lv or (lv == best.lv and n > best.n)))))
                if better then best = e end
            end
        end
    end
    return best
end

NS.Rules.add{id = 'FIELD-13', title = 'Cook experience food out in the field',
    -- FIELD-13: the first row, red like FIELD-11 (none to eat, Well Fed gone); the craft row places a campfire
    -- from the bags and cooks (PROF-33a); then FIELD-11 says to eat it.
    wants = function(ctx)
        local s = F.foodState(ctx)
        if not s or s.stack then return end
        local c = F.cookable(ctx)
        if not c then return end
        local stack = (ctx:info(c.r.item) or {}).stack or 20
        local n = math.min(c.n, stack)
        local name = tostring(ctx:name(c.r.item))
        local parts = {}
        for _, g in ipairs(c.r.reagents) do parts[#parts + 1] = {item = tostring(g.item), count = n * (tonumber(g.count) or 1)} end
        ctx:remind{kind = 'craft', id = 'xp-cook', text = 'Make ' .. n .. ' ' .. name, item = tostring(c.r.item), count = n,
            spell = tonumber(c.spell) or c.spell, profession = 'Cooking', parts = parts, urgent = true, where = 'field',
            tier = 'fight',
            why = 'Your Well Fed has worn off and no experience food is in your bags, but what you carry makes ' .. name
                .. ': cook it here and eat it for 5% more experience from kills.'}
    end,
}

NS.Rules.add{id = 'FIELD-12', title = 'No experience food in the bags',
    -- FIELD-12: none to eat: a greyed "next town" line, never the button's (UI-08), as FIELD-10
    wants = function(ctx)
        local s = F.foodState(ctx)
        if not s or s.stack or F.cookable(ctx) then return end
        ctx:remind{kind = 'eat-none', text = 'No experience food in your bags', where = 'field', tier = 'fight',
            grey = 'Next town: experience food comes on your next visit to a town',
            why = 'Your Well Fed has worn off and no Nutritious food is in your bags. Your next town visit '
                .. 'brings a stack (it adds 5% to the experience from kills).'}
    end,
}

-- OTHER-08 (stones) with UI-43: a weapon with nothing on it (no stone, no poison) while a stone it takes is in the
-- bags is a button in the missing-buffs bar, the best such stone; his click puts it on that hand (Game/Field.lua's
-- press, a secure macro as a poison's, Q-SEC-18). In a town or out; the bar changes out of combat only. Never for a
-- rogue that poisons (FIGHT-23: the same place on the weapon) nor a class whose imbues or forms leave a stone
-- nothing to do (Rules/Fight.lua F.melee). The hands are Game/Field.lua's read (Q-SPELL-10: a temporary enchant).
NS.Rules.add{id = 'OTHER-08-stone', title = 'A stone on your weapon',
    wants = function(ctx)
        if not ctx.current then return end
        local Fi = NS.Fight
        local m = Fi and Fi.melee and Fi.melee(ctx)
        if not (m and m.stones) then return end
        local f = ctx:mine('field')
        if not (f and f.hands) then return end                 -- not read: nothing said
        local level = ctx:level()
        for _, h in ipairs(Fi.stoneHands(ctx)) do
            local st = f.hands[h.hand]
            -- the read's weapon is the one worn now (a swap the read has not caught asks nothing)
            if st and st.on == false and tostring(st.weapon) == tostring(U.itemId(h.weapon)) then
                local best, bestLv
                for _, s in ipairs(ctx:stacks('bags')) do
                    local lv = Fi.stoneLevel(ctx, s.item, h.kind)
                    if lv and lv <= level and (not bestLv or lv > bestLv or (lv == bestLv and s.count > best.count)) then
                        best, bestLv = s, lv
                    end
                end
                if best then
                    local name = tostring(ctx:name(best.item))
                    ctx:remind{kind = 'stone', id = 'stone:' .. h.hand, text = 'Use ' .. name .. ' on your ' .. h.word,
                        buff = Fi.STONE_WORD[h.kind], where = 'any', tier = 'fight', item = best.item, stack = best.id,
                        slot = h.slot, hand = h.hand,
                        why = 'Your ' .. h.word .. ' has nothing on it. ' .. name .. ' adds damage to every hit for 30 '
                            .. 'minutes; your click puts it on (a few seconds, standing still).'}
                end
            end
        end
    end,
}
-- OTHER-08 (kits) with UI-43 (11-17: "yes armor kits should also get a click button"): a chest, legs, hands or
-- feet piece worn with nothing on it while a kit this level uses is in the bags is a button in the missing-buffs
-- bar, the first such piece (the next shows once it is done); his click puts the best kit held on it (Game/Field.lua's
-- press, a secure macro as a stone's). A permanent enchant: only on a piece with none (its link says so).
-- OTHER-08a (11-19: "when putting on armor kits its still trying to replace the armor kit that i had just put on prior
-- ... maybe when i apply the armor kit to one piece of gear you just move on already and target the next piece"): a
-- piece his click is putting a kit on is passed over for a while (the kit takes a few seconds, and the piece's link
-- shows it only after), so the button moves on to the next bare piece at once.
NS.Store.KINDS.kitPending = 'character'     -- {[slot] = {at, item, kit, before, done}}: a kit his click put on that piece
local KIT_PENDING = 15                       -- seconds a piece is passed over after his click (ours)
-- OTHER-08b (11-23, the whole-process review: a kit the game did not put on came back on the same piece every 15 s): a
-- piece that did not take the kit is passed over this long while it is worn (ours)
local KIT_REFUSED = 1800

NS.Rules.add{id = 'OTHER-08-kit', title = 'An armor kit on your armor',
    wants = function(ctx)
        if not ctx.current then return end
        local Fi = NS.Fight
        local m = Fi and Fi.melee and Fi.melee(ctx)
        if not (m and m.kits) then return end
        local level, best, bestLv = ctx:level(), nil, nil
        for _, s in ipairs(ctx:stacks('bags')) do
            local id = U.itemId(s.item)
            for _, e in ipairs(Fi.KITS) do
                if id == e[1] then
                    local lv = Fi.level(ctx, s.item, e[2]) or e[2]
                    if lv <= level and (not bestLv or lv > bestLv) then best, bestLv = s, lv end
                end
            end
        end
        if not best then return end
        local eq = ctx:mine('equipped') or {}
        local pending = ctx:mine('kitPending') or {}
        local bare = {}
        for _, slot in ipairs(Fi.KIT_SLOTS) do
            local e = eq[slot]
            local i = e and e.item and ctx:info(e.item)
            -- his click on it a moment ago, or the kit gone from the bags after it while the same piece is worn
            local p = pending[slot]
            local going = type(p) == 'table' and e and p.item == e.item and (p.done or (ctx.now or 0) - (p.at or 0) < KIT_PENDING
                or (p.refused and (ctx.now or 0) - p.refused < KIT_REFUSED))
            if i and i.class == NS.Know.CLASS.armor and Fi.enchantOf(e.link) == 0 and not going then bare[#bare + 1] = slot end
        end
        if #bare == 0 then return end
        local slot, name = bare[1], tostring(ctx:name(best.item))
        local word = Fi.KIT_WORD[slot]
        ctx:remind{kind = 'kit', id = 'kit', text = 'Use ' .. name .. ' on your ' .. word, buff = 'Armor kit',
            where = 'any', tier = 'fight', item = best.item, stack = best.id, slot = slot,
            why = 'Your ' .. word .. ' has nothing on it. ' .. name .. ' adds armor to it for good; your click puts it on.'
                .. (#bare > 1 and (' Then ' .. (#bare - 1) .. ' more piece' .. (#bare > 2 and 's' or '') .. '.') or '')}
    end,
}

NS.Rules.add{id = 'FIELD-10', title = 'No poison in the bags',
    -- FIELD-10: a weapon bare after the first fight and no poison in the bags: a greyed "next town" line,
    -- never the button's (UI-08). Poisons are made in the Poisons window in a town (FIGHT-27).
    wants = function(ctx)
        local s = F.state(ctx)
        if not s or #s.bare == 0 or #s.held > 0 then return end
        ctx:remind{kind = 'poison-none', text = 'No poison in your bags', where = 'field', tier = 'fight',
            hands = handList(s.bare), grey = 'Next town: poisons are made on your next visit to a town',
            why = 'Your ' .. words(s.bare) .. (#s.bare > 1 and ' have' or ' has') .. ' no poison and none is in your bags: '
                .. 'made in your Poisons window on your next visit to a town.'}
    end,
}
