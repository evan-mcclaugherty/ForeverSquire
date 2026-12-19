-- Gear: held gear (GEAR-01..21, 28, 34; BANK-21; the gear part of MAIL-09) and gear from the house
-- (GEAR-22, 23, 27..29, 31..33; MONEY-17 for gear ahead). Gear is just wants (GEAR-01): what is worn is
-- kept, a better held piece is wanted worn ("Put on"), a piece for a later level waits in the bank, a piece
-- not weighed yet is kept, and a spare that beats what another playing character wears is that
-- character's want (mail is the planner's own source). Whatever no want claims is spare and goes to the
-- selling rules (GEAR-18, GEAR-21). The house's best piece for a slot nothing held covers is a want too,
-- bought at the house (GEAR-22, below).
-- Scores are facts (score[char|item], written by Game/Value.lua with OneForAll's weights): nothing here calls
-- OneForAll or the game, so a test with the same facts gets the same plan (the gloves, docs/history/REDESIGN.md why 5).
local _, NS = ...
local U = NS.U
local G = {}
NS.Gear = G

-- Facts this area reads, written by Game/Value.lua.
NS.Store.KINDS.gearSpec = 'character'      -- {tree, name, custom, customSig}: OneForAll's spec for it, read at its login
NS.Store.KINDS.gearWeights = 'account'     -- {loaded}: OneForAll's weights were there this login (GEAR-10)
NS.Store.KINDS.stats = 'item key'          -- {mods = GetItemStats, speed, str, agi, sta, int, spi} (Q-ITEM-12)
NS.Store.KINDS.proficiency = 'character'   -- {weapons = {[skill] = true}} from the spells known (GEAR-07)

G.EMPTY = -1e9          -- nothing worn there (an empty slot takes anything, GEAR-02)
-- GEAR-03a (11-20, Sparkwright, a level 3 Frost Mage: Dwarven Cloth Britches, 9 armor, and the worn Apprentice's Pants, 2,
-- both scored 0 on OneForAll's caster weights, so the Britches were "bound gear nobody wears", to be vendored: "why
-- isn't our app putting these on based on armor alone?"): between held pieces the spec scores alike, the one with more
-- armor (then weapon damage a second) is worn. A tie-break only, worth far less than any score: never a buy or a mail.
G.TIE = 1e-7
G.OUTGROWN = 5          -- GEAR-20: gear more than 5 levels under falls off the buy/craft plans (ours, adjustable)
G.MIN_UPGRADE = 50      -- GEAR-02: the default minimum to buy or craft (a setting)
G.WEAPON_MIN = 25       -- GEAR-02a (11-19: "as far as weapon yes 25% is fine"): a weapon's minimum to buy or craft

-- Where a piece is worn (inventory slots). A shirt or a tabard carries nothing and is not gear.
G.SLOT_OF = {
    INVTYPE_HEAD = {1}, INVTYPE_NECK = {2}, INVTYPE_SHOULDER = {3}, INVTYPE_CHEST = {5}, INVTYPE_ROBE = {5},
    INVTYPE_WAIST = {6}, INVTYPE_LEGS = {7}, INVTYPE_FEET = {8}, INVTYPE_WRIST = {9}, INVTYPE_HAND = {10},
    INVTYPE_FINGER = {11, 12}, INVTYPE_TRINKET = {13, 14}, INVTYPE_CLOAK = {15},
    INVTYPE_WEAPON = {16, 17}, INVTYPE_2HWEAPON = {16}, INVTYPE_WEAPONMAINHAND = {16},
    INVTYPE_WEAPONOFFHAND = {17}, INVTYPE_SHIELD = {17}, INVTYPE_HOLDABLE = {17},
    INVTYPE_RANGED = {18}, INVTYPE_RANGEDRIGHT = {18}, INVTYPE_THROWN = {18}, INVTYPE_RELIC = {18},
}
G.HANDS = {INVTYPE_WEAPON = true, INVTYPE_2HWEAPON = true, INVTYPE_WEAPONMAINHAND = true,
    INVTYPE_WEAPONOFFHAND = true, INVTYPE_SHIELD = true, INVTYPE_HOLDABLE = true}
-- The slot groups besides the hands; each keeps as many copies as it has slots (GEAR-18).
G.GROUPS = {{1}, {2}, {3}, {15}, {5}, {9}, {10}, {6}, {7}, {8}, {11, 12}, {13, 14}, {18}}
G.SLOT_NAME = {[1] = 'head', [2] = 'neck', [3] = 'shoulders', [5] = 'chest', [6] = 'waist', [7] = 'legs',
    [8] = 'feet', [9] = 'wrists', [10] = 'hands', [11] = 'ring', [12] = 'ring', [13] = 'trinket', [14] = 'trinket',
    [15] = 'back', [16] = 'main hand', [17] = 'off hand', [18] = 'ranged slot'}
G.WEAPON_SLOTS = {[16] = true, [17] = true, [18] = true}
-- GEAR-17a (11-27: "wands are extremely important for classes who can equip them, this is the #1 gear priority for
-- upgrades and should be picked up or crafted as soon as possible"; "First within gear only"): a wand class's ranged
-- slot holds only a wand; its upgrade comes before every other piece, weapons included (gear keeps its money-list step)
G.WAND_CLASSES = {MAGE = true, PRIEST = true, WARLOCK = true}
G.WAND_SLOT = 18
function G.isWandSlot(slot, class) return slot == G.WAND_SLOT and G.WAND_CLASSES[class or ''] == true end
-- 0 a wand, 1 another weapon, 2 the rest (GEAR-17, GEAR-17a)
function G.slotRank(slot, class)
    if G.isWandSlot(slot, class) then return 0 end
    return G.WEAPON_SLOTS[slot] and 1 or 2
end
G.HANDS_SLOT = {[16] = true, [17] = true}

-- GEAR-06: armor by class. Warrior and paladin mail, plate at 40; hunter and shaman leather, mail at
-- 40; druid and rogue leather; casters cloth. Shields for warrior, paladin and shaman.
G.ARMOR_SUB = {[1] = 'cloth', [2] = 'leather', [3] = 'mail', [4] = 'plate', [6] = 'shield', [7] = 'libram',
    [8] = 'idol', [9] = 'totem'}
G.CLASS_ARMOR = {MAGE = {'cloth'}, PRIEST = {'cloth'}, WARLOCK = {'cloth'}, DRUID = {'leather'}, ROGUE = {'leather'},
    HUNTER = {'leather', 'mail', 40}, SHAMAN = {'leather', 'mail', 40},
    WARRIOR = {'mail', 'plate', 40}, PALADIN = {'mail', 'plate', 40}}
G.CLOTH = {MAGE = true, PRIEST = true, WARLOCK = true}
G.MAIL_FROM = {WARRIOR = 1, PALADIN = 1, HUNTER = 40, SHAMAN = 40}
G.PLATE_FROM = {WARRIOR = 40, PALADIN = 40}
G.SHIELD_CLASSES = {WARRIOR = true, PALADIN = true, SHAMAN = true}
G.RELIC_CLASS = {libram = 'PALADIN', idol = 'DRUID', totem = 'SHAMAN'}
-- Weapons follow the class's proficiencies (weapon subclass ids); 14 (miscellaneous) is everyone's.
local function set(...) local t = {}; for _, v in ipairs({...}) do t[v] = true end; return t end
G.CLASS_WEAPONS = {
    WARRIOR = set(0, 1, 2, 3, 4, 5, 6, 7, 8, 10, 13, 15, 16, 18), PALADIN = set(0, 1, 4, 5, 6, 7, 8),
    HUNTER = set(0, 1, 2, 3, 6, 7, 8, 10, 13, 15, 16, 18), ROGUE = set(2, 3, 4, 7, 13, 15, 16, 18),
    PRIEST = set(4, 10, 15, 19), SHAMAN = set(0, 1, 4, 5, 10, 13, 15), MAGE = set(7, 10, 15, 19),
    WARLOCK = set(7, 10, 15, 19), DRUID = set(4, 5, 10, 13, 15)}
-- The skill a weapon subclass needs (GEAR-07: learned at a weapon master).
G.WEAPON_SKILL = {[0] = 'One-Handed Axes', [1] = 'Two-Handed Axes', [2] = 'Bows', [3] = 'Guns',
    [4] = 'One-Handed Maces', [5] = 'Two-Handed Maces', [6] = 'Polearms', [7] = 'One-Handed Swords',
    [8] = 'Two-Handed Swords', [10] = 'Staves', [13] = 'Fist Weapons', [15] = 'Daggers', [16] = 'Thrown',
    [18] = 'Crossbows', [19] = 'Wands'}
G.STAFF = 10
G.WEAPON_FEE = 1000     -- a weapon master's fee until one is read (10s, the old addon's number)

-- GEAR-08: each class's three specs, the weapon style each wields (2h, shield: a one-hander and a
-- shield, dual: a one-hander in each hand, caster: a staff, or a one-hander and something held) and
-- its stat weights for GEAR-13 (a point of a stat against a point of item level).
local STR = {str = 1, agi = 0.5, sta = 0.5}
local AGI = {agi = 1, str = 0.5, sta = 0.5}
local INT = {int = 1, spi = 0.5, sta = 0.5}
local HEAL = {int = 1, spi = 0.7, sta = 0.4}
local TANK = {sta = 1, str = 0.7, agi = 0.5}
G.STATS = {'str', 'agi', 'sta', 'int', 'spi'}
-- Which weights a spec fights with, by name (FIGHT-05b: the experience food's stat follows it).
G.PROFILE = {[STR] = 'str', [AGI] = 'agi', [INT] = 'int', [HEAL] = 'heal', [TANK] = 'tank'}
G.SPECS = {
    WARRIOR = {{'Arms', '2h', STR}, {'Fury', 'dual', STR}, {'Protection', 'shield', TANK}},
    PALADIN = {{'Holy', 'shield', HEAL}, {'Protection', 'shield', TANK}, {'Retribution', '2h', STR}},
    HUNTER = {{'Beast Mastery', '2h', AGI}, {'Marksmanship', '2h', AGI}, {'Survival', '2h', AGI}},
    ROGUE = {{'Assassination', 'dual', AGI}, {'Combat', 'dual', AGI}, {'Subtlety', 'dual', AGI}},
    PRIEST = {{'Discipline', 'caster', HEAL}, {'Holy', 'caster', HEAL}, {'Shadow', 'caster', INT}},
    SHAMAN = {{'Elemental', 'shield', INT}, {'Enhancement', '2h', STR}, {'Restoration', 'shield', HEAL}},
    MAGE = {{'Arcane', 'caster', INT}, {'Fire', 'caster', INT}, {'Frost', 'caster', INT}},
    WARLOCK = {{'Affliction', 'caster', INT}, {'Demonology', 'caster', INT}, {'Destruction', 'caster', INT}},
    -- OneForAll 6.2.13 weighs a bear apart from a cat: its fourth druid spec, a pick only (no fourth talent tree)
    DRUID = {{'Balance', 'caster', INT}, {'Feral Combat', '2h', AGI}, {'Restoration', 'caster', HEAL},
        {'Feral (Bear)', '2h', TANK}},
}
-- GEAR-13 (ours, adjustable): item level, +5 a quality step above common, -10 for grey.
G.QUALITY_BONUS = {[0] = -10, [1] = 0, [2] = 5, [3] = 10, [4] = 15, [5] = 20}

local MAIN = {INVTYPE_WEAPON = true, INVTYPE_WEAPONMAINHAND = true}
local OFF_OF = {shield = {INVTYPE_SHIELD = true}, dual = {INVTYPE_WEAPON = true, INVTYPE_WEAPONOFFHAND = true},
    caster = {INVTYPE_HOLDABLE = true}, ['2h'] = {}}
local ONE_HAND_OFF = {INVTYPE_WEAPON = true, INVTYPE_WEAPONOFFHAND = true}

---------------------------------------------------------------------------------------------------
-- Pieces.

local function infoOf(view, item)
    local id = U.itemId(item)
    return id and (view:get('iteminfo', tostring(id))) or nil
end
G.infoOf = infoOf

local function isTool(item)
    local id = U.itemId(item) or 0
    return NS.Lib.TOOLS[id] ~= nil or id == NS.Lib.FLINT
end

-- A piece of gear: armor or a weapon with a slot to wear it in, never a profession tool (GEAR-34,
-- Q-ITEM-20: the spanner is a main-hand weapon to the game, the hammer a mace).
function G.isGear(item, info)
    if not info or (info.class ~= 2 and info.class ~= 4) then return false end
    if not G.SLOT_OF[info.equip or ''] then return false end
    return not isTool(item)
end

-- GEAR-05: a held piece is worn if the class can wear it at that level, any armor type except
-- cloth on a class that does not wear cloth.
-- GEAR-05b (11-23): never a piece whose tooltip names other classes ("Classes: Rogue", read by Game/Readers.lua).
-- GEAR-05c (11-27, Flying Tiger Goggles: "i can't wear these because they require engineering 100"): a piece asking a
-- profession's skill: 'none' when the character has not that profession, 'short' while his skill is under it, nil when
-- he meets it, it asks none, or his skills are not known.
function G.skillNeed(skills, info)
    local prof, need = info and info.reqProf, info and tonumber(info.reqSkill)
    if not (prof and need) or type(skills) ~= 'table' then return nil end
    local s = skills[prof]
    if type(s) ~= 'table' then return 'none' end
    if (tonumber(s.rank) or 0) < need then return 'short' end
    return nil
end
function G.canWear(class, level, info, skills)
    if class and type(info.classes) == 'table' and next(info.classes) and not info.classes[class] then return false end
    if G.skillNeed(skills, info) == 'none' then return false end                 -- GEAR-05c: not his profession
    if info.class == 2 then
        local sub = info.sub
        if sub == nil or sub == 14 or sub == 20 then return true end
        local w = G.CLASS_WEAPONS[class or '']
        return w == nil or w[sub] == true
    end
    if info.class ~= 4 then return false end
    local sub = info.sub
    if info.equip == 'INVTYPE_CLOAK' or sub == 0 or sub == nil then return true end
    local kind = G.ARMOR_SUB[sub]
    if not kind or not G.CLASS_ARMOR[class or ''] then return true end
    if kind == 'shield' then return G.SHIELD_CLASSES[class] == true end
    if G.RELIC_CLASS[kind] then return G.RELIC_CLASS[kind] == class end
    if kind == 'cloth' then return G.CLOTH[class] == true end
    if kind == 'leather' then return not G.CLOTH[class] end
    local from = (kind == 'mail' and G.MAIL_FROM or G.PLATE_FROM)[class]
    return from ~= nil and (level or 1) >= from
end

-- GEAR-05/06: the one armor type a class buys or crafts (for the buy and craft step).
function G.ownType(class, level, info, skills)
    if not G.canWear(class, level, info, skills) then return false end -- GEAR-05b too: never another class's piece
    if info.class ~= 4 then return true end
    local kind = G.ARMOR_SUB[info.sub or 0]
    local rule = G.CLASS_ARMOR[class or '']
    if info.equip == 'INVTYPE_CLOAK' or not kind or not rule or kind == 'shield' or G.RELIC_CLASS[kind] then
        return true
    end
    local want = (rule[3] and (level or 1) >= rule[3]) and rule[2] or rule[1]
    return kind == want
end

-- GEAR-09a (11-18: "some how oneforall already knew my spec"): the spec's talent tree a character is weighed on:
-- its pick in the addon (GEAR-08), else OneForAll's for it (its Gear Planner's pick, else the tree with the most
-- talent points, read at that character's login), else none (OneForAll's leveling curve). Returns the tree index,
-- or OneForAll's own custom weights and their signature, and whether it was picked here.
function G.valueSpec(view, char, class)
    local list = G.SPECS[class or ''] or {}
    local s = view:get('settings', char)
    for i, e in ipairs(list) do if s and e[1] == s.spec then return i, nil, nil, true end end
    local gs = view:get('gearSpec', char)
    if gs and gs.custom then return nil, gs.custom, gs.customSig, false end
    return gs and gs.tree or nil, nil, nil, false
end

-- GEAR-10: which weights a value is on: OneForAll's for the class, the tree (or its custom set) and the level. A
-- value on other weights is never compared (a level up or a new spec weighs again). GEAR-10a: and the fingerprint of
-- OneForAll's weights (new weights in an update weigh again).
function G.valueSig(class, level, tree, customSig, weightsSig)
    return 'ofa:' .. tostring(class) .. ':' .. (customSig and ('C' .. tostring(customSig)) or tostring(tree or 'L'))
        .. ':' .. tostring(level) .. (weightsSig and (':W' .. tostring(weightsSig)) or '')
end

-- The spec row (name, weapon style, GEAR-13's weights): the pick (GEAR-08), else OneForAll's tree (GEAR-09a).
-- Returns the spec row and whether it was picked.
-- The second answer: the spec is known (picked here, or OneForAll's talent read), so gear may be bought (G.buyer).
function G.specOf(view, char, class)
    local list = G.SPECS[class or ''] or {}
    local tree = G.valueSpec(view, char, class)
    if tree and list[tree] then return list[tree], true end
    return nil, false
end

-- Who wears: class, level, spec, style, how pieces are weighed. nil while the class is unknown.
local function wearer(view, char)
    local id = view:get('identity', char)
    local class = id and id.class and tostring(id.class):upper()
    if not class or not G.SPECS[class] then return nil end
    local spec, picked = G.specOf(view, char, class)
    local eq = view:get('equipped', char)
    local st = view:get('settings', char)
    local w = {char = char, class = class, level = id.level or 1, spec = spec and spec[1], picked = picked,
        style = spec and spec[2], weights = spec and spec[3],
        equipped = eq or {}, eqKnown = eq ~= nil, prof = view:get('proficiency', char),
        skills = view:get('skills', char),                                       -- GEAR-05c
        resting = st and st.resting or false}
    -- GEAR-10: OneForAll's weights (Game/Value.lua writes every piece's value on them); without them GEAR-13's score.
    -- Before this login's read of them nothing is weighed: every piece is kept (GEAR-19).
    local wl = view:get('gearWeights', 'account')
    if wl then
        if wl.loaded then
            local tree, _, customSig = G.valueSpec(view, char, class)
            w.mode, w.scale = 'value', G.valueSig(class, w.level, tree, customSig, wl.sig)
        else
            w.mode = 'fallback'
        end
    end
    local off = w.equipped[17]
    local offInfo = off and infoOf(view, off.item)
    w.dual = w.style == 'dual' or (w.style == nil and offInfo ~= nil and ONE_HAND_OFF[offInfo.equip or ''] == true)
    -- GEAR-14: a dual wielder's off hand on OneForAll's off-hand weapon weight (its value for the off hand).
    if w.dual and w.mode == 'value' then w.offScale = w.scale end
    return w
end
G.wearer = wearer

-- A piece's score for a wearer in a slot, nil until it can be weighed. The candidate and what is
-- worn are always on the same weights (GEAR-10).
function G.score(view, w, item, slot)
    local info = infoOf(view, item)
    if not info then return nil end
    if w.mode == 'value' then
        local s = view:get('score', w.char .. '|' .. tostring(item))
        if not s then return nil end
        if slot == 17 and w.offScale then
            if s.offScale == w.offScale then return s.off end
            return nil
        end
        if s.scale == w.scale then return s.value end
        return nil
    elseif w.mode == 'fallback' then
        local v = (info.ilvl or 0) + (G.QUALITY_BONUS[info.quality or 1] or 0)
        if w.weights then
            local st = view:get('stats', tostring(item))
            if not st then return nil end
            for _, k in ipairs(G.STATS) do v = v + (st[k] or 0) * (w.weights[k] or 0) end
        end
        return v
    end
    return nil
end

-- GEAR-07: the skill a weapon still needs in that slot, or nil. Never read: nothing is blocked.
local function blockOf(w, info, slot)
    if info.class ~= 2 then return nil end
    local known = w.prof and w.prof.weapons
    if type(known) ~= 'table' then return nil end
    local skill = G.WEAPON_SKILL[info.sub or -1]
    if skill and not known[skill] then return skill end
    if slot == 17 and ONE_HAND_OFF[info.equip or ''] and not known['Dual Wield'] then return 'Dual Wield' end
    return nil
end
G.blockOf = blockOf

-- An off hand a character without Dual Wield cannot hold (a class lesson: never bought ahead of it). Never read:
-- nothing is blocked.
function G.needsDualWield(w, info, slot)
    local known = w.prof and w.prof.weapons
    return slot == 17 and info.class == 2 and ONE_HAND_OFF[info.equip or ''] and type(known) == 'table'
        and not known['Dual Wield'] or false
end

-- GEAR-13's measure without the stats: item level, and a step a quality (Game/Value.lua's cheap pass).
function G.cheap(info)
    return (info.ilvl or 0) + (G.QUALITY_BONUS[info.quality or 1] or 0)
end

---------------------------------------------------------------------------------------------------
-- Choosing what is worn in a group of slots.

-- How much a piece in a slot is worth against what is worn there: 1 = as good. An empty slot takes
-- anything (GEAR-02). Shares, so a dual wielder's hands on two scales compare fairly (GEAR-15).
local function value(v, base)
    if base == G.EMPTY then return 1000 + v end
    return 1 + (v - base) / math.max(base, 1)
end

-- Which candidates replace what is worn, slot by slot: the best total, a change only when it gains
-- (any gain: a held piece costs nothing to wear, GEAR-03). field: the candidates' score table.
local function assign(slots, base, list, field, tie)
    local opts = {}
    for i, s in ipairs(slots) do
        local o = {{v = base[s] == G.EMPTY and 0 or 1}}
        local ranked = {}
        for _, r in ipairs(list) do
            local sc = r[field][s]
            if sc ~= nil then
                local v = value(sc, base[s])
                -- GEAR-03a: more armor (or weapon damage) breaks a tie of the spec's scores
                if tie and base[s] ~= G.EMPTY then v = v + ((r.tie or 0) - (tie[s] or 0)) * G.TIE end
                ranked[#ranked + 1] = {r = r, v = v, sc = sc}
            end
        end
        table.sort(ranked, function(a, b) if a.v ~= b.v then return a.v > b.v end return a.r.order < b.r.order end)
        for j = 1, math.min(#ranked, 3) do o[#o + 1] = ranked[j] end
        opts[i] = o
    end
    local best, bestV
    local function try(pick, v) if not bestV or v > bestV + 1e-9 then best, bestV = pick, v end end
    if #slots == 1 then
        for _, a in ipairs(opts[1]) do try({a}, a.v) end
    else
        for _, a in ipairs(opts[1]) do
            for _, b in ipairs(opts[2]) do
                if not (a.r and b.r and a.r == b.r) then try({a, b}, a.v + b.v) end
            end
        end
    end
    local out = {}
    for i, s in ipairs(slots) do if best[i].r then out[s] = best[i] end end
    return out
end

-- GEAR-03a: a piece's armor and weapon damage a second (its stats read, GEAR-13), for the tie-break; 0 when unread.
local function tieOf(view, item)
    local st = item and view:get('stats', tostring(item))
    local m = type(st) == 'table' and type(st.mods) == 'table' and st.mods or {}
    return (tonumber(m.RESISTANCE0_NAME) or 0) + (tonumber(m.ITEM_MOD_DAMAGE_PER_SECOND_SHORT) or 0)
end
local function tieBase(view, w, slot)
    local e = w.equipped and w.equipped[slot]
    return (e and e.item) and tieOf(view, e.item) or 0
end

-- What is worn in a slot, scored: a number, EMPTY, or nil (not weighed yet). A weapon the spec
-- does not wield counts as nothing worn (GEAR-16); so does a tool in the hands.
local function baseOf(view, w, slot, fits)
    if not w.eqKnown then return nil end
    local e = w.equipped[slot]
    if not e or not e.item or isTool(e.item) then return G.EMPTY end
    local info = infoOf(view, e.item)
    if not info then return nil end
    if fits and not fits(info, slot) then return G.EMPTY end
    return G.score(view, w, e.item, slot)
end

-- The slot groups of a wearer, each {key, slots, fit(info, slot), base, paused, form}. The hands
-- follow the spec's style: one form (2h, or a main hand and an off hand) is weighed against the
-- same form only (GEAR-16).
local function handGroups(view, w)
    local forms
    if w.style == '2h' then forms = {'2h'} elseif w.style == 'shield' or w.style == 'dual' then forms = {'1h'}
    else forms = {'2h', '1h'} end
    local offs = w.style and OFF_OF[w.style]
    if not offs then
        local off = w.equipped[17]
        local info = off and not isTool(off.item) and infoOf(view, off.item)
        if info and info.equip then
            offs = ONE_HAND_OFF[info.equip] and OFF_OF.dual or {[info.equip] = true}
        else
            offs = {INVTYPE_HOLDABLE = true}
            if G.SHIELD_CLASSES[w.class] then offs.INVTYPE_SHIELD = true end
        end
    end
    local main = w.equipped[16]
    local paused = (main and isTool(main.item)) or (w.equipped[17] and isTool(w.equipped[17].item)) or false
    local mainInfo = main and not isTool(main.item) and infoOf(view, main.item)
    local current = mainInfo and ((mainInfo.equip == 'INVTYPE_2HWEAPON' and '2h') or (MAIN[mainInfo.equip or ''] and '1h')) or nil
    if #forms == 2 and current then forms = {current} end
    local out = {}
    for _, form in ipairs(forms) do
        local fit
        if form == '2h' then
            fit = function(info, slot)
                return slot == 16 and info.equip == 'INVTYPE_2HWEAPON' and not (w.style == 'caster' and info.sub ~= G.STAFF)
            end
        else
            fit = function(info, slot)
                if slot == 16 then return MAIN[info.equip or ''] == true end
                return offs[info.equip or ''] == true
            end
        end
        local slots = form == '2h' and {16} or {16, 17}
        local base, tie = {}, {}
        for _, s in ipairs(slots) do base[s] = baseOf(view, w, s, fit); tie[s] = tieBase(view, w, s) end
        out[#out + 1] = {key = 'hands:' .. form, slots = slots, fit = fit, base = base, paused = paused, form = form, tie = tie}
    end
    return out
end

local GROUP_OF = {}         -- an equip location's group key ('11,12' for a ring)
for equip, slots in pairs(G.SLOT_OF) do GROUP_OF[equip] = table.concat(slots, ',') end

local function groupsOf(view, w)
    local out = {}
    for _, slots in ipairs(G.GROUPS) do
        local key = table.concat(slots, ',')
        local base, tie = {}, {}
        for _, s in ipairs(slots) do base[s] = baseOf(view, w, s); tie[s] = tieBase(view, w, s) end
        out[#out + 1] = {key = key, slots = slots, base = base, tie = tie,
            fit = function(info) return GROUP_OF[info.equip or ''] == key end}
    end
    return out, handGroups(view, w)
end

-- One piece weighed for a group: its usable scores, its blocked ones (a weapon skill to learn), and
-- whether any is unknown.
local function weigh(view, w, grp, c, order)
    local r = {c = c, order = order, use = {}, blk = {}, unk = false, fits = false, tie = tieOf(view, c.item)}
    for _, s in ipairs(grp.slots) do
        if grp.fit(c.info, s) then
            r.fits = true
            local v = G.score(view, w, c.item, s)
            local skill = blockOf(w, c.info, s)
            if v == nil then r.unk = true
            elseif skill then r.blk[s] = v; r.skill = skill
            else r.use[s] = v end
        end
    end
    return r
end

-- Solve one group: what is put on (and where), what waits for a weapon skill, what waits for a
-- later level, what is kept unweighed; and the scores worn afterwards (final).
local function solve(view, w, grp, units)
    local res = {grp = grp, wear = {}, learn = {}, later = {}, unknown = {}, total = 0}
    local now, later = {}, {}
    for i, c in ipairs(units) do
        NS.Planner.deepTick()                                   -- OTHER-14 (11-27): a pause a piece
        local r = weigh(view, w, grp, c, i)
        if r.fits then
            if c.later then later[#later + 1] = r else now[#now + 1] = r end
        end
    end
    local unknownGroup = false
    for _, s in ipairs(grp.slots) do if grp.base[s] == nil then unknownGroup = true end end
    if unknownGroup then
        for _, r in ipairs(now) do res.unknown[#res.unknown + 1] = r.c end
        for _, r in ipairs(later) do res.unknown[#res.unknown + 1] = r.c end
        return res
    end
    local known = {}
    for _, r in ipairs(now) do
        if r.unk then res.unknown[#res.unknown + 1] = r.c else known[#known + 1] = r end
    end
    local pick = assign(grp.slots, grp.base, known, 'use', grp.tie)                 -- GEAR-03a: held pieces only
    local final = {}
    for _, s in ipairs(grp.slots) do
        local o = pick[s]
        final[s] = o and o.sc or grp.base[s]
        if o then
            res.wear[#res.wear + 1] = {c = o.r.c, slot = s, score = o.sc, base = grp.base[s], paused = grp.paused,
                tie = grp.base[s] ~= G.EMPTY and math.abs(o.sc - grp.base[s]) < 1e-9 or nil}   -- GEAR-03a: won on armor
        end
        if final[s] ~= G.EMPTY then res.total = res.total + final[s] end
    end
    res.final = final
    -- GEAR-07: a better weapon of a kind not learned is still a pick.
    local blocked = {}
    for _, r in ipairs(known) do if next(r.blk) and not next(r.use) then blocked[#blocked + 1] = r end end
    local lpick = assign(grp.slots, final, blocked, 'blk')
    for _, s in ipairs(grp.slots) do
        local o = lpick[s]
        if o then res.learn[#res.learn + 1] = {c = o.r.c, skill = o.r.skill, slot = s} end
    end
    -- BANK-21: the copies for a later level that beat what will be worn wait in the bank (a weapon
    -- skill may be learned by then).
    local lknown = {}
    for _, r in ipairs(later) do
        if r.unk then res.unknown[#res.unknown + 1] = r.c
        else
            for _, s in ipairs(grp.slots) do if r.blk[s] ~= nil then r.use[s] = r.blk[s] end end
            lknown[#lknown + 1] = r
        end
    end
    local apick = assign(grp.slots, final, lknown, 'use')
    for _, s in ipairs(grp.slots) do
        local o = apick[s]
        if o then res.later[#res.later + 1] = {c = o.r.c} end
    end
    return res
end

-- The units (one per copy) of the gear a character holds at the given places.
local function units(view, w, holdings, places, owner)
    local out = {}
    for _, h in ipairs(holdings) do
        if places[h.place] then
            local info = infoOf(view, h.item)
            if G.isGear(h.item, info) then
                local req = info.req or 0
                if G.canWear(w.class, math.max(req, w.level), info, w.skills) then
                    for u = 1, math.min(h.count or 1, 2) do
                        out[#out + 1] = {item = h.item, stack = h.id, place = h.place, info = info, req = req,
                            later = req > w.level or G.skillNeed(w.skills, info) == 'short',   -- GEAR-05c
                            owner = owner or h.char, bound = h.bound}
                    end
                end
            end
        end
    end
    table.sort(out, function(a, b)
        if a.item ~= b.item then return a.item < b.item end
        return a.stack < b.stack
    end)
    return out
end

local OWN = {bags = true, bank = true, mail = true, transit = true}

---------------------------------------------------------------------------------------------------
-- A character's own gear: computed once a plan (the memo is keyed by the plan's view).
local memo = setmetatable({}, {__mode = 'k'})
local function memoOf(view)
    local m = memo[view]
    if not m then m = {own = {}, remote = {}}; memo[view] = m end
    return m
end

local function slotLessFor(class)
    return function(a, b)
        local wa, wb = G.slotRank(a.slot, class), G.slotRank(b.slot, class)
        if wa ~= wb then return wa < wb end            -- GEAR-17a: a wand first; GEAR-17: then weapons
        if (a.gain or 0) ~= (b.gain or 0) then return (a.gain or 0) > (b.gain or 0) end   -- then the biggest
        if a.slot ~= b.slot then return a.slot < b.slot end
        return a.item < b.item
    end
end

-- The gain of a piece over what it replaces, as a share; nil for an empty slot.
local function share(score, base)
    if base == G.EMPTY or base <= 0 then return nil end
    return (score - base) / base
end

local function decideOwn(view, char, holdingsOf)
    local w = wearer(view, char)
    if not w then return nil end
    local d = {w = w, worn = {}, wear = {}, learn = {}, later = {}, unknown = {}, keep = {}, groups = {}}
    for slot = 1, 19 do                                    -- slot 0 is the ammo, the supplies' (FIGHT)
        local e = w.equipped[slot]
        if e and e.item then d.worn[e.item] = (d.worn[e.item] or 0) + 1 end
    end
    local list = units(view, w, holdingsOf(char), OWN)
    local fixed, hands = groupsOf(view, w)
    local results = {}
    for _, grp in ipairs(fixed) do results[#results + 1] = solve(view, w, grp, list) end
    -- The hands: with nothing in them and two forms to choose from, the better form is worn; the
    -- pieces either form cannot weigh yet are kept all the same.
    local handRes
    for _, grp in ipairs(hands) do
        local r = solve(view, w, grp, list)
        if not handRes or (r.total > handRes.total + 1e-9) then
            if handRes then for _, c in ipairs(handRes.unknown) do r.unknown[#r.unknown + 1] = c end end
            handRes = r
        else
            for _, c in ipairs(r.unknown) do handRes.unknown[#handRes.unknown + 1] = c end
        end
    end
    if handRes then results[#results + 1] = handRes end

    local seen = {}
    local function once(c) if seen[c] then return false end; seen[c] = true; return true end
    local function add(item, n) d.keep[item] = (d.keep[item] or 0) + n end
    for _, r in ipairs(results) do
        d.groups[r.grp.key] = r
        for _, x in ipairs(r.wear) do
            if once(x.c) then
                d.wear[#d.wear + 1] = {item = x.c.item, slot = x.slot, score = x.score, base = x.base,
                    gain = share(x.score, x.base), paused = x.paused, place = x.c.place, tie = x.tie}
                add(x.c.item, 1)
            end
        end
        for _, x in ipairs(r.learn) do
            if once(x.c) then d.learn[#d.learn + 1] = {item = x.c.item, skill = x.skill, slot = x.slot}; add(x.c.item, 1) end
        end
        for _, x in ipairs(r.later) do
            if once(x.c) then
                local short = x.c.info and G.skillNeed(w.skills, x.c.info) == 'short'                   -- GEAR-05c
                d.later[#d.later + 1] = {item = x.c.item, req = x.c.req,
                    prof = short and x.c.info.reqProf or nil, skill = short and x.c.info.reqSkill or nil}
                add(x.c.item, 1)
            end
        end
        -- GEAR-19: not weighed yet, kept up to the slot's count, never sold on a guess.
        local cap = #r.grp.slots
        local per = {}
        for _, c in ipairs(r.unknown) do
            if (per[c.item] or 0) < cap and once(c) then
                per[c.item] = (per[c.item] or 0) + 1
                d.unknown[#d.unknown + 1] = {item = c.item}
                add(c.item, 1)
            end
        end
    end
    table.sort(d.wear, slotLessFor(w and w.class))
    return d
end

function G.own(view, char, holdingsOf)
    local m = memoOf(view)
    local d = m.own[char]
    if d == nil then d = decideOwn(view, char, holdingsOf) or false; m.own[char] = d end
    return d or nil
end

-- MAIL-09 (the gear part): another playing character's spare that beats what this one will wear,
-- never when this one already wears or holds one (GEAR-28), never bound (MAIL-08), never to a
-- resting character (MAIL-30). Weighed after its own held pieces, so its own upgrades go on first.
local function decideRemote(view, char, holdingsOf)
    local d = G.own(view, char, holdingsOf)
    if not d or d.w.resting or not d.w.eqKnown then return {} end
    local w = d.w
    local mine = {}
    for _, h in ipairs(holdingsOf(char)) do local id = U.itemId(h.item); if id then mine[id] = true end end
    local list = {}
    for _, other in ipairs(view:keys('identity')) do
        if other ~= char then
            local od = G.own(view, other, holdingsOf)
            if od then
                -- what the other keeps comes first: its keeps take its bound copies before the free ones
                local free, total = {}, {}
                for _, h in ipairs(holdingsOf(other)) do
                    if OWN[h.place] then
                        total[h.item] = (total[h.item] or 0) + (h.count or 1)
                        if not h.bound and h.place ~= 'transit' then free[h.item] = (free[h.item] or 0) + (h.count or 1) end
                    end
                end
                for _, item in ipairs(U.keys(free)) do
                    local spare = math.min(free[item], total[item] - (od.keep[item] or 0))
                    local info = infoOf(view, item)
                    local id = U.itemId(item)
                    if spare > 0 and G.isGear(item, info) and not mine[id] and (info.req or 0) <= w.level
                        and G.canWear(w.class, w.level, info, w.skills) and not G.skillNeed(w.skills, info) then
                        for u = 1, math.min(spare, 2) do
                            list[#list + 1] = {item = item, stack = other .. '|' .. item .. '|' .. u, info = info,
                                req = info.req or 0, later = false, owner = other}
                        end
                    end
                end
            end
        end
    end
    if #list == 0 then return {} end
    local out = {}
    for _, key in ipairs(U.keys(d.groups)) do
        local r = d.groups[key]
        if r.final and not r.grp.paused then
            local cands = {}
            for i, c in ipairs(list) do
                local x = weigh(view, w, r.grp, c, i)
                if x.fits and not x.unk and next(x.use) then cands[#cands + 1] = x end
            end
            local pick = assign(r.grp.slots, r.final, cands, 'use')
            for _, s in ipairs(r.grp.slots) do
                local o = pick[s]
                if o then
                    out[#out + 1] = {item = o.r.c.item, from = o.r.c.owner, slot = s, score = o.sc, base = r.final[s],
                        gain = share(o.sc, r.final[s])}
                end
            end
        end
    end
    table.sort(out, slotLessFor(d.w and d.w.class))
    return out
end

function G.remote(view, char, holdingsOf)
    local m = memoOf(view)
    local r = m.remote[char]
    if not r then r = decideRemote(view, char, holdingsOf); m.remote[char] = r end
    return r
end

---------------------------------------------------------------------------------------------------
-- Gear from the house (GEAR-22, GEAR-23, GEAR-27..29, GEAR-31..33; MONEY-17). Game/Value.lua's cheap pass picks
-- the house pieces worth weighing for each playing character from the price feed (gearCands) and weighs
-- them (score facts); here the best piece per slot is chosen, and Prof's gear plan (P.gearPlan) sets it
-- against what a crafter of ours makes (GEAR-25, GEAR-26). Nothing is saved between plans (GEAR-31: 11-14,
-- "why is it searching for bard's boots many times?"): each plan chooses again, each visit checks again.

NS.Store.KINDS.gearCands = 'character'   -- {items = {key, ...}}: house pieces worth weighing (Game/Value.lua)
-- gearBought (a core kind), written by Game/Value.lua as a gear buy lands: {[item key] = {slots = {slot, ...},
-- req, n, last, at}}: the slots a piece was bought for (GEAR-29), and never disenchanted (PROF-47)

G.ALMOST = 0.95          -- GEAR-22: of the pieces within 95% of the best, the cheapest (ours, adjustable)
G.ALIKE = 0.90           -- GEAR-25: a crafted piece within 10% is about as good (ours)
G.PIECE_SHARE = 0.25     -- a piece may take a quarter of the spare gold, a weapon half ("thats fine", 11-13)
G.WEAPON_SHARE = 0.50
G.OLD_SHARE = 0.50       -- GEAR-22b: a slot whose worn piece is 5+ levels under him may take half, like a weapon
G.REST = 2               -- GEAR-29: a slot bought for rests until 2 levels past the piece's level (ours, adjustable)
G.LIVE = 60 * 60         -- AH-30: the house's own check counts for an hour
G.DAY = 24 * 60 * 60     -- AH-54: none at its price is remembered a day

-- Who may buy gear: a playing character whose spec is known (picked, GEAR-08, or OneForAll's talent read,
-- GEAR-09a; GEAR-12: the spec sets the weapon style, so nothing is bought before it), whose gear can be weighed and
-- whose worn gear was read. A Resting character buys nothing (OTHER-09). Its gear decision, or nil.
function G.buyer(view, char, holdingsOf)
    local d = G.own(view, char, holdingsOf)
    if not d then return nil end
    local w = d.w
    if w.resting or not w.picked or not w.mode or not w.eqKnown then return nil end
    return d
end

-- The slots a piece fits for this wearer: its chosen groups only (the hands of its style, GEAR-15,
-- GEAR-16): {{gk, s, n (the group's slots)}}. A group held back by a tool in the hands takes nothing.
function G.fitGroups(d, info)
    local out = {}
    for _, gk in ipairs(U.keys(d.groups)) do
        local r = d.groups[gk]
        if not r.grp.paused then
            for _, s in ipairs(r.grp.slots) do
                if r.grp.fit(info, s) then out[#out + 1] = {gk = gk, s = s, n = #r.grp.slots} end
            end
        end
    end
    return out
end

-- The key a slot is planned by, as Prof's gear plan keys it: each hand alone ('hand16', 'hand17'), else the
-- group ('8' the feet, '11,12' the rings).
function G.slotKey(gk, s) return gk:find('^hands') and ('hand' .. s) or gk end

local OWN_HELD = {bags = true, bank = true, mail = true, transit = true}

-- GEAR-28, GEAR-29: the slots a wearer may not buy for, and whether anything it holds is not loaded yet
-- (then nothing is bought: decide nothing about an unloaded item, Q-ITEM-02).
local function coveredSlots(view, d, char, holdingsOf)
    local cov = {}
    local w = d.w
    -- GEAR-28: a held piece covers its slot: one that goes on (GEAR-03), waits on its weapon skill (GEAR-07),
    -- waits for its level (BANK-21) or is not weighed yet (GEAR-19), whatever its name; and so does one
    -- another character mails it (MAIL-09). "this can't happen if she has already purchased upgrade gear
    -- for a slot" (11-15)
    for _, x in ipairs(d.wear) do cov[x.slot] = true end
    for _, x in ipairs(d.learn) do cov[x.slot] = true end
    -- QUEST-08: a slot a reward of a quest in his log fills as an upgrade, the quest no more than 2 levels over him
    local qr = view:get('questRewards', char)
    for _, r in pairs(type(qr) == 'table' and qr or {}) do
        if type(r) == 'table' and (tonumber(r.level) or 0) <= (w.level or 1) + 2 then
            for sl, gain in pairs(type(r.slots) == 'table' and r.slots or {}) do
                if (tonumber(gain) or 0) > 0 then cov[tonumber(sl) or sl] = true end
            end
        end
    end
    for _, x in ipairs(G.remote(view, char, holdingsOf)) do cov[x.slot] = true end
    local counted = {}
    local function cover(item)
        local info = infoOf(view, item)
        if not info then return end
        counted[item] = (counted[item] or 0) + 1
        for _, f in ipairs(G.fitGroups(d, info)) do
            if not cov[f.s] then cov[f.s] = true; return end
        end
    end
    for _, x in ipairs(d.later) do cover(x.item) end
    for _, x in ipairs(d.unknown) do cover(x.item) end
    -- a piece held for a later level covers its slot whatever it weighs (each copy once, two at most)
    local unloaded = false
    local later = {}
    for _, h in ipairs(holdingsOf(char)) do
        if OWN_HELD[h.place] then
            local info = infoOf(view, h.item)
            if not info then unloaded = true
            elseif G.isGear(h.item, info) and ((info.req or 0) > w.level or G.skillNeed(w.skills, info) == 'short')
                    and G.canWear(w.class, math.max(info.req or 0, w.level), info, w.skills) then      -- GEAR-05c too
                later[h.item] = (later[h.item] or 0) + (h.count or 1)
            end
        end
    end
    for _, item in ipairs(U.keys(later)) do
        for _ = 1, math.min(later[item], 2) - (counted[item] or 0) do cover(item) end
    end
    -- GEAR-29: a slot bought for rests until the wearer is 2 levels past that piece's level, worn, held, sold
    -- or lost since (11-15: "kept appearing on her todo after she bought 1. so now she has multiples")
    local bought = view:get('gearBought', char)
    for _, item in ipairs(U.keys(type(bought) == 'table' and bought or {})) do
        local b = bought[item]
        if type(b) == 'table' and w.level < (b.req or 0) + G.REST then
            for _, s in ipairs(b.slots or {}) do cov[s] = true end
        end
    end
    return cov, unloaded
end

-- The gold a piece may take: a quarter of the spare gold, a weapon half (11-13: "thats fine"). Gear at your
-- level counts every playing character's spare, as the gold a gear need cannot afford comes by mail
-- (MONEY-13); getting ahead only its own (MONEY-17: never a gold mail).
local function spareOf(ctx)
    local M = NS.Money
    return math.max(0, M and M.spare and M.spare(ctx) or ctx:money())
end

-- What one costs at the house, at most `limit`, n wanted: the house's own check within the hour (AH-30), else
-- a check within the day or the cheapest its last scan saw (the feed's `last`, still listed then), on a
-- guessed price (CITY-21). Returns units, their cost, guessed; nil when none is to be had at the limit:
-- none at it within the hour (AH-29) or the day (AH-54: no trip back for a day), or none listed at the scan.
function G.housePrice(ctx, item, limit, n)
    local HR = NS.HouseRules
    n = n or 1
    if not HR or not limit then return nil end
    local check, age = ctx:houseCheck(item, G.DAY)
    if check then
        local units, cost = HR.within(check, limit, n)
        if units <= 0 then return nil end
        return units, cost, age > G.LIVE
    end
    local p = ctx:price(item)
    if not p or (p.qty or 0) <= 0 or not p.last or p.last <= 0 or p.last > limit then return nil end
    local units = math.min(n, p.qty)
    return units, p.last * units, true
end

-- The most a piece pays: AH-43's 15% over its normal price (AH-43a; never bought on a guess without one), and its
-- share of the spare gold.
local function limitOf(ctx, item, cap)
    local HR = NS.HouseRules
    local need = HR and HR.buyLimit(ctx, item)
    if not need then return nil end
    return math.min(need, cap)
end

local function minUpgradeOf(view, char)
    local s = view:get('settings', char)
    if s and s.minUpgrade then return s.minUpgrade end
    local a = view:get('settings', 'account')
    return a and a.minUpgrade or G.MIN_UPGRADE
end

-- Of the pieces a slot could take, the best, then of those within 95% of it the cheapest (GEAR-22). Ahead,
-- only the nearest level the house has an upgrade for (GEAR-23, MONEY-17: no level cap, but a piece far
-- ahead would hold its slot for every level between, GEAR-29).
local function choose(list, skipId)
    local top
    local ok = {}
    for _, c in ipairs(list) do
        if not (skipId and c.id == skipId) then ok[#ok + 1] = c end
    end
    if #ok == 0 then return nil end
    local near
    for _, c in ipairs(ok) do if c.tier == 'ahead' and (not near or c.req < near) then near = c.req end end
    local set = {}
    for _, c in ipairs(ok) do if c.tier ~= 'ahead' or c.req == near then set[#set + 1] = c end end
    for _, c in ipairs(set) do if not top or c.score > top then top = c.score end end
    local best
    for _, c in ipairs(set) do
        if c.score >= top * G.ALMOST - 1e-9 then
            if not best or c.price < best.price or (c.price == best.price and (c.score > best.score
                    or (c.score == best.score and c.item < best.item))) then best = c end
        end
    end
    return best
end

-- GEAR-22 (with GEAR-02, GEAR-05, GEAR-07, GEAR-15, GEAR-16, GEAR-20, GEAR-23, GEAR-27, GEAR-28, GEAR-29): the
-- house's best piece for each slot of one wearer: {[slotKey] = pick}. A pick: {char, slotKey, slot, item, id,
-- score, base, gain, price, guess, limit, req, tier ('gear' now, 'ahead' for a later level), weapon, empty}.
-- GEAR-22b: the piece worn in a slot is 5 or more levels under him (an empty slot is GEAR-02's own case).
local function outgrownSlot(view, w, s)
    local e = w.equipped and w.equipped[s]
    local info = e and e.item and infoOf(view, e.item)
    return info ~= nil and (info.req or 0) <= w.level - G.OUTGROWN
end
G.outgrownSlot = outgrownSlot

local function picksFor(ctx, char, holdingsOf)
    local view = ctx.view
    local d = G.buyer(view, char, holdingsOf)
    if not d then return {} end
    local cands = view:get('gearCands', char)
    if not (type(cands) == 'table' and type(cands.items) == 'table' and #cands.items > 0) then return {} end
    local HR = NS.HouseRules
    if not HR then return {} end
    local w = d.w
    local cov, unloaded = coveredSlots(view, d, char, holdingsOf)
    if unloaded then return {} end
    local min = minUpgradeOf(view, char)
    -- what it wears or holds, by item id (GEAR-28: no second)
    local holds = {}
    for _, h in ipairs(holdingsOf(char)) do
        local id = U.itemId(h.item)
        if id then holds[id] = (holds[id] or 0) + (h.count or 1) end
    end
    -- the gold: gear now on every playing character's spare, getting ahead on its own (MONEY-17)
    local own = spareOf(ctx)
    local all = own
    for _, other in ipairs(view:keys('identity')) do
        local s = view:get('settings', other)
        if other ~= char and not (s and s.resting) then
            all = all + spareOf(NS.Rules.context(view, other, nil, ctx.rule, ctx.out))
        end
    end
    -- a group of two slots that is not the hands (rings, trinkets) buys for its weaker slot only, one at a time
    local target = {}
    for _, gk in ipairs(U.keys(d.groups)) do
        local r = d.groups[gk]
        if r.final and #r.grp.slots == 2 and not gk:find('^hands') then
            local t
            for _, s in ipairs(r.grp.slots) do
                if not cov[s] and (not t or r.final[s] < r.final[t]) then t = s end
            end
            target[gk] = t or false
        end
    end
    local bySlot, order = {}, {}
    for _, item in ipairs(cands.items) do
        NS.Planner.deepTick()
        local info = infoOf(view, item)
        local id = U.itemId(item)
        local req = info and (info.req or 0)
        if info and id and G.isGear(item, info) and HR.buyable(ctx, item) and req >= w.level - G.OUTGROWN
                and G.ownType(w.class, math.max(req, w.level), info, w.skills) -- GEAR-05: its own armor type only
                and not G.skillNeed(w.skills, info)                                 -- GEAR-05c: his skill reaches it
                and not ctx:housePassed('buy', item) and not ctx:houseReset(item) then   -- AH-51, AH-18
            local weapon = info.class == 2
            local ahead = req > w.level
            -- GEAR-22b (11-19, Ashgrove at 18 in level 12-13 pieces, "2. yes up the gold for old armor"): a slot whose
            -- worn piece is 5 or more levels under him (GEAR-20's 5) may take half the spare gold, like a weapon
            local old = false
            if not weapon then
                for _, f in ipairs(G.fitGroups(d, info)) do
                    if outgrownSlot(view, w, f.s) then old = true end
                end
            end
            local pieceCap = math.floor((ahead and own or all) * G.PIECE_SHARE)
            local cap = math.floor((ahead and own or all) * (weapon and G.WEAPON_SHARE or (old and G.OLD_SHARE or G.PIECE_SHARE)))
            local limit = limitOf(ctx, item, cap)
            -- GEAR-22a (11-19: "show it greyed with its price instead of hiding it"): a weapon for his level over its
            -- half of the spare gold is still a pick, greyed, never bought or paid for by mail (Core/Planner.lua's hold)
            local overCap
            if weapon and not ahead then
                local full = limitOf(ctx, item, math.huge)
                if full and not (limit and limit > 0 and G.housePrice(ctx, item, limit, 1)) and G.housePrice(ctx, item, full, 1) then
                    limit, overCap = full, cap
                end
            end
            -- GEAR-27: a dual wielder's one-hander may be held once for the other hand; a unique one never twice
            local flags = view:get('item', tostring(id))
            local twice = w.dual and ONE_HAND_OFF[info.equip or ''] and not (flags and flags.unique)
            if limit and limit > 0 and (holds[id] or 0) <= (twice and 1 or 0) then
                local units, cost, guess = G.housePrice(ctx, item, limit, 1)
                for _, f in ipairs(units and units > 0 and G.fitGroups(d, info) or {}) do
                    local r = d.groups[f.gk]
                    local s = f.s
                    local base = r.final and r.final[s]
                    -- GEAR-07 ("is still a pick: the weapon master's fee is saved for, and it is put on once
                    -- learned"; 11-17 "yes to your settled 7"): a weapon of a kind not learned yet is bought too, and
                    -- once held GEAR-07's "Learn X" row and fee follow. Dual Wield is a class lesson, not a kind: an
                    -- off hand waits for it.
                    local share = weapon or not old or outgrownSlot(view, w, s) or (cost or 0) <= pieceCap   -- GEAR-22b
                    if base ~= nil and share and not cov[s] and (target[f.gk] == nil or target[f.gk] == s) and not G.needsDualWield(w, info, s) then
                        local sc = G.score(view, w, item, s)       -- never on a guess (GEAR-19)
                        local gain
                        if sc and base == G.EMPTY then gain = math.huge                   -- GEAR-02: anything fills it
                        elseif sc and base <= 0 then gain = sc > base and math.huge or nil
                        elseif sc then gain = (sc - base) / base end
                        local need = weapon and math.min(min, G.WEAPON_MIN) or min             -- GEAR-02a: weapons 25%
                        if gain and (gain == math.huge or gain * 100 >= need - 1e-9) then  -- GEAR-02: 50%, a setting
                            local sk = G.slotKey(f.gk, s)
                            if not bySlot[sk] then bySlot[sk] = {}; order[#order + 1] = sk end
                            table.insert(bySlot[sk], {char = char, slotKey = sk, slot = s, item = item, id = id,
                                score = sc, base = base, gain = gain, price = cost, guess = guess, limit = limit,
                                req = req, tier = ahead and 'ahead' or 'gear', weapon = weapon or nil, overCap = overCap,
                                wand = G.isWandSlot(s, w.class) or nil,                          -- GEAR-17a
                                empty = base == G.EMPTY or nil, unique = (flags and flags.unique) or nil})
                        end
                    end
                end
            end
        end
    end
    -- GEAR-23: gear for your level first; a later level's only for a slot with no upgrade at this one
    local out = {}
    table.sort(order)
    for _, sk in ipairs(order) do
        local now, later, over = {}, {}, {}
        for _, c in ipairs(bySlot[sk]) do
            if c.overCap then over[#over + 1] = c
            elseif c.tier == 'gear' then now[#now + 1] = c else later[#later + 1] = c end
        end
        -- GEAR-22a: what the gold reaches first; a weapon over its share only when nothing else is an upgrade
        out[sk] = choose(#now > 0 and now or (#later > 0 and later or over))
    end
    -- GEAR-27: one piece best for both hands is bought twice, unless it is unique: then the off hand takes its next best
    local m, o = out.hand16, out.hand17
    if m and o and m.id == o.id and m.unique then
        local now, later = {}, {}
        for _, c in ipairs(bySlot.hand17) do
            if c.tier == 'gear' then now[#now + 1] = c else later[#later + 1] = c end
        end
        out.hand17 = choose(#now > 0 and now or later, m.id)
    end
    return out
end

-- Every playing character's house picks, once a plan: {[char] = {[slotKey] = pick}}.
function G.housePicks(ctx)
    local m = memoOf(ctx.view)
    if m.house then return m.house end
    local out = {}
    for _, c in ipairs(ctx.view:keys('identity')) do
        local s = ctx.view:get('settings', c)
        if not (s and s.resting) then
            local cctx = c == ctx.char and ctx or NS.Rules.context(ctx.view, c, nil, ctx.rule, ctx.out)
            out[c] = picksFor(cctx, c, ctx.out.holdingsOf)
        end
    end
    m.house = out
    return out
end

-- GEAR-33: the row and its tooltip. "Buy X to wear (+N%, slot)", saying when it is worn.
local function buyWords(view, b)
    local info = infoOf(view, b.item)
    local name = info and info.name or U.itemName(b.item)
    local slot = b.count > 1 and 'both hands' or (G.SLOT_NAME[b.slot] or 'gear')
    local pct = (b.gain and b.gain ~= math.huge) and math.floor(b.gain * 100 + 0.5) or nil
    local size = b.empty and ('empty ' .. slot) or (pct and ('+' .. pct .. '%, ' .. slot)) or ('new, ' .. slot)
    local when = b.tier == 'ahead' and (' at ' .. b.req) or ''
    local title = string.format('Buy %s%s to wear%s (%s)', b.count > 1 and (b.count .. ' ') or '', name, when, size)
    local over = b.empty and ('fills your empty ' .. slot) or (pct and string.format('+%d%% over your %s', pct, slot))
        or ('better than nothing on your ' .. slot)
    local price = U.money(b.price) .. (b.count > 1 and ' each' or '')
    local why
    if b.tier == 'ahead' then
        why = string.format('Getting ahead, for level %d: %s. Paid with what is left once everything else is: %s',
            b.req, over, price)
    else
        why = string.format('Gear for your level: %s. The best the house lists for it, or the cheapest close to it: %s',
            over, price)
    end
    if b.guess then why = why .. ', checked at the house first' end
    if b.overCap then
        why = why .. string.format('. Waits for gold: a weapon may take half your spare gold (%s now)', U.money(b.overCap))
    end
    return title, why
end

-- The house buys, every playing character's, in the order the gold goes: the lowest level first, then
-- weapons, then empty slots, then the most gained per gold (11-13). A dual wielder's one-hander best for
-- both hands is one buy of two (GEAR-27). After GEAR-25/26 (Prof's gear plan), when it is loaded.
function G.houseBuys(ctx)
    local m = memoOf(ctx.view)
    if m.buys then return m.buys end
    local view = ctx.view
    local per
    if NS.Prof and NS.Prof.gearPlan then
        per = NS.Prof.gearPlan(ctx).house or {}
    else
        per = {}
        for c, picks in pairs(G.housePicks(ctx)) do
            per[c] = {}
            for _, sk in ipairs(U.keys(picks)) do table.insert(per[c], picks[sk]) end
        end
    end
    local list = {}
    for _, c in ipairs(U.keys(per)) do
        local byItem = {}
        local picks = per[c]
        table.sort(picks, function(a, b) return a.slotKey < b.slotKey end)
        for _, p in ipairs(picks) do
            local same = byItem[p.item]
            if same and same.slots[1] and G.HANDS_SLOT[same.slots[1]] and G.HANDS_SLOT[p.slot] and not p.unique then
                same.count = same.count + 1
                same.slots[#same.slots + 1] = p.slot
                if p.gain < same.gain then same.gain = p.gain end
                same.empty = same.empty and p.empty or nil
            elseif not same then
                local b = {}
                for k, v in pairs(p) do b[k] = v end
                b.count, b.slots = 1, {p.slot}
                byItem[p.item] = b
                list[#list + 1] = b
            end
        end
    end
    local function levelOf(c) local id = view:get('identity', c); return id and id.level or 1 end
    local function perGold(b)
        local gained = (b.base == G.EMPTY or b.base <= 0) and b.score or (b.score - b.base)
        return gained / math.max(1, b.price)
    end
    table.sort(list, function(a, b)
        local la, lb = levelOf(a.char), levelOf(b.char)
        if la ~= lb then return la < lb end
        if (a.wand and 1 or 2) ~= (b.wand and 1 or 2) then return a.wand ~= nil end       -- GEAR-17a: a wand first
        if (a.weapon and 1 or 2) ~= (b.weapon and 1 or 2) then return a.weapon ~= nil end
        if (a.empty and 1 or 2) ~= (b.empty and 1 or 2) then return a.empty ~= nil end
        local ga, gb = perGold(a), perGold(b)
        if ga ~= gb then return ga > gb end
        if a.char ~= b.char then return a.char < b.char end
        return a.item < b.item
    end)
    for i, b in ipairs(list) do
        b.rank = i
        b.title, b.why = buyWords(view, b)
    end
    m.buys = list
    return list
end

-- The house's offer for a gear want (the rule's source; AH-43's own source leaves the gear rules' wants
-- alone): units at most at the want's limit, those an earlier source of it took left out.
function G.houseOffer(ctx, w)
    local item = w.items[1]
    local units, cost, guess = G.housePrice(ctx, item, w.limit, w.count)
    if not units then return nil end
    local skip = w.count - w.unmet
    local n = math.min(units - skip, w.unmet)
    if n <= 0 then return nil end
    local each = cost / units
    -- a guessed price is offered only while this character's own gold covers it: no gold is mailed on a guess
    -- (MONEY-26: gold moves only on recorded needs). The house checks it on the visit all the same (AH-27), and
    -- the price it finds may then be paid with gold mailed for gear (MONEY-13).
    local budget = guess and ctx.out and ctx.out.budget and ctx.out.budget(ctx.char, w.tier)
    if budget and each * n > budget and not w.overCap then return nil end
    -- GEAR-22a: a weapon over its share of the gold is shown and held, never bought
    local hold = w.overCap and true or nil
    return {kind = 'house', item = item, count = n, cost = math.floor(each * n + 0.5), guess = guess or nil, hold = hold,
        waitText = hold and string.format('Waits for gold: %s; a weapon may take half your spare gold (%s now)',
            U.money(math.floor(each * n + 0.5)), U.money(w.overCap)) or nil,
        why = guess and string.format("the house's last word: %s each", U.money(math.floor(each + 0.5)))
            or string.format('the house has it at %s each', U.money(math.floor(each + 0.5)))}
end

---------------------------------------------------------------------------------------------------
-- Words (UI-03: a few plain words; UI-04: what it is for).

local function pct(gain) return gain and math.floor(gain * 100 + 0.5) or nil end

local function slotWords(slot)
    local name = G.SLOT_NAME[slot] or 'gear'
    if slot == 11 or slot == 12 or slot == 13 or slot == 14 then return 'weaker ' .. name end
    return name
end

function G.upgradeText(x, whose)
    whose = whose or 'your'
    if x.base == G.EMPTY then return 'Fills ' .. whose .. ' empty ' .. (G.SLOT_NAME[x.slot] or 'slot') end
    if x.tie then return 'Upgrade for ' .. whose .. ' ' .. slotWords(x.slot) .. ': more armor' end        -- GEAR-03a
    local p = pct(x.gain)
    return 'Upgrade for ' .. whose .. ' ' .. slotWords(x.slot) .. ((p and p > 0) and (' (+' .. p .. '%)') or '')
end

---------------------------------------------------------------------------------------------------
-- For the actions, the tooltip and later steps (pure; `view` is a store view).

local function plannedHoldings(view)
    local cache = {}
    return function(c)
        local h = cache[c]
        if not h then h = NS.Planner.holdings(view, c); cache[c] = h end
        return h
    end
end

-- GEAR-15, Q-ITEM-21: the inventory slot a held piece goes in (the hand it improves most, the weaker
-- ring or trinket), checked again from the facts at the moment of acting (GEAR-10); nil when it is
-- no longer a piece to put on. slotFor(view, char, item), or slotFor(item or link) from the actions:
-- then the live facts (NS.store) for the character the plan is for (NS.plan.char).
function G.slotFor(a, b, c)
    local view, char, item
    if type(a) == 'table' and a.get then
        view, char, item = a, b, c
    else
        if not (NS.store and NS.plan and NS.plan.char) then return nil end
        view, char, item = NS.store:view(), NS.plan.char, a
    end
    item = U.itemKey(item) or tostring(item)
    local d = G.own(view, char, plannedHoldings(view))
    if not d then return nil end
    for _, x in ipairs(d.wear) do
        if x.item == item and not x.paused then return x.slot, G.SLOT_NAME[x.slot] end
    end
    return nil
end

-- UI-37: who a piece is an upgrade for now (held pieces at any gain): {{char, slot, pct}}.
function G.upgradeFor(view, item)
    item = tostring(item)
    local hold = plannedHoldings(view)
    local out = {}
    for _, c in ipairs(view:keys('identity')) do
        local s = view:get('settings', c)
        if not (s and s.resting) then
            local d = G.own(view, c, hold)
            for _, x in ipairs(d and d.wear or {}) do
                if x.item == item then out[#out + 1] = {char = c, slot = x.slot, pct = pct(x.gain)}; break end
            end
            for _, x in ipairs(G.remote(view, c, hold)) do
                if x.item == item then out[#out + 1] = {char = c, slot = x.slot, pct = pct(x.gain), from = x.from}; break end
            end
        end
    end
    return out
end

-- BAG-19b (11-19: "quest items, gear upgrades first"): a piece of loot this character could put on now (its level,
-- GEAR-05/06/07) that beats what it wears in a slot it fits on the gear finder's quick measure (item level and a step
-- a quality, G.cheap; its first pass for the house), or fills an empty slot. The slot's name, or nil; nil too while
-- what is worn is not read.
function G.lootUpgrade(view, char, item)
    local w = wearer(view, char)
    local info = infoOf(view, item)
    if not (w and w.eqKnown and info and G.isGear(item, info)) then return nil end
    if (info.req or 0) > (w.level or 1) or not G.canWear(w.class, w.level, info, w.skills)
        or G.skillNeed(w.skills, info) then return nil end                                   -- GEAR-05c
    local groups, hands = groupsOf(view, w)
    for _, list in ipairs({groups, hands}) do
        for _, grp in ipairs(list) do
            if not grp.paused then
                for _, s in ipairs(grp.slots) do
                    if grp.fit(info, s) and not blockOf(w, info, s) then
                        local e = w.equipped[s]
                        local einfo = e and e.item and not isTool(e.item) and infoOf(view, e.item)
                        if not (e and e.item) or (einfo and G.cheap(info) > G.cheap(einfo)) then
                            return G.SLOT_NAME[s] or 'gear'
                        end
                    end
                end
            end
        end
    end
    return nil
end

-- GEAR-02: the minimum upgrade to buy or craft (a setting; for the buy and craft step).
function G.minUpgrade(ctx) return ctx:setting('minUpgrade', G.MIN_UPGRADE) end

---------------------------------------------------------------------------------------------------
-- The rules.

local function short(char) return NS.Planner.short(char) end

-- A weapon master that teaches a skill, from the trainers read (GEAR-07): npc and fee.
local function weaponMaster(ctx, skill)
    local best
    for _, npc in ipairs(ctx:keys('trainer')) do
        local t = ctx:fact('trainer', npc)
        for _, s in ipairs(t and t.services or {}) do
            if s.name == skill and (not best or (s.cost or 0) < best.cost) then best = {npc = npc, cost = s.cost or G.WEAPON_FEE} end
        end
    end
    return best
end

-- GEAR-07a: the guide's weapon masters of this side that teach a skill ({"weapon", skill, ...}): the errands take
-- the nearest (11-16: "send me to the weapon master location when i click the todo button, it it
-- definietly not 'here'").
local function guideWeaponMasters(ctx, skill)
    local RC = NS.Recipes
    local out = {}
    for _, npc in ipairs(RC and RC.trainers and RC.trainers(ctx, 'weapon') or {}) do
        local t = ctx:ref('guide.trainers', npc)
        for i = 2, #(t or {}) do
            if t[i] == skill then out[#out + 1] = npc; break end
        end
    end
    return out
end

function G.register()
    -- GEAR-01: what is worn is kept (never sold, mailed or destroyed while on), the tools in the
    -- hands too (Q-ITEM-20).
    NS.Rules.add{id = 'GEAR-01', title = 'You wear it', wants = function(ctx)
        local d = G.own(ctx.view, ctx.char, ctx.out.holdingsOf)
        if not d then return end
        for _, item in ipairs(U.keys(d.worn)) do
            ctx:keep{item = item, count = d.worn[item], where = 'worn', tier = 'must', why = 'You wear it'}
        end
    end}

    -- GEAR-03 (with GEAR-04, GEAR-05, GEAR-10, GEAR-14..18, GEAR-20; the spec is GEAR-09's: the
    -- player's pick only): a better held piece is put on, at any gain, whoever
    -- made it; each slot keeps as many as it takes, best first; the rest are spares. Weapons first,
    -- then the biggest upgrade (GEAR-17: the keeps' order). A tool in the hands holds the weapons
    -- back without a "Put on".
    NS.Rules.add{id = 'GEAR-03', title = 'An upgrade to put on', wants = function(ctx)
        local d = G.own(ctx.view, ctx.char, ctx.out.holdingsOf)
        if not d then return end
        local n, order = {}, {}
        for _, x in ipairs(d.wear) do
            local k = x.item .. (x.paused and '|p' or '')
            if not n[k] then n[k] = {x = x, count = 0}; order[#order + 1] = k end
            n[k].count = n[k].count + 1
        end
        for _, k in ipairs(order) do
            local x = n[k].x
            ctx:keep{item = x.item, count = n[k].count, where = x.paused and 'any' or 'worn', tier = 'gear',
                equipSlot = x.slot,          -- for the equip step (Q-ITEM-21), when the core carries it
                why = x.paused and 'Your weapon: back on once the tool is put away' or G.upgradeText(x)}
        end
    end}

    -- GEAR-07: a better weapon of a kind not learned yet is kept, and the lesson is a reminder.
    NS.Rules.add{id = 'GEAR-07', title = 'A weapon skill to learn', wants = function(ctx)
        local d = G.own(ctx.view, ctx.char, ctx.out.holdingsOf)
        if not d or #d.learn == 0 then return end
        local said = {}
        for _, x in ipairs(d.learn) do
            ctx:keep{item = x.item, count = 1, where = 'any', tier = 'gear', why = 'An upgrade once you learn ' .. x.skill}
            -- Dual Wield is a class lesson (TRAIN); a weapon skill is a weapon master's.
            if x.skill ~= 'Dual Wield' and not said[x.skill] then
                said[x.skill] = true
                local m = weaponMaster(ctx, x.skill)
                local place = m and {kind = 'trainer', npc = m.npc} or nil
                if not place then
                    local npcs = guideWeaponMasters(ctx, x.skill)
                    if #npcs > 0 then place = {kind = 'trainer', npcs = npcs} end
                end
                ctx:remind{id = 'learn:' .. x.skill, text = 'Learn ' .. x.skill, tier = 'gear', where = 'town',
                    kind = 'weapon-skill', skill = x.skill, item = x.item, cost = m and m.cost or G.WEAPON_FEE,
                    place = place,
                    why = 'To wield ' .. ctx:name(x.item) .. ': a weapon master teaches it'}
            end
        end
    end}

    -- GEAR-19: a piece not weighed yet is never sold on a guess (up to the slot's count).
    NS.Rules.add{id = 'GEAR-19', title = 'Not weighed yet', wants = function(ctx)
        local d = G.own(ctx.view, ctx.char, ctx.out.holdingsOf)
        if not d then return end
        local n, order = {}, {}
        for _, x in ipairs(d.unknown) do
            if not n[x.item] then n[x.item] = 0; order[#order + 1] = x.item end
            n[x.item] = n[x.item] + 1
        end
        for _, item in ipairs(order) do
            ctx:keep{item = item, count = n[item], where = 'any', tier = 'gear', why = 'Not weighed yet: kept until it is'}
        end
    end}

    -- BANK-21: gear for a later level (the copy that beats what will be worn) waits in the bank,
    -- without a row of its own; once wearable, GEAR-03 takes it out to put on.
    NS.Rules.add{id = 'BANK-21-gear', title = 'Gear for a later level', wants = function(ctx)
        local d = G.own(ctx.view, ctx.char, ctx.out.holdingsOf)
        if not d then return end
        local n, order, req, need = {}, {}, {}, {}
        for _, x in ipairs(d.later) do
            if not n[x.item] then
                n[x.item] = 0; order[#order + 1] = x.item; req[x.item] = x.req
                if x.prof and x.skill then need[x.item] = x.prof .. ' ' .. x.skill end              -- GEAR-05c
            end
            n[x.item] = n[x.item] + 1
        end
        for _, item in ipairs(order) do
            local lv = (req[item] or 0) > (d.w and d.w.level or 0) and ('level ' .. req[item]) or nil
            local words = (lv and need[item]) and (lv .. ' and ' .. need[item]) or lv or need[item] or ('level ' .. tostring(req[item]))
            ctx:keep{item = item, count = n[item], where = 'bank', tier = 'ahead',
                why = 'For ' .. words .. ': waits in the bank'}
        end
    end}

    -- MAIL-09 (gear): a spare another playing character holds that beats what this one wears comes
    -- by mail (the planner's own source, MAIL-01; a need goes whatever its sale value, MAIL-03).
    NS.Rules.add{id = 'MAIL-09-gear', title = 'An upgrade another character holds', wants = function(ctx)
        local list = G.remote(ctx.view, ctx.char, ctx.out.holdingsOf)
        local n, order = {}, {}
        for _, x in ipairs(list) do
            if not n[x.item] then n[x.item] = {x = x, count = 0}; order[#order + 1] = x.item end
            n[x.item].count = n[x.item].count + 1
        end
        for _, item in ipairs(order) do
            local x = n[item].x
            ctx:want{item = item, count = n[item].count, where = 'worn', tier = 'gear', equipSlot = x.slot,
                why = G.upgradeText(x, short(ctx.char) .. "'s")}
        end
    end}

    -- GEAR-22 (with GEAR-23, GEAR-27, GEAR-28, GEAR-29, GEAR-31, GEAR-32, GEAR-33; MONEY-17): the house's best piece
    -- for each slot of every playing character ("having good gear for your level is very important and it
    -- makes the game way more fun", 11-13), after the crafters' (GEAR-25, GEAR-26, Prof's gear plan). Gear at
    -- your level is money list #4 (tier gear); for a later level, getting ahead (#7, tier ahead), with no
    -- level cap while nothing above it goes without (MONEY-17: the planner pays the tiers in order, and the
    -- training due is held first). A want, bought by the house's source below at the want's own limit (AH-43's
    -- 15% over usual, and the piece's share of the gold); the house checks it first each visit (AH-27,
    -- GEAR-31), and a buy priced on a guess is a trip only within 150 yd of the house (CITY-21, which
    -- replaced GEAR-32's 400 yd on 11-17). Once bought it is held, on its way (AH-48), and covers its slot.
    NS.Rules.add{id = 'GEAR-22', title = 'Gear from the house',
        wants = function(ctx)
            for _, b in ipairs(G.houseBuys(ctx)) do
                if b.char == ctx.char then
                    local T = NS.Train
                    ctx:want{item = b.item, count = b.count, tier = b.tier, where = 'any', order = b.rank,
                        lead = b.wand,                    -- GEAR-17a: a wand first of its money-list step
                        limit = b.limit,                  -- the house pays no more (Rules/Money.lua E.buyLimit)
                        -- MONEY-09a: a big upgrade at his level may use the savings for spells 2+ levels away
                        lend = (b.tier == 'gear' and T and T.bigUpgrade and (b.empty or T.bigUpgrade(b.gain))) or nil,
                        equipSlot = b.slots[1], gearSlots = b.slots, gearReq = b.req, overCap = b.overCap,
                        rowTitle = b.title,               -- GEAR-33: "Buy X to wear (+N%, slot)"
                        why = b.why}
                end
            end
        end,
        source = function(ctx, w)
            if w.rule ~= 'GEAR-22' or (w.unmet or 0) <= 0 then return end
            local o = G.houseOffer(ctx, w)
            if o then ctx:offer(o) end
        end}

    -- GEAR-12: the notices. "Pick your spec" comes first (tier must), only while no spec is known: none picked and
    -- no talents spent (OneForAll reads the spec from them, GEAR-09a). Then, for the one logged in, OneForAll
    -- missing (11-18: Pawn dropped, "do it i don't like pawn"; gear then goes by item level and quality, GEAR-13).
    NS.Rules.add{id = 'GEAR-12', title = 'Gear needs a spec and OneForAll', wants = function(ctx)
        local w = wearer(ctx.view, ctx.char)
        if not w then return end
        if not w.picked then
            ctx:remind{id = 'spec', text = 'Pick your spec', tier = 'must', kind = 'spec',
                why = 'Gear is weighed for a spec: pick one in Settings (OneForAll reads it from your talents once you spend some)'}
            return
        end
        if not ctx.current then return end
        local wl = ctx.view:get('gearWeights', 'account')
        if wl and wl.loaded == false then
            ctx:remind{id = 'gear-weights', text = 'OneForAll is missing', tier = 'must', kind = 'remind',
                why = 'Gear is weighed with OneForAll\'s stat weights (another author\'s addon); without it, by item '
                    .. 'level, quality and stats'}
        end
    end}
end

G.register()
