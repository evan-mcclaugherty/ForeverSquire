-- Camp: camp items and Flint and Tinder (RULES.md CAMP-01..11).
-- Who can make a camp item comes from the profession windows (the `recipes` fact, a later step:
-- recipes[char] = {[profession] = {[spellId] = {item, learned, header}}}). Until a character's
-- recipes are read, every camp item it holds is kept where it is and nothing is made (the
-- conservative reading of CAMP-03/04).
local _, NS = ...
local U, L = NS.U, NS.Lib
local F = NS.Fight
local C = {}
NS.Camp = C

C.COUNT = 5                  -- CAMP-04: five of each
C.REFILL_AT = 1              -- CAMP-05: nothing more until one is left
-- CAMP-04a (11-18: "campfires can stack so why not just have a stack too?"; "A stack of 20", "Trip at half"): a
-- campfire kit is a stack, made again once down to half
C.FIRE_COUNT, C.FIRE_REFILL_AT = 20, 10
C.MAKE_SECONDS = 10          -- a campfire is a 10-second cast (Q-CRAFT-12)
-- CAMP-07: the campfires, weakest first, with the Cooking each needs to be placed (Q-ITEM-13).
C.CAMPFIRES = {{279981, 0}, {279961, 90}, {279974, 220}}
C.CAMPFIRE = {}
for _, f in ipairs(C.CAMPFIRES) do C.CAMPFIRE[tostring(f[1])] = true end

local function short(c) return NS.Planner.short(c) end

-- Every item the account's recipes file under a "Camping" header (CAMP-02, Q-CRAFT-09).
function C.fromRecipes(ctx)
    local small = ctx:fact('campItems', 'account')
    if small then return small end
    return F.memo(ctx, 'camp:recipes', function()
        local out = {}
        for _, char in ipairs(ctx:keys('recipes')) do
            for _, list in U.spairs(ctx:fact('recipes', char) or {}) do
                if type(list) == 'table' then
                    for _, r in U.spairs(list) do
                        local id = type(r) == 'table' and r.item and U.itemId(r.item)
                        if id and type(r.header) == 'string' and r.header:lower():find('camping', 1, true) then
                            out[tostring(id)] = true
                        end
                    end
                end
            end
        end
        return out
    end)
end

-- CAMP-01: a camp item is on the known list, says "campfire" in its tooltip, or sits under a Camping
-- header. Flint and Tinder is a tool, not a camp item (CAMP-11).
function C.isCamp(ctx, item)
    local id = U.itemId(item)
    if not id or id == L.FLINT then return false end
    return ctx:isCamp(item) or C.fromRecipes(ctx)[tostring(id)] or false
end

