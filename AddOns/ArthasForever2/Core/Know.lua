-- Know: what rules ask about items, the character and the world, in one place, on the rule context.
-- Everything comes from facts or reference data through the view (so snapshots keep it); nothing
-- here calls the game.
local _, NS = ...
local U = NS.U
local K = {}
NS.Know = K
local Ctx = NS.Rules.Ctx

-- Item classes the rules rely on (Q-ITEM-24).
K.CLASS = {consumable = 0, container = 1, weapon = 2, armor = 4, reagent = 5, projectile = 6,
    trade = 7, recipe = 9, quiver = 11, quest = 12, key = 13, misc = 15}
K.SUB = {food = 5, bandage = 7, potion = 1, plainBag = 0, reagentBag = 11, bow = 2, gun = 3,
    crossbow = 18, fishingPole = 20, miscWeapon = 14, arrow = 2, bullet = 3, leather = 6}
K.QUALITY = {poor = 0, common = 1, uncommon = 2, rare = 3, epic = 4}

-- Classes (FIGHT-01, FIGHT-02, FIGHT-03): who has no heal, who uses mana.
K.NO_HEAL = {WARRIOR = true, ROGUE = true, HUNTER = true, WARLOCK = true}
K.MANA = {MAGE = true, PRIEST = true, WARLOCK = true, DRUID = true, PALADIN = true, SHAMAN = true, HUNTER = true}
K.CLOTH = {MAGE = true, PRIEST = true, WARLOCK = true}

-- Inventory slots (Q-ITEM-23).
K.SLOT = {ammo = 0, mainHand = 16, offHand = 17, ranged = 18}

-- Placed vendors and stations are never vendors or places (DATA-07, Q-VEND-14).
K.PLACED = {['Reagent Bot'] = true, ['Repair Bot'] = true, ['Field Repair Bot 74A'] = true, ['Mana Well'] = true}

-- DATA-08b (11-17, at Three Corners: "there absolutely was a banker here but now tis a mailbox???"): the
-- trade camps' spot changes. Seen within 5 yd of each other: a mailbox Tue 11-10 and Tue 11-17, a banker
-- Sun 11-15 (four times, both PCs); the guides: it rotates between an auctioneer, a banker and a mailbox,
-- no schedule given. A bank or mailbox there counts only on the day it was last seen (by him or by the
-- others sharing, DATA-14), on his clock; every sighting is kept to learn the schedule.
K.CAMP_PLACES = {['Three Corners'] = true, ['Durotar Supply and Logistics'] = true}
K.CAMP_SEEN_MAX = 60          -- sightings kept per place
K.CAMP_SEEN_GAP = 1800        -- a new sighting once half an hour has passed since the last
K.dayOffset = 0               -- his clock's offset from UTC, in seconds (Game/Env.lua sets it)
function K.campPlace(p) return type(p) == 'table' and K.CAMP_PLACES[p.sub or ''] == true end
function K.day(t) return math.floor(((tonumber(t) or 0) + (K.dayOffset or 0)) / 86400) end
function K.lastSeen(p)
    local a, b = tonumber(p.at), tonumber(p.othersAt)
    if a and b then return math.max(a, b) end
    return a or b or 0
end
function K.placeToday(p, now)
    if not K.campPlace(p) then return true end
    return now ~= nil and K.day(K.lastSeen(p)) == K.day(now)
end

-- This character.
function Ctx:me() return self.view:get('identity', self.char) or {} end
function Ctx:class() return self:me().class end
function Ctx:level() return self:me().level or 1 end
function Ctx:money() return self:me().money or 0 end
function Ctx:usesMana() return K.MANA[self:class() or ''] or false end
function Ctx:canHeal() return not K.NO_HEAL[self:class() or ''] end

-- The client's item info ({name, quality, ilvl, req, class, sub, equip, stack, sell, bind}), nil
-- while the item is not loaded (Q-ITEM-02: never a guess).
function Ctx:info(item)
    local id = U.itemId(item)
    return id and (self.view:get('iteminfo', tostring(id)))
end
-- What the game taught about an item: tooltip flags (open, camp, questStart, scarce, bagSlots,
-- unique) and what happened to it (refuse: a vendor would not buy it).
function Ctx:flags(item)
    local id = U.itemId(item)
    return id and (self.view:get('item', tostring(id))) or {}
end
function Ctx:name(item)
    local i = self:info(item)
    return i and i.name or U.itemName(item)
end
function Ctx:vendorPrice(item)
    local i = self:info(item)
    if not i or self:flags(item).refuse then return 0 end
    return i.sell or 0
end

