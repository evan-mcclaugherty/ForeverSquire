-- Bag: what the bags keep and what makes room (RULES.md BAG-01..31).
--   * quest items to the log's count, recipes to learn, openables opened (BAG-05..09);
--   * bags judged by slot count: own slots first, a spare to whoever gains most (BAG-10..17);
--   * room: the cheapest stack nothing claims, never what BAG-24 protects (BAG-23..25, 28);
--   * soulbound gear nobody buys is destroyed (BAG-29).
-- BAG-01, 02 and 04 are the planner itself (one fate a stack, selling by default, own wants first);
-- BAG-03 is the absence of any keep for trade goods "some profession might use some day".
-- Shared helpers live on NS.Bag, so Sell.lua and Bank.lua judge items the same way.
local _, NS = ...
local U, L, K = NS.U, NS.Lib, NS.Know
local B = {}
NS.Bag = B

B.CUT = 0.05               -- the faction house's cut (old Identity.lua I.cut)
B.GENERAL = {1, 2, 3, 4}   -- the four bag slots after the backpack (Q-BAG-01)
B.REAGENT_SLOT = 5         -- Enum.BagIndex.ReagentBag (Q-BAG-01, Q-BAG-02)
B.OPEN_VALUE = 1e9         -- openables are opened first (BAG-08, BAG-09; BUILD-C value conventions)
B.MAIL_VALUE = 1e8         -- a planned need beats any sale (MAIL-03)

-- Recipe item subclasses (class 9) to the profession that learns them.
B.RECIPE_PROF = {[1] = 'Leatherworking', [2] = 'Tailoring', [3] = 'Engineering', [4] = 'Blacksmithing',
    [5] = 'Cooking', [6] = 'Alchemy', [7] = 'First Aid', [8] = 'Enchanting', [9] = 'Fishing', [10] = 'Jewelcrafting'}

