-- Guard: his never-lists, checked on every plan (OTHER-14). Whatever rule offered it, a part of a
-- stack that would break one is turned into "hold", named in plan.violations and in /af rules, and so
-- never acted on. The tests require no violations at all: a violation is a rule bug to fix, never a
-- behaviour.
local _, NS = ...
local U = NS.U
local L = NS.Lib
local K = NS.Know
local Guard = {}
NS.Guard = Guard

local function id(item) return U.itemId(item) or 0 end

local function isKit(ctx, item)
    local n = id(item)
    if n == L.FLASH_POWDER or n == L.THIEVES_TOOLS then return true end
    local poisons = NS.Fight and NS.Fight.POISON_RECIPES
    return poisons and poisons[n] ~= nil or false
end

-- How many of an item this character holds everywhere, and how many a part of the plan takes away.
local function heldAll(plan, char, item)
    local n = 0
    for _, h in ipairs(plan.holdings[char] or {}) do if h.item == item then n = n + h.count end end
    return n
end

-- Each guarantee: the rule it comes from, what it covers, the fates it never allows, and an optional
-- `allow(ctx, stack, part, plan)` for the copies the rule lets go (a second tool, quest items beyond
-- the log's count).
Guard.LIST = {
    {id = 'FIGHT-26', what = 'the rogue kit', never = {vendor = 1, sell = 1, mail = 1, destroy = 1, disenchant = 1},
        match = function(ctx, st) return isKit(ctx, st.item) end},
    {id = 'CRATE-02', what = "a Merchant's Favor item", never = {vendor = 1, sell = 1, mail = 1, destroy = 1, disenchant = 1},
        match = function(ctx, st) return ctx:isFavorItem(st.item) end},
    {id = 'FIGHT-35', what = 'a totem', never = {vendor = 1, sell = 1, mail = 1, destroy = 1, bank = 1},
        match = function(ctx, st) return L.TOTEMS[id(st.item)] ~= nil end},
    {id = 'CAMP-03', what = 'a camp item', never = {vendor = 1, sell = 1, destroy = 1},
        match = function(ctx, st) return ctx:isCamp(st.item) end},
    {id = 'CAMP-11', what = 'Flint and Tinder', never = {vendor = 1, sell = 1, mail = 1, destroy = 1},
        match = function(ctx, st) return id(st.item) == L.FLINT end},
    {id = 'PROF-50', what = 'a profession tool', never = {vendor = 1, sell = 1, destroy = 1},
        match = function(ctx, st) return L.TOOLS[id(st.item)] ~= nil end,
        -- one each is kept; a second copy on the same character may go
        allow = function(ctx, st, part, plan) return heldAll(plan, st.char, st.item) - part.count >= 1 end},
    {id = 'BAG-05', what = 'a quest item the log asks for', never = {vendor = 1, sell = 1, mail = 1, destroy = 1},
        match = function(ctx, st) return ctx:questNeed(st.item) > 0 end,
        allow = function(ctx, st, part, plan) return heldAll(plan, st.char, st.item) - part.count >= ctx:questNeed(st.item) end},
    {id = 'BAG-33', what = 'his holding bin', never = {vendor = 1, sell = 1, mail = 1, destroy = 1, disenchant = 1},
        match = function(ctx, st)
            local bin = ctx:mine('holdBin')
            return type(bin) == 'table' and bin[st.item] ~= nil or false
        end},
    {id = 'BAG-34', what = "an item a quest on his route uses", never = {vendor = 1, sell = 1, mail = 1, destroy = 1, disenchant = 1},
        match = function(ctx, st)
            local list = ctx:mine('guideItems')
            return type(list) == 'table' and list[st.item] ~= nil or false
        end},
    {id = 'BAG-35', what = 'a library book', never = {vendor = 1, sell = 1, mail = 1, destroy = 1, disenchant = 1},
        match = function(ctx, st) return L.BOOKS[id(st.item)] ~= nil end},
    {id = 'BAG-38', what = 'a Light Feather', never = {vendor = 1, sell = 1, destroy = 1},
        match = function(ctx, st) return id(st.item) == 17056 end},
    {id = 'BAG-24', what = 'blue or better', never = {destroy = 1},
        match = function(ctx, st) local i = ctx:info(st.item); return i and (i.quality or 0) >= K.QUALITY.rare or false end},
    {id = 'BAG-24', what = 'something no vendor buys (a hearthstone, a key)', never = {destroy = 1},
        -- BAG-29 lets soulbound gear no vendor buys go: gear is not covered here
        match = function(ctx, st)
            local i = ctx:info(st.item)
            return i ~= nil and (i.sell or 0) <= 0 and not ctx:isGear(st.item)
        end,
        -- FIGHT-07f (11-20: "when i learn a new water i need you to destory all the old water"): a mage's conjured
        -- water or food of a rank under the one he knows may go
        allow = function(ctx, st)
            local F = NS.Fight
            if not (F and F.conjuredRank and F.knownRank) or tostring(ctx:class() or ''):upper() ~= 'MAGE' then return false end
            for _, kind in ipairs({'drink', 'food'}) do
                local r = F.conjuredRank(st.item, kind)
                local known = r and F.knownRank(ctx, kind)
                if r and known and r < known then return true end
            end
            return false
        end},
    {id = 'MAIL-08', what = 'a bound item', never = {mail = 1},
        match = function(ctx, st) return st.bound and true or false end},
}

-- Check every stack's parts; turn a breaking part into "hold". Returns the violations.
function Guard.check(plan, view)
    local out = {holdingsOf = function(c) return plan.holdings[c] or {} end,
        want = function() end, remind = function() end, offer = function() end}
    local rule = {id = 'GUARD', title = 'never-lists'}
    local ctxs, violations = {}, {}
    for sid, s in U.spairs(plan.stacks) do
        local st = s.stack
        local ctx = ctxs[st.char]
        if not ctx then ctx = NS.Rules.context(view, st.char, plan.char, rule, out); ctxs[st.char] = ctx end
        for _, part in ipairs(s.parts) do
            for _, g in ipairs(Guard.LIST) do
                if g.never[part.fate] then
                    local ok, hit = NS.Planner.pcall(g.match, ctx, st)
                    if ok and hit and not (g.allow and g.allow(ctx, st, part, plan)) then
                        violations[#violations + 1] = {guard = g.id, what = g.what, stack = sid, item = st.item,
                            char = st.char, fate = part.fate, rule = part.rule, count = part.count}
                        part.blocked = {fate = part.fate, rule = part.rule, guard = g.id}
                        part.fate, part.to, part.value = 'hold', nil, nil
                        part.rule = 'GUARD'
                        part.why = 'Held: ' .. g.what .. ' is never ' .. (({vendor = 'vendored', sell = 'sold', mail = 'mailed',
                            destroy = 'destroyed', disenchant = 'disenchanted', bank = 'banked'})[g.never and part.blocked.fate] or part.blocked.fate)
                            .. ' (' .. g.id .. ')'
                        break
                    end
                end
            end
        end
    end
    return violations
end