-- The house's price row for this character's market (Data.lua's feed), and the usual price
-- (DATA-03: the 7-day low, else the reference price).
function Ctx:price(item)
    return self.view:ref('prices', tostring(item))
end
function Ctx:usual(item)
    local p = self:price(item)
    if not p then return nil end
    local v = p.low7 or p.ref                           -- DATA-03: the 7-day low, else the reference
    if v and v > 0 then return v end
    return nil
end

-- Skills ({[name] = {rank, max}}) and known spells ({[name] = true}).
function Ctx:skill(name)
    local s = self:mine('skills')
    local r = s and s[name]
    if r then return r.rank or 0, r.max or 0 end
    return nil
end
function Ctx:knows(spellName)
    local s = self:mine('spells')
    return s and s.known and s.known[spellName] or false
end

-- How many of an item the quests in the log ask for (BAG-05, by the objective's item name, in any
-- case: the log and the item may write it differently, as the old addon found).
function Ctx:questNeed(item)
    local q = self:mine('quests')
    if not q then return 0 end
    local name = self:info(item) and self:info(item).name
    if not name then return 0 end
    name = name:lower()
    local need = 0
    for _, quest in ipairs(q.quests or {}) do
        for _, o in ipairs(quest.items or {}) do
            if o.name and o.name:lower() == name then need = need + math.max(0, (o.need or 0)) end
        end
    end
    return need
end

-- BAG-05a (11-17: "quest items that are attached to a quest in my quest log should not be asked about they are still
-- working"): the title of a quest in the log that uses the item (hands it over, needs it brought or asks for it:
-- Game/Readers.lua's Questie read), else nil.
function Ctx:questUse(item)
    local q = self:mine('quests')
    local id = U.itemId(item)
    if not (q and id) then return nil end
    for _, quest in ipairs(q.quests or {}) do
        if type(quest.itemIds) == 'table' and quest.itemIds[id] then return quest.title or 'a quest' end
    end
    return nil
end
-- Whether every quest in the log was known to Questie's database: only then may a quest item be called unused.
function Ctx:questItemsKnown()
    local q = self:mine('quests')
    return q ~= nil and q.itemsKnown == true
end

-- Where the character is: {zone, sub, map, town, capital, instance}.
function Ctx:where() return self:mine('where') or {} end
function Ctx:inTown() local w = self:where(); return w.town ~= nil and not w.instance end
-- PROF-01a: a city: a town with a bank (a capital, or a bank he has used near).
function Ctx:inCity() local w = self:where(); return w.town ~= nil and not w.instance and (w.bank or w.capital) and true or false end

-- PROF-60b (11-20): an item a vendor sells only at a reputation (the guide's price entry's faction and rank, VMaNGOS
-- 0 hated .. 7 exalted) is this character's only at that standing, as the game read it (the reps fact: the game's
-- standing, 1 hated .. 8 exalted); not read is not had.
NS.Store.KINDS.reps = 'character'   -- {[faction id] = standing (1 hated .. 8 exalted)} for the factions the guide's vendors ask
function Ctx:repOk(item)
    local id = U.itemId(item)
    local price = id and self.view:ref('guide.prices', id)
    local faction, rank = price and tonumber(price[3]), price and tonumber(price[4])
    if not faction then return true end
    local reps = self:mine('reps')
    local st = type(reps) == 'table' and tonumber(reps[tostring(faction)]) or nil
    return st ~= nil and st >= (rank or 0) + 1
end

-- Who sells an item: live captures first, then the guide (DATA-09), each
-- {npc, name, price (a unit), lot, limited, src}. Positions come with the vendor fact.
-- OTHER-11a: once a view, character and item (the callers only read it).
local sellersOf = setmetatable({}, {__mode = 'k'})
function Ctx:sellers(item)
    local byView = sellersOf[self.view]
    if not byView then byView = {}; sellersOf[self.view] = byView end
    local byChar = byView[self.char or '']
    if not byChar then byChar = {}; byView[self.char or ''] = byChar end
    local hit = byChar[item]
    if hit then return hit end
    local out = Ctx.sellersNow(self, item)
    byChar[item] = out
    return out
end
function Ctx:sellersNow(item)
    local out, seen = {}, {}
    if not self:repOk(item) then return out end                    -- PROF-60b
    local idx = self.view:get('sells', tostring(item))
    for _, npc in ipairs(idx or {}) do
        local v = self.view:get('vendor', npc)
        local it = v and v.items and v.items[tostring(item)]
        if it and not it.favor then
            seen[npc] = true
            out[#out + 1] = {npc = npc, name = v.name, price = it.price, lot = it.lot or 1, limited = it.limited,
                src = 'live', place = v.place}
        end
    end
    local id = U.itemId(item)
    local g = id and self.view:ref('guide.sells', id)
    if g then
        local price = self.view:ref('guide.prices', id)
        for _, s in ipairs(g) do
            -- DATA-09a (11-23, the whole-process review): a vendor he has read whose own list lacks it does not sell
            -- it: his live capture wins over the guide (DATA-09), so no trip ends in "Go to" the vendor he stands at
            local live = self.view:get('vendor', s.npc)
            local readLacks = type(live) == 'table' and type(live.items) == 'table' and next(live.items) ~= nil
            if not seen[s.npc] and not readLacks then
                out[#out + 1] = {npc = s.npc, name = s.name, price = price and math.floor(price[1] / math.max(1, price[2] or 1)) or nil,
                    lot = price and price[2] or 1, limited = s.limited, src = 'guide', place = s.place}
            end
        end
    end
    table.sort(out, function(a, b)
        if (a.src == 'live') ~= (b.src == 'live') then return a.src == 'live' end
        if (a.price or 1e12) ~= (b.price or 1e12) then return (a.price or 1e12) < (b.price or 1e12) end
        return tostring(a.npc) < tostring(b.npc)
    end)
    return out
end

-- The best price an unlimited seller asks for a unit, or nil.
function Ctx:vendorBuyPrice(item)
    for _, s in ipairs(self:sellers(item)) do
        if not s.limited and s.price then return s.price end
    end
end

-- Count of an item across everything this character holds (bags, bank, mail, in transit, worn).
function Ctx:holds(item) return self:held(item) end

-- The settings of the account: who levels which profession, the cook, the fisherman.
function Ctx:leveler(profession)
    local acct = self.view:get('settings', 'account')
    return acct and acct.levelers and acct.levelers[profession]
end