-- Class items (BANK-04's field kit, FIGHT-36: his list of 11-16), by the class that casts with them. Our list, from the
-- Classic spellbooks; the rogue kit's Flash Powder is the supplies builder's (FIGHT-25).
B.CLASS_REAGENTS = {
    -- Light Feather, Runes of Teleportation and Portals, Arcane Powder; the conjured mana gems (Agate,
    -- Jade, Citrine, Ruby: The player's list, 11-16)
    MAGE = {17056, 17031, 17032, 17020, 5514, 5513, 8007, 8008},
    PRIEST = {17056, 17028, 17029},               -- Light Feather, Holy and Sacred Candles
    PALADIN = {17033, 21177},                     -- Symbols of Divinity and Kings
    SHAMAN = {17030, 17058},                      -- Ankh, Fish Oil (Shiny Fish Scales: one stack, BAG-39)
    WARLOCK = {6265, 5565, 16583},                -- Soul Shard, Infernal Stone, Demonic Figurine
    DRUID = {17034, 17035, 17036, 17037, 17038, 17021, 17026},   -- Rebirth seeds, Wild Berries, Wild Thornroot
    ROGUE = {5530},                               -- Blinding Powder
}

local function id(item) return U.itemId(item) or 0 end

function B.isClassReagent(ctx, item)
    for _, r in ipairs(B.CLASS_REAGENTS[ctx:class() or ''] or {}) do
        if r == id(item) then return true end
    end
    return false
end

-- Rogue kit and poisons are never sold, vendored, mailed or destroyed (FIGHT-26): a safety net here,
-- the supplies builder keeps them. A poison is a consumable named "... Poison ...".
function B.isRogueKit(ctx, item)
    local n = id(item)
    if n == L.THIEVES_TOOLS or n == L.FLASH_POWDER then return true end
    local i = ctx:info(item)
    return i and i.class == K.CLASS.consumable and i.name and i.name:find('Poison', 1, true) ~= nil or false
end

-- Food a hunter's pet eats is never sold, vendored, mailed or banked (FIGHT-30): a safety net here,
-- the supplies builder keeps it. The diet is the game's (GetPetFoodTypes), the food kind the guide's.
B.PET_DIET = {Meat = 1, Fish = 2, Cheese = 3, Bread = 4, Fungus = 5, Fruit = 6}
function B.isPetFood(ctx, item)
    if ctx:class() ~= 'HUNTER' then return false end
    local pet = ctx:mine('pet')
    local g = pet and pet.diet and ctx:ref('guide.petfood', id(item))
    if not g then return false end
    for _, d in ipairs(pet.diet) do
        if B.PET_DIET[d] == g[1] then return true end
    end
    return false
end

-- An openable that the open press can open: "<Right Click to Open>", never a locked box (Q-ITEM-16)
-- unless this very stack was picked (its slot's tooltip no longer says Locked, BAG-32).
-- CRATE-02b (11-26: "3. yes"): a sealed writ ("Sealed Journeyman's Writ") is opened into its Craftsman's Writ.
function B.sealedWrit(ctx, item)
    local i = ctx:info(item)
    return i ~= nil and i.name ~= nil and tostring(i.name):find('^Sealed .*Writ$') ~= nil
end
function B.canOpen(ctx, item, stack)
    local f = ctx:flags(item)
    if f.locked then return stack ~= nil and stack.lockedBox == false end
    return f.open or false
end

-- BAG-32: a locked box, not picked yet: its own slot says Locked; with no slot read (the bank, the
-- mail), an item whose tooltip says Locked counts as locked.
function B.isLocked(ctx, stack)
    if stack.lockedBox ~= nil then return stack.lockedBox end
    return ctx:flags(stack.item).locked or false
end

-- BAG-32: the rogue a locked box goes to: one whose Lockpicking already opens it, the highest first,
-- else the rogue with the most Lockpicking (it gets there by picking). Never a Resting character.
function B.rogueFor(ctx, item)
    local need = ctx:flags(item).lockSkill or 0
    local best, bestRank, bestCan
    for _, c in ipairs(ctx:keys('identity')) do
        local id = ctx:fact('identity', c)
        local s = ctx:fact('settings', c)
        if id and tostring(id.class or ''):upper() == 'ROGUE' and not (s and s.resting) then
            local sk = ctx:fact('skills', c)
            local rank = sk and sk.Lockpicking and sk.Lockpicking.rank or 0
            local can = rank >= need
            if not best or (can and not bestCan) or (can == bestCan and (rank > bestRank or (rank == bestRank and c < best))) then
                best, bestRank, bestCan = c, rank, can
            end
        end
    end
    return best
end

-- What no vendor sale may take (BAG-08, CAMP-03, CRATE-02, FIGHT-26, FIGHT-30, FIGHT-35, PROF-50,
-- BANK-04). A tool other than Flint and Tinder is only protected as the one copy kept (Bank.lua); a
-- second may go.
function B.neverSell(ctx, item)
    local n = id(item)
    if L.FIELD_KIT[n] or n == L.FLINT or L.TOTEMS[n] then return true end
    if ctx:isCamp(item) or ctx:isFavorItem(item) or B.isRogueKit(ctx, item) or B.isPetFood(ctx, item) then return true end
    if ctx:flags(item).open then return true end
    if B.isCipher(ctx, item) then return true end                           -- BAG-37: a scroll for the mage
    if n == 17056 then return true end                                      -- BAG-38: a Light Feather for the mage's Study
    local i = ctx:info(item)
    if i and i.class == K.CLASS.key then return true end
    return B.isClassReagent(ctx, item)
end

-- BAG-37: a scroll a mage reads with Comprehend Scroll (Forever, 11-20: "Scroll: TOPAZ YORAK"; the read ones are
-- "Scroll of ..."), by its name.
function B.isCipher(ctx, item)
    local i = ctx:info(item)
    return i ~= nil and type(i.name) == 'string' and i.name:find('^Scroll: ') ~= nil
end

---------------------------------------------------------------------------------------------------
-- Containers.

-- An ordinary bag: family 0 and not the reagent bag (BAG-25, Q-BAG-02, Q-BAG-05).
function B.general(c)
    return type(c) == 'table' and (c.family or 0) == 0 and not c.reagent
end

-- Free slots in the general bags (BAG-25: never the reagent bag, profession bags or the keyring).
function B.freeSlots(bags)
    local free = 0
    for bag, c in U.spairs(bags or {}) do
        if type(bag) == 'number' and bag >= 0 and B.general(c) then
            local used = 0
            for _ in pairs(c.items or {}) do used = used + 1 end
            free = free + (c.size or 0) - used
        end
    end
    return free
end

-- A bag item's kind: 'plain' (class 1, sub 0), 'reagent' (sub 11), 'special' (herb, soul, ...), or
-- nil for anything else. Quivers (class 11) are the ammo's (BAG-11: never pooled with plain bags).
function B.bagKind(ctx, item)
    local i = ctx:info(item)
    if not i or i.class ~= K.CLASS.container then return nil end
    if i.sub == K.SUB.plainBag then return 'plain' end
    if i.sub == K.SUB.reagentBag then return 'reagent' end
    return 'special'
end

-- Every bag worn on the account, by item id, with its real size (Q-BAG-15: a worn bag says its own).
local function wornSizes(ctx)
    local out = {}
    for _, kind in ipairs({'bags', 'bank'}) do
        for _, c in ipairs(ctx:keys(kind)) do
            for _, box in U.spairs(ctx:fact(kind, c) or {}) do
                if type(box) == 'table' and box.bag and (box.size or 0) > 0 then out[id(box.bag)] = box.size end
            end
        end
    end
    return out
end
B.wornSizes = wornSizes

-- A bag's slots (Q-BAG-15): a worn copy first, then its tooltip, then the guide; nil when unknown.
function B.bagSize(ctx, item, worn)
    local n = U.itemId(item)
    if not n then return nil end
    worn = worn or wornSizes(ctx)
    if worn[n] then return worn[n] end
    local f = ctx:flags(item).bagSlots
    if f then return f end
    return ctx:ref('guide.bags', n)
end

-- The characters the bags are shared between: everyone planned, never a resting one (MAIL-30).
function B.chars(ctx)
    local out = {}
    for _, c in ipairs(ctx:keys('identity')) do
        local s = ctx:fact('settings', c)
        if c == ctx.char or not (s and s.resting) then out[#out + 1] = c end
    end
    return out
end

-- The account has a reagent bag slot once any character's reagent bag has been read (Q-BAG-01).
local function hasReagentSlot(ctx)
    for _, c in ipairs(ctx:keys('bags')) do
        for _, box in U.spairs(ctx:fact('bags', c) or {}) do
            if type(box) == 'table' and box.reagent then return true end
        end
    end
    return false
end

-- How many things a bag holds.
function B.usedIn(c)
    local n = 0
    for _ in pairs(type(c) == 'table' and c.items or {}) do n = n + 1 end
    return n
end

-- A character's bag slots a plain bag may fill: empty, or holding a plain bag (never a quiver or a
-- profession bag, Q-BAG-05), with what each holds (BAG-17a). nil while its bags were never read.
local function slotsOf(ctx, char, reagentSlot)
    local bags = ctx:fact('bags', char)
    if not bags then return nil end
    local plain = {}
    for _, b in ipairs(B.GENERAL) do
        local c = bags[b]
        if not c or B.general(c) then
            plain[#plain + 1] = {bag = b, size = c and c.size or 0, item = c and c.bag, used = B.usedIn(c)}
        end
    end
    local reagent
    if reagentSlot then
        local c = bags[B.REAGENT_SLOT]
        reagent = {{bag = B.REAGENT_SLOT, size = c and c.size or 0, item = c and c.bag, used = B.usedIn(c)}}
    end
    return {plain = plain, reagent = reagent}
end

-- A character's bank bag slots: those bought (BANK-18, Q-UNSURE-11 settled 11-16), each with the size
-- of the bag in it (0 when empty). nil while the bank was never read. BANK-18c: on Forever's tab bank, the tabs holding
-- a bag and the empty ones (list.tabs set); none read: nil.
function B.bankSlotsOf(ctx, char)
    local bank = ctx:fact('bank', char)
    if not bank or type(bank.slots) ~= 'table' then return nil end
    local list = {}
    for bag, c in U.spairs(bank) do
        if type(bag) == 'number' and bag >= 0 and type(c) == 'table' and c.bag then
            list[#list + 1] = {bag = bag, size = c.size or 0, item = c.bag}
        end
    end
    if bank.slots.tabs then
        for _, id in ipairs(bank.slots.emptyTabs or {}) do list[#list + 1] = {bag = id, size = 0} end
        if #list == 0 then return nil end
        list.tabs = true
        return list
    end
    for _ = 1, math.max(0, (bank.slots.owned or 0) - #list) do list[#list + 1] = {size = 0} end
    return list
end

-- The smallest slot; of equal ones, the one holding the fewest things (BAG-17a: the least to empty).
local function smallest(list)
    local best
    for _, s in ipairs(list or {}) do
        if not best or s.size < best.size or (s.size == best.size and (s.used or 0) < (best.used or 0)) then best = s end
    end
    return best
end

-- Who gets which bag, account-wide and the same from every character's view (BAG-10, 11, 14..17):
--   1. a character's own bags (held, in the mail or on their way, BAG-16) fill its own smaller slots
--      first, biggest bag into the smallest slot (BAG-04);
--   2. each spare unbound bag, biggest first, goes to whoever it adds the most slots to: an empty
--      slot before a smaller bag, the higher level on a tie (BAG-10);
--   3. what is left fills its holder's own bank bag slots, biggest first (BAG-17, BANK-19);
--   4. an unbound bag left over that would still add bank slots to anyone is kept (BAG-14).
-- Reagent bags the same way, in the reagent slot (BAG-13 counts them apart, BAG-11).
function B.allocate(ctx)
    local chars = B.chars(ctx)
    local worn = wornSizes(ctx)
    local reagentSlot = hasReagentSlot(ctx)
    local slots, level, pool = {}, {}, {}
    for _, c in ipairs(chars) do
        slots[c] = slotsOf(ctx, c, reagentSlot)
        local who = ctx:fact('identity', c)
        level[c] = who and who.level or 0
        for _, h in ipairs(ctx.out.holdingsOf(c)) do
            if h.place ~= 'worn' then
                local kind = B.bagKind(ctx, h.item)
                local size = (kind == 'plain' or kind == 'reagent') and B.bagSize(ctx, h.item, worn)
                if size and size > 0 then pool[#pool + 1] = {h = h, size = size, kind = kind, char = c} end
            end
        end
    end
    table.sort(pool, function(a, b)
        if a.size ~= b.size then return a.size > b.size end
        return a.h.id < b.h.id
    end)
    local res = {own = {}, give = {}, bank = {}, keep = {}}
    -- 1. own slots
    for _, p in ipairs(pool) do
        local s = slots[p.char] and smallest(slots[p.char][p.kind])
        if s and s.size < p.size then
            res.own[p.h.id] = {char = p.char, bag = s.bag, over = s.size, overItem = s.item, size = p.size}
            s.size, s.item, s.filled, s.used = p.size, p.h.item, true, 0
        end
    end
    -- 2. spares to whoever gains most (only what can be mailed now: unbound, in the bags or bank)
    for _, p in ipairs(pool) do
        if not res.own[p.h.id] and not p.h.bound and (p.h.place == 'bags' or p.h.place == 'bank') then
            local best, bestGain, bestSlot
            for _, c in ipairs(chars) do
                local s = c ~= p.char and slots[c] and smallest(slots[c][p.kind])
                local gain = s and p.size - s.size or 0
                if gain > 0 and (not best or gain > bestGain or (gain == bestGain and (level[c] > level[best]
                        or (level[c] == level[best] and c < best)))) then
                    best, bestGain, bestSlot = c, gain, s
                end
            end
            if best then
                res.give[p.h.id] = {to = best, over = bestSlot.size, size = p.size}
                bestSlot.size, bestSlot.item = p.size, p.h.item
            end
        end
    end
    -- 3. the holder's own bank bag slots (plain bags only), 4. still useful to someone's bank
    local bankSlots = {}
    for _, c in ipairs(chars) do bankSlots[c] = B.bankSlotsOf(ctx, c) end
    for _, p in ipairs(pool) do
        if p.kind == 'plain' and not res.own[p.h.id] and not res.give[p.h.id] then
            local s = smallest(bankSlots[p.char])
            if s and s.size < p.size and (p.h.place == 'bags' or p.h.place == 'bank') then
                res.bank[p.h.id] = {char = p.char, over = s.size, size = p.size, bag = s.bag}   -- BANK-18a: which slot
                s.size = p.size
            elseif not p.h.bound then
                for _, c in ipairs(chars) do
                    local t = smallest(bankSlots[c])
                    if t and t.size < p.size then res.keep[p.h.id] = {char = p.char, size = p.size}; break end
                end
            end
        end
    end
    res.slots, res.bankSlots, res.chars = slots, bankSlots, chars
    return res
end

---------------------------------------------------------------------------------------------------
-- Room (BAG-23..25): what may be destroyed to make room, and what it is worth.

-- Why an item is never destroyed for room (BAG-24), or nil. strict adds what step C's other rules
-- may keep, for the reminder that is made before the keeps are known (BAG-28).
function B.neverDestroy(ctx, item, strict)
    local i = ctx:info(item)
    if not i then return 'not loaded' end                                  -- Q-ITEM-02: never a guess
    if L.BOOKS[id(item)] then return 'a library book' end                  -- BAG-35
    if B.isCipher(ctx, item) then return 'a scroll for the mage' end        -- BAG-37
    -- FIGHT-07f: a mage's old conjured water or food (a rank under the one he knows) may go, though no vendor buys it
    local F = NS.Fight
    if F and F.conjuredRank and F.knownRank and tostring(ctx:class() or ''):upper() == 'MAGE' then
        for _, kind in ipairs({'drink', 'food'}) do
            local r = F.conjuredRank(item, kind)
            local known = r and F.knownRank(ctx, kind)
            if r and known and r < known then return nil end
        end
    end
    if (i.quality or 0) >= K.QUALITY.rare then return 'blue or better' end
    if ctx:vendorPrice(item) <= 0 then return 'no vendor buys it' end      -- a hearthstone, a key (Q-VEND-11)
    if i.class == K.CLASS.container or i.class == K.CLASS.quiver then return 'a bag' end
    if ctx:isTool(item) then return 'a tool' end
    if ctx:isCamp(item) then return 'a camp item' end
    if B.isRogueKit(ctx, item) then return 'the rogue kit' end
    if L.TOTEMS[id(item)] then return 'a totem' end
    -- quest needs; Quest-class items too, though Q-ITEM-18 says not all are (never destroy on a doubt)
    if ctx:isQuestItem(item) or i.class == K.CLASS.quest or i.class == K.CLASS.key then return 'for a quest' end
    if ctx:isFavorItem(item) then return "Merchant's Favor" end
    if ctx:flags(item).open then return 'to open' end
    if L.FIELD_KIT[id(item)] or B.isClassReagent(ctx, item) then return 'field kit' end
    if strict then
        -- what step C's other rules may claim: gear to wear, supplies, ammo, and recipes and materials
        -- a crafter or leveler may be sent (MAIL-07, MAIL-11)
        local q = i.quality or 0
        if (i.class == K.CLASS.weapon or i.class == K.CLASS.armor) and q >= K.QUALITY.common then return 'gear' end
        if i.class == K.CLASS.consumable and q >= K.QUALITY.common then return 'supplies' end
        if i.class == K.CLASS.projectile then return 'ammo' end
        if i.class == K.CLASS.recipe or i.class == K.CLASS.trade then return 'for a crafter' end
    end
    return nil
end

-- A stack's worth at its best (BAG-23): the vendor, the house's usual after the cut (unbound only),
-- or what the plan offered for it (a house check, disenchanting).
function B.worth(ctx, h, parts)
    local count = h.count or 1
    local v = ctx:vendorPrice(h.item) * count
    local usual = not h.bound and ctx:usual(h.item)
    if usual then v = math.max(v, math.floor(usual * (1 - B.CUT) * count)) end
    for _, p in ipairs(parts or {}) do
        if (p.fate == 'sell' or p.fate == 'disenchant') and (p.value or 0) > v then v = p.value end
    end
    return v
end

-- What a plan stack's parts say: claimed (kept, worn, mailed, opened) means never destroyed.
local CLAIMED = {keep = true, wear = true, mail = true, open = true}
local function claimed(s)
    if not s then return true end
    for _, p in ipairs(s.parts) do if CLAIMED[p.fate] then return true end end
    return false
end

-- Every stack in the general bags that may go for room, the cheapest first. isFree(h) says whether nothing
-- claims it (from the plan), or nil to judge on BAG-24 alone (strict).
local function collect(ctx, char, isFree)
    local bags = ctx:fact('bags', char)
    if not bags then return {} end
    local out = {}
    for _, h in ipairs(ctx.out.holdingsOf(char)) do
        if h.place == 'bags' and B.general(bags[h.bag]) then
            local free, parts = true, nil
            if isFree then free, parts = isFree(h) end
            if free and not B.neverDestroy(ctx, h.item, not isFree) then
                local v = B.worth(ctx, h, parts)
                out[#out + 1] = {stack = h.id, item = h.item, count = h.count, value = v,
                    why = string.format('The cheapest thing nothing needs (%s)', U.money(v))}
            end
        end
    end
    table.sort(out, function(a, b)
        if a.value ~= b.value then return a.value < b.value end
        return a.stack < b.stack
    end)
    return out
end
local function pick(ctx, char, isFree) return collect(ctx, char, isFree)[1] end
B.pickRoom = pick

-- NS.Room.candidate(plan, view, char): the cheapest unclaimed stack in the general bags that may be
-- destroyed for room, as {stack, item, count, value, why}, or nil (BAG-19..28 use it).
NS.Room = {}
function NS.Room.candidate(plan, view, char)
    char = char or plan.char
    local out = {holdingsOf = function(c) return plan.holdings and plan.holdings[c] or {} end}
    local ctx = NS.Rules.context(view, char, plan.char, {id = 'BAG-23', title = 'Room for loot'}, out)
    return pick(ctx, char, function(h)
        local s = plan.stacks and plan.stacks[h.id]
        if claimed(s) then return false end
        return true, s.parts
    end)
end
-- BAG-19 (11-19, the bags-full window): every such stack, the cheapest first.
function NS.Room.candidates(plan, view, char)
    char = char or plan.char
    local out = {holdingsOf = function(c) return plan.holdings and plan.holdings[c] or {} end}
    local ctx = NS.Rules.context(view, char, plan.char, {id = 'BAG-23', title = 'Room for loot'}, out)
    return collect(ctx, char, function(h)
        local s = plan.stacks and plan.stacks[h.id]
        if claimed(s) then return false end
        return true, s.parts
    end)
end

---------------------------------------------------------------------------------------------------
-- BANK-23a (11-17: "i dn't know what do to with dead bank items ... maybe once its considered dead we have a pop up
-- window that gives us the choices? one of them being just leave it alone?"): dead weight is a stack in the bags or
-- the bank that no rule has a use or a price for (its parts all held, rule 'none', or for an unbound one only
-- BANK-05's "waits in the bank") and no vendor buys: a bound thing nothing uses, or one with no price anywhere (no
-- reliable house worth, DATA-04). Never blue or better (BAG-24), a key, or an item not loaded
-- (Q-ITEM-02). One he chose to leave alone (the 'deadItems' fact) is never asked again. The bank's popup asks him
-- (UI/Popups.lua): destroy, leave it alone, or later. {item, name, count, stacks = {{id, count}}, why}, by name.
NS.Dead = {}
function NS.Dead.list(plan, view, char)
    char = char or (plan and plan.char)
    if not (plan and plan.stacks and char) then return {} end
    local out = {holdingsOf = function(c) return plan.holdings and plan.holdings[c] or {} end}
    local ctx = NS.Rules.context(view, char, plan.char, {id = 'BANK-23a', title = 'Dead weight'}, out)
    local left = view:get('deadItems', 'account') or {}
    local by, list = {}, {}
    for _, h in ipairs(out.holdingsOf(char)) do
        local s = (h.place == 'bags' or h.place == 'bank') and plan.stacks[h.id]
        local dead = s and #s.parts > 0 or false
        for _, p in ipairs(s and s.parts or {}) do
            if not ((p.fate == 'hold' and p.rule == 'none') or (p.fate == 'bank' and p.rule == 'BANK-05')) then dead = false end
        end
        local i = dead and not left[h.item] and ctx:info(h.item)
        -- BAG-05a (11-17): never a quest item a quest in the log uses, and a quest item at all unless every quest in
        -- the log is known (Questie's database): an unknown quest may need it
        local questItem = i and (i.class == K.CLASS.quest or i.bind == 4)        -- a quest class, or bound as a quest item
        if i and (ctx:questUse(h.item) or (questItem and not ctx:questItemsKnown())) then i = nil end
        if i and i.name and (i.quality or 0) < K.QUALITY.rare and i.class ~= K.CLASS.key and ctx:vendorPrice(h.item) <= 0
                and (h.bound or ctx:worth(h.item) <= 0) then
            local e = by[h.item]
            if not e then
                e = {item = h.item, name = i.name, quality = i.quality, count = 0, stacks = {}, link = h.link,
                    why = questItem and 'A quest item no quest in your log uses (Questie checked them all); no vendor buys it'
                        or (h.bound and 'Bound: no vendor buys it, the house cannot take it, and nothing uses it')
                        or 'No vendor buys it, the house has no price for it, and nothing uses it'}
                by[h.item] = e
                list[#list + 1] = e
            end
            e.count = e.count + (h.count or 1)
            e.stacks[#e.stacks + 1] = {id = h.id, count = h.count or 1}
        end
    end
    table.sort(list, function(a, b)
        if a.name ~= b.name then return tostring(a.name) < tostring(b.name) end
        return tostring(a.item) < tostring(b.item)
    end)
    return list
end

---------------------------------------------------------------------------------------------------
-- The rules.

-- BAG-05, BAG-06: quest items, as many as the log asks for, kept in the bags (BANK-04, BANK-16: the
-- bank's come out). An item that starts a quest is kept, one; when its quest is in the log it is
-- that quest's objective and the log's count rules (BAG-06).
-- BAG-33 (11-18: "its just a permanent 'temporary' holding bin"): what he holds in his bin stays where it is, all of it,
-- before any other rule (first): never sold, vendored, mailed, banked, disenchanted or destroyed (Rules/Guard.lua too).
NS.Rules.add{id = 'BAG-33', title = 'In your holding bin',
    wants = function(ctx)
        local bin = ctx:mine('holdBin')
        if type(bin) ~= 'table' then return end
        for _, item in ipairs(U.keys(bin)) do
            local n = ctx:held(item)
            -- BAG-33a (11-19, Ashgrove's Battering Hammer, bought by hand and held by the bin: "Upgrade for your main hand
            -- (+44%)" never became "Put on"): a piece to wear is put on (GEAR-03), the bin keeps the rest
            local wear = NS.Gear and NS.Gear.slotFor and NS.Gear.slotFor(ctx.view, ctx.char, item)
            if wear then n = math.max(0, n - 1) end
            if n > 0 then
                ctx:keep{item = item, count = n, where = 'stay', tier = 'must', first = true,
                    why = 'In your holding bin: kept until you take it out'}
            end
        end
    end}

-- BAG-34 (11-18: "the guide has me picking up items from the auction house ahead of time and killing for items ahead
-- of time"; RestedXP deleted 11-24): what a quest on his route uses (QUEST-01a, Game/Hold.lua) stays in the bags;
-- only what is in the bags counts, and never what the addon bought for another plan (Game/Act.lua planBuys) until
-- that is used.
NS.Rules.add{id = 'BAG-34', title = 'For your quests',
    wants = function(ctx)
        local list = ctx:mine('guideItems')
        if type(list) ~= 'table' then return end
        local pb = ctx:mine('planBuys') or {}
        for _, item in ipairs(U.keys(list)) do
            local e = pb[tostring(item)]
            local bought = type(e) == 'table' and (tonumber(e.n) or 0) or 0
            local away = ctx:held(item, 'transit') + ctx:held(item, 'mail')
            local n = ctx:held(item, 'bags') - math.max(0, bought - away)
            local g = list[item]
            if n > 0 and type(g) == 'table' then
                -- BAG-34b (11-19, Ashgrove's Healing Potions banked by FIGHT-04 and taken back for it): the guide's keep claims
                -- last, so it only holds what no other rule already keeps in the bags
                ctx:keep{item = item, count = n, where = 'bags', tier = 'must', claimLast = true,
                    why = 'A quest the route will pick up asks for it (' .. tostring(g.guide or '?'):gsub('^the route: ', '')
                        .. '): kept until the quest is turned in'}                          -- QUEST-01a: the route's
            end
        end
    end}

-- BAG-35 (11-19: "there is like a bunch of books in the game that require collecting, one of the addons i believe is
-- oneforall has the list, those items should never be in question about what to do with. they all go to the person in
-- the top of the mage tower for turn in"): Forever's library books (Rules/Lib.lua L.BOOKS) are kept, every one: never
-- sold, vendored, mailed, disenchanted, destroyed or asked about (BANK-23a, Rules/Guard.lua). In the turn-in's city a
-- book this character has not turned in comes out of the bank for it (BAG-36); elsewhere it stays where it is.
local function bookSpot(ctx) return L.BOOK_TURN_IN[ctx:me().faction or ''] or L.BOOK_TURN_IN.Alliance end
B.bookSpot = bookSpot
local function inBookCity(ctx)
    local w = ctx:where()
    return not w.instance and w.zone == bookSpot(ctx).zone
end
-- BAG-36a (11-25: "they can just go in the bank until i'm actually in stormwind ... once i have 5 books that's when we
-- actually go and turn them in no sooner"): the books this character has not turned in, held anywhere.
function B.booksToTurnIn(ctx)
    local done = ctx:mine('booksDone') or {}
    local n, seen = 0, {}
    for _, h in ipairs(ctx:stacks()) do
        local q = L.BOOKS[id(h.item)]
        if q and h.place ~= 'worn' and h.place ~= 'transit' and not done[q] and not seen[q] then seen[q] = true; n = n + 1 end
    end
    return n
end
NS.Rules.add{id = 'BAG-35', title = 'Library books',
    wants = function(ctx)
        local done = ctx:mine('booksDone') or {}
        local s = bookSpot(ctx)
        local here = inBookCity(ctx) and B.booksToTurnIn(ctx) >= L.BOOK_BATCH                 -- BAG-36a
        local seen = {}
        for _, h in ipairs(ctx:stacks()) do
            local q = L.BOOKS[id(h.item)]
            if q and h.place ~= 'worn' and not seen[h.item] then
                seen[h.item] = true
                local n = ctx:held(h.item)
                if done[q] then
                    ctx:keep{item = h.item, count = n, where = 'bank', tier = 'must',
                        why = 'A library book you have turned in already: kept in the bank, never sold or destroyed'}
                else
                    ctx:keep{item = h.item, count = n, where = here and 'bags' or 'bank', tier = 'must',
                        why = here and ('A library book: ' .. s.who .. ' takes it, ' .. s.where)
                            or string.format('A library book: in the bank until you are in %s with %d to turn in', s.zone,
                                L.BOOK_BATCH)}
                end
            end
        end
    end}

-- BAG-36: in the turn-in's city, the books in the bags this character has not turned in are one stop at the turn-in
-- (Garion Wendell, the top of the Stormwind Mage Tower; Horde: Owen Thadd, Undercity), where he talked to them last
-- time, else QuestieDB Forever's spot.
NS.Rules.add{id = 'BAG-36', title = 'Turn in library books',
    wants = function(ctx)
        if not inBookCity(ctx) or B.booksToTurnIn(ctx) < L.BOOK_BATCH then return end              -- BAG-36a
        local done = ctx:mine('booksDone') or {}
        local n, seen = 0, {}
        for _, h in ipairs(ctx:stacks('bags')) do
            local q = L.BOOKS[id(h.item)]
            if q and not done[q] and not seen[q] then seen[q] = true; n = n + 1 end
        end
        if n == 0 then return end
        local s = bookSpot(ctx)
        local place = {name = s.who, map = s.map, x = s.x, y = s.y, zone = s.zone}
        for _, p in ipairs(ctx:fact('place', 'books') or {}) do
            if p.zone == s.zone and p.map and p.x then place = {name = s.who, map = p.map, x = p.x, y = p.y, zone = p.zone}; break end
        end
        ctx:remind{id = 'book-turn-in', text = string.format('Turn in %d library book%s to %s', n, n > 1 and 's' or '', s.who),
            kind = 'goto', tier = 'must', count = n, place = place,                         -- UI-08b: the button leads there
            why = 'Library books for the collection: ' .. s.who .. ' takes each one once a character, ' .. s.where}
    end}

NS.Rules.add{id = 'BAG-05', title = 'For a quest in your log',
    wants = function(ctx)
        local seen = {}
        for _, h in ipairs(ctx:stacks()) do
            if not seen[h.item] and h.place ~= 'worn' and ctx:info(h.item) then
                seen[h.item] = true
                local need = ctx:questNeed(h.item)
                local count = need > 0 and need or (ctx:flags(h.item).questStart and 1 or 0)
                -- BAG-05b (11-17, 5 Embossed Leather Cloaks for Moonglow Vest while its boots are still to make:
                -- "these are not 'quest items' they don't say 'Quest Item' on them and we have control of when and
                -- how we finish the quest so stuff like this can go in the bank"): what a quest asks for that is no
                -- quest item waits in the bank until everything its quest's items ask for is held, then comes out
                local i = ctx:info(h.item)
                local plain = need > 0 and i and i.class ~= K.CLASS.quest and i.bind ~= 4
                if plain and not B.questReady(ctx, h.item) then
                    ctx:keep{item = h.item, count = need, where = 'bank', tier = 'must',
                        why = 'Your quests ask for ' .. need .. ': it waits in the bank until the rest of the quest is ready'}
                elseif count > 0 then
                    ctx:keep{item = h.item, count = count, where = 'bags', tier = 'must',
                        why = need > 0 and ('Your quests ask for ' .. need) or 'Starts a quest'}
                elseif ctx:questUse(h.item) then
                    -- BAG-05a (11-17: "the items you had me destory were for quests that say complete, meaning i
                    -- STILL have to turn them in with the quest item"): what a quest in the log hands over or needs
                    -- brought is kept, all of it, in the bags to turn in
                    ctx:keep{item = h.item, count = ctx:held(h.item), where = 'bags', tier = 'must',
                        why = 'For your quest ' .. tostring(ctx:questUse(h.item)) .. ': turned in with it'}
                end
            end
        end
    end}

-- BAG-05b: a quest asking for this item has everything its item objectives ask for held (bags, bank, mail, on its
-- way; by name, as the log writes them): it is ready to be turned in once they are in the bags.
function B.questReady(ctx, item)
    local i = ctx:info(item)
    local name = i and i.name and i.name:lower()
    local q = ctx:mine('quests')
    if not (name and q) then return true end
    local held = {}
    for _, h in ipairs(ctx:stacks()) do
        local hi = h.place ~= 'worn' and ctx:info(h.item)
        if hi and hi.name then held[hi.name:lower()] = (held[hi.name:lower()] or 0) + (h.count or 1) end
    end
    local asked = false
    for _, quest in ipairs(q.quests or {}) do
        local mine, ready = false, true
        for _, o in ipairs(quest.items or {}) do
            local on = o.name and o.name:lower()
            if on == name then mine = true end
            if on and (held[on] or 0) < (o.need or 0) then ready = false end
        end
        if mine then
            asked = true
            if ready then return true end
        end
    end
    return not asked
end

-- Whether this character levels a profession, for its recipes (BAG-07). The cook and the fisherman
-- are one each (PROF-10, SKILL-07); First Aid follows its switch (PROF-03). Unset means yes: a
-- recipe is kept on a doubt.
function B.ownProfession(ctx, prof)
    if not prof or not ctx:skill(prof) then return false end
    if prof == 'Cooking' then local who = ctx:setting('cook'); return who == nil or who == ctx.char end
    if prof == 'Fishing' then local who = ctx:setting('fisherman'); return who == nil or who == ctx.char end
    if prof == 'First Aid' then return ctx:setting('firstAid', true) ~= false end
    return true
end

-- Whether a recipe item is learned, from the profession window's read (the `recipes` fact): true,
-- false, or nil when the window was never read. Matched by the recipe item, else by the name it
-- teaches ("Pattern: Red Linen Bag" teaches "Red Linen Bag").
-- OTHER-14 (11-27, his stutter report: plan pieces of 36-48 ms in PROF-70a, FIGHT-04, AH-56, AH-61; replayed on his
-- saved data, the time went to the same lookups asked thousands of times a build): the book indexed once a plan, character and
-- profession: by the recipe item, the name, and the made item's name, each with its place in the book's order.
local bookIndex = setmetatable({}, {__mode = 'k'})
local function bookOf(ctx, prof, list)
    local byView = bookIndex[ctx.view]
    if not byView then byView = {}; bookIndex[ctx.view] = byView end
    local k = tostring(ctx.char) .. '|' .. tostring(prof)
    local idx = byView[k]
    if idx then return idx end
    idx = {recipe = {}, name = {}, made = {}}
    local i = 0
    for _, r in U.spairs(list) do
        NS.Planner.deepTick()  -- OTHER-14 (11-27): a pause
        if type(r) == 'table' then
            i = i + 1
            local e = {i = i, learned = r.learned and true or false}
            if r.recipe and not idx.recipe[tostring(r.recipe)] then idx.recipe[tostring(r.recipe)] = e end
            if r.name and not idx.name[r.name] then idx.name[r.name] = e end
            if r.item and ctx:info(r.item) then
                local n = ctx:name(r.item)
                if n and not idx.made[n] then idx.made[n] = e end
            end
        end
    end
    byView[k] = idx
    return idx
end
function B.recipeLearned(ctx, item, prof)
    local rec = ctx:mine('recipes')
    local list = rec and rec[prof]
    if type(list) ~= 'table' then return nil end
    local info = ctx:info(item)
    local teaches = info and info.name and (info.name:gsub('^[^:]+:%s*', ''))
    local idx = bookOf(ctx, prof, list)
    local best
    local found = {idx.recipe[tostring(item)] or false, teaches and idx.name[teaches] or false,
        teaches and idx.made[teaches] or false}
    for n = 1, 3 do
        local e = found[n]
        if e and (not best or e.i < best.i) then best = e end
    end
    if best then return best.learned end
    return false      -- the window lists what is learned; a recipe not in it is not
end

-- BAG-07: a recipe for this character's own profession that it has not learned is kept to learn; it
-- waits in the bank (BANK-05). Tier 'ahead' so a learn-now want (PROF-28) claims it first.
NS.Rules.add{id = 'BAG-07', title = 'A recipe for your profession, to learn',
    wants = function(ctx)
        local seen = {}
        for _, h in ipairs(ctx:stacks()) do
            if not seen[h.item] and h.place ~= 'worn' and ctx:isRecipe(h.item) then
                seen[h.item] = true
                local prof = B.RECIPE_PROF[ctx:info(h.item).sub or -1]
                if B.ownProfession(ctx, prof) and B.recipeLearned(ctx, h.item, prof) ~= true then
                    ctx:keep{item = h.item, count = 1, where = 'bank', tier = 'ahead',
                        why = 'A ' .. prof .. ' recipe to learn'}
                end
            end
        end
    end}

-- BAG-08, BAG-09: "<Right Click to Open>" is opened by whoever holds it, first of all fates; one in
-- the bank comes out for it. Never a locked box (Q-ITEM-16, SKILL-09), never a Favor item (CRATE-02).
NS.Rules.add{id = 'BAG-08', title = 'Open it',
    fate = function(ctx, st)
        if not ((st.place == 'bags' or st.place == 'bank') and ctx:info(st.item)) then return end
        if B.sealedWrit(ctx, st.item) then                                           -- CRATE-02b
            ctx:offer{fate = 'open', value = B.OPEN_VALUE, why = "A sealed writ: opened into its Craftsman's Writ order"}
        elseif B.canOpen(ctx, st.item, st) and not ctx:isFavorItem(st.item) then
            ctx:offer{fate = 'open', value = B.OPEN_VALUE, why = 'Right click to open'}
        end
    end}

-- BAG-32: anything "Locked, Requires Pick Lock" goes to the rogue (the player, 11-16: "anything that says
-- Locked Requires Pick Lock, should be sent to my rogue"). The rogue picks and opens every locked box
-- at once (the player, 11-16: "the correct thing to do is immediately unlock them and open them"): it rides
-- in the bags with a "Pick the lock" row (practice for SKILL-11; done anywhere), and a picked box opens
-- (BAG-08). Only a box the game refused (its skill too low, Game/ExecItems.lua's pickRefused) or one a
-- live Lockpicking read says is too hard waits in the bank, tried again at the next level.
NS.Store.KINDS.pickRefused = 'char|item'        -- {level, at, text}: the game refused Pick Lock on it
function B.canPick(ctx, item)
    if not ctx:knows('Pick Lock') then return false, 'waits for Pick Lock' end
    local need = ctx:flags(item).lockSkill or 0
    local rank = ctx:skill('Lockpicking')
    if rank and rank > 0 and rank < need then return false, 'waits for Lockpicking ' .. need end
    local refused = ctx:fact('pickRefused', ctx.char .. '|' .. tostring(item))
    if refused and (refused.level or 0) >= (ctx:level() or 0) then
        return false, 'too hard for now: tried again at level ' .. ((refused.level or 0) + 1)
    end
    return true
end
NS.Rules.add{id = 'BAG-32', title = 'A locked box goes to the rogue',
    wants = function(ctx)
        if tostring(ctx:class() or ''):upper() ~= 'ROGUE' then return end
        local rank = ctx:skill('Lockpicking')
        local seen = {}
        for _, h in ipairs(ctx:stacks()) do
            if h.place ~= 'worn' and h.place ~= 'transit' and B.isLocked(ctx, h) then
                local need = ctx:flags(h.item).lockSkill or 0
                local can, wait = B.canPick(ctx, h.item)
                if not seen[h.item] then
                    seen[h.item] = true
                    -- BAG-32a (11-17, Bumblewit with two Battered Junkboxes: "the 2nd box i didn't get one"): the keep
                    -- holds only the boxes still locked; a picked one of the same kind is left to open (BAG-08).
                    local n, only = 0, {}
                    for _, o in ipairs(ctx:stacks()) do
                        if o.item == h.item and o.place ~= 'worn' and o.place ~= 'transit' and B.isLocked(ctx, o) then
                            n = n + o.count; only[o.id] = true
                        end
                    end
                    ctx:keep{item = h.item, count = n, only = only, where = can and 'bags' or 'bank', tier = 'must',
                        why = can and 'Locked: pick it, then open it' or ('Locked: ' .. wait)}
                end
                if can and h.place == 'bags' then
                    ctx:remind{kind = 'pick', text = 'Pick the lock: ' .. ctx:name(h.item), item = h.item, stack = h.id,
                        tier = 'must', where = 'field', why = 'Pick Lock opens it' ..
                            (need > 0 and (' (needs Lockpicking ' .. need .. (rank and rank > 0 and ('; you have ' .. rank) or '') .. ')') or '')}
                end
            end
        end
    end,
    fate = function(ctx, st)
        if st.bound or (st.place ~= 'bags' and st.place ~= 'bank' and st.place ~= 'mail') then return end
        if tostring(ctx:class() or ''):upper() == 'ROGUE' or not B.isLocked(ctx, st) then return end
        local rogue = B.rogueFor(ctx, st.item)
        if rogue and rogue ~= ctx.char then
            ctx:offer{fate = 'mail', to = rogue, value = 1e8, why = 'Locked: ' .. NS.Planner.short(rogue) .. ' picks it'}
        end
    end}

-- BAG-37 (11-20, Sparkwright, a level 6 mage, just learned Comprehend Scroll: "should we add this in so when we get a
-- scroll in our bags the todo has up comprehend it? ... should we have all characters mail their scrolls to
-- Sparkwright?"; "1 and 2, go"): a scroll to read (B.isCipher) is never sold, vendored or destroyed. The mage reads it
-- where it stands, one press a scroll ("Comprehend Scroll: TOPAZ YORAK": +1 Comprehension, and a spell, familiar or
-- imbue; a misread turns him into a sheep for a few seconds and the scroll stays). Another character mails its
-- scrolls to the mage once 3 wait (MAIL-04: 30c a scroll, they do not stack), keeping fewer meanwhile. A scroll the
-- game would not let him read (his level or Comprehension too low) waits, tried again at his next level.
B.SCROLL_BATCH = 3
NS.Store.KINDS.comprehendRefused = 'char|item'     -- {level, rank, at, text}: the game refused to read it
local function knowsComprehend(ctx, c)
    if c == ctx.char then return ctx:knows('Comprehend Scroll') end
    local sp = ctx:fact('spells', c)
    return sp ~= nil and type(sp.known) == 'table' and sp.known['Comprehend Scroll'] == true
end
-- The mage the scrolls go to: one that reads them, the highest level first; else the highest mage (it learns at 6).
-- Never a Resting character.
function B.mageFor(ctx)
    local best, bestCan, bestLevel
    for _, c in ipairs(ctx:keys('identity')) do
        local who = ctx:fact('identity', c)
        local s = ctx:fact('settings', c)
        if who and tostring(who.class or ''):upper() == 'MAGE' and not (s and s.resting) then
            local can, level = knowsComprehend(ctx, c), who.level or 0
            if not best or (can and not bestCan) or (can == bestCan and (level > bestLevel or (level == bestLevel and c < best))) then
                best, bestCan, bestLevel = c, can, level
            end
        end
    end
    return best
end
-- BAG-37a (11-25: "Trying to comprehend scrolls that are too high in skill level for me, they should probably be put
-- in the bank for later"): whether a scroll waits, and why ('refused': the game said no to it at this level and
-- Comprehension; 'level': it said no to one of this item level or lower; 'after': the lowest of them is tried first).
-- held: his scrolls' item ids (bags and bank), for the one tried first after a rise.
local function ilvlOf(ctx, item) local i = ctx:info(item); return i and tonumber(i.ilvl) or nil end
function B.readWaits(ctx, item, held)
    local lvl, comp = ctx:level() or 0, ctx:skill('Comprehension') or 0
    local function fresh(r) return (r.level or 0) >= lvl and (r.rank or 0) >= comp end
    local own = ctx:fact('comprehendRefused', ctx.char .. '|' .. tostring(item))
    if own and fresh(own) then return true, 'refused' end
    local il = ilvlOf(ctx, item)
    if not il then return false end
    local pre, staleLow = ctx.char .. '|', nil
    for _, k in ipairs(ctx:keys('comprehendRefused')) do
        if type(k) == 'string' and k:sub(1, #pre) == pre then
            local r, l2 = ctx:fact('comprehendRefused', k), ilvlOf(ctx, k:sub(#pre + 1))
            if type(r) == 'table' and l2 and l2 <= il then
                if fresh(r) then return true, 'level', l2 end
                if not staleLow or l2 < staleLow then staleLow = l2 end
            end
        end
    end
    if staleLow and held then
        local probe, pl
        for _, it in ipairs(held) do
            local l2 = ilvlOf(ctx, it)
            if l2 and l2 >= staleLow and (not probe or l2 < pl or (l2 == pl and tostring(it) < tostring(probe))) then
                probe, pl = it, l2
            end
        end
        if probe and tostring(probe) ~= tostring(item) then return true, 'after', probe end
    end
    return false
end
-- BAG-37c (11-27: "the only scrolls i think we need to keep from comprehension as a mage for sure is the Scroll of
-- Liminal Passage, so never get rid of those unless we have like 2 full stacks, then we can sell them"): a mage keeps it,
-- up to two of the game's stacks (bags and bank together); the stack size not read yet: all of it.
B.LIMINAL = 'Scroll of Liminal Passage'
B.LIMINAL_STACKS = 2
NS.Rules.add{id = 'BAG-37c', title = 'A mage keeps his Scroll of Liminal Passage',
    wants = function(ctx)
        if tostring(ctx:class() or ''):upper() ~= 'MAGE' then return end
        local seen = {}
        for _, h in ipairs(ctx:stacks()) do
            if h.place ~= 'worn' and h.place ~= 'transit' and not seen[h.item] then
                seen[h.item] = true
                local i = ctx:info(h.item)
                if i and i.name == B.LIMINAL then
                    local n = ctx:held(h.item) - ctx:held(h.item, 'transit')
                    local cap = tonumber(i.stack) and i.stack * B.LIMINAL_STACKS or n
                    if math.min(n, cap) > 0 then
                        ctx:keep{item = h.item, count = math.min(n, cap), where = 'any', tier = 'must',
                            why = 'Scroll of Liminal Passage: kept, up to two full stacks'}
                    end
                end
            end
        end
    end}

NS.Rules.add{id = 'BAG-37', title = 'A scroll goes to the mage',
    wants = function(ctx)
        local mage = tostring(ctx:class() or ''):upper() == 'MAGE'
        local can = mage and ctx:knows('Comprehend Scroll')
        local held, seen = {}, {}
        for _, h in ipairs(ctx:stacks()) do
            if h.place ~= 'worn' and h.place ~= 'transit' and not h.bound and B.isCipher(ctx, h.item) then
                held[h.item] = (held[h.item] or 0) + (h.count or 1)
            end
        end
        local total = 0
        for _, n in pairs(held) do total = total + n end
        local to = not mage and B.mageFor(ctx) or nil
        local heldIds = NS.U.keys(held)
        for _, item in ipairs(heldIds) do
            if mage then
                local waits, how, other = B.readWaits(ctx, item, heldIds)
                local why = 'A scroll to read: Comprehend Scroll'
                if not can then why = 'A scroll to read once you learn Comprehend Scroll (level 6)'
                elseif how == 'refused' then why = 'A scroll to read: too hard for now, in the bank until your next level'
                elseif how == 'level' then
                    why = 'A scroll to read: one of item level ' .. tostring(other) .. ' was too hard, so this one waits in '
                        .. 'the bank too, until your next level'
                elseif how == 'after' then
                    why = 'A scroll to read: waits in the bank while ' .. ctx:name(other) .. ' is tried first'
                end
                -- BAG-37a: one he cannot read yet waits in the bank (bag room)
                ctx:keep{item = item, count = held[item], where = (can and not waits) and 'bags' or (can and 'bank') or 'any',
                    tier = 'must', why = why}
            elseif not to or total < B.SCROLL_BATCH then
                -- fewer than 3 wait here (a letter is 30c a scroll); no mage at all: kept all the same
                ctx:keep{item = item, count = held[item], where = 'any', tier = 'must',
                    why = to and string.format('A scroll for %s: mailed once %d wait', NS.Planner.short(to), B.SCROLL_BATCH)
                        or 'A scroll only a mage reads'}
            end
        end
        if not can then return end
        for _, h in ipairs(ctx:stacks()) do
            if h.place == 'bags' and not h.bound and B.isCipher(ctx, h.item) and not B.readWaits(ctx, h.item, heldIds) then
                ctx:remind{kind = 'comprehend', text = 'Comprehend ' .. ctx:name(h.item), item = h.item, stack = h.id,
                    tier = 'must', where = 'field',
                    why = 'Comprehend Scroll reads it: +1 Comprehension, and a spell, familiar or imbue. A misread turns you '
                        .. 'into a sheep for a few seconds; the scroll stays, press again.'}
            end
        end
    end,
    fate = function(ctx, st)
        if st.bound or (st.place ~= 'bags' and st.place ~= 'bank' and st.place ~= 'mail') then return end
        if tostring(ctx:class() or ''):upper() == 'MAGE' or not B.isCipher(ctx, st.item) then return end
        local mage = B.mageFor(ctx)
        if mage and mage ~= ctx.char then
            ctx:offer{fate = 'mail', to = mage, value = 1e8, why = 'A scroll to read: ' .. NS.Planner.short(mage) .. ' comprehends it'}
        end
    end}

-- BAG-38 (11-22: "light feathers are used for mages to go once an hour and learn comprehension ... so i think all feathers
-- must go to the mage"; his find: Forever's Study, cast in a faction library, uses 1 Light Feather, an hour's cooldown,
-- and makes a Bundle of Scrolls): a Light Feather is never sold, vendored or destroyed. A mage keeps its own (FIGHT-36);
-- another character mails its feathers to the mage (B.mageFor: the one who reads scrolls, the highest level first) once
-- 5 wait (ours: MAIL-04, 30c a letter), keeping fewer meanwhile. A priest keeps its own for Levitate (FIGHT-36).
B.FEATHER = 17056
B.FEATHER_BATCH = 5
local function keepsFeathers(ctx)
    local cls = tostring(ctx:class() or ''):upper()
    return cls == 'MAGE' or cls == 'PRIEST'
end
-- BAG-38a (11-22: "5. yes study reminder and buy feathers"; his find: Study, cast inside a faction library, takes 1 Light
-- Feather and is ready again an hour later): the mage who knows Study keeps 10 feathers in the bags (10 ours), bought
-- where a vendor sells them or at the house; with a feather in the bags and Study ready, To do sends him to the library
-- (Garion Wendell's, at the top of the Mage Tower in Stormwind; Owen Thadd's in Undercity) and the big button casts it.
B.STUDY = 'Study'
B.STUDY_HOURS = 1
B.FEATHER_STOCK = 10
NS.Store.KINDS.study = 'char'          -- {readyAt}: when Study is ready again (Game/Readers.lua: the cast, the cooldown)
function B.knowsStudy(ctx)
    return ctx:knows(B.STUDY) and true or false
end
-- BAG-38b (11-25: "whenever i'm near one on cooldown the todo can divert me"): the libraries Study is cast in (his
-- faction's, and every spot he cast it in since), and the one in the town he is in, the nearest; nil elsewhere.
NS.Store.KINDS.studySpots = 'account'  -- {{map, x, y, zone, sub}}: where Study was cast (Game/Readers.lua)
function B.studySpots(ctx)
    local out = {}
    for _, s in ipairs(L.STUDY_SPOTS[ctx:me().faction or ''] or L.STUDY_SPOTS.Alliance) do out[#out + 1] = s end
    for _, s in ipairs(ctx:fact('studySpots', 'account') or {}) do
        if type(s) == 'table' and s.map and s.x and s.zone then
            out[#out + 1] = {name = 'the library' .. (s.sub and s.sub ~= '' and (' (' .. s.sub .. ')') or ''), zone = s.zone,
                map = s.map, x = s.x, y = s.y}
        end
    end
    return out
end
function B.libraryPlace(ctx)
    local w = ctx:where()
    if not w.zone or w.instance then return nil end
    local best, bd
    for _, s in ipairs(B.studySpots(ctx)) do
        if s.zone == w.zone then
            local d = (w.map == s.map and w.x and w.y) and ((w.x - s.x) ^ 2 + (w.y - s.y) ^ 2) or 1
            if not bd or d < bd then best, bd = s, d end
        end
    end
    return best and {name = best.name, zone = best.zone, map = best.map, x = best.x, y = best.y} or nil
end
NS.Rules.add{id = 'BAG-38a', title = 'Study in the library',
    wants = function(ctx)
        if tostring(ctx:class() or ''):upper() ~= 'MAGE' or not B.knowsStudy(ctx) then return end
        ctx:want{item = tostring(B.FEATHER), count = B.FEATHER_STOCK, where = 'bags', tier = 'prof',
            why = 'Light Feathers for Study: one a cast in the library, an hour apart'}
        if ctx:held(tostring(B.FEATHER), 'bags') <= 0 then return end
        local st = ctx:mine('study')
        local ready = not (type(st) == 'table' and (st.readyAt or 0) > ctx.now)
        if not ready then return end
        local place = B.libraryPlace(ctx)
        if not place then return end                                         -- BAG-38b: only in a library's town
        ctx:remind{id = 'study', kind = 'study', text = 'Cast Study in the library', tier = 'prof', place = place,
            why = 'Study uses 1 Light Feather inside ' .. place.name .. ': a Bundle of Scrolls; ready again in an hour'}
    end,
    source = function(ctx, w)
        if w.rule ~= 'BAG-38a' or w.noBuy or (w.unmet or 0) <= 0 then return end
        local F = NS.Fight
        if F and F.offerVendor then F.offerVendor(ctx, w, w.items[1]) end
    end}

NS.Rules.add{id = 'BAG-38', title = 'Light Feathers go to the mage',
    wants = function(ctx)
        if keepsFeathers(ctx) then return end
        local n = 0
        for _, h in ipairs(ctx:stacks()) do
            if h.place ~= 'worn' and h.place ~= 'transit' and id(h.item) == B.FEATHER then n = n + (h.count or 1) end
        end
        if n <= 0 then return end
        local to = B.mageFor(ctx)
        if to and to ~= ctx.char and n >= B.FEATHER_BATCH then return end              -- the fate mails them
        ctx:keep{item = tostring(B.FEATHER), count = n, where = 'any', tier = 'must',
            why = to and string.format("For %s's Study: mailed once %d wait", NS.Planner.short(to), B.FEATHER_BATCH)
                or "A mage's Study uses it: kept"}
    end,
    fate = function(ctx, st)
        if st.bound or id(st.item) ~= B.FEATHER or keepsFeathers(ctx) then return end
        if st.place ~= 'bags' and st.place ~= 'bank' and st.place ~= 'mail' then return end
        local mage = B.mageFor(ctx)
        if mage and mage ~= ctx.char then
            ctx:offer{fate = 'mail', to = mage, value = 1e8, why = "For " .. NS.Planner.short(mage) .. "'s Study: one a cast in a library"}
        end
    end}

-- BAG-39 (11-23: "Shiny Fish scales are used by the Shaman class to breath underwater, they should be sent to to him.
-- Shaman should keep at most 1 stack in bags."): the shaman (the highest level one, not resting) keeps one stack of
-- Shiny Fish Scales in the bags, out of the bank or the mail if his bags hold fewer; what is past the stack follows the
-- other rules. Every other character mails its scales to him while he holds less than a stack (in his bags, bank, mail
-- or on its way), once B.SCALES_BATCH wait or what he lacks (ours: MAIL-04's 30c a letter); past that they follow the
-- other rules too.
B.SCALES = 17057
B.SCALES_BATCH = 5
B.SCALES_STACK = 20          -- only while the client has not said its stack size
function B.shamanFor(ctx)
    local best, bestLevel
    for _, c in ipairs(ctx:keys('identity')) do
        local who = ctx:fact('identity', c)
        local set = ctx:fact('settings', c)
        if who and tostring(who.class or ''):upper() == 'SHAMAN' and not (set and set.resting) then
            local level = who.level or 0
            if not best or level > bestLevel or (level == bestLevel and c < best) then best, bestLevel = c, level end
        end
    end
    return best
end
local function scalesHeld(ctx, c)
    local n = 0
    for _, h in ipairs(ctx.out.holdingsOf(c)) do
        if h.place ~= 'worn' and id(h.item) == B.SCALES then n = n + (h.count or 1) end
    end
    return n
end
local function scalesStack(ctx)
    local i = ctx:info(tostring(B.SCALES))
    return (i and (i.stack or 0) > 0) and i.stack or B.SCALES_STACK
end
NS.Rules.add{id = 'BAG-39', title = 'Shiny Fish Scales go to the shaman',
    wants = function(ctx)
        local shaman = B.shamanFor(ctx)
        if not shaman then return end
        local stack = scalesStack(ctx)
        local mine = scalesHeld(ctx, ctx.char)
        if mine <= 0 then return end
        if shaman == ctx.char then
            ctx:keep{item = tostring(B.SCALES), count = math.min(mine, stack), where = 'bags', tier = 'fight',
                why = 'Water Breathing uses them: one stack in your bags'}
            return
        end
        local short = stack - scalesHeld(ctx, shaman)
        if short <= 0 then return end
        if mine >= math.min(B.SCALES_BATCH, short) then return end              -- the fate mails them
        ctx:keep{item = tostring(B.SCALES), count = mine, where = 'any', tier = 'must',
            why = string.format("For %s's Water Breathing: mailed once %d wait", NS.Planner.short(shaman),
                math.min(B.SCALES_BATCH, short))}
    end,
    fate = function(ctx, st)
        if st.bound or id(st.item) ~= B.SCALES then return end
        if st.place ~= 'bags' and st.place ~= 'bank' and st.place ~= 'mail' then return end
        local shaman = B.shamanFor(ctx)
        if not shaman or shaman == ctx.char then return end
        if scalesHeld(ctx, shaman) >= scalesStack(ctx) then return end
        ctx:offer{fate = 'mail', to = shaman, value = 1e8,
            why = 'For ' .. NS.Planner.short(shaman) .. "'s Water Breathing: one stack in his bags"}
    end}

-- BAG-10..17: bags by slot count. Own bags go on by a press (an empty slot, or over a smaller bag:
-- BAG-17a); a spare goes by mail to whoever gains the most; a bag that would add bank slots is kept.
NS.Rules.add{id = 'BAG-10', title = 'Every character gets bags',
    wants = function(ctx)
        local has = false
        for _, h in ipairs(ctx:stacks()) do
            local k = h.place ~= 'worn' and B.bagKind(ctx, h.item)
            if k == 'plain' or k == 'reagent' then has = true; break end
        end
        if not has then return end
        local a = B.allocate(ctx)
        local own, kept = {}, {}
        for _, h in ipairs(ctx:stacks()) do
            local o = a.own[h.id]
            if o then
                own[h.item] = (own[h.item] or 0) + 1
                if h.place == 'bags' then
                    local name = ctx:name(h.item)
                    if o.over == 0 then
                        -- BAG-17: into an empty slot by a press
                        ctx:remind{kind = 'equip-bag', text = 'Put on ' .. name, item = h.item, stack = h.id,
                            bag = o.bag, tier = 'gear', why = 'An empty bag slot: ' .. o.size .. ' more slots'}
                    else
                        -- BAG-17a: over a smaller bag by a press: what it holds and then the bag itself go to free
                        -- slots of the other bags; with too few, at the bank (the rest goes in the bank)
                        local bags = ctx:fact('bags', o.char) or {}
                        local box = bags[o.bag]
                        local inside = B.usedIn(box)
                        local room = B.freeSlots(bags) - (B.general(box) and (box.size or 0) - inside or 0)
                        local fits = room >= inside + 1
                        local more = o.size - o.over
                        ctx:remind{kind = 'swap-bag', text = 'Swap in ' .. name, item = h.item, stack = h.id, bag = o.bag,
                            over = o.over, place = not fits and {kind = 'bank'} or nil, tier = 'gear',
                            why = fits and string.format('Bigger than your %d-slot bag: %d more slots', o.over, more)
                                or string.format('Bigger than your %d-slot bag (%d more slots): your bags lack room for '
                                    .. 'the %d things in it, so they go in the bank', o.over, more, inside)}
                    end
                end
            elseif a.bank[h.id] or a.keep[h.id] then
                kept[h.item] = (kept[h.item] or 0) + 1
            end
        end
        for _, item in ipairs(U.keys(own)) do
            ctx:keep{item = item, count = own[item], where = 'bags', tier = 'gear', why = 'A bigger bag for you'}
        end
        -- BAG-14, BAG-15: kept for a bank bag slot; it waits in the bank (Bank.lua puts it in when the
        -- bank needs it, BANK-19, BANK-20)
        for _, item in ipairs(U.keys(kept)) do
            ctx:keep{item = item, count = kept[item], where = 'bank', tier = 'ahead', why = 'A bigger bag for a bank bag slot'}
        end
    end,
    fate = function(ctx, st)
        if not ctx:isBag(st.item) then return end
        local g = B.allocate(ctx).give[st.id]
        if g then
            ctx:offer{fate = 'mail', to = g.to, value = B.MAIL_VALUE,
                why = string.format('A bigger bag for %s (%d more slots)', NS.Planner.short(g.to), g.size - g.over)}
        end
    end}

-- BAG-28: bags full out of town: the first row destroys the cheapest stack nothing needs, one a
-- press. Made before the keeps are known, so it judges strictly; the press itself destroys what
-- NS.Room.candidate picks from the plan. In a town the vendor and the bank make room instead.
NS.Rules.add{id = 'BAG-28', title = 'Bags full: make room',
    wants = function(ctx)
        if not ctx.current or ctx:inTown() then return end
        local bags = ctx:mine('bags')
        if not bags or B.freeSlots(bags) > 0 then return end
        local c = pick(ctx, ctx.char, nil)
        if c then
            ctx:remind{kind = 'destroy', text = 'Destroy ' .. ctx:name(c.item) .. ' (bags full)', item = c.item,
                count = c.count, stack = c.stack, value = c.value, where = 'field', tier = 'must', why = c.why}
        end
    end}

-- BAG-29: soulbound weapons and armor, green or lower, that no vendor buys and the house cannot take
-- (bound), not kept to wear (the fate rules see only what nothing claimed) and not a tool, are
-- destroyed one a press. The one destroy fate: it is not for room, it is the stack's only end, and a
-- fate keeps the tooltip's sentence the same as the row's (UI-05). Value 0: anything else wins.
NS.Rules.add{id = 'BAG-29', title = 'Nothing can sell it',
    fate = function(ctx, st)
        if not st.bound or (st.place ~= 'bags' and st.place ~= 'bank') then return end
        local i = ctx:info(st.item)
        if not i or (i.quality or 0) > K.QUALITY.uncommon or not ctx:isGear(st.item) then return end
        if ctx:vendorPrice(st.item) > 0 or ctx:isQuestItem(st.item) or L.FIELD_KIT[id(st.item)] then return end
        ctx:offer{fate = 'destroy', value = 0, why = 'Bound, and no vendor buys it'}
    end}