-- The characters planned with this one: every known character but the Resting (MAIL-30).
function C.chars(ctx)
    return F.memo(ctx, 'camp:chars', function()
        local out = {}
        for _, c in ipairs(ctx:keys('identity')) do
            local s = ctx:fact('settings', c)
            if c == ctx.char or not (s and s.resting) then out[#out + 1] = c end
        end
        return out
    end)
end

-- The camp items a character keeps five of: those it makes (CAMP-04), the campfires cut to the best
-- tier it can both place and make (CAMP-07). {[item] = {profession, spell}}, or nil before its
-- recipes are read.
function C.wanted(ctx, char)
    return F.memo(ctx, 'camp:wanted:' .. tostring(char), function()
        local makes = F.makes(ctx, char)
        if not makes then return nil end
        local out = {}
        for item, m in pairs(makes) do
            if not C.CAMPFIRE[item] and C.isCamp(ctx, item) then out[item] = m end
        end
        local skills = ctx:fact('skills', char)
        local cooking = skills and (skills.Cooking and skills.Cooking.rank or 0)
        for i = #C.CAMPFIRES, 1, -1 do
            local id, need = tostring(C.CAMPFIRES[i][1]), C.CAMPFIRES[i][2]
            if makes[id] and (cooking == nil or cooking >= need) then out[id] = makes[id]; break end
        end
        return out
    end)
end

-- How many of a camp item are carried, and the count it is made again at (CAMP-04, 04a, 05).
function C.countOf(item) return C.CAMPFIRE[tostring(item)] and C.FIRE_COUNT or C.COUNT end
function C.refillAt(item) return C.CAMPFIRE[tostring(item)] and C.FIRE_REFILL_AT or C.REFILL_AT end

-- What a character holds of an item, everywhere (bags, bank, mail, on its way: CAMP-08).
local function heldBy(ctx, char, item)
    local n = 0
    for _, h in ipairs(ctx.out.holdingsOf(char)) do
        if h.item == item and h.place ~= 'worn' then n = n + h.count end
    end
    return n
end

-- Who a camp item held by a character that cannot place it goes to (CAMP-06): of those that make
-- it, the one holding the fewest, then by name.
function C.target(ctx, item)
    return F.memo(ctx, 'camp:target:' .. tostring(item), function()
        local best, bestN
        for _, c in ipairs(C.chars(ctx)) do
            local w = C.wanted(ctx, c)
            if w and w[item] then
                local n = heldBy(ctx, c, item)
                if not best or n < bestN then best, bestN = c, n end
            end
        end
        return best
    end)
end

-- This character's camp plan: {[item] = {have, make, wanted}} for each it makes, and the camp
-- items it holds (with whether any stack is bound).
function C.plan(ctx)
    return F.memo(ctx, 'camp:plan', function()
        local out = {held = {}, wanted = C.wanted(ctx, ctx.char), making = {}}
        for item, c in U.spairs(F.counts(ctx)) do
            if c.all > 0 and C.isCamp(ctx, item) then out.held[item] = c end
        end
        local filling = ctx:mine('campFill') or {}
        for item in pairs(out.wanted or {}) do
            local have = F.held(ctx, item)
            -- CAMP-05: filled to five, then nothing until one is left; CAMP-05a: a refill once begun runs to five
            -- (11-16: two Enchanted Lutes made of five, and with two held the rest were dropped, the wood
            -- bought for them sold and their Strange Dust mailed away)
            local full = C.countOf(item)
            out.making[item] = (have <= C.refillAt(item) or (filling[item] and have < full)) and (full - have) or 0
        end
        return out
    end)
end

-- CAMP-05: the refills under way, for the game side to keep in the `campFill` fact after each plan: an
-- item at one left (or none) starts one, five held ends it. Before the first record (this build) a part
-- set counts as a refill under way: until now a refill stopped once two were held, so a part set is one
-- that never reached five (Ashgrove's lutes and campfire kits, 2 of 5 each, 11-16).
NS.Store.KINDS.campFill = 'character'      -- {[camp item] = true}: a refill to five under way (CAMP-05)
function C.fillState(ctx)
    local cur = ctx:mine('campFill')
    local out = {}
    for item in pairs(C.wanted(ctx, ctx.char) or {}) do
        local have = F.held(ctx, item)
        if have < C.countOf(item) and (have <= C.refillAt(item) or cur == nil or cur[item]) then out[item] = true end
    end
    return out
end

function C.whyText(item, have)
    local full = C.countOf(item)
    if C.CAMPFIRE[tostring(item)] then
        return string.format('Campfire kits: a stack in your bags, made again at %d (%d of %d)', C.refillAt(item), have, full)
    end
    return string.format('A camp item you make and place: five in your bags (%d of %d)', have, full)
end

-- Whether this character makes a campfire this visit (CAMP-10 takes Flint and Tinder out for it).
function C.makingCampfire(ctx)
    local p = C.plan(ctx)
    for item, n in pairs(p.making) do
        if C.CAMPFIRE[item] and n > 0 then return true end
    end
    return false
end

-- How the craft plan gets a camp item this visit (Rules/Prof.lua), or nil.
function C.choice(ctx, item)
    local P = NS.Prof
    return P and P.campChoice and P.campChoice(ctx, item) or nil
end

NS.Rules.add{id = 'CAMP-04', title = 'Five of each camp item its maker can place',
    -- CAMP-03 never sold or vendored: every camp item held is claimed. CAMP-04 five in the bags of each
    -- character that makes it; one that cannot keeps none (CAMP-06 sends it on). CAMP-05 made again
    -- at one left, four more. CAMP-07 the best campfire it can place and make. CAMP-08 what is in the
    -- mail or on its way counts. CAMP-09 field kit: the bank's come out up to five.
    wants = function(ctx)
        local p = C.plan(ctx)
        if not p.wanted then
            for _, item in ipairs(U.keys(p.held)) do
                ctx:keep{item = item, count = p.held[item].all, where = 'any', tier = 'must',
                    why = 'A camp item: never sold (your profession windows are not read yet)'}
            end
            return
        end
        for _, item in ipairs(U.keys(p.wanted)) do
            local have = F.held(ctx, item)
            -- made through the craft plan (Rules/Prof.lua P.campChoice): never also bought at the house
            local choice = C.choice(ctx, item)
            local full = C.countOf(item)
            ctx:want{item = item, count = full, where = 'bags', tier = 'fight', acquire = p.making[item] > 0,
                label = 'camp', noBuy = (choice and choice.how == 'craft') or nil,
                why = C.whyText(item, have)}
            if have > full then
                ctx:keep{item = item, count = have - full, where = 'any', tier = 'fight', why = 'A camp item: never sold'}
            end
        end
        for _, item in ipairs(U.keys(p.held)) do
            if not p.wanted[item] then
                local to = C.target(ctx, item)
                -- left to CAMP-06's mail only when every copy can go; else kept, never sold
                if not to or to == ctx.char or p.held[item].bound then
                    ctx:keep{item = item, count = p.held[item].all, where = 'any', tier = 'must', why = 'A camp item: never sold'}
                end
            end
        end
    end,
    source = function(ctx, w)
        if w.rule ~= 'CAMP-04' or w.unmet <= 0 then return end
        local p = C.plan(ctx)
        local m = p.wanted and p.wanted[w.items[1]]
        if not m then return end
        -- the craft plan makes it (its parts asked for, its row "Make N"), or the house sells it cheaper;
        -- only a recipe the craft plan cannot read yet is offered here as before
        if C.choice(ctx, w.items[1]) then return end
        ctx:offer{kind = 'craft', item = w.items[1], count = w.unmet, cost = 0,
            minutes = math.ceil(w.unmet * C.MAKE_SECONDS / 60), why = 'Made in your ' .. tostring(m.profession) .. ' window'}
    end,
}

NS.Rules.add{id = 'CAMP-06', title = 'Camp items go only to a character that makes them',
    -- One held by a character that cannot place it goes to one that can; a planned need beats any
    -- sale (MAIL-03), so it is never sold on the way.
    fate = function(ctx, st)
        if st.bound or not C.isCamp(ctx, st.item) then return end
        local p = C.plan(ctx)
        if not p.wanted or p.wanted[st.item] then return end
        local to = C.target(ctx, st.item)
        if to and to ~= ctx.char then
            ctx:offer{fate = 'mail', to = to, value = 1e8, why = 'Only ' .. short(to) .. ' makes and places it'}
        end
    end,
    -- Mailed only to a character with the same craft.
    mailable = function(ctx, w, st, n)
        if not C.isCamp(ctx, st.item) then return n end
        local wanted = C.wanted(ctx, w.char)
        if wanted and wanted[st.item] then return n end
        return 0
    end,
}

NS.Rules.add{id = 'CAMP-10', title = 'Flint and Tinder lives in the bank',
    -- CAMP-10 out of the bank to make campfires, back once the bags hold the five; CAMP-11 a tool:
    -- never sold, vendored or mailed (every copy is kept).
    wants = function(ctx)
        local item = tostring(L.FLINT)
        local n = F.held(ctx, item)
        if C.makingCampfire(ctx) then
            ctx:want{item = item, count = 1, where = 'bags', tier = 'fight', mail = false, acquire = n == 0,
                why = 'Flint and Tinder: out of the bank to make your campfires'}
            if n > 1 then ctx:keep{item = item, count = n - 1, where = 'bank', tier = 'fight', why = 'Flint and Tinder lives in the bank'} end
        elseif n > 0 then
            ctx:keep{item = item, count = n, where = 'bank', tier = 'fight', why = 'Flint and Tinder lives in the bank'}
        end
    end,
    source = function(ctx, w)
        if w.rule == 'CAMP-10' then F.offerVendor(ctx, w, w.items[1]) end
    end,
    mailable = function(ctx, w, st, n)
        if U.itemId(st.item) == L.FLINT then return 0 end
        return n
    end,
}
