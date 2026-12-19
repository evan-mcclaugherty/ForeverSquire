-- Sell: what a vendor gets (RULES.md SELL-01..19). A vendor offer is the vendor's price for the
-- stack (BUILD-C value conventions); the planner weighs it against the house, the mail and the bank.
-- A vendor gets a stack only for a reason below; otherwise the house nets more (SELL-05) and the
-- stack waits in the bank for the house's check (Bank.lua, BANK-07).
-- Not here: the popup and its clicks (SELL-09, 10, 12: the companion and Visit.lua), the selling
-- itself (SELL-13..16: the actions), junk joining the first vendor stop and the bank's junk coming
-- out (SELL-17, 18: Errands), the row's words (SELL-19). SELL-11 is the absence of any "never sell".
local _, NS = ...
local U, K, B = NS.U, NS.Know, NS.Bag
local S = {}
NS.Sell = S

S.VENDOR_SHARE = 0.9      -- SELL-05: the vendor wins at 90% of the house's net
S.JUNK_SHARE = 0.005      -- SELL-07: the junk limit is 0.5% of spare gold (ours, adjustable)
S.JUNK_FLOOR = 20         -- SELL-07: never under 20c (ours, adjustable)
S.MIN_LISTING = 25        -- AH-02a: 25c since the deposit fell to 1c (was 1s; settings.account.minListing wins)

function S.junkLimit(ctx)
    return math.max(S.JUNK_FLOOR, math.floor(ctx:money() * S.JUNK_SHARE))
end

-- The house's net for one, after the cut, from the usual price (DATA-03); nil without a price.
function S.unitNet(ctx, item)
    local u = ctx:usual(item)
    return u and u * (1 - B.CUT) or nil
end

-- The house's own word on an item, from the house rules' checks (Rules/House.lua, loaded after this
-- file): 'no' when it gave up after 3 returns (AH-12, AH-13) or its check within the hour says it
-- cannot sell at a profit (SELL-06); 'yes' when that check would post it; nil: no word, so the usual
-- price stands in (BANK-07).
function S.houseSays(ctx, item, count)
    local HR = NS.HouseRules
    if not (HR and ctx.houseCheck) then return nil end
    count = count or 1
    if HR.gaveUp and HR.gaveUp(ctx, item, count) then return 'no' end
    local check = ctx:houseCheck(item, HR.LIVE)
    if check and HR.quote then
        local q = HR.quote(ctx, item, count, check)
        if q.action == 'post' then return 'yes' end
        if not (HR.WAITS and HR.WAITS[q.code]) then return 'no' end
    end
    return nil
end

-- How many are weighed: everything held, less what the quests keep (SELL-07, BAG-05).
function S.weighed(ctx, st)
    return math.max(st.count, ctx:held(st.item) - ctx:questNeed(st.item))
end
-- How many one listing would hold ("a stack that would net under the minimum listing", For the player
-- 11): one piece of what does not stack, everything held of what does (AH-20 posts what is held).
function S.listing(ctx, st, info)
    if (info and info.stack or 1) <= 1 then return st.count end
    return S.weighed(ctx, st)
end

-- Why the vendor gets this stack: the rule id and the reason, or nil when it is not the vendor's
-- (never sold, no vendor price, taken out this visit, or the house nets more).
-- SELL-20: bought by the addon in the last 2 hours, for anything but a flip (AH-58, AH-59): never sold
-- back while the plan settles (11-17: Mild Spices bought and a stack sold two minutes later).
S.RECENT = 7200
function S.justBought(ctx, item)
    local t = ctx:mine('recentBuys')
    local b = type(t) == 'table' and t[tostring(item)]
    if type(b) ~= 'table' or (ctx.now or 0) - (b.at or 0) > S.RECENT then return false end
    return not tostring(b.rule or ''):find('^AH%-5[89]')
end

