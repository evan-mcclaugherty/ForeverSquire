-- Prof: what each character crafts, and where its materials come from (RULES.md PROF-01..24, PROF-31..33,
-- PROF-38, PROF-40; GEAR-24, GEAR-30; BAG-12, BAG-13, BAG-30; BANK-11, BANK-13, BANK-22; MAIL-11, MAIL-29;
-- MONEY-22, MONEY-24). Pure: facts through ctx, never the game.
--
-- Each character's crafts are worked out once a plan (memo by the plan's view), in the money list's order:
--   1. quest objectives its recipes make (PROF-22), bags for the account (BAG-12, BAG-13), gear for every
--      playing character (GEAR-24, GEAR-30, PROF-11), parts another character asked for (PROF-23);
--   2. profession skill on the pace line (PROF-01, PROF-04), the cheapest real cost a point (PROF-15..19);
--   3. getting ahead: a cooldown ready (PROF-24), skill past the line (PROF-04).
-- Each craft is walked with the character's held materials and its gold (MONEY-24: whole crafts in plan
-- order). A craft becomes wants for its parts and a `craft` reminder (BUILD-D "How a craft is planned").
-- The house (AH-43), another character's spare (MAIL-01) and gathering (Rules/Gather.lua) are the other
-- sources of a part; the vendor's is here (PROF-20, PROF-40).
local _, NS = ...
local U, K = NS.U, NS.Know
local P = {}
NS.Prof = P

-- Professions. PROF-05: the six crafts are legacy-eligible (a point at 150, 225 and 300, the skill alone,
-- once per account); gathering, Cooking, First Aid and Fishing give none. The pace line (PROF-04) is on
-- every profession a character is switched on for all the same; nothing here marks the points (PROF-05,
-- no legacy mark in tooltips).
P.CRAFTS = {Alchemy = true, Blacksmithing = true, Engineering = true, Enchanting = true, Leatherworking = true,
    Tailoring = true}
