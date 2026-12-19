-- Mail: what may go to whom, and whether it is worth the stamp (RULES.md MAIL-01..12, MAIL-29, MAIL-30),
-- and the gold every character keeps (MONEY-19..21).
--   * Mail from another character is the planner's own source (MAIL-01: the stamp is its cost, so a
--     cheaper vendor, house or gather offer wins, MAIL-02; a need goes whatever its sale value, MAIL-03).
--     The `mailable` hooks here shape it: raw materials only in full stacks (MAIL-05), nothing a
--     vendor sells without a limit (MAIL-06), nothing bound (MAIL-08), never one's own food, drink or
--     kit (MAIL-12), nothing to or from a Resting character (MAIL-30).
--   * Recipes go to the profession's one leveler, or the one character with it who can learn them
--     (MAIL-07, MAIL-11): a mail fate, worth a planned need (value 1e8, BUILD-C).
--   * Gold: a floor of 20c a level (MONEY-19); gold in the mailbox is the character's own and is
--     collected (MONEY-21). Lessons wait for their gold (MONEY-20: Train.lua's save rows).
-- The mailbox actions (MAIL-13..23) are Game/ExecMail.lua's. Gold mail (MAIL-24..28, MONEY-13) needs
-- the planner to move gold, which it does not yet.
local _, NS = ...
local U, L, K = NS.U, NS.Lib, NS.Know
local M = {}
NS.Mail = M
local Money = {}
NS.Money = Money

M.NEED_VALUE = 1e8          -- MAIL-03: a planned need beats any sale (BUILD-C value conventions)

-- Item classes the mail rules read (Q-ITEM-24).
M.TRADE = 7
M.RAW_SUB = {[5] = 'cloth', [6] = 'leather', [7] = 'metal and stone', [9] = 'herb'}
-- What a recipe makes from these is not raw (MAIL-05: "ore, stone no recipe makes"): bolts, bars,
-- cured hides, grinding stones. Leather made from lesser leather is still skinned (FARM-24): raw.
M.CRAFTED_NAMES = {'^Bolt of ', ' Bar$', '^Cured ', 'Grinding Stone$', '^Enchanted ', '^Mooncloth$'}
-- Recipe subclasses (class 9) to the profession that learns them (Q-ITEM-24; the same table as Bag.lua).
M.RECIPE_PROF = {[1] = 'Leatherworking', [2] = 'Tailoring', [3] = 'Engineering', [4] = 'Blacksmithing',
    [5] = 'Cooking', [6] = 'Alchemy', [7] = 'First Aid', [8] = 'Enchanting', [9] = 'Fishing', [10] = 'Jewelcrafting'}
-- Enum.ItemBind (Q-MAIL-03): 1 bind on pickup, 4 a quest item. Neither is ever mailed.
M.NEVER_BINDS = {[1] = true, [4] = true}

local function id(item) return U.itemId(item) or 0 end
local short = function(c) return NS.Planner.short(c) end

---------------------------------------------------------------------------------------------------
-- Gold (MONEY-19..21).

Money.FLOOR_PER_LEVEL = 20  -- MONEY-19: 20c a level (ours, adjustable)

function Money.floor(level)
    return Money.FLOOR_PER_LEVEL * math.max(1, math.floor(tonumber(level) or 1))
end

-- MONEY-21: gold in this character's mailbox, as last read; a cash-on-delivery mail is not ours
-- (Q-MAIL-09).
function Money.mailGold(view, char)
    local mb = view:get('mailbox', char)
    local g = 0
    for _, m in ipairs(mb and mb.mails or {}) do
        if (m.cod or 0) <= 0 then g = g + (m.money or 0) end
    end
    return g
end

-- MONEY-24a (11-17: the vests waited for the Goblin Deviled Clams' 21s 50c, and the bolts, the thread and the
-- dye took a second trip each: "count the money from things it's about to sell to a vendor in this town" -
-- "yes"): what the last plan sells to vendors in this town counts as gold while he is in that town. Never the
-- house's sales: they are not sure.
function Money.saleIncome(view, char)
    local s = view:get('saleIncome', char)
    if type(s) ~= 'table' or (s.gold or 0) <= 0 or not s.town then return 0 end
    local w = view:get('where', char)
    if not (w and w.town == s.town) then return 0 end
    return s.gold
end

-- What this character can spend: its purse, its mailbox gold and this town's vendor sales, less the floor
-- (MONEY-19..21, MONEY-24a).
function Money.purse(ctx) return ctx:money() + Money.mailGold(ctx.view, ctx.char) + Money.saleIncome(ctx.view, ctx.char) end
function Money.spare(ctx) return Money.purse(ctx) - Money.floor(ctx:level()) end

---------------------------------------------------------------------------------------------------
-- Items.

-- MAIL-05: raw gathered materials: cloth, leather, herbs, ore and stone that no recipe makes.
function M.raw(info)
    if not info or info.class ~= M.TRADE or not M.RAW_SUB[info.sub or -1] then return false end
    for _, pat in ipairs(M.CRAFTED_NAMES) do
        if tostring(info.name or ''):find(pat) then return false end
    end
    return true
end

-- MAIL-12: own food, drink and kit. Food and drink are one item class; the kit is the rogue's
-- (Thieves' Tools, Flash Powder, poisons) and the shaman's totems. Read as never mailed at all (the
-- most careful reading of "own": see the report).
function M.ownKit(ctx, item)
    local n = id(item)
    if n == L.THIEVES_TOOLS or n == L.FLASH_POWDER or L.TOTEMS[n] then return true end
    local i = ctx:info(item)
    if not i or i.class ~= K.CLASS.consumable then return false end
    if i.sub == K.SUB.food then return true end
    return tostring(i.name or ''):find('Poison', 1, true) ~= nil
end

-- MAIL-06: a vendor sells it without a limit (live captures first, then the guide).
function M.vendorSells(ctx, item)
    for _, s in ipairs(ctx:sellers(item)) do
        if not s.limited then return true end
    end
    return false
end

-- MAIL-30: a Resting character is mailed nothing and asked for nothing.
function M.resting(view, char)
    local s = view:get('settings', char)
    return s and s.resting and true or false
end

---------------------------------------------------------------------------------------------------
-- Recipes (MAIL-07, MAIL-11).

-- The one leveler of a profession, from the switches (PROF settings): the cook and the fisherman
-- are their own switches (round 5, round 8 item 7).
function M.leveler(view, prof)
    local acct = view:get('settings', 'account')
    if not acct then return nil end
    local who = acct.levelers and acct.levelers[prof]
    if who then return who end
    if prof == 'Cooking' then return acct.cook end
    if prof == 'Fishing' then return acct.fisherman end
    return nil
end

-- A profession's rank on a character, or nil when it has none.
local function rank(view, char, prof)
    local s = view:get('skills', char)
    local r = s and s[prof]
    if r and (r.rank or 0) > 0 then return r.rank end
    return nil
end

-- Whether a character knows a recipe, from its profession window's read (the `recipes` fact, the
-- shape Bag.lua reads: {[profession] = {{recipe, name, item, learned}, ...}}): true, false, or nil
-- when that window was never read.
function M.knows(view, char, prof, item, teaches)
    local rec = view:get('recipes', char)
    local list = rec and rec[prof]
    if type(list) ~= 'table' then return nil end
    for _, r in U.spairs(list) do
        if type(r) == 'table' and ((r.recipe and tostring(r.recipe) == tostring(item)) or (r.name and r.name == teaches)) then
            return r.learned and true or false
        end
    end
    return false
end

-- Who a spare recipe goes to: the profession's leveler when one is set (MAIL-11), else the character
-- with the profession that does not know it, the highest rank first (ours, on a tie: the name). Never
-- a Resting character (MAIL-30); never on a doubt (a window never read: MAIL-07 "can learn").
function M.recipeHome(ctx, item)
    local i = ctx:info(item)
    if not i or i.class ~= K.CLASS.recipe then return nil end
    local prof = M.RECIPE_PROF[i.sub or -1]
    if not prof then return nil end
    local teaches = tostring(i.name or ''):gsub('^[^:]+:%s*', '')
    local view = ctx.view
    local lead = M.leveler(view, prof)
    local cands = lead and {lead} or ctx:keys('identity')
    local best, bestRank
    for _, c in ipairs(cands) do
        local r = rank(view, c, prof)
        if r and not M.resting(view, c) and M.knows(view, c, prof, item, teaches) == false then
            if not bestRank or r > bestRank or (r == bestRank and c < best) then best, bestRank = c, r end
        end
    end
    return best, prof, teaches
end

---------------------------------------------------------------------------------------------------
-- The rules.

-- MAIL-05, first half: "a full stack even when fewer are needed" (the stamp is the same for one item
-- or a whole stack, MAIL-04): a full raw stack goes whole. Raises only a count already allowed (n > 0).
-- The planner then clamps it to what the sender has spare, and MAIL-05-part (sorted after) holds back
-- what is no longer whole.
NS.Rules.add{id = 'MAIL-05', title = 'A stamp carries a whole stack',
    mailable = function(ctx, want, stack, n)
        local i = ctx:info(stack.item)
        if want.exact then return n end                         -- MAIL-05b, 05c: as many as needed (11-27)
        if n > 0 and M.raw(i) and i.stack and (stack.count or 0) >= i.stack then return stack.count end
        return n
    end}

-- MAIL-05, second half: raw gathered materials move only in full stacks; a part stack waits (the
-- sender keeping part of one leaves a part). An item not loaded is not judged: the hooks only narrow
-- what the planner would mail.
-- MAIL-05a: a stack gathered for another character's waiting craft goes as soon as it covers what that
-- craft still needs, whole stack or not: its sender gathers the item (Rules/Gather.lua G.places) and the
-- want is a craft's part (PROF-01). The player, 11-16, after Idlewood picked the 10 Peacebloom asked of it for
-- Bumblewit's potions and nothing sent them: "Send 10 now".
function M.gatheredFor(ctx, want, stack, n)
    -- what the craft still lacks, gathering planned for it not counted: a part stack short of it waits
    if not want.craft or n < (want.count or 0) - (want.have or 0) then return false end
    local G = NS.Gather
    if not (G and G.places) then return false end
    local ok, places = NS.Planner.pcall(G.places, ctx, ctx.char, stack.item, true)    -- FARM-32c: grey or not
    return ok and #places > 0
end
NS.Rules.add{id = 'MAIL-05-part', title = 'Raw materials go in full stacks',
    mailable = function(ctx, want, stack, n)
        local i = ctx:info(stack.item)
        if want.exact then return n end                         -- MAIL-05b, 05c: as many as needed (11-27)
        if M.raw(i) and (not i.stack or n < i.stack) and not M.gatheredFor(ctx, want, stack, n) then return 0 end
        return n
    end}

-- MAIL-06: each character buys its own of what a vendor sells without a limit.
NS.Rules.add{id = 'MAIL-06', title = 'A vendor sells it: each buys its own',
    mailable = function(ctx, want, stack, n)
        -- Trickle-down (FIGHT-40) is the exception: FIGHT-41 mails an outgrown supply only when the
        -- receiver's price beats its sale value plus the stamp (the player, 11-16).
        if want.rule == 'FIGHT-40' then return n end
        if M.vendorSells(ctx, stack.item) then return 0 end
        return n
    end}

-- MAIL-08: bound and bind-on-pickup items are never mailed: the slot's bound flag first, then the
-- item's bind type (Q-MAIL-03).
NS.Rules.add{id = 'MAIL-08', title = 'Bound items stay',
    mailable = function(ctx, want, stack, n)
        if stack.bound then return 0 end
        local i = ctx:info(stack.item)
        if i and M.NEVER_BINDS[i.bind or 0] then return 0 end
        return n
    end}

-- MAIL-12: own food, drink and kit that the character still uses are never mailed away. Outgrown
-- supplies trickle down (FIGHT-40): what a giver still uses is claimed by its own wants first, so a
-- trickle-down want only ever sees what it does not use; FIGHT-41 decides whether the stamp is worth it.
NS.Rules.add{id = 'MAIL-12', title = 'Your own food, drink and kit stay',
    mailable = function(ctx, want, stack, n)
        if want.rule == 'FIGHT-40' then return n end
        if M.ownKit(ctx, stack.item) then return 0 end
        return n
    end}

-- MAIL-30: nothing to a Resting character, and a Resting one is asked for nothing (the planner leaves
-- them out unless one is being played).
NS.Rules.add{id = 'MAIL-30', title = 'Resting characters are left alone',
    mailable = function(ctx, want, stack, n)
        if M.resting(ctx.view, ctx.char) or M.resting(ctx.view, want.char) then return 0 end
        return n
    end}

-- MAIL-07, MAIL-11 (recipes): a spare recipe goes to whoever levels its profession and can learn it;
-- one everybody knows is stock to sell (no offer here). The holder's own copy to learn is Bag.lua's
-- keep (BAG-07), so only what nothing claimed comes here. Never bound (MAIL-08), never one a vendor
-- sells (MAIL-06), never to a Resting character (MAIL-30).
NS.Rules.add{id = 'MAIL-07', title = 'A recipe for the one who can learn it',
    fate = function(ctx, st)
        if st.bound or (st.place ~= 'bags' and st.place ~= 'bank' and st.place ~= 'mail') then return end
        local i = ctx:info(st.item)
        if not i or i.class ~= K.CLASS.recipe or M.NEVER_BINDS[i.bind or 0] then return end
        -- MAIL-07a: a recipe drop a vendor also sells still goes when the stamp is cheaper than the cook
        -- buying it (11-16: Blood Sausage, 4s at Kendor Kabonka: "why not send this to my cook instead")
        if M.vendorSells(ctx, st.item) and (ctx:vendorBuyPrice(st.item) or 0) <= NS.Planner.STAMP then return end
        local to, prof, teaches = M.recipeHome(ctx, st.item)
        if not to or to == ctx.char then return end
        ctx:offer{fate = 'mail', to = to, value = M.NEED_VALUE,
            why = string.format('%s can learn %s (%s)', short(to), teaches, prof)}
    end}

-- MONEY-21: gold waiting in the mailbox counts as this character's own (Money.purse), and To do
-- collects it (the mailbox stop; CITY-11 puts it before the house's buys only when the purse is short).
NS.Rules.add{id = 'MONEY-21', title = 'Gold in your mailbox is yours',
    wants = function(ctx)
        local g = Money.mailGold(ctx.view, ctx.char)
        if g > 0 and M.cityOrUpgrade(ctx) then                                          -- MAIL-23a: money waits for a city
            ctx:remind{id = 'mail-gold', kind = 'mail-collect', text = 'Collect your mail', tier = 'fight',
                place = {kind = 'mailbox'}, why = U.money(g) .. ' waits in your mailbox: it counts as your gold'}
        end
    end}

-- MAIL-23: "Collect your mail" shows for what was bought or sent to the character being played and not
-- collected yet: it is in the mailbox at once (Q-MAIL-15, Q-MAIL-21). What a plan claims of it is
-- collected by its own step (Core/Planner.lua: the move from 'transit'); this row says the rest is
-- there too. Opening the mailbox settles the list (Game/ExecMail.lua M.settle), so it never sticks.
-- The game's new-mail flag says so too (mailFlag, Game/Readers.lua): mail from the house or a stranger
-- (11-17: "todo never had me go get my mail").
-- MAIL-23a (11-27: "yes if its just money coming in - if i can wear an upgrade go get it if its sitting in the mail"):
-- out of a city what simply waits in the mail is no stop; a piece he can wear as an upgrade still is.
function M.cityOrUpgrade(ctx)
    if not ctx.current or ctx:inCity() then return true, nil end
    local Gr = NS.Gear
    for _, t in ipairs(ctx:mine('transit') or {}) do
        if t.item and Gr and Gr.lootUpgrade and Gr.lootUpgrade(ctx.view, ctx.char, t.item) then return false, t.item end
    end
    return false, nil
end
NS.Rules.add{id = 'MAIL-23', title = 'Collect what was bought or sent',
    wants = function(ctx)
        if not ctx.current then return end
        local city, upgrade = M.cityOrUpgrade(ctx)                                     -- MAIL-23a
        if not city then
            if upgrade then
                ctx:remind{id = 'mail-transit', kind = 'mail-collect', text = 'Collect your mail', tier = 'fight',
                    place = {kind = 'mailbox'}, why = 'An upgrade to wear waits in your mailbox: ' .. tostring(ctx:name(upgrade))}
            end
            return
        end
        local names, gold, seen = {}, 0, {}
        for _, t in ipairs(ctx:mine('transit') or {}) do
            if t.item then
                local n = ctx:name(t.item)
                if n and not seen[n] then seen[n] = true; names[#names + 1] = n end
            elseif (t.money or 0) > 0 then
                gold = gold + t.money
            end
        end
        local flag = ctx.view:get('mailFlag', ctx.char)
        if #names == 0 and gold <= 0 then
            if type(flag) ~= 'table' or not flag.new then return end
            local from = type(flag.from) == 'table' and #flag.from > 0 and table.concat(flag.from, ', ')
            ctx:remind{id = 'mail-transit', kind = 'mail-collect', text = 'Collect your mail', tier = 'fight',
                place = {kind = 'mailbox'}, why = 'New mail waits in your mailbox' .. (from and (' (from ' .. from .. ')') or '')}
            return
        end
        local what = {}
        if #names > 0 then
            what[1] = #names <= 3 and table.concat(names, ', ') or (names[1] .. ', ' .. names[2] .. ' and ' .. (#names - 2) .. ' more')
        end
        if gold > 0 then what[#what + 1] = U.money(gold) end
        ctx:remind{id = 'mail-transit', kind = 'mail-collect', text = 'Collect your mail', tier = 'fight',
            place = {kind = 'mailbox'}, why = 'Bought or sent to you and waiting in your mailbox: ' .. table.concat(what, ', ')}
    end}

-- MAIL-05c (11-27, his "go ahead with whatever is left to build", to "Quest items from the bank or the auction house ...
-- Gathering Materials needs 10 Linen Cloth, which you farm now"): an item a quest in this character's log asks for, that
-- another of ours holds spare (unbound, in its bags, bank or mailbox), is mailed to it, as many as the quest still asks.
-- Only by mail: none is bought for it (the house's part waits on his price limit).
-- QUEST-11c (11-27: "3. that works", to "only when its price is less than the gold your time would earn while farming it"):
-- an item of a quest in his log that none of ours holds is bought at the house under its worth, the pantry's (QUEST-11b:
-- the minutes it saves at his gold a minute); another of ours that holds it mails it first. No spot measured: mail only.
NS.Rules.add{id = 'MAIL-05c', title = "A quest's item another of ours holds",
    wants = function(ctx)
        local q = ctx:mine('quests')
        if type(q) ~= 'table' or #(q.quests or {}) == 0 then return end
        local p = ctx:mine('pantry')
        local worth = type(p) == 'table' and tonumber(p.itemWorth) or nil
        if worth and worth <= 0 then worth = nil end
        local seen = {}
        local function want(item, need)
            local short = need - ctx:held(item)
            if short <= 0 then return end
            ctx:want{item = item, count = short, where = 'bags', tier = 'must', acquire = true, exact = true,
                onlyMail = (worth == nil) or nil, maxEach = worth,
                why = worth and string.format('Your quests ask for %d: from another of yours, else bought under %s each '
                    .. '(the farming it saves)', need, U.money(worth))
                    or string.format('Your quests ask for %d: another of yours has it', need)}
        end
        for _, c in ipairs(ctx:keys('identity')) do
            if c ~= ctx.char then
                for _, h in ipairs(ctx.out.holdingsOf(c)) do
                    if not h.bound and not seen[h.item] and (h.place == 'bags' or h.place == 'bank' or h.place == 'mail') then
                        seen[h.item] = true
                        local i = ctx:info(h.item)
                        local need = i and i.class ~= K.CLASS.quest and ctx:questNeed(h.item) or 0
                        if need > 0 then want(h.item, need) end
                    end
                end
            end
        end
        -- QUEST-11c: the log's quests' items none of ours holds, bought under their worth
        local QD = NS.QData
        if worth and QD and QD.loaded and QD.loaded() then
            for _, lq in ipairs(q.quests) do
                local qd = tonumber(lq.id) and QD.quest(tonumber(lq.id))
                for _, it in ipairs(qd and type(qd.i) == 'table' and qd.i or {}) do
                    local item = tostring(it)
                    local i = not seen[item] and ctx:info(item)
                    if i and i.class ~= K.CLASS.quest then
                        seen[item] = true
                        local need = ctx:questNeed(item)
                        if need > 0 then want(item, need) end
                    end
                end
            end
        end
    end}