-- BANK-09: the bank's stacks are weighed exactly as the bags' are. BANK-23 (11-13: "these are the things i
-- need you to find and get rid of"): so the bank holds no dead weight: what won't sell is vendored (the
-- house gave up, SELL-06), quest items beyond the count (BAG-05) and a bound bag no slot needs (BAG-15) go
-- to a vendor too, out of the bank first (SELL-18); bound gear no vendor buys is destroyed (BAG-29).
local reasonOf
function S.vendorReason(ctx, st)
    local rule, why = reasonOf(ctx, st)
    -- PROF-50 (11-21: "AGAIN telling her to sell her arclight spanner, a crafting tool": her bank held two, and the
    -- second was offered with only the house's reason, as if it were her only one): a tool's spare says so.
    if rule and ctx:isTool(st.item) then
        why = 'A second one (' .. ctx:held(st.item) .. ' held, one stays as your tool): ' .. why
    end
    return rule, why
end
function reasonOf(ctx, st)
    if st.place ~= 'bags' and st.place ~= 'bank' then return nil end      -- worn, in the mail, on its way
    local item = st.item
    if S.justBought(ctx, item) then return nil end                        -- SELL-20
    local i = ctx:info(item)
    if not i then return nil end                                          -- Q-ITEM-02: decide nothing
    if ctx:skipped('sell', item) then return nil end                      -- SELL-09: out for this visit
    if ctx:vendorPrice(item) <= 0 then return nil end                     -- SELL-08: refused, or no price
    if B.neverSell(ctx, item) then return nil end
    -- PROF-50, PROF-54: one tool of each is kept (Bank.lua); only a second copy may go
    if ctx:isTool(item) and ctx:held(item) < 2 then return nil end
    -- a rogue picks locked boxes for Lockpicking (SKILL-11): not sold on a doubt
    if ctx:flags(item).locked and ctx:class() == 'ROGUE' then return nil end
    local q = i.quality or 0
    if q == K.QUALITY.poor then return 'SELL-01', 'Grey: junk' end
    if st.bound then
        if ctx:isGear(item) then return 'SELL-03', 'Bound gear nobody wears' end
        if ctx:isRecipe(item) then return 'SELL-04', 'A bound recipe nobody here will learn' end
        return 'SELL-06', 'Bound: the house cannot take it'
    end
    -- AH-21b (11-17): the house refuses a damaged piece ("must be repaired first"); a vendor takes it
    if st.damaged then return 'SELL-06', 'Damaged: the house will not take it' end
    if q == K.QUALITY.common and ctx:isGear(item) then return 'SELL-02', 'White gear nobody wears' end
    if S.houseSays(ctx, item, st.count) == 'no' then return 'SELL-06', 'The house will not sell it at a profit' end
    local net = S.unitNet(ctx, item)
    if not net then return 'SELL-06', 'The house has no price for it' end
    if net * S.listing(ctx, st, i) < ctx:setting('minListing', S.MIN_LISTING) then
        return 'SELL-06', 'Under the minimum listing at the house'
    end
    if q <= K.QUALITY.common and net * S.weighed(ctx, st) < S.junkLimit(ctx) then return 'SELL-07', 'Under the junk limit' end
    if ctx:vendorPrice(item) >= S.VENDOR_SHARE * net then return 'SELL-05', 'The vendor pays about what the house would' end
    return nil
end

-- Whether the house should have it: unbound, a price, and no reason for the vendor (SELL-05, BANK-07).
function S.forTheHouse(ctx, st)
    if st.bound or st.damaged or (st.place ~= 'bags' and st.place ~= 'bank') then return false end
    if S.justBought(ctx, st.item) then return false end                   -- SELL-20
    local i = ctx:info(st.item)
    if not i or (i.quality or 0) == K.QUALITY.poor or not S.unitNet(ctx, st.item) then return false end
    if ctx:skipped('sell', st.item) or S.houseSays(ctx, st.item, st.count) == 'no' then return false end
    if ctx:vendorPrice(st.item) > 0 and not B.neverSell(ctx, st.item) then
        return S.vendorReason(ctx, st) == nil
    end
    -- no vendor buys it: the house if it clears the minimum listing and the junk limit
    local net = S.unitNet(ctx, st.item)
    if net * S.listing(ctx, st, i) < ctx:setting('minListing', S.MIN_LISTING) then return false end
    if (i.quality or 0) <= K.QUALITY.common and net * S.weighed(ctx, st) < S.junkLimit(ctx) then return false end
    return true
end

-- One rule a reason, so the trace and the tooltip name the rule that sent it to the vendor.
local TITLES = {
    ['SELL-01'] = 'Grey items are junk',
    ['SELL-02'] = 'White gear nobody wears goes to the vendor',
    ['SELL-03'] = 'Bound gear that is no upgrade is vendored',
    ['SELL-04'] = 'A bound recipe nobody will learn is vendored',
    ['SELL-05'] = 'The vendor wins at 90% of the house net',
    ['SELL-06'] = 'What the house cannot sell goes to a vendor',
    ['SELL-07'] = 'Cheap stacks under the junk limit are junk',
}
for _, rid in ipairs(U.keys(TITLES)) do
    NS.Rules.add{id = rid, title = TITLES[rid],
        fate = function(ctx, st)
            local r, why = S.vendorReason(ctx, st)
            if r == rid then
                ctx:offer{fate = 'vendor', value = ctx:vendorPrice(st.item) * st.count, why = why}
            end
        end}
end