P.ELIGIBLE = P.CRAFTS
P.SECONDARY = {Cooking = true, ['First Aid'] = true}       -- leveled like a craft, from house materials
P.CRAFTED = {}                                             -- the professions whose skill is crafted here
for k in pairs(P.CRAFTS) do P.CRAFTED[k] = true end
for k in pairs(P.SECONDARY) do P.CRAFTED[k] = true end
-- PROF-04f (11-22: "we need secondary priorities for skill ups.. Cooking > fishing > first aid is last. as far as leveling
-- them up"): the secondary professions' order, for the gold, the materials and the To do's rows; every primary craft
-- comes before them (MAIL-29). A profession's rank: 1 a primary craft, then 2, 3, 4 in this order.
P.SECONDARY_ORDER = {'Cooking', 'Fishing', 'First Aid'}
function P.profRank(prof)
    if P.CRAFTS[prof] then return 1 end
    for i, p in ipairs(P.SECONDARY_ORDER) do if p == prof then return 1 + i end end
    return 2 + #P.SECONDARY_ORDER
end

-- Numbers. "Ours" are adjustable (RULES.md).
P.CHANCE = {orange = 1, yellow = 0.75, green = 0.25}       -- PROF-17: a skill point a craft (ours)
P.UNPRICED = 50000                                         -- PROF-19: a part with no price counts 5g a unit (ours)
P.WITHIN = 0.10                                            -- PROF-16: within 10% of the cheapest (ours)
P.BATCH = 10                                               -- PROF-07: skill points asked at a time (ours)
P.LEGACY_PUSH = 150                                        -- PROF-04d: every craft climbs to 150 now, whatever the level
P.SPAN = {orange = 20, yellow = 10}                        -- PROF-18: points a colour lasts, the catalogue's medians (ours)
-- PROF-07a reads the colours the windows showed (Game/Professions.lua writes them)
NS.Store.KINDS.bands = NS.Store.KINDS.bands or 'profession (the colours the windows showed, at which skill: Q-CRAFT-04)'
P.GUESS = {orange = 10, yellow = 20}                       -- a colour from the lesson's skill, when the window has none (ours)
P.STAMP = 30                                               -- MAIL-04
P.MAIL_VALUE = 1e8                                         -- MAIL-03: a planned need beats any sale
P.LIVE = 60 * 60                                           -- AH-30: a house check is live for an hour
-- Purposes, in walk order inside a tier (the money list's order is the tier's).
P.GROUP = {quest = 1, bag = 2, gear = 3, part = 4, skill = 5, cooldown = 6}
-- PROF-09: ranks no trainer gives. Fishing's from his guide (the old addon's numbers); First Aid's and
-- Cooking's are Classic's books and quests, not yet seen on Forever (said so in the row's why).
P.SPECIAL_RANKS = {
    Fishing = {
        [150] = {word = 'Expert', level = 20, skill = 125, text = 'Expert Fishing: a book in Booty Bay',
            why = 'No trainer teaches Expert Fishing: the book "Expert Fishing - The Bass and You" from Old Man Heming '
                .. 'on the Booty Bay docks (level 20, Fishing 125). Fish Mystral Lake (Stonetalon) or Dustwallow Marsh with a lure on',
            place = {kind = 'place', name = 'Booty Bay docks', map = 1434, x = 0.276, y = 0.772}},
        [225] = {word = 'Artisan', level = 35, skill = 225, text = "Artisan Fishing: Nat Pagle's quest",
            npcs = {Alliance = 12919, Horde = 12919},
            why = 'No trainer teaches Artisan Fishing: Nat Pagle\'s quest "Nat Pagle, Angler Extreme" in Dustwallow '
                .. 'Marsh (level 35, Fishing 225). Fish Feralas or Dustwallow Marsh',
            place = {kind = 'place', name = 'Nat Pagle', map = 1445, x = 0.586, y = 0.602}},
    },
    ['First Aid'] = {
        [150] = {word = 'Expert', level = 20, skill = 125, text = 'Expert First Aid: a book',
            npcs = {Alliance = 2805, Horde = 13476}, item = '16084',
            why = 'No trainer teaches Expert First Aid: in Classic the book "Expert First Aid - Under Wraps" (Deneb Walker '
                .. 'in Arathi Highlands, Balai Lok\'Wein in Dustwallow Marsh); not yet seen on Forever'},
        [225] = {word = 'Artisan', level = 35, skill = 225, text = 'Artisan First Aid: a quest',
            npcs = {Alliance = 12939, Horde = 12920},
            why = 'No trainer teaches Artisan First Aid: in Classic the quest "Triage" (Theramore, or Hammerfall in '
                .. 'Arathi Highlands); not yet seen on Forever'},
    },
    Cooking = {
        [150] = {word = 'Expert', level = 20, skill = 125, text = 'Expert Cooking: a book',
            npcs = {Alliance = 3955, Horde = 12033}, item = '16072',
            why = 'No trainer teaches Expert Cooking: in Classic the "Expert Cookbook" (Shandrina in Ashenvale, Wulan in '
                .. 'Desolace); not yet seen on Forever'},
        [225] = {word = 'Artisan', level = 35, skill = 225, text = 'Artisan Cooking: a quest',
            npcs = {Alliance = 8125, Horde = 8125},
            why = 'No trainer teaches Artisan Cooking: in Classic the quest "Clamlette Surprise" from Dirge Quikcleave in '
                .. 'Gadgetzan; not yet seen on Forever'},
    },
}
-- The names a trainer may give a rank lesson ("Journeyman Tailor", "Journeyman Tailoring").
P.NOUN = {Alchemy = 'Alchemist', Blacksmithing = 'Blacksmith', Enchanting = 'Enchanter', Engineering = 'Engineer',
    Leatherworking = 'Leatherworker', Tailoring = 'Tailor', Cooking = 'Cook', ['First Aid'] = 'First Aid',
    Herbalism = 'Herbalist', Mining = 'Miner', Skinning = 'Skinner', Fishing = 'Fisherman'}

local TIER_RANK = NS.Planner.TIER_RANK
local function RC() return NS.Recipes end
local function short(c) return NS.Planner.short(c) end
local function key(item) return tostring(U.itemId(item) or item) end
-- The plan may pause here, a slice a frame (Core/Planner.lua P.deepTick; 11-17: 140-250 ms frames)
local function tick() NS.Planner.deepTick() end

local memos = setmetatable({}, {__mode = 'k'})
local function memo(ctx, k, fn)
    local m = memos[ctx.view]
    if not m then m = {}; memos[ctx.view] = m end
    local v = m[k]
    if v == nil then
        v = fn()
        if v == nil then v = false end
        m[k] = v
    end
    return v or nil
end
P.memo = memo

local function ctxFor(ctx, char)
    if char == ctx.char then return ctx end
    return NS.Rules.context(ctx.view, char, nil, ctx.rule, ctx.out)
end
P.ctxFor = ctxFor

---------------------------------------------------------------------------------------------------
-- Who levels what (PROF-02, PROF-03, PROF-10), and the pace (PROF-04).

-- PROF-04: 150 by level 25, 225 by 45, 300 by 60, straight between (6 a level before 25). Rounded to the
-- nearest point (level 30: 169, 40: 206, 50: 250).
function P.line(level)
    level = math.max(1, math.floor(tonumber(level) or 1))
    local v
    if level <= 25 then v = 6 * level
    elseif level <= 45 then v = 150 + (level - 25) * 75 / 20
    elseif level <= 60 then v = 225 + (level - 45) * 5
    else v = 300 end
    return math.floor(v + 0.5)
end

-- PROF-02, PROF-03: a profession is leveled only on the character switched on for it: its one leveler
-- (the Settings page), the one cook (PROF-10) and the one fisherman (SKILL-07); First Aid on each
-- character that switches it on. Not set means not switched on: nothing is spent on a doubt.
function P.levels(view, char, prof)
    local acct = view:get('settings', 'account') or {}
    if prof == 'Cooking' then return acct.cook == char end
    if prof == 'Fishing' then return acct.fisherman == char end
    if prof == 'First Aid' then
        local s = view:get('settings', char)
        return s ~= nil and s.firstAid == true
    end
    if type(acct.levelers) == 'table' and acct.levelers[prof] == char then return true end
    -- PROF-02a (11-20: "wteckless is going to level mining as well while he levels"): a gathering profession may be
    -- leveled by more than one character, each by its own gathering and smelting; the first named (levelers) is the
    -- one the others' materials go to
    local also = type(acct.alsoLevel) == 'table' and acct.alsoLevel[prof]
    return P.GATHERING[prof] and type(also) == 'table' and also[char] == true or false
end

-- The one leveler of a profession (MAIL-11), or nil (First Aid has none: each switched on levels its own).
function P.leveler(view, prof)
    local acct = view:get('settings', 'account') or {}
    if prof == 'Cooking' then return acct.cook end
    if prof == 'Fishing' then return acct.fisherman end
    return type(acct.levelers) == 'table' and acct.levelers[prof] or nil
end

local function resting(view, char)
    local s = view:get('settings', char)
    return s and s.resting and true or false
end

-- The playing characters: every known one but the Resting (MAIL-30, OTHER-09), sorted.
function P.playing(ctx)
    return memo(ctx, 'playing', function()
        local out = {}
        for _, c in ipairs(ctx:keys('identity')) do
            if not resting(ctx.view, c) then out[#out + 1] = c end
        end
        return out
    end) or {}
end

-- FARM-24: leather is skinned or bought, never made from lesser leather while someone skins (11-16: with
-- no house offer for Light Leather the plan made 70 of it from 210 Ruined Leather Scraps).
local function isLeather(ctx, item)
    local i = ctx:info(item)
    return i ~= nil and i.class == K.CLASS.trade and i.sub == K.SUB.leather
end
function P.leatherFromLeather(ctx, product, r)
    if not isLeather(ctx, product) or type(r) ~= 'table' or not r.reagents or #r.reagents == 0 then return false end
    for _, g in ipairs(r.reagents) do
        if not isLeather(ctx, g.item) then return false end
    end
    return true
end
function P.someoneSkins(ctx)
    return memo(ctx, 'skins', function()
        for _, c in ipairs(P.playing(ctx)) do
            local s = ctx.view:get('skills', c)
            if s and s.Skinning and (s.Skinning.rank or 0) > 0 then return true end
        end
        return false
    end) or false
end

-- A character's skill in a profession: the skills fact, else the window's read.
function P.skill(ctx, prof, book)
    local s, m = ctx:skill(prof)
    if (not s or not m or m == 0) and book then s, m = book._skill, book._max end
    return s, m
end

-- A book's recipes in spell order, sorted once per read of the window (a fact is a new table when it
-- changes): {spell, recipe} pairs, the bookkeeping keys (_at, _skill, _max) left out.
local sorted = setmetatable({}, {__mode = 'k'})
function P.each(book)
    local list = sorted[book]
    if not list then
        list = {}
        for _, k in ipairs(U.keys(book)) do
            local r = book[k]
            if type(r) == 'table' then list[#list + 1] = {k, r} end
        end
        sorted[book] = list
    end
    local i = 0
    return function()
        i = i + 1
        local e = list[i]
        if e then return e[1], e[2] end
    end
end

function P.book(view, char, prof)
    local rec = view:get('recipes', char)
    local b = rec and rec[prof]
    return type(b) == 'table' and b or nil
end

---------------------------------------------------------------------------------------------------
-- What things cost (PROF-15, PROF-19, PROF-20; MONEY-22).

-- What a character holds of each item, worn left out: bags, bank, mail and on its way (BANK-01, BANK-02).
-- CRATE-11b: what was bought to fill a crate held is the crate's, never a craft's (Rules/Crate.lua C.fillKept); by
-- place it is counted where a buy comes from first: on its way, then the mailbox, the bank, the bags.
local KEPT_FROM = {'transit', 'mail', 'bank', 'bags'}
local function heldCounts(ctx, char, place)
    local out, at = {}, {}
    for _, h in ipairs(ctx.out.holdingsOf(char)) do
        if h.place ~= 'worn' then
            if not place or h.place == place then out[h.item] = (out[h.item] or 0) + (h.count or 1) end
            at[h.item] = at[h.item] or {}
            at[h.item][h.place] = (at[h.item][h.place] or 0) + (h.count or 1)
        end
    end
    local Cr = NS.Crate
    if Cr and Cr.fillKept then
        local cctx = ctx.char == char and ctx
            or NS.Rules.context(ctx.view, char, ctx.out and ctx.out.current, ctx.rule, ctx.out)
        local okK, kept = NS.Planner.pcall(Cr.fillKept, cctx)
        for item, keep in pairs(okK and kept or {}) do
            if out[item] then
                local cut = keep
                if place then
                    cut = 0
                    for _, p in ipairs(KEPT_FROM) do
                        local here = math.min(keep, at[item][p] or 0)
                        keep = keep - here
                        if p == place then cut = here; break end
                    end
                end
                out[item] = math.max(0, out[item] - cut)
                if out[item] == 0 then out[item] = nil end
            end
        end
    end
    return out
end
P.heldCounts = heldCounts
-- The same, once a plan (the walk takes its own copy).
local function heldOnce(ctx)
    return memo(ctx, 'held:' .. ctx.char, function() return heldCounts(ctx, ctx.char) end) or {}
end

-- The house can be bought from on its own check within the hour, or on a usual price that sells every
-- day (DATA-04): the same test as the house's own source (AH-43, CITY-21).
-- The house's own offer decides (11-16: Peacebloom priced at its usual 26c here while the house's check
-- had none under the 29c limit, AH-54; the potions' vials and spices were bought for a craft whose
-- Peacebloom then waited on Idlewood's gathering).
local function houseUnit(ctx, item)
    local HR = NS.HouseRules
    if HR and HR.buyOffer then
        local o = HR.buyOffer(ctx, item, 1, true)                              -- AH-43b: a craft's part
        if not o then return nil end
        return (o.cost or 0) / math.max(1, o.count or 1)
    end
    local u = ctx:usual(item)
    if not u then return nil end
    if ctx.houseCheck and ctx:houseCheck(item, P.LIVE) then return u end
    if ctx.worth and ctx:worth(item) <= 0 then return nil end
    return u
end

-- The price to buy one now, and from where: an unlimited vendor or the house, the cheaper. nil when
-- neither sells it (MONEY-22: then it is gathered, crafted or farmed).
function P.buyPrice(ctx, item)
    return memo(ctx, 'buy:' .. ctx.char .. ':' .. tostring(item), function()
        local v, h = ctx:vendorBuyPrice(item), houseUnit(ctx, item)
        if v and (not h or v <= h) then return {v, 'vendor'} end
        if h then return {h, 'house'} end
        return nil
    end)
end
local function price(ctx, item)
    local b = P.buyPrice(ctx, item)
    if b then return b[1], b[2] end
end

-- PROF-15: a held part counts at what it would fetch (the vendor's price when the rules would vendor it),
-- never more than buying it again: else a craft picked with bought parts looks dearer once they are held,
-- another is picked, the parts are sold as junk and bought again (11-16: Empty Vials and Mild Spices for
-- Minor Healing Potion, bought and sold in a loop at Edna Mullby).
local function worthOf(ctx, item)
    return memo(ctx, 'worth:' .. ctx.char .. ':' .. tostring(item), function()
        local w
        if ctx.heldWorth then w = ctx:heldWorth(item, 1) or 0 else w = ctx:vendorPrice(item) end
        local b = P.buyPrice(ctx, item)
        if b and b[1] < w then w = b[1] end
        return w
    end) or 0
end

-- The tools of a recipe are held by this character (anywhere: PROF-52 takes them out of the bank).
local function hasTools(ctx, r)
    for _, t in ipairs(r.tools or {}) do
        if ctx:held(tostring(t)) <= 0 then return false end
    end
    return true
end
P.hasTools = hasTools

-- What a character's learned recipes make: {[item] = {prof, spell, r}} (the first recipe by spell id).
function P.makes(ctx, char)
    return memo(ctx, 'makes:' .. char, function()
        local out = {}
        local rec = ctx.view:get('recipes', char)
        local cctx = ctxFor(ctx, char)
        for _, prof in ipairs(U.keys(rec or {})) do
            local book = rec[prof]
            if type(book) == 'table' then
                for spell, r in P.each(book) do
                    if type(r) == 'table' and r.learned and r.item and type(r.reagents) == 'table' and #r.reagents > 0
                            and not out[r.item] and hasTools(cctx, r) then
                        out[r.item] = {prof = prof, spell = spell, r = r}
                    end
                end
            end
        end
        return out
    end) or {}
end

-- One of an item made by a recipe, its parts at their buying price (a part with none: 5g, PROF-19).
function P.unitMake(ctx, m)
    local c = 0
    for _, g in ipairs(m.r.reagents) do c = c + (price(ctx, g.item) or P.UNPRICED) * g.count end
    return c / math.max(1, m.r.qty or 1)
end

-- PROF-20: the cheapest way to get one more of a part: buy it, or make it from bought parts.
function P.unitCost(ctx, item)
    local p, how = price(ctx, item)
    local m = P.makes(ctx, ctx.char)[item]
    if m then
        local c = P.unitMake(ctx, m)
        if not p or c < p then p, how = c, 'make' end
    end
    return p or P.UNPRICED, how or 'none'
end

-- PROF-23: another playing character that makes a part, and one unit's cost there.
function P.maker(ctx, item)
    local best
    for _, c in ipairs(P.playing(ctx)) do
        if c ~= ctx.char then
            local m = P.makes(ctx, c)[item]
            if m then
                local u = P.unitMake(ctxFor(ctx, c), m)
                if not best or u < best.unit then best = {char = c, unit = u, m = m} end
            end
        end
    end
    return best
end

-- n crafts at full price (PROF-15): held parts at what they would fetch, the rest at the cheapest way to
-- get them (PROF-20, PROF-19). Also the gold it takes from the purse, and whether it needs a part only
-- the house sells.
function P.cost(ctx, r, n, held)
    local total, pocket, houseOnly = 0, 0, false
    held = held or heldOnce(ctx)
    for _, g in ipairs(r.reagents or {}) do
        local need = n * g.count
        local have = math.min(held[g.item] or 0, need)
        total = total + have * worthOf(ctx, g.item)
        local rest = need - have
        if rest > 0 then
            local p, how = P.unitCost(ctx, g.item)
            total = total + rest * p
            pocket = pocket + rest * p
            if how == 'house' or how == 'none' then houseOnly = true end
        end
    end
    return total, pocket, houseOnly
end

-- PROF-21: what the house asks for n of a product (its own check within the hour, else its usual price
-- when the item sells there every day), or nil.
function P.houseOffer(ctx, item, n)
    local HR = NS.HouseRules
    if not (HR and HR.buyOffer) then return nil end
    local o = HR.buyOffer(ctx, item, n)
    if o and (o.count or 0) >= n then return o end
    return nil
end

---------------------------------------------------------------------------------------------------
-- Gear for every playing character (GEAR-24, GEAR-30, PROF-11..13, PROF-21, GEAR-28).

local function minUpgrade(view, char)
    local s = view:get('settings', char)
    if s and s.minUpgrade then return s.minUpgrade end
    local a = view:get('settings', 'account')
    return a and a.minUpgrade or (NS.Gear and NS.Gear.MIN_UPGRADE) or 50
end

-- Where a piece would go for a wearer and what it gains over what will be worn (held upgrades already on,
-- GEAR-03): {group, slot, score, base, gain}, or nil when it is no upgrade worth making (GEAR-02: 50%,
-- an empty slot takes anything) or cannot be weighed yet (never on a guess, GEAR-19).
local function upgradeFor(view, W, item, info)
    local G = NS.Gear
    local w, d = W.d.w, W.d
    local req = info.req or 0
    -- GEAR-20a (11-17: Brawler's Leather Boots, level 17, +101% for Bumblewit at 24, never planned: "i can't believe
    -- i'm not wearing them right now"; "Upgrade decides, crafts"): a craft has no level cutoff; it stays while it
    -- clears the minimum upgrade over what is worn (GEAR-02). House buys keep GEAR-20's 5 levels.
    if req > w.level then return nil end
    if G.skillNeed and G.skillNeed(w.skills, info) == 'none' then return nil end              -- GEAR-05c: not his
    -- the slots this kind of piece fits, once per wearer and kind (a fit reads only the item's class, equip
    -- location and subclass): none unless it is the wearer's own armor type (GEAR-05/06)
    local fk = tostring(info.class) .. ':' .. tostring(info.equip) .. ':' .. tostring(info.sub)
    W.fits = W.fits or {}
    local fits = W.fits[fk]
    if not fits then
        fits = {}
        for _, gk in ipairs(G.ownType(w.class, w.level, info) and U.keys(d.groups) or {}) do
            local res = d.groups[gk]
            if res.final and not res.grp.paused then
                for _, s in ipairs(res.grp.slots) do
                    if res.grp.fit(info, s) then fits[#fits + 1] = {gk = gk, s = s, base = res.final[s]} end
                end
            end
        end
        W.fits[fk] = fits
    end
    local best
    for _, f in ipairs(fits) do
        local sc = G.score(view, w, item, f.s)
        local base = f.base
        if sc and base ~= nil then
            local gain
            if base == G.EMPTY then gain = math.huge elseif base > 0 then gain = (sc - base) / base end
            if gain and (base == G.EMPTY or gain * 100 >= W.min) then
                if not best or gain > best.gain then
                    best = {group = f.gk, slot = f.s, score = sc, base = base, gain = gain}
                end
            end
        end
    end
    return best
end

-- The account's crafted gear, worked out once a plan: {craft = {[crafter] = {jobs}}, buy = {[wearer] =
-- {buys}}, skill = {[leveler] = {[prof] = skill}}}.
function P.gearPlan(ctx)
    return memo(ctx, 'gear', function()
        local G = NS.Gear
        local out = {craft = {}, buy = {}, skill = {}}
        if not G then return out end
        local view, hold = ctx.view, ctx.out.holdingsOf
        local chars = P.playing(ctx)
        -- GEAR-17a: a wand for a wand class's ranged slot leads its money-list step
        local function wandFor(c, slot)
            local id = view:get('identity', c)
            return (G.isWandSlot and G.isWandSlot(slot, type(id) == 'table' and id.class or nil)) or nil
        end
        -- GEAR-28: never made twice: one the wearer holds anywhere, or a free spare anyone holds, covers it.
        -- A spare goes to its wearer by mail (MAIL-09's want); BANK-22: a piece made here for another
        -- character and kept in the bank is such a spare, so it comes out for the mail, never made again.
        local wearerHas, spare = {}, {}
        for _, c in ipairs(chars) do
            wearerHas[c] = {}
            for _, h in ipairs(hold(c)) do
                local k = key(h.item)
                wearerHas[c][k] = true
                if not h.bound and h.place ~= 'worn' then spare[k] = true end
            end
        end
        local wearers = {}
        for _, c in ipairs(chars) do
            local d = G.own(view, c, hold)
            if d and d.w and d.w.eqKnown then wearers[#wearers + 1] = {char = c, d = d, min = minUpgrade(view, c)} end
        end
        if #wearers == 0 then return out end
        -- GEAR-30: the best piece per wearer and slot, whoever makes it
        local best, order = {}, {}
        local function consider(cr, prof, spell, r, src, W, up, cost)
            local slotKey = (up.group:find('^hands') and ('hand' .. up.slot)) or up.group
            local k = W.char .. '|' .. slotKey
            local cur = best[k]
            local better = not cur or up.score > cur.up.score
                or (up.score == cur.up.score and (cost < cur.cost or (cost == cur.cost and (cr < cur.crafter
                    or (cr == cur.crafter and tostring(spell) < tostring(cur.spell))))))
            if better then
                if not cur then order[#order + 1] = k end
                best[k] = {crafter = cr, prof = prof, spell = spell, r = r, src = src, wearer = W.char, up = up, cost = cost}
            end
        end
        for _, cr in ipairs(chars) do
            local cctx = ctxFor(ctx, cr)
            local rec = view:get('recipes', cr)
            for _, prof in ipairs(U.keys(rec or {})) do
                local book = rec[prof]
                if type(book) == 'table' then
                    local s = P.skill(cctx, prof, book) or 0
                    for spell, r in P.each(book) do
                        tick()
                        if type(r) == 'table' and r.item and type(r.reagents) == 'table' and #r.reagents > 0 then
                            local info = G.infoOf(view, r.item)
                            local rk = info and key(r.item)
                            if info and G.isGear(r.item, info) and not spare[rk] then
                                -- known, or learnable now by the profession's leveler (PROF-13: at the trainer first)
                                local src, ok = nil, r.learned
                                if not ok and P.levels(view, cr, prof) and RC() then
                                    -- CRATE-19: else a recipe the crafter's Merchant's Favor buys (its own gear only)
                                    src = RC().source(cctx, prof, r) or (RC().favorSource and RC().favorSource(cctx, prof, r))
                                    -- a pattern's skill is not read: only one the window already colours
                                    ok = src ~= nil and src.ready and ((src.kind == 'trainer' and (src.skill or 0) <= s)
                                        or (src.kind ~= 'trainer' and r.diff ~= nil))
                                end
                                if ok and hasTools(cctx, r) then
                                    local cost
                                    -- CRATE-19: what binds on pickup (a Favor recipe's gear) is the crafter's own
                                    local ownOnly = (src and src.own) or info.bind == 1
                                    for _, W in ipairs(wearers) do
                                        if not wearerHas[W.char][rk] and not (ownOnly and W.char ~= cr) then
                                            local up = upgradeFor(view, W, r.item, info)
                                            if up then
                                                cost = cost or (P.cost(cctx, r, 1) + (src and src.cost or 0))
                                                consider(cr, prof, spell, r, src, W, up, cost)
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
            -- PROF-12: leveling the profession to reach a wearable piece counts as gear (the leveler's
            -- trainer lessons above its skill that make an upgrade)
            for _, prof in ipairs(U.keys(P.CRAFTS)) do
                local book = P.book(view, cr, prof)
                if book and P.levels(view, cr, prof) and RC() then
                    local s = P.skill(cctx, prof, book) or 0
                    for _, L in pairs(RC().lessons(cctx, prof).byItem) do
                        if L.skill and L.skill > s and L.item then
                            local item = tostring(L.item)
                            local info = G.infoOf(view, item)
                            if info and G.isGear(item, info) then
                                for _, W in ipairs(wearers) do
                                    if not wearerHas[W.char][item] and upgradeFor(view, W, item, info) then
                                        out.skill[cr] = out.skill[cr] or {}
                                        local cur = out.skill[cr][prof]
                                        if not cur or L.skill < cur then out.skill[cr][prof] = L.skill end
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
        -- GEAR-25, GEAR-26: the house's best piece for a slot (Rules/Gear.lua, GEAR-22) against the best a crafter
        -- of ours makes for it: the crafted piece wins when about as good (within 10%) and no dearer, or better;
        -- otherwise the house's, and the craft for that slot leaves the plan ("look first if i can craft items
        -- for way cheaper first ... or if its cheaper to just buy at the auction", 11-13). The house fills every
        -- slot no crafter of ours covers ("and yes buy for slots my crafter can't cover absolutely"); a piece
        -- for a later level never takes a slot a crafter fills now.
        out.house = {}
        local dropped = {}
        local picks = G.housePicks and G.housePicks(ctx) or {}
        for _, c in ipairs(chars) do
            local mine = picks[c] or {}
            for _, sk in ipairs(U.keys(mine)) do
                local h = mine[sk]
                local k = c .. '|' .. sk
                local b = best[k]
                local houseWins = true
                if b then
                    if h.tier ~= 'gear' then
                        houseWins = false
                    else
                        local cost = b.cost
                        local same = P.houseOffer(ctxFor(ctx, c), b.r.item, 1)      -- PROF-21: or bought when cheaper
                        if same and same.cost < cost then cost = same.cost end
                        local alike = b.up.score >= h.score * G.ALIKE - 1e-9 and h.score >= b.up.score * G.ALIKE - 1e-9
                        if alike then houseWins = cost > h.price else houseWins = h.score > b.up.score end
                    end
                end
                if houseWins then
                    if b then dropped[k] = true end
                    out.house[c] = out.house[c] or {}
                    table.insert(out.house[c], h)
                end
            end
        end
        -- PROF-21: the house first: bought when cheaper than the parts and the recipe's fee
        for _, k in ipairs(order) do
            if not dropped[k] then
                local b = best[k]
                local W = b.wearer
                local whose = (W == b.crafter) and 'your' or (short(W) .. "'s")
                local why = G.upgradeText({base = b.up.base, gain = b.up.gain, slot = b.up.slot}, whose)
                local house = P.houseOffer(ctxFor(ctx, W), b.r.item, 1)
                if house and house.cost < b.cost then
                    out.buy[W] = out.buy[W] or {}
                    table.insert(out.buy[W], {item = b.r.item, count = 1, tier = 'gear', slot = b.up.slot, gain = b.up.gain,
                        lead = wandFor(W, b.up.slot),                                    -- GEAR-17a
                        why = why .. ': cheaper at the house than making it'})
                else
                    out.craft[b.crafter] = out.craft[b.crafter] or {}
                    table.insert(out.craft[b.crafter], {purpose = 'gear', tier = 'gear', prof = b.prof, spell = b.spell, r = b.r,
                        product = b.r.item, n = 1, learned = b.r.learned and true or false, src = b.src, forChar = W,
                        slot = b.up.slot, gain = b.up.gain, why = why, lead = wandFor(W, b.up.slot)})   -- GEAR-17a
                end
            end
        end
        -- GEAR-17: weapons first (GEAR-17a: a wand before them), then the biggest upgrade
        for _, list in pairs(out.craft) do
            table.sort(list, function(a, b)
                local wa, wb = a.lead and 0 or (G.WEAPON_SLOTS[a.slot] and 1 or 2), b.lead and 0 or (G.WEAPON_SLOTS[b.slot] and 1 or 2)
                if wa ~= wb then return wa < wb end
                if a.gain ~= b.gain then return a.gain > b.gain end
                return tostring(a.product) < tostring(b.product)
            end)
        end
        return out
    end)
end

---------------------------------------------------------------------------------------------------
-- Bags for everyone (BAG-12, BAG-13).

-- BAG-12a (11-20, Sparkwright at level 3 with 76c and four bag slots waiting on his own gold for 8-slot satchels:
-- "just buy and mail the best bags we can afford"): the character playing buys at the house (or a vendor) for every
-- plain bag slot on the account, with its spare gold after training: of the sizes sold (bigger than the tailor's own,
-- or cheaper than making it), the one that adds the most slots for that gold, the bigger on a tie. BAG-10's
-- allocation then mails each bag to whoever gains the most (its own slots first). {p, k, size, gain, covered = {[slot]
-- = true}, whom}, or nil.
-- opts (MONEY-13b): only = function(char) the slots it buys for; empty = true: only its empty slots; hold = false: the
-- buyer's training savings count; skip = slots already bought for; spent = gold already spent on them.
function P.bagBuy(ctx, a, prices, best, each, buyer, opts)
    opts = opts or {}
    local view = ctx.view
    local list = {}
    for _, c in ipairs(a.chars) do
        if not resting(view, c) and (not opts.only or opts.only(c)) then
            for _, s in ipairs((a.slots[c] or {}).plain or {}) do
                if not (opts.skip and opts.skip[s]) and not (opts.empty and (s.size or 0) > 0) then
                    list[#list + 1] = {s = s, char = c}
                end
            end
        end
    end
    table.sort(list, function(x, y)
        if x.s.size ~= y.s.size then return x.s.size < y.s.size end
        return tostring(x.char) < tostring(y.char)
    end)
    local bctx = ctxFor(ctx, buyer)
    local gold = ((NS.Money and NS.Money.spare and NS.Money.spare(bctx)) or bctx:money()) - (opts.spent or 0)
    if opts.hold ~= false and NS.Train and NS.Train.trainingHold then gold = gold - NS.Train.trainingHold(bctx) end
    local pick
    for _, size in ipairs(U.keys(prices)) do
        local p = prices[size]
        if p.price and p.price > 0 and (not best or size > best.size or not each or p.price < each) then
            local afford = math.floor(math.max(0, gold) / p.price)
            local k, gain, covered, whom = 0, 0, {}, {}
            for _, e in ipairs(list) do
                if k >= afford or e.s.size >= size then break end
                k, gain = k + 1, gain + (size - e.s.size)
                covered[e.s] = true
                whom[e.char] = (whom[e.char] or 0) + 1
            end
            if k > 0 and (not pick or gain > pick.gain or (gain == pick.gain and size > pick.size)) then
                pick = {p = p, k = k, size = size, gain = gain, covered = covered, whom = whom}
            end
        end
    end
    return pick
end

-- BAG-12: the tailor makes its biggest plain bag for every smaller bag slot on the account, minus bags held
-- or on the way (the bags' own allocation, BAG-10, already gave those); a house or vendor bag of that size
-- or bigger that is cheaper than the parts is bought instead (BAG-12a: by the character playing, for all).
-- BAG-13: reagent bags the same way, one for every character's reagent slot. The tailor is Tailoring's
-- leveler, else whoever knows the biggest bag.
function P.bagPlan(ctx)
    return memo(ctx, 'bags', function()
        local B, BK = NS.Bag, NS.Bank
        local out = {craft = {}, buy = {}}
        if not (B and B.allocate) then return out end
        local view = ctx.view
        local a = B.allocate(ctx)
        local worn = B.wornSizes(ctx)
        local lead = P.leveler(view, 'Tailoring')
        local prices = BK and BK.bagPrices and BK.bagPrices(ctx, worn) or {}
        local buyer = ctx.out and ctx.out.current                                  -- BAG-12a
        if buyer and (resting(view, buyer) or not ctx:fact('identity', buyer)) then buyer = nil end
        for _, kind in ipairs({'plain', 'reagent'}) do
            local best
            for _, c in ipairs(a.chars) do
                if not resting(view, c) then
                    local cctx = ctxFor(ctx, c)
                    for spell, r in P.each(P.book(view, c, 'Tailoring') or {}) do
                        if type(r) == 'table' and r.learned and r.item and type(r.reagents) == 'table' and #r.reagents > 0
                                and B.bagKind(ctx, r.item) == kind and hasTools(cctx, r) then
                            local size = B.bagSize(ctx, r.item, worn)
                            local rank = (c == lead) and 0 or 1
                            if size and (not best or size > best.size or (size == best.size and (rank < best.rank
                                    or (rank == best.rank and c < best.char)))) then
                                best = {char = c, spell = spell, r = r, size = size, rank = rank}
                            end
                        end
                    end
                end
            end
            local each = best and P.cost(ctxFor(ctx, best.char), best.r, 1)
            -- BAG-12a: the house's bags, bought by the character playing for every plain slot
            local covered = {}
            if kind == 'plain' and buyer then
                local function names(pick)
                    local o = {}
                    for _, c in ipairs(U.keys(pick.whom)) do
                        o[#o + 1] = ((c == buyer) and 'you' or short(c)) .. (pick.whom[c] > 1 and (' ' .. pick.whom[c]) or '')
                    end
                    return table.concat(o, ', ')
                end
                out.buy[buyer] = out.buy[buyer] or {}
                -- MONEY-13b: a character under level 10 first, before any training savings (the training tier): its
                -- empty slots only (MONEY-13c: a bigger bag over one it wears waits behind the savings like any other)
                local lim = NS.Planner and NS.Planner.STARTER_LEVEL or 10
                local first = P.bagBuy(ctx, a, prices, best, each, buyer, {hold = false, empty = true, only = function(c)
                    local id = ctx:fact('identity', c)
                    return (id and id.level or lim) < lim
                end})
                local spent = 0
                if first then
                    covered, spent = first.covered, first.k * first.p.price
                    table.insert(out.buy[buyer], {item = first.p.item, count = first.k, tier = 'training', npc = first.p.npc,
                        starter = true, why = string.format('Setting up %s first: %d-slot bags, the best we can afford (mailed on)',
                            names(first), first.size)})
                end
                local pick = P.bagBuy(ctx, a, prices, best, each, buyer, {skip = covered, spent = spent})
                if pick then
                    for s in pairs(pick.covered) do covered[s] = true end
                    table.insert(out.buy[buyer], {item = pick.p.item, count = pick.k, tier = 'gear', npc = pick.p.npc,
                        why = string.format('The best bags we can afford: %d-slot, for %s (mailed on)', pick.size, names(pick))})
                end
            end
            if best then
                -- the cheapest bag the house or a vendor has of that size or bigger (plain bags only: BAG-11
                -- prices one bag a size)
                local buy
                if kind == 'plain' and not buyer then
                    for _, size in ipairs(U.keys(prices)) do
                        local p = prices[size]
                        if size >= best.size and (not buy or p.price < buy.price) then buy = p end
                    end
                end
                local made, whom = 0, {}
                for _, c in ipairs(a.chars) do
                    local slots = not resting(view, c) and a.slots[c] and a.slots[c][kind]
                    local n = 0
                    for _, s in ipairs(slots or {}) do if s.size < best.size and not covered[s] then n = n + 1 end end
                    if n > 0 then
                        if buy and buy.price < each then
                            out.buy[c] = out.buy[c] or {}
                            table.insert(out.buy[c], {item = buy.item, count = n, tier = 'gear', npc = buy.npc,
                                why = string.format('A %d-slot bag for a smaller bag slot: cheaper bought than made', buy.size)})
                        else
                            made = made + n
                            whom[#whom + 1] = (c == best.char) and 'you' or short(c)
                        end
                    end
                end
                if made > 0 then
                    out.craft[best.char] = out.craft[best.char] or {}
                    table.insert(out.craft[best.char], {purpose = 'bag', tier = 'gear', prof = 'Tailoring', spell = best.spell,
                        r = best.r, product = best.r.item, n = made, learned = true,
                        why = string.format('%d-slot %s for %s', best.size, kind == 'reagent' and 'reagent bags' or 'bags',
                            table.concat(whom, ', '))})
                end
            end
        end
        return out
    end)
end

---------------------------------------------------------------------------------------------------
-- Skill: the next craft of each profession on the pace (PROF-01, PROF-04, PROF-07, PROF-14..19, PROF-31).

-- A recipe's colour now: the window's own (PROF-31), else a guess from the skill its lesson needs.
local function colourOf(ctx, prof, r, s)
    if r.diff then return r.diff end
    local L = RC() and RC().lessonFor(ctx, prof, r)
    if not L or not L.skill or L.skill > s then return nil end
    local d = s - L.skill
    if d < P.GUESS.orange then return 'orange' end
    if d < P.GUESS.yellow then return 'yellow' end
    return nil
end

-- PROF-18: the points an unlearned recipe can still give, so its fee is spread over them.
local function pointsLeft(ctx, prof, r, d, s)
    local yellow = P.SPAN.yellow * P.CHANCE.yellow
    if d == 'orange' then
        local L = RC() and RC().lessonFor(ctx, prof, r)
        local used = (L and L.skill and s >= L.skill) and (s - L.skill) or 0
        return math.max(1, P.SPAN.orange - used) + yellow
    elseif d == 'yellow' then
        return yellow
    end
    return math.max(1, P.SPAN.yellow * P.CHANCE.green)
end

-- PROF-15a: what one craft's product gives back: the vendor's price, or half the house's reliable net, the more.
function P.giveBack(ctx, r)
    local item = r and r.item and tostring(r.item)
    if not item then return 0 end
    local qty = math.max(1, tonumber(r.qty) or 1)
    local vendor = ctx:vendorPrice(item) or 0
    local house = math.floor((ctx:worth(item) or 0) * 0.95 * 0.5)
    return math.max(vendor, house) * qty
end

-- The cheapest real cost a point (PROF-15) for `gap` points: the recipe, how many crafts, its colour.
-- Greens only when no orange or yellow gives the point and a recipe waits higher up (PROF-14). Getting
-- ahead spends nothing at the house (MONEY-07: paid from profits): only held parts and vendor ones.
function P.pick(ctx, prof, book, s, m, gap, tier, sim)
    -- PROF-07a: `sim` = {s0, used, held}: a later step of the path, at skill s reached from s0
    local held = sim and sim.held or heldOnce(ctx)
    local s0 = sim and sim.s0 or s
    local function candidates(allowGreen, gp)
        local list = {}
        for spell, r in P.each(book) do
            tick()
            if type(r) == 'table' and r.item and type(r.reagents) == 'table' and #r.reagents > 0
                    and not (sim and sim.used[spell]) then
                local d = (s ~= s0) and P.colourAt(ctx, prof, r, spell, s0, s) or colourOf(ctx, prof, r, s)
                local chance = d and P.CHANCE[d]
                if chance and (d ~= 'green' or allowGreen) and hasTools(ctx, r) then
                    local src, ok = nil, r.learned
                    if not ok and RC() then
                        src = RC().source(ctx, prof, r)
                        ok = src ~= nil and src.ready and (src.kind ~= 'trainer' or (src.skill or 0) <= s0)
                    end
                    if ok then
                        local per = chance * math.max(1, tonumber(r.skillUps) or 1)
                        local n = math.ceil(math.min(gp, P.BATCH) / per)
                        local total, pocket, houseOnly = P.cost(ctx, r, n, held)
                        if not (tier == 'ahead' and houseOnly) then
                            local fee = src and src.cost or 0
                            -- PROF-15a (11-19, the auction house analysis; 21 Lesser Magic Wands made for skill lost their
                            -- deposits): what the product gives back counts against the cost, the vendor's price or half
                            -- the house's reliable net (a sale isn't sure), whichever is more
                            local back = P.giveBack(ctx, r) * n
                            local perPoint = math.max(0, total - back) / (n * per) + fee / pointsLeft(ctx, prof, r, d, s)
                            list[#list + 1] = {spell = spell, r = r, n = n, d = d, src = src, perPoint = perPoint,
                                pocket = pocket + fee, fee = fee}
                        end
                    end
                end
            end
        end
        return list
    end
    local list = candidates(false, gap)
    if #list == 0 and RC() and not sim then                  -- a green only as the path's first step
        local unlock = RC().nextUnlock(ctx, prof, s, m)
        if unlock then list = candidates(true, math.min(gap, unlock - s)) end
    end
    if #list == 0 then return nil end
    local cheapest
    for _, c in ipairs(list) do if not cheapest or c.perPoint < cheapest then cheapest = c.perPoint end end
    -- PROF-16: within 10% of the cheapest, the one the bags and bank already pay for wins
    local best
    for _, c in ipairs(list) do
        if c.perPoint <= cheapest * (1 + P.WITHIN) + 1e-9 then
            if not best or c.pocket < best.pocket or (c.pocket == best.pocket and (c.perPoint < best.perPoint
                    or (c.perPoint == best.perPoint and tostring(c.spell) < tostring(best.spell)))) then
                best = c
            end
        end
    end
    return best
end

-- PROF-07a: the colour a recipe will have at skill t, from the one it shows at s0: the colours its window
-- showed (bands: the lowest skill seen yellow, green, grey), else the spans from its lesson's skill
-- (PROF-18's medians). A guess: the button stops a chain that turns green early (PROF-14a).
function P.colourAt(ctx, prof, r, spell, s0, t)
    local d0 = colourOf(ctx, prof, r, s0)
    if t <= s0 or d0 == nil or d0 == 'grey' then return d0 end
    local b = (ctx.view:get('bands', prof) or {})[spell] or {}
    if d0 == 'green' then return (b.greyMin and t >= b.greyMin) and 'grey' or 'green' end
    local Y = b.yellowMin
    if d0 == 'yellow' then Y = math.min(Y or s0, s0)
    elseif not Y or Y <= s0 then
        local L = RC() and RC().lessonFor(ctx, prof, r)
        Y = (L and L.skill and L.skill <= s0) and (L.skill + P.SPAN.orange) or (s0 + math.floor(P.SPAN.orange / 2))
        if Y <= s0 then Y = s0 + 1 end
    end
    local G = b.greenMin
    if not G then
        G = Y + P.SPAN.yellow
        if b.yellowMax and G <= b.yellowMax then G = b.yellowMax + 1 end
    end
    if G <= s0 then G = s0 + 1 end
    if t >= G then return 'green' end
    if t >= Y then return 'yellow' end
    return 'orange'
end

-- PROF-07a: the points a pick gives from skill t before it turns green (or reaches top), and the crafts.
local function span(ctx, prof, r, spell, s0, t, top)
    local ups = math.max(1, tonumber(r.skillUps) or 1)
    local crafts, x = 0, t
    while x < top do
        local c = P.CHANCE[P.colourAt(ctx, prof, r, spell, s0, x) or '']
        if not c or c < P.CHANCE.yellow then break end
        crafts = crafts + 1 / (c * ups)
        x = x + 1
    end
    return x - t, math.ceil(crafts - 1e-9)
end

-- PROF-07a (11-17: "the whole catch up if we can afford it, or up to what we can afford"): a catch-up
-- (to the pace line, or to a wearable piece) is planned as one path: each step the cheapest point at the
-- skill the steps before reach, made until it turns green, so one trainer stop learns every lesson and
-- one bank or house trip brings every part. The walk keeps the steps the gold covers (P.walk). Getting
-- ahead stays one batch (PROF-07); a green stays the first step alone (PROF-14).
P.PATH_STEPS = 6          -- steps a path plans at most (ours)
-- PROF-62a (11-20, the overhaul: "if so build it"): with Forever's recipe list in the addon the path is the profession's
-- route (Rules/Routes.lua): each step a stretch of it, made by the leveler, its first batch what a step falls back to
-- when the gold is short (PROF-07a); getting ahead is one batch and spends nothing at the house (MONEY-07); a green
-- stands alone (PROF-14). A recipe not learned yet comes with its lesson or pattern (its source); one the window has
-- never shown is planned from Forever's list until it is learned.
-- The route a character's profession follows: the 150 push's craft by the gold it takes up front (PROF-70), else the
-- usual one (by what it nets).
function P.routeOf(ctx, prof, char, opts)
    local RT = NS.Routes
    char = char or ctx.char
    if NS.Push and NS.Push.isPushCraft(ctx, char, prof) then return NS.Push.route(ctx, prof, char) end
    return RT.cached(ctxFor(ctx, char), prof, char, RT.GOAL, opts)
end

function P.routePath(ctx, prof, book, s, m, top, tier)
    local RT = NS.Routes
    -- one route to the profession's end (the stockpile's too), cut at the path's top
    local route = P.routeOf(ctx, prof, ctx.char, {noHouse = tier == 'ahead' or nil})
    local out = {}
    for _, sg in ipairs(route.segments or {}) do
        if #out >= P.PATH_STEPS or sg.from >= top then break end
        local c = sg.c
        local r, spell = c and c.entry, c and c.spell
        if not r and c then
            local g = {}
            for i, x in ipairs(c.r.parts) do g[i] = {item = tostring(x.item), count = x.count} end
            r = {name = c.r.name, item = tostring(c.r.id), reagents = g, qty = c.qty, learned = false}
            spell = 'route:' .. c.r.name
        end
        if not r then break end
        local learned = r.learned and true or false
        local src = (not learned) and c.src or nil
        if not learned and not src then break end                 -- nothing teaches it: the path ends there
        local crafts = sg.to > top and RT.craftsBetween(route, sg.from, top) or sg.crafts
        local n = math.max(1, math.ceil(crafts - 1e-6))
        local batch = math.max(1, math.ceil(math.min(sg.batch or crafts, crafts) - 1e-6))
        local pk = {spell = spell, r = r, n = n, d = sg.colour, src = src, chain = #out + 1, batchN = batch, from = sg.from,
            route = true}
        out[#out + 1] = pk
        if tier == 'ahead' or sg.colour == 'green' then                 -- PROF-07, PROF-14
            pk.n, pk.chain, pk.batchN = batch, nil, nil
            break
        end
    end
    if #out == 1 then out[1].chain, out[1].batchN = nil, nil end
    return out
end

function P.path(ctx, prof, book, s, m, top, tier)
    local RT = NS.Routes
    if RT and RT.recipes and RT.recipes(prof)[1] then return P.routePath(ctx, prof, book, s, m, top, tier) end
    local first = P.pick(ctx, prof, book, s, m, top - s, tier)
    if not first then return {} end
    if tier == 'ahead' or first.d == 'green' then return {first} end
    local held, used, out, t, pk = U.copy(heldOnce(ctx)), {}, {}, s, first
    while pk and #out < P.PATH_STEPS do
        tick()
        local pts, n = span(ctx, prof, pk.r, pk.spell, s, t, top)
        if pts <= 0 then break end
        pk.batchN = pk.n                       -- one batch: what a first step falls back to when gold is short
        pk.n = math.max(1, n)
        pk.chain, pk.from = #out + 1, t
        out[#out + 1] = pk
        used[pk.spell] = true
        for _, g in ipairs(pk.r.reagents) do held[g.item] = math.max(0, (held[g.item] or 0) - pk.n * g.count) end
        t = t + pts
        if t >= top then break end
        pk = P.pick(ctx, prof, book, t, m, top - t, tier, {s0 = s, used = used, held = held})
    end
    return out
end

---------------------------------------------------------------------------------------------------
-- A character's crafts, before the walk.

-- CAMP-04: how a camp item this character makes is got this visit: {how = 'craft'|'house', n (crafts),
-- need, why}, or nil when none is due (CAMP-05) or its recipe is not read. Made unless the house sells the
-- few it needs for less than their parts (buy if cheaper than crafting).
function P.campChoice(ctx, item)
    return memo(ctx, 'camp:' .. ctx.char .. ':' .. tostring(item), function()
        local Camp = NS.Camp
        if not (Camp and Camp.plan) then return nil end
        local need = (Camp.plan(ctx).making or {})[item] or 0
        local m = need > 0 and P.makes(ctx, ctx.char)[item]
        if not m then return nil end
        local n = math.ceil(need / math.max(1, m.r.qty or 1))
        local full = Camp.countOf and Camp.countOf(item) or 5
        local why = Camp.whyText and Camp.whyText(item, full - need) or string.format('A camp item you make and place: five in your bags (%d of %d)', full - need, full)
        local house = P.houseOffer(ctx, item, need)
        if house and house.cost < P.cost(ctx, m.r, n) then return {how = 'house', n = n, need = need, why = why} end
        return {how = 'craft', n = n, need = need, why = why}
    end)
end

function P.specs(ctx)
    return memo(ctx, 'specs:' .. ctx.char, function()
        local view, char = ctx.view, ctx.char
        local specs = {}
        local function add(s) specs[#specs + 1] = s end
        local rec = view:get('recipes', char) or {}

        -- CAMP-04, CAMP-05: the camp items this character makes and places are made here, through the craft
        -- plan, so their parts are asked for like any craft's; bought instead when the house is cheaper
        -- (11-16: "Make 5 First Aid Kit" waited on 15 Linen Bandage and 5 Spring Water nothing asked for)
        for item, m in U.spairs(P.makes(ctx, char)) do
            tick()                                                     -- 11-21 (Ashgrove's stutter report): one an item
            local c = P.campChoice(ctx, item)
            if c and c.how == 'craft' then
                add({purpose = 'camp', tier = 'fight', prof = m.prof, spell = m.spell, r = m.r, product = item,
                    n = c.n, learned = true, why = c.why})
            end
        end

        -- PROF-22: quest objectives its recipes make are always done: made, or bought at the house when
        -- cheaper; the bank's come out (BAG-05 keeps them in the bags)
        local done = {}
        for item, m in U.spairs(P.makes(ctx, char)) do
            tick()
            local need = ctx:questNeed(item)
            if need > 0 and not done[item] then
                done[item] = true
                local shortN = need - ctx:held(item)
                if shortN > 0 then
                    local n = math.ceil(shortN / math.max(1, m.r.qty or 1))
                    local house = P.houseOffer(ctx, item, shortN)
                    if house and house.cost < P.cost(ctx, m.r, n) then
                        P.addBuy(ctx, char, {item = item, count = shortN, tier = 'must', why = 'For your quest: cheaper at the house'})
                    else
                        add({purpose = 'quest', tier = 'must', prof = m.prof, spell = m.spell, r = m.r, product = item,
                            n = n, learned = true, why = string.format('For your quest (%d of %d)', need - shortN, need)})
                    end
                end
            end
        end

        -- FIGHT-04c (11-27: "Ashgrove but only the appropriate potion if he can, highest level"): the alchemist makes each
        -- playing character's top healing potion, 5 each, less what they hold; its parts never from the house
        local Fi = NS.Fight
        if Fi and Fi.potionOrders then
            for _, item in ipairs(U.keys(Fi.potionOrders(ctx))) do
                local o = Fi.potionOrders(ctx)[item]
                local m = o.maker == char and P.makes(ctx, char)[item]
                if m then
                    local names = {}
                    for _, c in ipairs(o.whom) do names[#names + 1] = (c == char) and 'you' or short(c) end
                    local request = math.max(0, o.count - o.held)
                    if request > 0 then
                        add({purpose = 'supply', tier = 'fight', prof = m.prof, spell = m.spell, r = m.r, product = item,
                            request = request, n = math.ceil(request / math.max(1, m.r.qty or 1)), learned = true,
                            noHouse = true, why = string.format('Healing potions for %s (%d each)', table.concat(names, ', '),
                                Fi.POTION_COUNT)})
                    end
                end
            end
        end

        -- MONEY-02c (11-21, the 150 push: "everything goes on hold"; "3. pause their crafting and send gold"): while a
        -- push runs, a character crafts only for fighting and its quests (above), and the push character its push crafts
        local Push = NS.Push
        local leveling = Push and Push.leveling(ctx)                                               -- PROF-72
        local pushOn = (Push and Push.target(ctx) ~= nil) or leveling

        -- BAG-12, BAG-13: bags for the account, if this is the tailor
        if not pushOn then
            for _, s in ipairs((P.bagPlan(ctx).craft or {})[char] or {}) do add(s) end
        end

        -- GEAR-24: crafted gear for every playing character
        local gp = P.gearPlan(ctx)
        if not pushOn then
            for _, s in ipairs(gp.craft[char] or {}) do add(s) end
        end

        -- PROF-01: skill, a goal of its own; the pace line (PROF-04), gear reached by skill (PROF-12)
        local level = ctx:level()
        for _, prof in ipairs(U.keys(rec)) do
            tick()
            local book = rec[prof]
            if type(book) == 'table' and P.CRAFTED[prof] and P.levels(view, char, prof) and not leveling   -- PROF-72
                    and (not pushOn or Push.isPushCraft(ctx, char, prof)) then                     -- MONEY-02c
                local s, m = P.skill(ctx, prof, book)
                if s and m and m > 0 then
                    local line = P.line(level)
                    local gearAt = gp.skill[char] and gp.skill[char][prof]
                    local tier, top
                    -- PROF-04d: a craft under 150 climbs there now, on the legacy tier (gear crafting resumes past it)
                    local legacyTo = P.CRAFTS[prof] and math.min(P.LEGACY_PUSH, m) or nil
                    if legacyTo and s < legacyTo then tier, top = 'legacy', legacyTo
                    elseif gearAt and gearAt > s and s < m then tier, top = 'gear', math.min(gearAt, m)
                    elseif s < math.min(line, m) then tier, top = 'prof', math.min(line, m)
                    elseif s < m then tier, top = 'ahead', math.min(m, s + P.BATCH) end
                    if tier then
                        for _, pk in ipairs(P.path(ctx, prof, book, s, m, top, tier)) do
                            local at = pk.from or s
                            local why
                            if tier == 'legacy' then
                                why = string.format('%s skill %d of %d: the legacy point at %d', prof, at, top, P.LEGACY_PUSH)
                            elseif tier == 'gear' then
                                why = string.format('%s skill %d of %d, to make gear you can wear', prof, at, top)
                            elseif tier == 'prof' then
                                why = string.format('%s skill %d of %d for your level', prof, at, top)
                            else
                                why = string.format('%s skill %d, getting ahead (cap %d)', prof, s, m)
                            end
                            add({purpose = 'skill', tier = tier, prof = prof, spell = pk.spell, r = pk.r, product = pk.r.item,
                                skillTo = top,                                            -- FIGHT-03a: the skill it reaches
                                n = pk.n, learned = pk.r.learned and true or false, src = pk.src, colour = pk.d,
                                chain = pk.chain, batchN = pk.batchN,                     -- PROF-07a
                                -- MAIL-29: a primary profession before a secondary one; PROF-04f: Cooking,
                                -- Fishing, First Aid
                                rank = P.profRank(prof), why = why})
                        end
                    end
                end
            end
        end

        -- PROF-66a: leftovers of what our crafts make, crafted on into something that sells for more
        if pushOn then return specs end                                                            -- MONEY-02c
        for _, s in ipairs(P.onward(ctx)) do add(s) end

        -- PROF-24: a crafting cooldown that is ready: free gold, run it (only when the product sells for
        -- more than its parts)
        for _, prof in ipairs(U.keys(rec)) do
            local book = rec[prof]
            if type(book) == 'table' then
                for spell, r in P.each(book) do
                    if type(r) == 'table' and r.learned and r.cooldown and r.cooldown <= ctx.now and r.item
                            and type(r.reagents) == 'table' and #r.reagents > 0 and hasTools(ctx, r) then
                        local cost = P.cost(ctx, r, 1)
                        local sells = (ctx:usual(r.item) or 0) * (r.qty or 1) * 0.95
                        if sells > cost then
                            add({purpose = 'cooldown', tier = 'ahead', prof = prof, spell = spell, r = r, product = r.item,
                                n = 1, learned = true, why = 'Cooldown ready: free gold, run it'})
                        end
                    end
                end
            end
        end
        return specs
    end) or {}
end

-- PROF-66, PROF-66a (11-20, the overhaul's leftovers: "as long as no other profession needs them or they can't be crafted into
-- something to sell for more"): what our crafts make, held beyond what this character's routes keep (PROF-64) and not
-- wanted by another character's profession (MAIL-11's homes), is crafted on when a recipe this character knows turns
-- it into something that sells for more: the product at the house's reliable price less its cut (DATA-04: it sells at
-- least once a day) against the leftovers at what they would sell for and the other parts at a vendor's price (held
-- leftovers only, nothing bought at the house), the gain at least P.ONWARD_MIN and 10% of the parts. At most
-- P.ONWARD_MAX crafts a visit. What it makes is sold by the selling rules.
P.ONWARD_MIN = 50          -- copper a craft gains at least (ours)
P.ONWARD_SHARE = 0.10      -- and a tenth of what its parts are worth (ours)
P.ONWARD_MAX = 10          -- crafts a visit (ours)
local function made(ctx)
    return memo(ctx, 'madeByUs', function()
        local set = {}
        for _, c in ipairs(P.playing(ctx)) do
            for _, book in pairs(ctx.view:get('recipes', c) or {}) do
                tick()  -- OTHER-14 (11-27): a pause
                for _, r in P.each(type(book) == 'table' and book or {}) do
                    if type(r) == 'table' and r.item then set[key(r.item)] = true end
                end
            end
        end
        return set
    end) or {}
end
local function saleValue(ctx, item)
    local v = ctx:vendorPrice(item) or 0
    local w = ctx:worth(item) or 0
    return math.max(v, math.floor(w * 0.95))
end
function P.onward(ctx)
    return memo(ctx, 'onward:' .. ctx.char, function()
        local out = {}
        local held = heldCounts(ctx, ctx.char)
        local keep = P.holdNeeds(ctx).need
        local homes = P.materialHomes(ctx)
        local ours = made(ctx)
        local function spare(item)
            if not ours[item] then return 0 end
            for _, e in ipairs(homes[item] or {}) do if e.to ~= ctx.char then return 0 end end
            local k = keep[item] or 0
            if k == math.huge then return 0 end
            return math.max(0, (held[item] or 0) - k)
        end
        local rec = ctx:mine('recipes') or {}
        local used = {}
        for _, prof in ipairs(U.keys(rec)) do
            local book = rec[prof]
            for spell, r in P.each(type(book) == 'table' and book or {}) do
                tick()  -- OTHER-14 (11-27): a pause
                if type(r) == 'table' and r.learned and r.item and type(r.reagents) == 'table' and #r.reagents > 0
                        and hasTools(ctx, r) and not used[key(r.item)] then
                    local product = key(r.item)
                    local worth = ctx:worth(product) or 0
                    local qty = math.max(1, tonumber(r.qty) or 1)
                    local n, parts, leftover, ok = P.ONWARD_MAX, 0, nil, worth > 0
                    for _, g in ipairs(r.reagents) do
                        if not ok then break end
                        local item = key(g.item)
                        local s = spare(item)
                        if s >= g.count then
                            n = math.min(n, math.floor(s / g.count))
                            parts = parts + saleValue(ctx, item) * g.count
                            leftover = leftover or item
                        else
                            local v = ctx:vendorBuyPrice(item)
                            if v then parts = parts + v * g.count else ok = false end
                        end
                    end
                    local gain = math.floor(worth * 0.95) * qty - parts
                    if ok and leftover and n > 0 and gain >= math.max(P.ONWARD_MIN, parts * P.ONWARD_SHARE) then
                        used[product] = true
                        out[#out + 1] = {purpose = 'onward', tier = 'ahead', prof = prof, spell = spell, r = r, product = product,
                            n = n, learned = true,
                            why = string.format('Your leftover %s made into %s sells for more: about %s a craft against %s',
                                tostring(ctx:name(leftover)), tostring(ctx:name(product)), U.money(math.floor(worth * 0.95) * qty), U.money(parts))}
                    end
                end
            end
        end
        return out
    end) or {}
end

-- Buys the plan makes instead of crafts (PROF-21, PROF-22), by the character they are for.
function P.addBuy(ctx, char, b)
    local m = memos[ctx.view]
    if not m then m = {}; memos[ctx.view] = m end
    m.buys = m.buys or {}
    m.buys[char] = m.buys[char] or {}
    table.insert(m.buys[char], b)
end
function P.buysFor(ctx)
    local out = {}
    P.specs(ctx)                                   -- its own quest buys
    for _, b in ipairs((P.gearPlan(ctx).buy or {})[ctx.char] or {}) do out[#out + 1] = b end
    for _, b in ipairs((P.bagPlan(ctx).buy or {})[ctx.char] or {}) do out[#out + 1] = b end
    local m = memos[ctx.view]
    for _, b in ipairs(m and m.buys and m.buys[ctx.char] or {}) do out[#out + 1] = b end
    return out
end

---------------------------------------------------------------------------------------------------
-- The walk: crafts in plan order, against what the character holds and its gold (MONEY-24, MONEY-22,
-- BANK-11, BANK-13, PROF-20, PROF-23).

local function sortSpecs(specs)
    for i, s in ipairs(specs) do s.seq = s.seq or i end
    table.sort(specs, function(a, b)
        local ta, tb = TIER_RANK[a.tier], TIER_RANK[b.tier]
        if ta ~= tb then return ta < tb end
        if (a.lead and 0 or 1) ~= (b.lead and 0 or 1) then return a.lead and true or false end   -- GEAR-17a: a wand
        local ga, gb = P.GROUP[a.purpose] or 9, P.GROUP[b.purpose] or 9
        if ga ~= gb then return ga < gb end
        -- MAIL-29, PROF-04f: a profession's whole path before the next profession's (Cooking's before First Aid's)
        if (a.rank or 1) ~= (b.rank or 1) then return (a.rank or 1) < (b.rank or 1) end
        if (a.chain or 1) ~= (b.chain or 1) then return (a.chain or 1) < (b.chain or 1) end   -- PROF-07a
        return a.seq < b.seq
    end)
    return specs
end

function P.walk(ctx, specs)
    local char = ctx.char
    local pool = heldCounts(ctx, char)
    local bpool = heldCounts(ctx, char, 'bags')
    local gold = NS.Money and NS.Money.spare and NS.Money.spare(ctx) or ctx:money()
    -- MONEY-02, MONEY-09: what training holds is never a craft's (the planner holds it from every buy below it);
    -- MONEY-02c: during the 150 push only the training due now comes before it
    local pushOn = NS.Push and NS.Push.target(ctx) ~= nil
    if pushOn and NS.Train and NS.Train.dueHold then gold = gold - NS.Train.dueHold(ctx)
    elseif NS.Train and NS.Train.trainingHold then gold = gold - NS.Train.trainingHold(ctx) end
    -- MONEY-02d (11-21, the 150 push): the push character's path goes as far as the account's gold, the others' spare
    -- mailed to it when its buys need it; Merchant's Favor waits meanwhile
    local Push = NS.Push
    local pushT = Push and Push.target(ctx)
    local isTarget = pushT ~= nil and pushT.char == char
    if isTarget then gold = gold + Push.pool(ctx) end
    -- CRATE-04: Merchant's Favor comes next, with up to half of what is left: the crafts never plan on it
    if not pushT and NS.Crate and NS.Crate.hold then gold = gold - NS.Crate.hold(ctx, gold) end
    local pushFarmed = {}
    -- MONEY-09a: a big gear upgrade may also use the savings for spells 2 or more levels away
    local T = NS.Train
    local lend = T and T.lendable and T.lendable(ctx) or 0
    local starved = false
    local out = {}
    local n = 0

    local function process(spec, depth, unit)
        n = n + 1
        local c = {}
        for k, v in pairs(spec) do c[k] = v end
        c.key = char .. ':' .. tostring(spec.spell) .. ':' .. spec.purpose .. ':' .. n
        c.parts = {}
        local qty = math.max(1, spec.r.qty or 1)
        if spec.request then
            -- PROF-23: what the maker already holds spare is mailed, not made again
            local have = math.max(0, math.min(pool[spec.product] or 0, spec.request))
            pool[spec.product] = (pool[spec.product] or 0) - have
            c.n = math.ceil((spec.request - have) / qty)
            if c.n <= 0 then return 0 end
        end
        local buy = (not spec.learned and spec.src and spec.src.cost) or 0
        for _, g in ipairs(spec.r.reagents) do
            local need = c.n * g.count
            local have = math.max(0, math.min(pool[g.item] or 0, need))
            pool[g.item] = (pool[g.item] or 0) - have
            local inBags = math.max(0, math.min(bpool[g.item] or 0, have))
            bpool[g.item] = (bpool[g.item] or 0) - inBags
            local p = {item = g.item, per = g.count, need = need, held = have, bags = inBags, short = need - have}
            if p.short > 0 then
                local cost, from = price(ctx, g.item)
                if spec.noHouse and from == 'house' then                  -- FIGHT-04c: never bought at the house
                    local v = ctx:vendorBuyPrice(g.item)
                    cost, from = v, v and 'vendor' or nil
                end
                local m = depth < 2 and P.makes(ctx, char)[g.item]
                if m and P.leatherFromLeather(ctx, g.item, m.r) and P.someoneSkins(ctx) then m = nil end   -- FARM-24
                local makeCost = m and m.spell ~= spec.spell and P.unitMake(ctx, m)
                if makeCost and (not cost or makeCost < cost) then
                    -- PROF-20: made from its own parts (a bolt from cloth), before the craft that uses it
                    p.how = 'make'
                    local sub = {purpose = spec.purpose, tier = spec.tier, prof = m.prof, spell = m.spell, r = m.r,
                        product = g.item, n = math.ceil(p.short / math.max(1, m.r.qty or 1)), learned = true,
                        rank = spec.rank, forChar = spec.forChar, sub = true, chain = spec.chain,
                        why = 'For ' .. tostring(c.n) .. ' ' .. tostring(ctx:name(spec.product)) .. ': ' .. tostring(spec.why)}
                    buy = buy + process(sub, depth + 1, unit)
                else
                    local mk = P.maker(ctx, g.item)
                    if mk and (not cost or mk.unit + P.STAMP / p.short < cost) then
                        p.how, p.maker = 'mail', mk.char                  -- PROF-23: the maker's step
                    elseif cost then
                        p.how, p.price, p.from = 'buy', cost, from        -- MONEY-22: the house or a vendor
                        buy = buy + cost * p.short
                    else
                        p.how = 'gather'                                  -- MONEY-22: gathered, crafted or farmed
                    end
                end
            end
            c.parts[#c.parts + 1] = p
        end
        unit[#unit + 1] = c
        return buy
    end

    local dropped = {}
    for _, spec in ipairs(specs) do
      tick()
      if not (spec.chain and spec.chain > 1 and dropped[spec.prof]) then
        local unit = {}
        local savePool, saveBags = spec.chain and U.copy(pool), spec.chain and U.copy(bpool)
        local buy = process(spec, 0, unit)
        local short = buy > 0 and (starved or buy > gold)
        -- PROF-07a: a path reaches only as far as gold and held parts do; a part to gather keeps the
        -- step to one batch, as before (gathering asks stay doable: "this is just too much")
        local farm = false
        for _, c in ipairs(unit) do
            for _, p in ipairs(c.parts) do if p.how == 'gather' and p.short > 0 then farm = true end end
        end
        -- PROF-71 (11-21: "buy whatever we can first and tell me what to farm and as i farm i'll be making gold and getting
        -- material and the new gold can buy more"): past the account's gold, the push's next steps are farmed: their
        -- parts are asked of gathering and farming (never bought), at most Push.FARM_STEPS steps a craft
        local pushStep = isTarget and spec.purpose == 'skill' and spec.tier == 'legacy' and not spec.sub
        if spec.chain and (short or farm) and pushStep and spec.chain > 1
                and (pushFarmed[spec.prof] or 0) < Push.FARM_STEPS then
            pushFarmed[spec.prof] = (pushFarmed[spec.prof] or 0) + 1
            if short then starved = true end
            -- one batch a step (PROF-07: gathering asks stay doable; 11-21: "Copper Ore: 187 more")
            if spec.batchN and spec.n > spec.batchN then
                pool, bpool = savePool, saveBags
                local one = {}
                for k, v in pairs(spec) do one[k] = v end
                one.n = spec.batchN
                unit = {}
                buy = process(one, 0, unit)
            end
        elseif spec.chain and (short or farm) then
            pool, bpool = savePool, saveBags
            if spec.chain > 1 then
                -- PROF-07a: the path goes as far as the gold: this step and the rest wait (no gather asks)
                dropped[spec.prof], unit, buy = true, nil, 0
                if short then starved = true end
            elseif spec.batchN and spec.n > spec.batchN then
                -- a first step the gold does not cover gathers one batch, as before (MONEY-24, PROF-07)
                local one = {}
                for k, v in pairs(spec) do one[k] = v end
                one.n = spec.batchN
                dropped[spec.prof] = true
                unit = {}
                buy = process(one, 0, unit)
            else
                dropped[spec.prof] = true
                unit = {}
                buy = process(spec, 0, unit)
            end
        end
        -- MONEY-24: whole crafts only, in plan order; once the gold stops covering a whole craft, it and
        -- every craft after it gather their own parts (AH-46: a craft's parts bought whole or not at all)
        local needsGold = buy > 0
        -- MONEY-09a: only for gear the crafter wears itself (its own spell savings, never lent to another's piece)
        local big = spec.purpose == 'gear' and spec.tier == 'gear' and (spec.forChar == nil or spec.forChar == char)
            and T and T.bigUpgrade and T.bigUpgrade(spec.gain) or false
        if needsGold then
            local extra = big and lend or 0                                   -- MONEY-09a
            if not starved and buy <= gold + extra then
                local fromGold = math.min(buy, math.max(0, gold))
                gold = gold - fromGold
                lend = lend - (big and (buy - fromGold) or 0)
            else starved = true end
        end
        -- PROF-52b: what this unit's crafts make this visit; a part's own craft comes before the craft that uses it
        local madeNow = {}
        for _, c in ipairs(unit or {}) do
            c.noBuy = (needsGold and starved) or nil
            c.lend = big or nil                                               -- MONEY-09a: its parts may borrow
            -- BANK-11: what can be made this visit: held parts, and bought ones while the gold covers them
            local k, kb, kv = c.n, c.n, c.n
            for _, p in ipairs(c.parts) do
                local avail = p.held + ((p.how == 'buy' and not c.noBuy) and p.short or 0)
                k = math.min(k, math.floor(avail / p.per))
                kb = math.min(kb, math.floor(p.bags / p.per))
                kv = math.min(kv, math.floor((avail + (p.how == 'make' and madeNow[p.item] or 0)) / p.per))
            end
            -- PROF-32: an unlearned recipe is never craftable
            c.k = c.learned and math.max(0, k) or 0
            c.kBags = c.learned and math.max(0, kb) or 0
            -- BANK-11a: one learned at a trainer this visit is made this visit too (PROF-01 decides "here")
            local soon = not c.learned and c.src and c.src.kind == 'trainer' and c.src.ready
            c.kSoon = soon and math.max(0, k) or 0
            -- PROF-52b: counting the parts its own sub-crafts make this visit too (the bolts before the pants): its tools
            -- and its other parts come out of the bank on the first stop; its row still waits for those parts (PROF-20)
            c.kVisit = (c.learned or soon) and math.max(0, kv) or 0
            -- a craft that makes no item (an enchant) is no part of another: nothing to count (11-24, his report: "table
            -- index is nil" here stopped every character's profession rules in Stormwind)
            if c.kVisit > 0 and c.product ~= nil then
                madeNow[c.product] = (madeNow[c.product] or 0) + c.kVisit * math.max(1, tonumber(c.r and c.r.qty) or 1)
            end
            out[#out + 1] = c
        end
        -- PROF-20a (11-22, his partner sent across Ironforge's forges to "Make 14 Copper Bar" for Bronze Bars for Aquadynamic
        -- Fish Attractors with no Tin Ore at all: "had her go to groum to make copper bars but there was nothing in her bag
        -- to make them"): a part's own craft is made this visit only as far as the craft it is for is made this visit
        -- (none while that one cannot be made), what is held of the part counted first
        local top = unit and unit[#unit]
        if top and not top.sub then
            for _, c in ipairs(unit) do if c.sub then c.forNow = 0 end end
            local function demand(c, crafts, depth)
                if crafts <= 0 or depth > 4 then return end
                for _, p in ipairs(c.parts) do
                    if p.how == 'make' then
                        local want = math.max(0, crafts * p.per - p.held)
                        for _, sc in ipairs(unit) do
                            if sc.sub and sc ~= c and sc.product == p.item then
                                local n = math.min(sc.kVisit or 0,
                                    math.ceil(want / math.max(1, tonumber(sc.r and sc.r.qty) or 1)))
                                sc.forNow = sc.forNow + n
                                demand(sc, n, depth + 1)
                                break
                            end
                        end
                    end
                end
            end
            demand(top, top.kVisit or 0, 0)
        end
      end
    end
    return out
end

-- A character's own crafts walked (no parts for others): what it asks other makers for (PROF-23).
function P.baseWalk(ctx)
    return memo(ctx, 'base:' .. ctx.char, function()
        return P.walk(ctx, sortSpecs(P.specs(ctx)))
    end) or {}
end

-- PROF-23: the parts the other playing characters' plans ask this character to make.
function P.requests(ctx)
    local maker = ctx.char
    return memo(ctx, 'requests:' .. maker, function()
        local asks, order = {}, {}
        for _, a in ipairs(P.playing(ctx)) do
            tick()
            if a ~= maker then
                for _, c in ipairs(P.baseWalk(ctxFor(ctx, a))) do
                    for _, p in ipairs(c.parts) do
                        if p.how == 'mail' and p.maker == maker and p.short > 0 then
                            local q = asks[p.item]
                            if not q then q = {count = 0, tier = c.tier, whos = {}, names = {}}; asks[p.item] = q; order[#order + 1] = p.item end
                            q.count = q.count + p.short
                            if TIER_RANK[c.tier] < TIER_RANK[q.tier] then q.tier = c.tier end
                            if not q.whos[a] then q.whos[a] = true; q.names[#q.names + 1] = short(a) end
                        end
                    end
                end
            end
        end
        local specs = {}
        local makes = P.makes(ctx, maker)
        for _, item in ipairs(order) do
            local q, m = asks[item], makes[item]
            if m then
                specs[#specs + 1] = {purpose = 'part', tier = q.tier, prof = m.prof, spell = m.spell, r = m.r, product = item,
                    request = q.count, n = 0, learned = true,
                    why = string.format('For %s: %d, mailed once made', table.concat(q.names, ', '), q.count)}
            end
        end
        return specs
    end) or {}
end

-- PROF-28b: the skill this plan's own skill crafts reach this visit: what can be made now (held parts and
-- bought ones the gold covers, BANK-11), and what a trainer here teaches and is made this visit (BANK-11a),
-- a point a craft by its colour's chance (11-17: the bracers took Blacksmithing 100 to 110, and the 110
-- plans waiting in the bank took a second trip).
function P.reach(ctx, prof)
    local s = ctx:skill(prof) or 0
    local gain = 0
    for _, c in ipairs((P.plan(ctx) or {}).crafts or {}) do
        if c.prof == prof and c.purpose == 'skill' and not c.sub then
            local made = math.max(c.k or 0, c.kSoon or 0)
            local ch = P.CHANCE[c.colour or '']
            if made > 0 and ch then gain = gain + made * ch * math.max(1, tonumber(c.r and c.r.skillUps) or 1) end
        end
    end
    return s + math.floor(gain + 1e-9)
end

-- The plan for this character: its crafts and the parts others asked for, walked together; the lessons
-- and patterns its unlearned recipes need (PROF-13, PROF-29, AH-56).
function P.plan(ctx)
    return memo(ctx, 'plan:' .. ctx.char, function()
        local specs = {}
        for _, s in ipairs(P.specs(ctx)) do specs[#specs + 1] = s end
        for _, s in ipairs(P.requests(ctx)) do specs[#specs + 1] = s end
        local crafts = P.walk(ctx, sortSpecs(specs))
        local plan = {crafts = crafts, lessons = {}, recipeBuys = {}}
        local seenL, seenB, gearLesson = {}, {}, {}
        for _, c in ipairs(crafts) do
            local src = not c.learned and c.src
            if src then
                local what = 'To make ' .. tostring(ctx:name(c.product)) .. ': ' .. tostring(c.why)
                -- PROF-29a: a lesson the route learns later is no trip until the trainer teaches it (skill and level)
                if src.kind == 'trainer' and src.lesson and not seenL[src.lesson] and src.ready ~= false then
                    seenL[src.lesson] = true
                    plan.lessons[#plan.lessons + 1] = {lesson = src.lesson, cost = src.cost, npcs = src.npcs,
                        profession = c.prof, tier = c.tier, why = what}
                    if c.tier == 'gear' then gearLesson[c.prof] = true end
                elseif (src.kind == 'house' or src.kind == 'vendor') and src.item and not seenB[src.item] then
                    seenB[src.item] = true
                    plan.recipeBuys[#plan.recipeBuys + 1] = {item = src.item, tier = c.tier, recipe = c.r.name,
                        profession = c.prof, why = what}
                end
            end
        end
        -- PROF-13: recipes for picked gear are learned at the trainer before anything is crafted for skill
        for _, c in ipairs(crafts) do
            if c.purpose == 'skill' and gearLesson[c.prof] then c.wait = 'learn the gear recipe first' end
        end
        return plan
    end)
end

---------------------------------------------------------------------------------------------------
-- The bags (BAG-30).

function P.bagsFull(ctx)
    local bags = ctx:mine('bags')
    if not bags or not (NS.Bag and NS.Bag.freeSlots) then return false end
    return NS.Bag.freeSlots(bags) <= 0
end

-- BAG-30a (11-17, Bumblewit at 1 free slot of 56: "trying to have me make 25 boots.... with full bags"): how many of a
-- craft the bags take, made one after another: each product needs a slot (less the room in its own stacks), and
-- each stack of a part used up frees one. The parts counted are those in the bags now. Unknown stack sizes: no
-- limit (decided on nothing, Q-ITEM-02).
function P.fitCount(ctx, c, count)
    local bags = ctx:mine('bags')
    if not bags or not (NS.Bag and NS.Bag.freeSlots) or count <= 0 then return count end
    local free = NS.Bag.freeSlots(bags)
    local pi = ctx:info(c.product)
    if not (pi and pi.stack) then return count end
    local ps = math.max(1, pi.stack)
    local prodPart = 0
    local parts = {}
    for _, h in ipairs(ctx:stacks('bags')) do
        if h.item == c.product and not h.reagentBag then prodPart = prodPart + math.max(0, ps - (h.count or 1)) end
    end
    for _, p in ipairs(c.parts or {}) do
        local mi = ctx:info(p.item)
        if mi and mi.stack and (p.per or 0) > 0 then
            local held, stacks = 0, 0
            for _, h in ipairs(ctx:stacks('bags')) do
                if h.item == p.item and not h.reagentBag then held, stacks = held + (h.count or 1), stacks + 1 end
            end
            if stacks > 0 then parts[#parts + 1] = {per = p.per, held = held, stacks = stacks, size = math.max(1, mi.stack)} end
        end
    end
    local fit = 0
    for n = 1, count do
        local need = math.max(0, math.ceil((n - prodPart) / ps))
        local freed = 0
        for _, m in ipairs(parts) do
            local left = math.max(0, m.held - n * m.per)
            freed = freed + math.max(0, m.stacks - math.ceil(left / m.size))
        end
        if need - freed > free then break end
        fit = n
    end
    return fit
end

-- PROF-01a (11-18: "i dont' want a bunch of crafted items in my bag when i'm out questing"): out of a city, how many
-- of a craft to make so that the bags end with more free slots than they have now (the same count as P.fitCount: each
-- product needs a slot less the room in its own stacks, each stack of a part used up frees one); 0 when none does.
function P.freeingCount(ctx, c, count)
    if (count or 0) <= 0 then return 0 end
    local pi = ctx:info(c.product)
    if not (pi and pi.stack) then return 0 end
    local ps = math.max(1, pi.stack)
    local prodPart = 0
    for _, h in ipairs(ctx:stacks('bags')) do
        if h.item == c.product and not h.reagentBag then prodPart = prodPart + math.max(0, ps - (h.count or 1)) end
    end
    local parts = {}
    for _, p in ipairs(c.parts or {}) do
        local mi = ctx:info(p.item)
        if not (mi and mi.stack) then return 0 end                      -- decided on nothing (Q-ITEM-02)
        if (p.per or 0) > 0 then
            local held, stacks = 0, 0
            for _, h in ipairs(ctx:stacks('bags')) do
                if h.item == p.item and not h.reagentBag then held, stacks = held + (h.count or 1), stacks + 1 end
            end
            parts[#parts + 1] = {per = p.per, held = held, stacks = stacks, size = math.max(1, mi.stack)}
        end
    end
    local best = 0
    for n = 1, count do
        local need = math.max(0, math.ceil((n - prodPart) / ps))
        local freed = 0
        for _, m in ipairs(parts) do
            local left = math.max(0, m.held - n * m.per)
            freed = freed + math.max(0, m.stacks - math.ceil(left / m.size))
        end
        if freed - need >= 1 then best = n end
    end
    return best
end

-- The product stacks onto a stack already in the bags with room (Q-CRAFT-14).
function P.stacksOnto(ctx, item)
    local i = ctx:info(item)
    local stack = i and i.stack or 1
    if stack <= 1 then return false end
    local n = ctx:held(item, 'bags')
    return n > 0 and n % stack ~= 0
end

---------------------------------------------------------------------------------------------------
-- The rules.

-- Station crafts (PROF-33): an anvil or a forge is at the blacksmith trainer. PROF-33b: a fire in a
-- capital, where no campfire may be placed (11-16: "you can't place a campfire in a city"), is a fire
-- cooked at there before (Game/ExecCraft.lua records it), else the cooking trainer's; elsewhere a
-- campfire kit from the bags makes one where he stands (PROF-33a): no place.
local function stationPlace(ctx, station)
    local s = tostring(station or ''):lower()
    if (s:find('anvil', 1, true) or s:find('forge', 1, true)) and RC() then
        local npcs = RC().trainers(ctx, 'Blacksmithing')
        if #npcs > 0 then return {kind = 'trainer', npcs = npcs} end
    elseif s:find('fire', 1, true) then
        local where = ctx:where()
        if not where.capital then return nil end
        for _, p in ipairs(ctx:fact('place', 'fire') or {}) do
            if p.map == where.map then return {kind = 'fire'} end
        end
        local npcs = RC() and RC().trainers(ctx, 'Cooking') or {}
        if #npcs > 0 then return {kind = 'trainer', npcs = npcs} end
    end
    return nil
end
P.stationPlace = stationPlace

local function merged(base, extra)
    local t = {}
    for k, v in pairs(base) do t[k] = v end
    for k, v in pairs(extra) do t[k] = v end
    return t
end

-- PROF-01 (the main id of the craft plan; with PROF-11, PROF-21, PROF-22, PROF-23, PROF-38, GEAR-24,
-- BAG-12, BAG-13, BAG-30, BANK-11, BANK-13, MONEY-24): every planned craft becomes wants for its parts and
-- a craft reminder (BUILD-D). In a town the parts of what can be made this visit come into the bags
-- (BANK-11); what the plan needs beyond this visit stays where it is, its own (BANK-13); a part another
-- character makes comes only by mail (PROF-23); a part bought only while the gold covers the whole craft
-- (MONEY-24), else gathered (noBuy). One reminder a craft: the profession says what is next, not the
-- path (PROF-38).
-- PROF-01b (11-20: "still selling my linen cloth"; Sparkwright knows Rough Dynamite, which takes Linen Cloth, while his
-- Engineering path asks only Rough Blasting Powder for now): a character that levels a profession keeps, of each
-- material a recipe it knows still gives skill with (the game's colour: orange, yellow or green), up to one stack
-- from being sold or vendored; more than that goes the usual way.
-- PROF-01d (11-20: "is a crafter needs copper for himself that craft keeps it until its no longer needed. for
-- gathers, whoever needs it to level their profession gets it first"; "1. yes. 2. yes."): no longer one stack. Of each
-- material a known recipe still gives skill with, the character keeps what that recipe takes until it stops giving
-- skill at a yellow chance or better (the crafts the path would make, PROF-17's chances, to the profession's cap), the
-- most any one recipe takes; what it smelts itself into such a part (PROF-01c) the same, for the parts it makes. Its
-- own stacks are claimed before any other character's want (the planner's order), so only the rest goes on.
-- PROF-01f (11-20: "what's your plan to get sparkwright to 150? ... how many copper bars am i going to need for sure? ...
-- miners can SMELT. so sparkwright can SMELT too"): the hold looks along the whole climb, not one known recipe. While a
-- profession is under its goal (150 for a craft, PROF-04d; else its cap), every material a recipe of its window uses
-- (learned or the trainer's, whose lesson is within the goal) that is not grey yet is kept, all of it: the climb takes
-- more than any count the path sees today (Engineering to 150: about 150 Copper Bars, half of them as bronze with
-- about 65 Tin). The ore it smelts such a bar from itself is kept the same. A recipe gone grey frees its materials.
function P.holdNeeds(ctx)
    return memo(ctx, 'holdNeeds:' .. ctx.char, function()
        local rec = ctx:mine('recipes') or {}
        local need, why = {}, {}
        local function want(item, text)
            if not need[item] then need[item], why[item] = math.huge, text end
        end
        local RT = NS.Routes
        for _, prof in ipairs(U.keys(rec)) do
            local book = rec[prof]
            if type(book) == 'table' and P.CRAFTED[prof] and P.levels(ctx.view, ctx.char, prof) then
                local s, m = P.skill(ctx, prof, book)
                local goal = (P.CRAFTS[prof] and math.max(P.LEGACY_PUSH, m or 0)) or m
                if s and RT and RT.recipes(prof)[1] then
                    -- PROF-64: the whole profession's route: each material it uses (its parts, what it makes on the way
                    -- and theirs), as much as it uses, to the profession's end; two professions' needs add up
                    if s < RT.GOAL then
                        local route = P.routeOf(ctx, prof, ctx.char)                              -- PROF-70
                        for item, n in pairs(route.uses or {}) do
                            local k = math.ceil(n - 1e-6)
                            if k > 0 then
                                if need[item] ~= math.huge then need[item] = (need[item] or 0) + k end
                                why[item] = why[item] or string.format('%s to %d: the route uses %d', prof, RT.GOAL, k)
                            end
                        end
                    end
                elseif s and goal and s < goal then
                    for _, r in P.each(book) do
                        tick()  -- OTHER-14 (11-27): a pause
                        if type(r) == 'table' and type(r.reagents) == 'table' and r.diff ~= 'grey' and r.diff ~= nil then
                            local L = not r.learned and RC() and RC().lessonFor(ctx, prof, r)
                            if r.learned or (L and (L.skill or 0) <= goal) then
                                local what = tostring(r.name or ctx:name(r.item))
                                for _, g in ipairs(r.reagents) do
                                    want(g.item, string.format('%s to %d: %s and more use it', prof, goal, what))
                                    -- PROF-01c: what it makes that part from itself (its own ore, its own smelting)
                                    local own = P.makes(ctx, ctx.char)[g.item]
                                    if own and own.r and own.r ~= r then
                                        for _, x in ipairs(own.r.reagents or {}) do
                                            want(x.item, string.format('%s to %d: you smelt it into %s for %s and more',
                                                prof, goal, tostring(ctx:name(g.item)), what))
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
        return {need = need, why = why}
    end) or {need = {}, why = {}}
end
NS.Rules.add{id = 'PROF-01b', title = 'Keep the materials of known skill-up recipes',
    wants = function(ctx)
        local held = heldOnce(ctx)
        local h = P.holdNeeds(ctx)
        -- PROF-01g (11-22, his partner's Copper Ore, Copper Bars and Tin Ore kept for "Engineering to 300" while the route's
        -- next craft, Aquadynamic Fish Attractor getting ahead, went short of them and asked the house and gathering for
        -- more): what this character's own planned crafts use of its held materials is theirs (PROF-01 keeps it, BANK-13);
        -- the stockpile keeps the rest
        local using = {}
        local plan = P.plan(ctx)
        for _, c in ipairs(plan and plan.crafts or {}) do
            for _, p in ipairs(c.parts or {}) do
                local k = tostring(p.item)
                using[k] = (using[k] or 0) + (p.held or 0)
            end
        end
        -- PROF-01h (11-22, Ashgrove at the Ironforge bank with his Alchemy fish and vials and his Enchanting dust still in
        -- the bags: "why is all the stuff in my bags saved for later not going into the bank?"): what is kept for later
        -- waits in the bank (BANK-05: crafting materials go in the bank); a craft of this visit takes its share out
        for _, item in ipairs(U.keys(h.need)) do
            local have = (held[item] or 0) - (using[tostring(item)] or 0)
            if have > 0 then
                ctx:keep{item = item, count = math.min(have, h.need[item]), where = 'bank', tier = 'prof', why = h.why[item]}
            end
        end
    end}

NS.Rules.add{id = 'PROF-01', title = 'Your crafts',
    wants = function(ctx)
        local plan = P.plan(ctx)
        if not plan then return end
        -- PROF-01a (11-18: "when i'm out questing i want to focus on questing... i want to separate it from questing"):
        -- crafting is a city's (a town with a bank); a questing town is the field's
        local town = ctx.current and ctx:inCity()
        local field = ctx.current and not town
        local full = P.bagsFull(ctx)
        local tools = {}
        -- BANK-11a: a recipe whose trainer is in this town, its fee covered, is made this visit: its parts
        -- come out on the same bank stop as the rest, not on a second trip after the lesson. 11-17: Simple
        -- Kilt learned at 04:26, its bolts taken from the bank at 04:27 ("bank > trainer > bank")
        local spare = NS.Money and NS.Money.spare and NS.Money.spare(ctx) or ctx:money()
        local zone = ctx:where().zone
        local function learnsHere(c)
            if not town or c.learned or c.wait or math.max(c.kSoon or 0, c.kVisit or 0) <= 0 or (c.src.cost or 0) > spare then
                return false
            end
            for _, npc in ipairs((RC() and RC().open(ctx, c.prof, c.src.npcs)) or c.src.npcs or {}) do
                local f = ctx:fact('trainer', npc)
                local z = f and f.place and f.place.zone
                if not z then
                    local g = ctx:ref('guide.npcs', npc)
                    local gz = g and ctx:ref('guide.zones', g[3])
                    z = gz and gz[1]
                end
                if z and z == zone then return true end
            end
            return false
        end
        -- PROF-52b: how many of a craft are made this visit, its parts' own crafts counted (a recipe learned here too)
        local function visitK(c)
            if not town then return 0 end
            local k
            if c.learned then k = c.kVisit or c.k or 0
            else k = learnsHere(c) and (c.kVisit or c.kSoon or 0) or 0 end
            if c.sub and c.forNow then k = math.min(k, c.forNow) end                -- PROF-20a
            return k
        end
        -- PROF-04e (11-20: "whoever needs it to level their profession gets it first"; two who need it: "the one furthest
        -- behind their level's pace", "2. yes."): a skill craft's parts are ordered by how far its profession is
        -- behind its level's pace (PROF-04), the furthest behind first, before any other character's in the tier
        local rec = ctx:mine('recipes') or {}
        local pace = P.line(ctx:level())
        for i, c in ipairs(plan.crafts) do
            -- PROF-01i (11-28, Ashgrove's "Make 1 nil" and "Buy 34 Lesser Magic Essence: For 34 item nil": Enchant Bracer -
            -- Minor Spirit for skill): a craft that makes no item (an enchant) is named by its recipe
            local name = c.product ~= nil and ctx:name(c.product) or (c.r and c.r.name) or ('spell ' .. tostring(c.spell))
            local what = string.format('For %d %s: %s', c.n, tostring(name), tostring(c.why))
            local order = i
            if c.purpose == 'skill' then
                local s = P.skill(ctx, c.prof, rec[c.prof])
                order = i - 1000 * math.max(0, pace - (tonumber(s) or 0))
            end
            -- MAIL-29, PROF-04f: a primary craft's parts first, then Cooking's, Fishing's, First Aid's
            order = order + 1e7 * P.profRank(c.prof)
            for _, p in ipairs(c.parts) do
                local base = {item = p.item, tier = c.tier, order = order, craft = c.key, why = what, noBuy = c.noBuy,
                    lend = c.lend, lead = c.lead, noHouse = c.noHouse,       -- MONEY-09a; GEAR-17a; FIGHT-04c
                    exact = (c.purpose == 'supply') or nil}                   -- MAIL-05b: not in full stacks
                -- BANK-11: what is made this visit comes into the bags (taken, bought, collected)
                -- PROF-52b: a part its own craft makes this visit comes from that craft, not the bank
                local now = math.min(visitK(c) * p.per, p.held + ((p.how == 'buy' and not c.noBuy) and p.short or 0))
                if now > 0 then ctx:want(merged(base, {count = now, where = 'bags'})) end
                -- BANK-13: what is held for later crafts stays where it is, this character's own
                local heldRest = math.max(0, p.held - now)
                if heldRest > 0 then ctx:keep(merged(base, {count = heldRest, where = 'any'})) end
                -- what is still short for later: another character's make comes by mail (PROF-23); gathered,
                -- crafted or farmed when nobody sells it or the gold no longer covers the craft (MONEY-22,
                -- MONEY-24); bought in the next town; made by its own sub-craft (nothing to ask). In a town a
                -- part is bought only once its craft can be made this visit.
                local shortRest = p.need - now - heldRest
                if shortRest > 0 then
                    if p.how == 'mail' then
                        ctx:want(merged(base, {count = shortRest, where = 'any', onlyMail = true}))
                    elseif p.how == 'gather' or (p.how == 'buy' and (c.noBuy or not town)) then
                        ctx:want(merged(base, {count = shortRest, where = 'any'}))
                    end
                end
            end
            -- PROF-52b (11-22, his partner in Stormwind: "you had no idea the arclite spanner wasn't in my bags i had to run
            -- back. at the bank you didn't even have me put it in my bags"): a craft made this visit, whether its recipe is
            -- learned here or it is a later step of its path, takes its tools out with its parts, not only the next craft
            if visitK(c) > 0 then
                for _, t in ipairs(c.r.tools or {}) do
                    local tk = tostring(t)
                    if not tools[tk] and ctx:held(tk) > 0 then
                        tools[tk] = true
                        ctx:keep{item = tk, count = 1, where = 'bags', tier = c.tier, craft = c.key,
                            why = 'A tool for ' .. tostring(name)}
                    end
                end
            end
            -- the reminder: only for the character being played, a recipe learned (PROF-32)
            local count = 0
            -- PROF-38: the profession says what is next: a path's later steps fetch their parts now, but
            -- show once the step before is made (PROF-07a)
            -- PROF-38a (11-22, his partner at Therum Deepforge with the Copper and Tin Bars for 5 Bronze Bars and their
            -- Bronze Framework in her bags, sent to the bank instead: "when she gets to craft at the anvil you don't have
            -- her craft everything she can possibly craft while she's there"): in a city every step of the path whose
            -- parts are here shows, in the path's order (the next step still first); out of one only the next
            if ctx.current and c.learned and not c.wait and ((c.chain or 1) == 1 or town) then
                if town then count = c.k
                    if c.sub and c.forNow then count = math.min(count, c.forNow) end    -- PROF-20a
                elseif field and not c.r.station and #(c.r.tools or {}) == 0 then
                    -- PROF-01a: out of a city only what needs no tool and frees bag room ("to free up bag space")
                    count = P.freeingCount(ctx, c, c.kBags)
                end
            end
            local later = 0                                     -- BAG-30a: what waits for the bags' room
            if count > 0 then
                local stacks = P.stacksOnto(ctx, c.product)
                local grey
                local fit = P.fitCount(ctx, c, count)
                if fit <= 0 and not stacks then
                    if field then count = 0 else grey = 'Bags full: make room first' end   -- BAG-30
                elseif fit < count then
                    later, count = count - fit, fit
                end
                if count > 0 then
                    local parts = {}
                    for _, p in ipairs(c.parts) do parts[#parts + 1] = {item = p.item, count = count * p.per} end
                    -- tools ride along so the craft waits for the bank's take of one too (CITY-09, PROF-52)
                    ctx:remind{kind = 'craft', id = 'craft:' .. c.key, text = 'Make ' .. count .. ' ' .. tostring(name),
                        primary = P.profRank(c.prof),                                -- MAIL-29b, PROF-04f
                        item = c.product, count = count, spell = c.spell, profession = c.prof, parts = parts, tools = c.r.tools,
                        craftName = c.product == nil and name or nil,                -- PROF-01i: the row's name
                        place =stationPlace(ctx, c.r.station), tier = c.tier, where = 'any', grey = grey,
                        forChar = c.forChar, part = c.sub or nil,                    -- PROF-31a: a part, made grey or not
                        why = later > 0 and (tostring(c.why) .. ' (' .. later .. ' more once your bags have room)') or c.why,
                        colour = c.purpose == 'skill' and c.colour or nil}          -- PROF-14a: the colour it was picked at
                    -- PROF-52: its tools in the bags (one in the bank is taken out)
                    for _, t in ipairs(c.r.tools or {}) do
                        local tk = tostring(t)
                        if town and not tools[tk] and ctx:held(tk) > 0 then
                            tools[tk] = true
                            ctx:keep{item = tk, count = 1, where = 'bags', tier = c.tier, craft = c.key,
                                why = 'A tool for ' .. tostring(name)}
                        end
                    end
                end
            end
        end
        -- PROF-21, PROF-22, BAG-12: what is bought instead of made
        local T = NS.Train
        for _, b in ipairs(P.buysFor(ctx)) do
            ctx:want{item = b.item, count = b.count, tier = b.tier, order = 0, where = town and 'bags' or 'any',
                buyNpc = b.npc, equipSlot = b.slot, why = b.why, starter = b.starter,          -- MONEY-13b
                lead = b.lead,                                                                   -- GEAR-17a
                -- MONEY-09a: a big upgrade bought at the house (cheaper than making it) may use later levels' savings
                lend = (b.tier == 'gear' and b.slot and T and T.bigUpgrade and T.bigUpgrade(b.gain)) or nil}
        end
    end}

-- PROF-20, PROF-40: a part a vendor sells is bought there (the nearest seller in this zone first, then the
-- cheapest: Rules/Fight.lua's choice); the house's offer is AH-43's, another character's spare the
-- planner's own (MAIL-01), gathering Rules/Gather.lua's. A want the gold no longer covers is gathered
-- (MONEY-24: noBuy). At an open vendor the plan's buys are bought by the vendor actions.
NS.Rules.add{id = 'PROF-20', title = 'Sold by a vendor',
    source = function(ctx, w)
        if w.rule ~= 'PROF-01' or w.noBuy or (w.unmet or 0) <= 0 then return end
        -- PROF-01a (11-18: 15 Empty Vials bought at the Grove of the Ancients' trade supplies for Minor Troll's Blood
        -- Elixir): a craft's parts are bought in a city only, an open vendor's window out there buys none
        if ctx.current and not ctx:inCity() then return end
        local F = NS.Fight
        if F and F.offerVendor then F.offerVendor(ctx, w, w.items[1]) end
    end}

-- PROF-08: at a cap under 300 the next rank is trained once the skill, the level and the gold are there
-- (MONEY-20); crafting for use or sale goes on at the cap. PROF-09: ranks no trainer gives say where they
-- are got. On the pace, a rank the line needs now is a profession step; one it does not is getting ahead.
-- The gathering professions' ranks are the gathering rules' (FARM-21, Rules/Gather.lua).
P.GATHERING = {Herbalism = true, Mining = true, Skinning = true}
NS.Rules.add{id = 'PROF-08', title = 'Train the next rank',
    wants = function(ctx)
        local rec = ctx:mine('recipes') or {}
        local skills = ctx:mine('skills') or {}
        local seen = {}
        local profs = {}
        for _, p in ipairs(U.keys(skills)) do if not seen[p] then seen[p] = true; profs[#profs + 1] = p end end
        for _, p in ipairs(U.keys(rec)) do if not seen[p] then seen[p] = true; profs[#profs + 1] = p end end
        local level = ctx:level()
        local spare = NS.Money and NS.Money.spare and NS.Money.spare(ctx) or ctx:money()
        -- PROF-72: in leveling mode no craft's rank is trained (gathering's go on: Rules/Gather.lua); MONEY-02c: nor while
        -- this character's crafting waits for the push
        local Push = NS.Push
        local waits = Push and (Push.leveling(ctx) or Push.paused(ctx)) or false
        for _, prof in ipairs(profs) do
            if P.NOUN[prof] and not P.GATHERING[prof] and P.levels(ctx.view, ctx.char, prof) and not waits then
                local s, m = P.skill(ctx, prof, type(rec[prof]) == 'table' and rec[prof] or nil)
                if s and m and m > 0 and m < 300 then
                    local tier = P.line(level) > m and 'prof' or 'ahead'
                    if P.CRAFTS[prof] and m < P.LEGACY_PUSH then tier = 'legacy' end      -- PROF-04d: Journeyman now
                    local rk = RC() and RC().rank(ctx, prof, m)
                    local special = P.SPECIAL_RANKS[prof] and P.SPECIAL_RANKS[prof][m]
                    if special and not (rk and rk.lesson) then
                        -- the book held: PROF-28 says to learn it (Rules/Recipes.lua RC.rankBook)
                        local hasBook = special.item and ctx:held(special.item) > 0
                        if s >= special.skill and level >= special.level and not hasBook then
                            -- PROF-09a (11-17, in Astranaar: "its not pointing me to the expert book person"): the
                            -- row points at who gives it: a vendor seen selling the book, else the guide's NPC for
                            -- his side; and it stays on the list however far that is (a journey, not a town stop)
                            local place, why = special.place, special.why
                            if special.item then
                                for _, sv in ipairs(ctx:sellers(special.item)) do
                                    if sv.npc and sv.src == 'live' and not place then
                                        place = {kind = 'vendor', npc = sv.npc}
                                        why = string.format('%s sells it (seen). %s', tostring(sv.name or 'A vendor'), why)
                                    end
                                end
                            end
                            local id = ctx:mine('identity')
                            local npc = special.npcs and id and special.npcs[id.faction]
                            if not place and npc then place = {kind = special.item and 'vendor' or 'npc', npc = npc} end
                            ctx:remind{id = 'rank:' .. prof, text = special.text, tier = tier, where = 'town',
                                place = place, anywhere = place ~= nil or nil, profession = prof, why = why}
                        end
                    elseif rk and s >= rk.skill and level >= rk.level and rk.category ~= 'used' and #(rk.npcs or {}) > 0 then
                        if (rk.cost or 0) <= spare then
                            local names = rk.lesson and {rk.lesson} or {rk.word .. ' ' .. P.NOUN[prof], rk.word .. ' ' .. prof}
                            ctx:remind{kind = 'train', id = 'rank:' .. prof, text = 'Train ' .. rk.word .. ' ' .. prof,
                                lessons = names, cost = rk.cost, profession = prof, tier = tier, where = 'town',
                                place = {kind = 'trainer', npcs = rk.npcs},
                                why = string.format('%s %d of %d: the cap rises to %d at the trainer', prof, s, m, rk.to)}
                        end
                    end
                end
            end
        end
    end}

-- PROF-06: behind the pace line, a notice out in the world says to craft before questing (in a town the
-- crafts themselves are the rows).
NS.Rules.add{id = 'PROF-06', title = 'Craft before questing',
    wants = function(ctx)
        if not ctx.current or ctx:inTown() then return end
        if NS.Push and (NS.Push.leveling(ctx) or NS.Push.paused(ctx)) then return end              -- PROF-72, MONEY-02c
        local rec = ctx:mine('recipes') or {}
        local line = P.line(ctx:level())
        local behind = {}
        for _, prof in ipairs(U.keys(rec)) do
            if type(rec[prof]) == 'table' and P.CRAFTED[prof] and P.levels(ctx.view, ctx.char, prof) then
                local s = P.skill(ctx, prof, rec[prof])
                local goal = P.CRAFTS[prof] and math.max(line, P.LEGACY_PUSH) or line         -- PROF-04d
                if s and s < goal then behind[#behind + 1] = string.format('%s %d of %d', prof, s, goal) end
            end
        end
        if #behind > 0 then
            -- PROF-06a: a notice, greyed: out of town only urgent things drive the button (FIELD-01; 11-17: "Craft
            -- before questing" was the button in Redridge, with nothing to press)
            ctx:remind{id = 'behind', text = 'Craft before questing', tier = 'prof', where = 'field',
                grey = 'Next town: craft there before questing',
                why = 'Behind your level: ' .. table.concat(behind, ', ') .. '. Craft in the next town before questing'}
        end
    end}

-- MAIL-11 (with PROF-10): a profession's materials go to its one leveler: a spare stack a leveler's recipe
-- still gets skill from (orange or yellow, learned or not) is mailed to it, worth a planned need (MAIL-03).
-- MAIL-29: wanted by two professions, the primary one's leveler gets it (Blacksmithing before Cooking).
-- The stamp must be worth it (MAIL-02), raw materials go in full stacks (MAIL-05), nothing a vendor sells
-- (MAIL-06), nothing bound (MAIL-08), nobody resting (MAIL-30). Recipe drops are MAIL-07's (Rules/Mail.lua).
function P.materialHomes(ctx)
    return memo(ctx, 'homes', function()
        local view = ctx.view
        local out = {}
        local RT = NS.Routes
        local function add(item, prof, lead, book)
            local list = out[item] or {}
            out[item] = list
            for _, e in ipairs(list) do if e.prof == prof then return end end
            -- PROF-04e: how far its leveler is behind its level's pace in it
            local id = view:get('identity', lead)
            local sk = view:get('skills', lead)
            local s = (type(sk) == 'table' and type(sk[prof]) == 'table' and sk[prof].rank) or (book and book._skill) or 0
            list[#list + 1] = {prof = prof, to = lead, primary = P.profRank(prof),            -- PROF-04f
                behind = P.line(id and id.level or 1) - (tonumber(s) or 0),
                push = NS.Push and NS.Push.isPushCraft(ctx, lead, prof) or nil}                  -- MONEY-02f
        end
        for _, prof in ipairs(U.keys(P.CRAFTED)) do
            local lead = P.leveler(view, prof)
            local book = lead and not resting(view, lead) and P.book(view, lead, prof)
            -- PROF-64: with the route, every material its route uses to the profession's end goes to its crafter
            local sk = lead and view:get('skills', lead)
            local s = type(sk) == 'table' and type(sk[prof]) == 'table' and sk[prof].rank or nil
            if book and RT and RT.recipes(prof)[1] and s and s < RT.GOAL then
                local route = P.routeOf(ctx, prof, lead)                                          -- PROF-70
                for _, item in ipairs(U.keys(route.uses or {})) do add(item, prof, lead, book) end
                book = nil
            end
            if book then
                for _, r in P.each(book) do
                    tick()                                             -- OTHER-14 (11-27): a pause a recipe
                    if type(r) == 'table' and (r.diff == 'orange' or r.diff == 'yellow') then
                        for _, g in ipairs(r.reagents or {}) do
                            local list = out[g.item] or {}
                            out[g.item] = list
                            local has = false
                            for _, e in ipairs(list) do if e.prof == prof then has = true end end
                            if not has then
                                -- PROF-04e: how far its leveler is behind its level's pace in it
                                local id = view:get('identity', lead)
                                local sk = view:get('skills', lead)
                                local s = (type(sk) == 'table' and type(sk[prof]) == 'table' and sk[prof].rank) or book._skill or 0
                                list[#list + 1] = {prof = prof, to = lead, primary = P.profRank(prof),   -- PROF-04f
                                    behind = P.line(id and id.level or 1) - (tonumber(s) or 0)}
                            end
                        end
                    end
                end
            end
        end
        -- MAIL-29: a primary profession before a secondary one; PROF-04e (11-20, "2. yes"): between two of a kind, the
        -- one furthest behind its level's pace first (was: by name)
        for _, list in pairs(out) do
            table.sort(list, function(a, b)
                -- MONEY-02f: the push's craft first, before any other profession's
                if (a.push and 1 or 2) ~= (b.push and 1 or 2) then return a.push and true or false end
                if a.primary ~= b.primary then return a.primary < b.primary end
                if a.behind ~= b.behind then return a.behind > b.behind end
                return a.prof < b.prof
            end)
        end
        return out
    end) or {}
end

-- PROF-01e (11-20: "for gathers, whoever needs it to level their profession gets it first"): a part stack of a raw
-- material another character's craft is still short of (only whole stacks are mailed, MAIL-05) waits in the bank for
-- it, mailed once it makes a whole stack: never the house or the vendor meanwhile.
NS.Rules.add{id = 'PROF-01e', title = 'A part stack waits for the craft that needs it',
    fate = function(ctx, st)
        if st.bound or (st.place ~= 'bags' and st.place ~= 'bank') then return end
        local M = NS.Mail
        local i = ctx:info(st.item)
        if not (M and i and M.raw(i)) or (i.stack and (st.count or 0) >= i.stack) then return end
        local lacking = ctx.out and ctx.out.shortOf and ctx.out.shortOf(st.item) or {}
        for _, w in ipairs(lacking) do
            if w.char ~= ctx.char and w.rule == 'PROF-01' and not resting(ctx.view, w.char) then
                ctx:offer{fate = 'bank', value = P.MAIL_VALUE - 1,
                    why = string.format('Waits in the bank for %s: mailed once it makes a whole stack (%s)', short(w.char),
                        tostring(w.why))}
                return
            end
        end
    end}

NS.Rules.add{id = 'MAIL-11', title = "For the leveler's crafts",
    fate = function(ctx, st)
        if st.bound or (st.place ~= 'bags' and st.place ~= 'bank' and st.place ~= 'mail') then return end
        local i = ctx:info(st.item)
        if not i or i.class == K.CLASS.recipe then return end
        local list = P.materialHomes(ctx)[st.item]
        -- MAIL-29a: a material its holder's own leveling uses is never mailed away (11-16: Lesser Magic
        -- Essence, Ashgrove's Enchanting and Tidwell's Blacksmithing both use it: Ashgrove sent it, Tidwell's plan
        -- sent it back for Ashgrove's wands). MONEY-02f: but the push's craft takes it from a character whose crafting
        -- waits for the push
        local pushHome = list and list[1] and list[1].push and list[1].to ~= ctx.char
        if not pushHome then
            for _, e in ipairs(list or {}) do if e.to == ctx.char then return end end
        end
        local home = list and list[1]
        if not home or home.to == ctx.char or resting(ctx.view, home.to) then return end
        local M = NS.Mail
        if M and M.NEVER_BINDS[i.bind or 0] then return end
        -- PROF-01e (11-20: "for gathers, whoever needs it to level their profession gets it first"): a part stack of a
        -- raw material (MAIL-05: only whole stacks go) waits in the bank for its leveler, never for the house
        if M and M.raw(i) and (not i.stack or (st.count or 0) < i.stack) then
            ctx:offer{fate = 'bank', value = P.MAIL_VALUE - 1,
                why = string.format('Waits in the bank for %s (%s): mailed once it makes a whole stack', short(home.to), home.prof)}
            return
        end
        local worth = ctx.heldWorth and ctx:heldWorth(st.item, st.count) or (ctx:vendorPrice(st.item) * st.count)
        if worth < P.STAMP then return end
        if M and M.vendorSells(ctx, st.item) then return end
        ctx:offer{fate = 'mail', to = home.to, value = P.MAIL_VALUE,
            why = string.format("%s levels %s with it", short(home.to), home.prof)}
    end,
    -- MAIL-29a on the want's path too (MAIL-01): another character's leveling never takes a material its
    -- holder's own leveling uses
    mailable = function(ctx, w, st, n)
        if n <= 0 or w.tier ~= 'prof' or w.char == ctx.char then return n end
        local list = P.materialHomes(ctx)[st.item] or {}
        for _, e in ipairs(list) do if e.to == ctx.char then return 0 end end
        -- MAIL-29 on the want's path too: wanted by two professions, only the primary one's leveler takes it by
        -- mail (11-17: with stamps paid from level 15, the cook's want took the tailor's linen before the fates ran)
        if list[1] and list[1].to ~= w.char then return 0 end
        return n
    end}
