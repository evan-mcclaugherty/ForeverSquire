-- ForeverSquire service: Gear (squire/spec/gear.md; ArthasForever2's Rules/Gear.lua and Game/Value.lua: GEAR-01..34,
-- BANK-21, the gear part of MAIL-09, QUEST-08's reward pick, MONEY-17).
-- Every character's gear is weighed on OneForAll's stat weights (the Gear weights plug: class, talent tree, level), the
-- piece and what is worn on the same weights. What is worn stays; a better piece held is put on (the Quick button, at any
-- gain); a piece for a later level waits in the bank; a piece not weighed yet is kept; a spare that beats what another
-- character wears is mailed to it (from the bank too, BANK-22); everything else is a spare, and Bags lets Selling sell it.
-- The house's best piece for each slot nothing held covers is answered to Buying (`houseBuys`), with the minutes it
-- saves, unless one of our crafters makes as good a piece for no more (GEAR-24..26, 30; PROF-11..13, 21; AH-55: crafted
-- gear, the executor's crafts and the Job board's jobs). The "Put on" press answers the game's bind box (UI-10).
-- The game is reached only through the adapter (Foundation/GameGear.lua): stats, tooltips, talents, putting on.
local _, FS = ...
local G = FS.module('Gear', {
    job = "What each character wears: upgrades put on, gear for later banked, spares let go, the house's best piece a slot.",
    saved = {version = 1, limit = 400000},
    settings = {
        {key = 'spec', default = 0, min = 0, max = 4, step = 1, scope = 'character',
         words = "Gear spec: 0 from your talents, 1 to 3 your talent trees in order, 4 a druid's Feral (Bear) (GEAR-08)"},
        {key = 'minUpgrade', default = 50, min = 5, max = 300, step = 5,
         words = 'Least gain, in %, to buy or craft armor (GEAR-02; a piece held is put on at any gain)'},
        {key = 'weaponMin', default = 25, min = 5, max = 300, step = 5, words = 'Least gain, in %, to buy or craft a weapon (GEAR-02a)'},
        {key = 'house', default = true, words = 'Look for gear at the auction house (GEAR-22)'},
    },
})

-- Numbers ("ours" are ArthasForever2's own, adjustable).
G.EMPTY = -1e9                -- nothing worn there: an empty slot takes anything (GEAR-02)
G.TIE = 1e-7                  -- GEAR-03a: more armor (then weapon damage) breaks a tie of the spec's scores, worth far less
G.OUTGROWN = 5                -- GEAR-20: house gear more than 5 levels under him falls off (ours)
G.AHEAD = 2                   -- house gear up to 2 levels ahead (11-28: "up to 2 levels ahead")
G.ALMOST = 0.95               -- GEAR-22: of the pieces within 95% of the best, the cheapest (ours)
G.PIECE_SHARE = 0.25          -- a piece may take a quarter of the spare gold, a weapon half ("thats fine", 11-13)
G.WEAPON_SHARE = 0.50
G.OLD_SHARE = 0.50            -- GEAR-22b: a slot whose worn piece is 5+ levels under him may take half
G.REST = 2                    -- GEAR-29: a slot bought for rests until 2 levels past the piece's level (ours)
G.LIVE = 3600                 -- AH-30: the house's own check counts for an hour
G.PROC_PER_MIN = 1            -- GEAR-13b: a weapon's "Chance on hit" damage counts as firing once a minute
G.HORIZON = 2                 -- gear's minutes: to the end of the next two levels (11-28, ours, adjustable)
G.SHARE_WINDOW = 10 * 3600    -- played seconds the fighting share is measured over (ours)
G.SHARE_MIN = 1800            -- half an hour of play measured before that share counts (ours)
G.FIGHTS_KEEP = 300           -- the fights the share is measured on, at most (ours)
G.FLAGS_KEEP = 3000           -- tooltip reads kept; past it they are read again as needed (ours)
G.CAND_ITEMS, G.CAND_NOW, G.CAND_AHEAD = 6, 6, 4   -- GEAR-22's cheap pass: items a slot looked at, rolls weighed (ours)
G.CAND_ROWS = 25              -- feed rows looked at between pauses (11-30: 300 were 43-46 ms a frame in his game, 25 frames
                              -- in a row on entering a town; 25 keep a pause near 4 ms)
G.CAND_FRESH = 2 * 86400      -- listed at a scan at most 2 days older than the newest (ours)
G.PASS_MS = 3                 -- milliseconds of the house pass a frame
G.TRIES, G.RETRY = 5, 3       -- Q-ITEM-02: what the client had to load is looked at again 3 s later, 5 times
G.QUALITY_BONUS = {[0] = -10, [1] = 0, [2] = 5, [3] = 10, [4] = 15, [5] = 20}   -- GEAR-13 (ours)

-- Where a piece is worn (inventory slots). A shirt or a tabard carries nothing and is not gear.
G.SLOT_OF = {
    INVTYPE_HEAD = {1}, INVTYPE_NECK = {2}, INVTYPE_SHOULDER = {3}, INVTYPE_CHEST = {5}, INVTYPE_ROBE = {5},
    INVTYPE_WAIST = {6}, INVTYPE_LEGS = {7}, INVTYPE_FEET = {8}, INVTYPE_WRIST = {9}, INVTYPE_HAND = {10},
    INVTYPE_FINGER = {11, 12}, INVTYPE_TRINKET = {13, 14}, INVTYPE_CLOAK = {15},
    INVTYPE_WEAPON = {16, 17}, INVTYPE_2HWEAPON = {16}, INVTYPE_WEAPONMAINHAND = {16},
    INVTYPE_WEAPONOFFHAND = {17}, INVTYPE_SHIELD = {17}, INVTYPE_HOLDABLE = {17},
    INVTYPE_RANGED = {18}, INVTYPE_RANGEDRIGHT = {18}, INVTYPE_THROWN = {18}, INVTYPE_RELIC = {18},
}
-- The item list's inventory type numbers (VMaNGOS) as the game's equip locations.
G.INVTYPE = {[1] = 'INVTYPE_HEAD', [2] = 'INVTYPE_NECK', [3] = 'INVTYPE_SHOULDER', [4] = 'INVTYPE_BODY',
    [5] = 'INVTYPE_CHEST', [6] = 'INVTYPE_WAIST', [7] = 'INVTYPE_LEGS', [8] = 'INVTYPE_FEET', [9] = 'INVTYPE_WRIST',
    [10] = 'INVTYPE_HAND', [11] = 'INVTYPE_FINGER', [12] = 'INVTYPE_TRINKET', [13] = 'INVTYPE_WEAPON',
    [14] = 'INVTYPE_SHIELD', [15] = 'INVTYPE_RANGED', [16] = 'INVTYPE_CLOAK', [17] = 'INVTYPE_2HWEAPON',
    [18] = 'INVTYPE_BAG', [19] = 'INVTYPE_TABARD', [20] = 'INVTYPE_ROBE', [21] = 'INVTYPE_WEAPONMAINHAND',
    [22] = 'INVTYPE_WEAPONOFFHAND', [23] = 'INVTYPE_HOLDABLE', [24] = 'INVTYPE_AMMO', [25] = 'INVTYPE_THROWN',
    [26] = 'INVTYPE_RANGEDRIGHT', [27] = 'INVTYPE_QUIVER', [28] = 'INVTYPE_RELIC'}
G.GROUPS = {{1}, {2}, {3}, {15}, {5}, {9}, {10}, {6}, {7}, {8}, {11, 12}, {13, 14}, {18}}   -- GEAR-18: copies a group keeps
G.SLOT_NAME = {[1] = 'head', [2] = 'neck', [3] = 'shoulders', [5] = 'chest', [6] = 'waist', [7] = 'legs', [8] = 'feet',
    [9] = 'wrists', [10] = 'hands', [11] = 'ring', [12] = 'ring', [13] = 'trinket', [14] = 'trinket', [15] = 'back',
    [16] = 'main hand', [17] = 'off hand', [18] = 'ranged slot'}
G.WEAPON_SLOTS = {[16] = true, [17] = true, [18] = true}
G.HANDS_SLOT = {[16] = true, [17] = true}
-- GEAR-17a (11-27: "wands are extremely important for classes who can equip them, this is the #1 gear priority for
-- upgrades"; "First within gear only"): a wand class's ranged slot holds a wand; its upgrade comes before every other
-- piece, weapons included. Otherwise the wand stays a weapon (GEAR-02a's 25%, half the spare gold).
G.WAND_CLASSES = {MAGE = true, PRIEST = true, WARLOCK = true}
function G.isWandSlot(slot, class) return slot == 18 and G.WAND_CLASSES[class or ''] == true end
function G.slotRank(slot, class)                       -- 0 a wand, 1 another weapon, 2 the rest (GEAR-17, 17a)
    if G.isWandSlot(slot, class) then return 0 end
    return G.WEAPON_SLOTS[slot] and 1 or 2
end

-- GEAR-06: armor by class: warrior and paladin mail, plate at 40; hunter and shaman leather, mail at 40; druid and rogue
-- leather; casters cloth. Shields for warrior, paladin and shaman. Weapons follow the class's proficiencies.
G.ARMOR_SUB = {[1] = 'cloth', [2] = 'leather', [3] = 'mail', [4] = 'plate', [6] = 'shield', [7] = 'libram', [8] = 'idol',
    [9] = 'totem'}
G.CLASS_ARMOR = {MAGE = {'cloth'}, PRIEST = {'cloth'}, WARLOCK = {'cloth'}, DRUID = {'leather'}, ROGUE = {'leather'},
    HUNTER = {'leather', 'mail', 40}, SHAMAN = {'leather', 'mail', 40}, WARRIOR = {'mail', 'plate', 40},
    PALADIN = {'mail', 'plate', 40}}
G.CLOTH = {MAGE = true, PRIEST = true, WARLOCK = true}
G.MAIL_FROM = {WARRIOR = 1, PALADIN = 1, HUNTER = 40, SHAMAN = 40}
G.PLATE_FROM = {WARRIOR = 40, PALADIN = 40}
G.SHIELD_CLASSES = {WARRIOR = true, PALADIN = true, SHAMAN = true}
G.RELIC_CLASS = {libram = 'PALADIN', idol = 'DRUID', totem = 'SHAMAN'}
local function set(...) local t = {}; for _, v in ipairs({...}) do t[v] = true end; return t end
G.CLASS_WEAPONS = {
    WARRIOR = set(0, 1, 2, 3, 4, 5, 6, 7, 8, 10, 13, 15, 16, 18), PALADIN = set(0, 1, 4, 5, 6, 7, 8),
    -- GEAR-06a (12-02): no Thrown (16) for a hunter: his shots need a bow, gun or crossbow ("none of my spells work with
    -- this thrown weapon. it says requires a ranged weapon")
    HUNTER = set(0, 1, 2, 3, 6, 7, 8, 10, 13, 15, 18), ROGUE = set(2, 3, 4, 7, 13, 15, 16, 18),
    PRIEST = set(4, 10, 15, 19), SHAMAN = set(0, 1, 4, 5, 10, 13, 15), MAGE = set(7, 10, 15, 19),
    WARLOCK = set(7, 10, 15, 19), DRUID = set(4, 5, 10, 13, 15)}
-- GEAR-07: the skill a weapon subclass needs (learned at a weapon master).
G.WEAPON_SKILL = {[0] = 'One-Handed Axes', [1] = 'Two-Handed Axes', [2] = 'Bows', [3] = 'Guns', [4] = 'One-Handed Maces',
    [5] = 'Two-Handed Maces', [6] = 'Polearms', [7] = 'One-Handed Swords', [8] = 'Two-Handed Swords', [10] = 'Staves',
    [13] = 'Fist Weapons', [15] = 'Daggers', [16] = 'Thrown', [18] = 'Crossbows', [19] = 'Wands'}
G.STAFF = 10
-- GEAR-34, Q-ITEM-20: profession tools are never gear (the spanner is a main-hand weapon to the game, the hammer a mace).
G.TOOLS = {[5956] = true, [2901] = true, [7005] = true, [6219] = true, [10498] = true, [6218] = true, [6339] = true,
    [11130] = true, [11145] = true, [16207] = true, [9149] = true, [13503] = true, [6256] = true, [6365] = true,
    [6366] = true, [6367] = true, [12225] = true, [19970] = true, [19022] = true, [4471] = true}

-- GEAR-08: each tree's weapon style (2h; shield: a one-hander and a shield; dual: a one-hander in each hand; caster: a
-- staff, or a one-hander and something held), in OneForAll's tree order (its fourth druid spec is Feral (Bear), a pick).
G.STYLE = {WARRIOR = {'2h', 'dual', 'shield'}, PALADIN = {'shield', 'shield', '2h'}, HUNTER = {'2h', '2h', '2h'},
    ROGUE = {'dual', 'dual', 'dual'}, PRIEST = {'caster', 'caster', 'caster'}, SHAMAN = {'shield', '2h', 'shield'},
    MAGE = {'caster', 'caster', 'caster'}, WARLOCK = {'caster', 'caster', 'caster'}, DRUID = {'caster', '2h', 'caster', '2h'}}
-- GEAR-13 without the weights: a point of a stat against a point of item level, by the tree's way of fighting (ours).
local STR = {str = 1, agi = 0.5, sta = 0.5}
local AGI = {agi = 1, str = 0.5, sta = 0.5}
local INT = {int = 1, spi = 0.5, sta = 0.5}
local HEAL = {int = 1, spi = 0.7, sta = 0.4}
local TANK = {sta = 1, str = 0.7, agi = 0.5}
G.SIMPLE = {WARRIOR = {STR, STR, TANK}, PALADIN = {HEAL, TANK, STR}, HUNTER = {AGI, AGI, AGI}, ROGUE = {AGI, AGI, AGI},
    PRIEST = {HEAL, HEAL, INT}, SHAMAN = {INT, STR, HEAL}, MAGE = {INT, INT, INT}, WARLOCK = {INT, INT, INT},
    DRUID = {INT, AGI, HEAL, TANK}}
G.FIVE = {ITEM_MOD_STRENGTH_SHORT = 'str', ITEM_MOD_AGILITY_SHORT = 'agi', ITEM_MOD_STAMINA_SHORT = 'sta',
    ITEM_MOD_INTELLECT_SHORT = 'int', ITEM_MOD_SPIRIT_SHORT = 'spi'}

local MAIN = {INVTYPE_WEAPON = true, INVTYPE_WEAPONMAINHAND = true}
local OFF_OF = {shield = {INVTYPE_SHIELD = true}, dual = {INVTYPE_WEAPON = true, INVTYPE_WEAPONOFFHAND = true},
    caster = {INVTYPE_HOLDABLE = true}, ['2h'] = {}}
local ONE_HAND_OFF = {INVTYPE_WEAPON = true, INVTYPE_WEAPONOFFHAND = true}
local GROUP_OF = {}
for equip, slots in pairs(G.SLOT_OF) do GROUP_OF[equip] = table.concat(slots, ',') end

local function me() return FS.game.me() end
local function copy(t) local o = {}; for k, v in pairs(t or {}) do o[k] = v end; return o end
local function keys(t)
    local out = {}
    for k in pairs(t or {}) do out[#out + 1] = k end
    table.sort(out, function(a, b) return tostring(a) < tostring(b) end)
    return out
end
local function slotOf(eq, s) return type(eq) == 'table' and (eq[s] or eq[tostring(s)]) or nil end
local function nameOf(item) return FS.ask('Item data', 'name', FS.game.itemId(item)) or ('item ' .. tostring(item)) end
local function money(c) return FS.ask('House prices', 'money', c) or (tostring(c) .. 'c') end
local function stateOf(key)
    if not key or key == me() then return G:charSaved() end
    local all = G:charsSaved()
    return all and all[key]
end

----------------------------------------------------------------------------------------------- what is known now
-- Everything below is worked out from the modules' answers and kept until something it reads changes (a generation).
local gen, memo = 0, {}
local function bump() gen = gen + 1; memo = {} end
local function memoOf(name)
    local m = memo[name]
    if not m then m = {}; memo[name] = m end
    return m
end

------------------------------------------------------------------------------------------------------- the pieces
-- GEAR-05b, GEAR-05c, GEAR-27, GEAR-13b: what an item's tooltip says (its classes, a profession's skill, unique, a
-- weapon's speed and blast), read once by its id and kept; nothing while the client is still retrieving it.
local triedLines = {}
-- 11-29: the items Gear found not loaded yet (no item data, no stats, a tooltip still retrieving). Only their arrival
-- weighs again; the client loads thousands for others (the house, other addons) that change nothing here.
local waiting = {}
function G.parseLines(lines, words)
    local f = {v = 1}
    for _, l in ipairs(lines or {}) do
        local t, r = tostring(l[1] or ''), tostring(l[2] or '')
        if t == words.unique then f.u = true end
        local pre = words.classes or ''
        if pre ~= '' and t:sub(1, #pre) == pre then
            local cl = {}
            for name in t:sub(#pre + 1):gmatch('[^,]+') do
                name = name:gsub('^%s+', ''):gsub('%s+$', '')
                if name ~= '' then cl[(words.classNames or {})[name] or (name:upper():gsub('%s', ''))] = true end
            end
            if next(cl) then f.c = cl end
        end
        local rp, rs = t:match('^Requires (.-) %((%d+)%)$')
        if rp and rp ~= 'Pick Lock' then f.rp, f.rs = rp, tonumber(rs) end
        if r ~= '' and r:find(words.speed or 'Speed', 1, true) then
            local v = r:match('(%d+[%.,]%d+)')
            if v then f.sp = tonumber((v:gsub(',', '.'))) end
        end
        if t:find(words.onProc or 'Chance on hit:', 1, true) then
            local lo, hi = t:match('(%d+) to (%d+)')
            if lo then f.pr = (tonumber(lo) + tonumber(hi)) / 2
            else
                local n = t:match('(%d+) %a* ?[Dd]amage')
                if n then f.pr = tonumber(n) end
            end
        end
    end
    return f
end
local words
local function flags(id)
    local s = G:saved()
    if not s then return {} end
    s.flags = s.flags or {}
    local f = s.flags[tostring(id)]
    if f then return f end
    if triedLines[id] then return {} end
    triedLines[id] = true
    local lines = FS.game.itemLines(id)
    if not lines then                                   -- still retrieving: asked, read again when it comes
        waiting[id] = true
        FS.game.requestItem(id)
        return {}
    end
    words = words or FS.game.itemWords()
    f = G.parseLines(lines, words)
    s.flags[tostring(id)] = f
    return f
end

-- A piece as the rules read it: {id, name, class, sub, equip, ilvl, quality, req, classes, reqProf, reqSkill, unique,
-- speed, proc}; nothing until the item data knows it.
-- OTHER-11y (12-03, Ironforge: 964 items asked of the game by this, 285 of them no gear by the item list): what the list
-- calls no gear (no weapon or armor with a slot) is read from its row, never loaded; its class and slot are all the rules
-- read of it. Gear is read from the game as before (its tooltip, its stats).
function G.listGear(r)
    return (r.classId == 2 or r.classId == 4) and (tonumber(r.slot) or 0) > 0
end
function G.info(item)
    local k = tostring(item)
    local m = memoOf('info')
    if m[k] ~= nil then return m[k] or nil end
    local id = FS.game.itemId(k)
    local it = id and FS.ask('Item data', 'listed', id)
    if not (it and it.from == 'list' and not G.listGear(it)) then it = id and FS.ask('Item data', 'item', id) end
    if not it then
        m[k] = false
        if id then waiting[id] = true end
        return nil
    end
    local equip = it.equipLoc
    if equip == '' then equip = nil end
    if not equip and it.slot then equip = G.INVTYPE[it.slot] end
    local cls, sub = it.classId, it.subclassId
    if cls == nil then
        local kind = FS.game.itemKind(id)
        if kind then cls, sub, equip = kind.class, kind.sub, equip or kind.equip end
    end
    local out = {id = id, name = it.name, class = cls, sub = sub, equip = equip, ilvl = it.ilvl or 0, quality = it.quality,
                 req = it.reqLevel or 0}
    if (cls == 2 or cls == 4) and G.SLOT_OF[equip or ''] then
        local f = flags(id)
        out.classes, out.reqProf, out.reqSkill, out.unique, out.speed, out.proc = f.c, f.rp, f.rs, f.u, f.sp, f.pr
    end
    m[k] = out
    return out
end

-- GEAR-22c (11-30, his town entry, "unplayable": the house pass asked the client for ~3,700 auction items the feed could
-- not name, 25 a frame for 15 seconds, and each arrival weighed the crafts and the gold again): an item as the house
-- pass reads it, never making the client load it: what G.info already read, else the game's answer when the client holds
-- it, else the item list's row (no tooltip flags); nothing otherwise. Only the chosen candidates are loaded (their stats).
function G.infoKnown(item)
    local k = tostring(item)
    local m = memoOf('info')
    if m[k] then return m[k] end
    local km = memoOf('known')
    if km[k] ~= nil then return km[k] or nil end
    local id = FS.game.itemId(k)
    local it = id and FS.ask('Item data', 'listed', id)
    local out = false
    if it then
        local equip = it.equipLoc
        if equip == '' then equip = nil end
        if not equip and it.slot then equip = G.INVTYPE[it.slot] end
        local cls, sub = it.classId, it.subclassId
        if cls == nil then
            local kind = FS.game.itemKind(id)
            if kind then cls, sub, equip = kind.class, kind.sub, equip or kind.equip end
        end
        out = {id = id, name = it.name, class = cls, sub = sub, equip = equip, ilvl = it.ilvl or 0, quality = it.quality,
               req = it.reqLevel or 0}
    end
    km[k] = out
    return out or nil
end

-- A piece of gear: armor or a weapon with a slot to wear it in, never a profession tool (GEAR-34, Q-ITEM-20).
function G.isGear(item, inf)
    if not inf or (inf.class ~= 2 and inf.class ~= 4) then return false end
    if not G.SLOT_OF[inf.equip or ''] then return false end
    return not G.TOOLS[FS.game.itemId(item) or 0]
end
local function isTool(item) return G.TOOLS[FS.game.itemId(item) or 0] == true end

-- GEAR-05c: a piece asking a profession's skill: 'none' without that profession, 'short' while his skill is under it.
function G.skillNeed(skills, inf)
    local prof, need = inf and inf.reqProf, inf and tonumber(inf.reqSkill)
    if not (prof and need) or type(skills) ~= 'table' then return nil end
    local s = skills[prof]
    if type(s) ~= 'table' then return 'none' end
    if (tonumber(s.rank) or 0) < need then return 'short' end
    return nil
end
-- GEAR-05: a piece the class can wear at that level, any armor type but cloth on a class that wears none; GEAR-05b: never
-- one whose tooltip names other classes.
function G.canWear(class, level, inf, skills)
    if class and type(inf.classes) == 'table' and next(inf.classes) and not inf.classes[class] then return false end
    if G.skillNeed(skills, inf) == 'none' then return false end
    if inf.class == 2 then
        local sub = inf.sub
        if sub == nil or sub == 14 or sub == 20 then return true end
        local w = G.CLASS_WEAPONS[class or '']
        return w == nil or w[sub] == true
    end
    if inf.class ~= 4 then return false end
    local sub = inf.sub
    if inf.equip == 'INVTYPE_CLOAK' or sub == 0 or sub == nil then return true end
    local kind = G.ARMOR_SUB[sub]
    if not kind or not G.CLASS_ARMOR[class or ''] then return true end
    if kind == 'shield' then return G.SHIELD_CLASSES[class] == true end
    if G.RELIC_CLASS[kind] then return G.RELIC_CLASS[kind] == class end
    if kind == 'cloth' then return G.CLOTH[class] == true end
    if kind == 'leather' then return not G.CLOTH[class] end
    local from = (kind == 'mail' and G.MAIL_FROM or G.PLATE_FROM)[class]
    return from ~= nil and (level or 1) >= from
end
-- UI-28c (Browse's Usable): whether the class can wear a piece at that level ({class, sub, equip}).
G:answer('canWear', function(class, level, inf) return type(inf) == 'table' and G.canWear(class, level, inf) or false end)
-- GEAR-05/06: the one armor type a class buys or crafts.
function G.ownType(class, level, inf, skills)
    if not G.canWear(class, level, inf, skills) then return false end
    if inf.class ~= 4 then return true end
    local kind = G.ARMOR_SUB[inf.sub or 0]
    local rule = G.CLASS_ARMOR[class or '']
    if inf.equip == 'INVTYPE_CLOAK' or not kind or not rule or kind == 'shield' or G.RELIC_CLASS[kind] then return true end
    local want = (rule[3] and (level or 1) >= rule[3]) and rule[2] or rule[1]
    return kind == want
end
function G.cheap(inf) return (inf.ilvl or 0) + (G.QUALITY_BONUS[inf.quality or 1] or 0) end    -- GEAR-13's measure

----------------------------------------------------------------------------------------------------- the weights
local statKeys, ratings, wcache = {}, {}, {}
local function statKey(mod)
    local v = statKeys[mod]
    if v == nil then v = FS.ask('Gear weights', 'statKey', mod) or false; statKeys[mod] = v end
    return v or nil
end
local function rating(stat)
    local v = ratings[stat]
    if v == nil then v = FS.ask('Gear weights', 'rating', stat) or false; ratings[stat] = v end
    return v or nil
end
local function weightsFor(class, tree, level)
    local k = tostring(class) .. '|' .. tostring(tree) .. '|' .. tostring(level)
    local w = wcache[k]
    if w == nil then w = FS.ask('Gear weights', 'weights', class, tree, level) or false; wcache[k] = w end
    return w or nil
end

-- A piece's value in a slot on OneForAll's weights (its GearValue's score, as Game/Value.lua's P.of): each stat by its
-- weight (ratings per 1%), weapon damage a second by the hand's own weight (an off hand's own, else half the main
-- hand's), spell power at the better of its damage and healing weights, one hit and one crit (Forever has one rating
-- of each), GEAR-13b's blast, and the weapon's speed. nil without its stats.
function G.value(st, slot, W, inf)
    if not (W and type(st) == 'table') then return nil end
    local wand = inf and inf.class == 2 and inf.sub == 19
    local total, dpsValue = 0, 0
    for k, v in pairs(st) do
        local s = statKey(k)
        if s and type(v) == 'number' then
            local wk = s
            if s == 'dps' then
                if slot == 17 and W.dpsoh then wk = 'dpsoh'
                elseif (slot == 16 or slot == 17) and W.dpsmelee then wk = 'dpsmelee'
                elseif wand and W.dpswand then wk = 'dpswand' end
            end
            local w = W[wk] or 0
            if s == 'hit' or s == 'shit' then w = math.max(W.hit or 0, W.shit or 0)
            elseif s == 'crit' or s == 'scrit' then w = math.max(W.crit or 0, W.scrit or 0) end
            if k == 'ITEM_MOD_SPELL_POWER_SHORT' then w = math.max(w, W.heal or 0) end
            if w > 0 then
                local r = rating(s)
                local val = r and v / r or v
                if slot == 17 and s == 'dps' and wk ~= 'dpsoh' then val = val * 0.5 end
                total = total + val * w
                if s == 'dps' then dpsValue = dpsValue + val * w end
            end
        end
    end
    -- GEAR-13b (11-19: the Ironforge Greathammer's 42 Fire damage blast counted as nothing): a weapon's blast fires once
    -- a minute, as weapon damage a second on the hand's own weight
    local proc = inf and tonumber(inf.proc)
    if proc and proc > 0 and (slot == 16 or slot == 17 or slot == 18) then
        local wk = (slot == 17 and W.dpsoh and 'dpsoh') or ((slot == 16 or slot == 17) and W.dpsmelee and 'dpsmelee')
            or (wand and W.dpswand and 'dpswand') or 'dps'
        local val = proc * G.PROC_PER_MIN / 60
        if slot == 17 and wk ~= 'dpsoh' then val = val * 0.5 end
        total = total + val * (W[wk] or 0)
    end
    local sp = inf and tonumber(inf.speed)
    local wsp = (slot == 16 and W.speed) or (slot == 17 and W.speedoh) or 0
    if wsp ~= 0 and st.ITEM_MOD_DAMAGE_PER_SECOND_SHORT and sp then
        total = total + (wsp > 0 and sp * wsp or -wsp * math.max(0, 4 - sp))
    end
    local pct = (slot == 16 and W.spdmh) or (slot == 17 and W.spdoh) or (slot == 18 and W.spdrg)
    if pct and pct ~= 0 and dpsValue > 0 and sp then
        local kind = 'ranged'
        if slot ~= 18 then
            kind = (inf.equip == 'INVTYPE_2HWEAPON' and 'twoHand') or (inf.class == 2 and inf.sub == 15 and 'dagger') or 'oneHand'
        end
        local k = ({twoHand = {3.3, 2.8, 3.9}, oneHand = {2.4, 1.5, 2.9}, dagger = {1.7, 1.3, 1.9}, ranged = {2.8, 2.0, 3.2}})[kind]
        total = total + dpsValue * pct / 100 * (math.min(math.max(sp, k[2]), k[3]) - k[1])
    end
    return math.floor(total * 100 + 0.5) / 100
end

-- A piece's own stats (the key's link: no enchant, as OneForAll counts it), kept this session; nothing while loading.
local statsCache = {}
-- OTHER-11h (12-01, his Stormwind visit "just horrible": the house pass asked the client for an item once for every roll
-- of it, ~6,000 asks on coming into town): an item is asked for once, again only after G.ASK_AGAIN seconds
G.ASK_AGAIN = 30
local askedAt = {}
-- OTHER-11ag (12-06: Forever's client forgets the items it loaded at a /reload, and every reload asked the server again
-- for every piece weighed): a piece's stats as the game gave them are kept between sessions, for this game build and
-- G.STATS_DAYS at most; a piece the client does not hold is weighed on them, nothing asked
G.STATS_DAYS, G.STATS_KEEP = 14, 4000
local statsStore
local function keptStats()
    if statsStore then return statsStore end
    local s = G:saved()
    if not s then return nil end
    local build, now = FS.game.build(), FS.game.time()
    local k = s.stats
    if type(k) ~= 'table' or k.build ~= build or type(k.items) ~= 'table'
            or now - (tonumber(k.at) or 0) > G.STATS_DAYS * 86400 then
        k = {build = build, at = now, items = {}}
        s.stats = k
    end
    statsStore = k.items
    return statsStore
end
local function encodeStats(t)
    local parts = {}
    for k, v in pairs(t) do
        local mid = tostring(k):match('^ITEM_MOD_(.+)_SHORT$')
        parts[#parts + 1] = (mid and ('M:' .. mid) or tostring(k)) .. '=' .. tostring(v)
    end
    table.sort(parts)
    return table.concat(parts, ',')
end
local function decodeStats(line)
    local t = {}
    for k, v in line:gmatch('([^=,]+)=([^,]*)') do
        local mid = k:match('^M:(.+)$')
        t[mid and ('ITEM_MOD_' .. mid .. '_SHORT') or k] = tonumber(v)
    end
    return t
end
G.encodeStats, G.decodeStats = encodeStats, decodeStats
local function stats(item, link)
    local k = tostring(item)
    local s = statsCache[k]
    if s ~= nil then return s or nil end
    local kid = FS.game.itemId(k)
    if kid and not FS.game.itemCached(kid) then
        local store = keptStats()
        local line = store and store[k]
        if type(line) == 'string' then
            s = decodeStats(line)
            statsCache[k] = s
            return s
        end
    end
    s = FS.game.itemStats(k, link)
    if s then
        local store = keptStats()
        if store then
            local line = encodeStats(s)
            if store[k] ~= line then store[k] = line end
        end
    end
    if not s then
        local id = FS.game.itemId(k)
        if id then
            waiting[id] = true
            local t = FS.game.now()
            if not askedAt[id] or t - askedAt[id] >= G.ASK_AGAIN then askedAt[id] = t; FS.game.requestItem(id) end   -- Q-ITEM-02
        end
        return nil
    end
    statsCache[k] = s
    return s
end

------------------------------------------------------------------------------------------------------ who wears
-- GEAR-08, GEAR-09a (11-28: the Settings pick, else the talent tree with the most points read from the game): the tree a
-- character is weighed on, whether it was picked, and whether the spec is known at all (no talents and no pick: weighed
-- on the leveling curve, and nothing is bought). Another character's tree is the one read at its own last login, else
-- ArthasForever2's read of OneForAll's (carried with its facts).
function G.specOf(key, c)
    local class = c and c.class and tostring(c.class):upper()
    local styles = G.STYLE[class or ''] or {}
    local pick = FS.settingOf('Gear', 'spec', key)
    if type(pick) == 'number' and pick > 0 and styles[pick] then return pick, true, true end
    local s = stateOf(key)
    if s and s.spec and styles[s.spec.tree] then return s.spec.tree, false, true end
    local gs = c and c.gearSpec
    local t = type(gs) == 'table' and tonumber(gs.tree)
    if t and styles[t] then return t, false, true end
    return nil, false, false
end

-- GEAR-07: the weapon skills a character knows: this login's read, else the carried one; nil: unknown (nothing blocked).
local function weaponsOf(key, c)
    local s = stateOf(key)
    if s and type(s.weapons) == 'table' then return s.weapons end
    local p = c and c.proficiency
    return type(p) == 'table' and type(p.weapons) == 'table' and p.weapons or nil
end

-- Who wears: class, level, spec, style, the weights; nil while the class is unknown.
-- GEAR-05d (12-14, Grimsby in Ironforge told "Put on Shadow Goggles", "Requires Engineering (120)" in red: "still having
-- this issue where you think i can wear goggles that specifically say requires engineering"): a character's profession
-- skills as the Professions module knows them (the read, the window's, the skill messages). Forever's client lists no
-- skill lines (Q-OTHER-23), so a character with no profession at all had no skills read, and that nil let every piece
-- asking a profession through; now a profession it does not have is none.
local function profSkills(key, c)
    local carried = type(c.skills) == 'table' and c.skills or {}
    return setmetatable({}, {__index = function(_, prof)
        local rank = FS.ask('Professions', 'skill', prof, key)
        if rank then return {rank = rank} end
        return carried[prof]
    end})
end
function G.wearer(key)
    key = key or me()
    local m = memoOf('wearer')
    if m[key] ~= nil then return m[key] or nil end
    local c = FS.ask('Characters', 'char', key)
    local class = c and c.class and tostring(c.class):upper()
    if not class or not G.STYLE[class] then m[key] = false; return nil end
    local tree, picked, known = G.specOf(key, c)
    local names = FS.ask('Gear weights', 'specs', class)
    local treeName = tree and type(names) == 'table' and names[tree] or nil
    local level = c.level or 1
    local W = weightsFor(class, treeName, level)
    local eq = c.equipped
    local w = {key = key, class = class, level = level, tree = tree, treeName = treeName, picked = picked,
               specKnown = known, style = tree and G.STYLE[class][tree] or nil, simple = tree and G.SIMPLE[class][tree] or nil,
               W = W, mode = W and 'value' or 'fallback', equipped = type(eq) == 'table' and eq or {}, eqKnown = type(eq) == 'table',
               skills = profSkills(key, c),     -- GEAR-05d prof = weaponsOf(key, c), side = c.side, money = c.money,   -- GEAR-05c
               resting = FS.ask('Characters', 'resting', key) == true}
    w.sig = key .. '|' .. tostring(treeName) .. '|' .. level .. '|' .. w.mode
    local off = slotOf(w.equipped, 17)
    local offInfo = off and off.item and G.info(off.item)
    w.dual = w.style == 'dual' or (w.style == nil and offInfo ~= nil and ONE_HAND_OFF[offInfo.equip or ''] == true)
    m[key] = w
    return w
end

-- A piece's score for a wearer in a slot, nil until it can be weighed (GEAR-10: the candidate and what is worn on the
-- same weights). Without weights, GEAR-13: item level, a step a quality, and the tree's simple stat weights.
function G.score(w, item, slot, link)
    local k = w.sig .. '|' .. tostring(item) .. '|' .. tostring(slot)
    local m = memoOf('score')
    if m[k] ~= nil then return m[k] or nil end
    local inf = G.info(item)
    local v
    if inf then
        if w.mode == 'value' then
            local st = stats(item, link)
            v = st and G.value(st, slot, w.W, inf)
        else
            v = G.cheap(inf)
            if w.simple then
                local st = stats(item, link)
                if st then
                    for mod, short in pairs(G.FIVE) do v = v + (st[mod] or 0) * (w.simple[short] or 0) end
                else
                    v = nil
                end
            end
        end
    end
    m[k] = v == nil and false or v
    return v
end

-- GEAR-07: the skill a weapon still needs in that slot, or nil (never read: nothing is blocked).
local function blockOf(w, inf, slot)
    if inf.class ~= 2 then return nil end
    local known = w.prof
    if type(known) ~= 'table' then return nil end
    local skill = G.WEAPON_SKILL[inf.sub or -1]
    if skill and not known[skill] then return skill end
    if slot == 17 and ONE_HAND_OFF[inf.equip or ''] and not known['Dual Wield'] then return 'Dual Wield' end
    return nil
end
local function needsDualWield(w, inf, slot)
    return slot == 17 and inf.class == 2 and ONE_HAND_OFF[inf.equip or ''] and type(w.prof) == 'table'
        and not w.prof['Dual Wield'] or false
end

----------------------------------------------------------------------------------------- choosing what is worn
-- How much a piece in a slot is worth against what is worn there: 1 = as good; an empty slot takes anything (GEAR-02).
local function worth(v, base)
    if base == G.EMPTY then return 1000 + v end
    return 1 + (v - base) / math.max(base, 1)
end

-- Which candidates replace what is worn, slot by slot: the best total, a change only when it gains (any gain: a held
-- piece costs nothing to wear, GEAR-03). field: the candidates' score table.
local function assign(slots, base, list, field, tie)
    local opts = {}
    for i, s in ipairs(slots) do
        local o = {{v = base[s] == G.EMPTY and 0 or 1}}
        local ranked = {}
        for _, r in ipairs(list) do
            local sc = r[field][s]
            if sc ~= nil then
                local v = worth(sc, base[s])
                if tie and base[s] ~= G.EMPTY then v = v + ((r.tie or 0) - (tie[s] or 0)) * G.TIE end   -- GEAR-03a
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

-- GEAR-03a: a piece's armor and weapon damage a second, for the tie-break; 0 when unread.
local function tieOf(item)
    local st = item and statsCache[tostring(item)]
    if type(st) ~= 'table' then return 0 end
    return (tonumber(st.RESISTANCE0_NAME) or 0) + (tonumber(st.ITEM_MOD_DAMAGE_PER_SECOND_SHORT) or 0)
end

-- What is worn in a slot, scored: a number, EMPTY, or nil (not weighed yet). A weapon the spec does not wield counts as
-- nothing worn (GEAR-16); so does a tool in the hands.
local function baseOf(w, slot, fits)
    if not w.eqKnown then return nil end
    local e = slotOf(w.equipped, slot)
    if not e or not e.item or isTool(e.item) then return G.EMPTY end
    local inf = G.info(e.item)
    if not inf then return nil end
    if fits and not fits(inf, slot) then return G.EMPTY end
    -- GEAR-06a: a worn weapon the class does not wield (a hunter's thrown) counts as nothing worn, so a held bow goes on
    if inf.class == 2 and not G.canWear(w.class, w.level, inf, w.skills) then return G.EMPTY end
    return G.score(w, e.item, slot)
end

-- The hands follow the spec's style: one form (2h, or a main hand and an off hand) is weighed against the same form
-- only (GEAR-16).
local function handGroups(w)
    local forms
    if w.style == '2h' then forms = {'2h'} elseif w.style == 'shield' or w.style == 'dual' then forms = {'1h'}
    else forms = {'2h', '1h'} end
    local offs = w.style and OFF_OF[w.style]
    if not offs then
        local off = slotOf(w.equipped, 17)
        local inf = off and off.item and not isTool(off.item) and G.info(off.item)
        if inf and inf.equip then
            offs = ONE_HAND_OFF[inf.equip] and OFF_OF.dual or {[inf.equip] = true}
        else
            offs = {INVTYPE_HOLDABLE = true}
            if G.SHIELD_CLASSES[w.class] then offs.INVTYPE_SHIELD = true end
        end
    end
    local main, off = slotOf(w.equipped, 16), slotOf(w.equipped, 17)
    local paused = (main and main.item and isTool(main.item)) or (off and off.item and isTool(off.item)) or false
    local mainInfo = main and main.item and not isTool(main.item) and G.info(main.item)
    local current = mainInfo and ((mainInfo.equip == 'INVTYPE_2HWEAPON' and '2h') or (MAIN[mainInfo.equip or ''] and '1h')) or nil
    -- GEAR-16a (12-05, "how long have i been sitting on this!!?!?!?!??!? massive upgrade why not equip?": Brightwell, a Shadow priest wearing a
    -- Solid Metal Club, held a Sturdy Quarterstaff of Healing filed for the bank): a caster weighs both forms, a staff
    -- against the one-hander and off hand it wears; the form worn comes first, so a tie keeps it. Others keep their form.
    if #forms == 2 and current then
        if w.style == 'caster' then forms = current == '2h' and {'2h', '1h'} or {'1h', '2h'} else forms = {current} end
    end
    local out = {}
    for _, form in ipairs(forms) do
        local fit
        if form == '2h' then
            fit = function(inf, slot)
                return slot == 16 and inf.equip == 'INVTYPE_2HWEAPON' and not (w.style == 'caster' and inf.sub ~= G.STAFF)
            end
        else
            fit = function(inf, slot)
                if slot == 16 then return MAIN[inf.equip or ''] == true end
                return offs[inf.equip or ''] == true
            end
        end
        local slots = form == '2h' and {16} or {16, 17}
        local base, tie = {}, {}
        for _, s in ipairs(slots) do
            base[s] = baseOf(w, s, fit)
            local e = slotOf(w.equipped, s)
            tie[s] = e and e.item and tieOf(e.item) or 0
        end
        out[#out + 1] = {key = 'hands:' .. form, slots = slots, fit = fit, base = base, paused = paused, form = form, tie = tie}
    end
    return out
end
local function groupsOf(w)
    local out = {}
    for _, slots in ipairs(G.GROUPS) do
        local key = table.concat(slots, ',')
        local base, tie = {}, {}
        for _, s in ipairs(slots) do
            base[s] = baseOf(w, s)
            local e = slotOf(w.equipped, s)
            tie[s] = e and e.item and tieOf(e.item) or 0
        end
        out[#out + 1] = {key = key, slots = slots, base = base, tie = tie,
                         fit = function(inf) return GROUP_OF[inf.equip or ''] == key end}
    end
    return out, handGroups(w)
end

-- One piece weighed for a group: its usable scores, its blocked ones (a weapon skill to learn), whether any is unknown.
local function weigh(w, grp, c, order)
    local r = {c = c, order = order, use = {}, blk = {}, unk = false, fits = false, tie = tieOf(c.item)}
    for _, s in ipairs(grp.slots) do
        if grp.fit(c.info, s) then
            r.fits = true
            local v = G.score(w, c.item, s, c.link)
            local skill = blockOf(w, c.info, s)
            if v == nil then r.unk = true
            elseif skill then r.blk[s] = v; r.skill = skill
            else r.use[s] = v end
        end
    end
    return r
end

-- One group solved: what is put on (and where), what waits for a weapon skill, what waits for a later level, what is
-- kept unweighed; and the scores worn afterwards (final).
local function solve(w, grp, units)
    local res = {grp = grp, wear = {}, learn = {}, later = {}, unknown = {}, total = 0}
    local now, later = {}, {}
    for i, c in ipairs(units) do
        local r = weigh(w, grp, c, i)
        if r.fits then
            if c.later then later[#later + 1] = r else now[#now + 1] = r end
        end
    end
    for _, s in ipairs(grp.slots) do
        if grp.base[s] == nil then                             -- what is worn is not weighed yet: everything kept (GEAR-19)
            for _, r in ipairs(now) do res.unknown[#res.unknown + 1] = r.c end
            for _, r in ipairs(later) do res.unknown[#res.unknown + 1] = r.c end
            return res
        end
    end
    local known = {}
    for _, r in ipairs(now) do
        if r.unk then res.unknown[#res.unknown + 1] = r.c else known[#known + 1] = r end
    end
    local pick = assign(grp.slots, grp.base, known, 'use', grp.tie)
    local final = {}
    for _, s in ipairs(grp.slots) do
        local o = pick[s]
        final[s] = o and o.sc or grp.base[s]
        if o then
            res.wear[#res.wear + 1] = {c = o.r.c, slot = s, score = o.sc, base = grp.base[s], paused = grp.paused,
                                       tie = grp.base[s] ~= G.EMPTY and math.abs(o.sc - grp.base[s]) < 1e-9 or nil}
        end
        if final[s] ~= G.EMPTY then res.total = res.total + final[s] end
    end
    res.final = final
    -- GEAR-07: a better weapon of a kind not learned is still a pick
    local blocked = {}
    for _, r in ipairs(known) do if next(r.blk) and not next(r.use) then blocked[#blocked + 1] = r end end
    local lpick = assign(grp.slots, final, blocked, 'blk')
    for _, s in ipairs(grp.slots) do
        local o = lpick[s]
        if o then res.learn[#res.learn + 1] = {c = o.r.c, skill = o.r.skill, slot = s} end
    end
    -- BANK-21: the copies for a later level that beat what will be worn wait in the bank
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

-- What a character holds: {item, count, bound, link, place ('bags'|'bank'|'worn'), bag, slot}.
function G.holdings(key)
    local m = memoOf('hold')
    if m[key] then return m[key] end
    local c = FS.ask('Characters', 'char', key) or {}
    local out = {}
    local function add(cont, place)
        for bag, cc in pairs(type(cont) == 'table' and cont or {}) do
            if type(cc) == 'table' and type(cc.items) == 'table' then
                for slot, e in pairs(cc.items) do
                    if type(e) == 'table' and e.item then
                        out[#out + 1] = {item = tostring(e.item), count = e.count or 1, bound = e.bound, link = e.link,
                                         place = place, bag = bag, slot = slot}
                    end
                end
            end
        end
    end
    add(c.bags, 'bags')
    add(c.bank, 'bank')
    for s = 1, 19 do
        local e = slotOf(c.equipped, s)
        if type(e) == 'table' and e.item then
            out[#out + 1] = {item = tostring(e.item), count = 1, bound = true, link = e.link, place = 'worn', slot = s}
        end
    end
    m[key] = out
    return out
end

local OWN = {bags = true, bank = true}
-- The units (a copy each, two at most an item) of the gear a character holds in its bags and bank.
local function units(w, hold)
    local out = {}
    for _, h in ipairs(hold) do
        if OWN[h.place] then
            local inf = G.info(h.item)
            if G.isGear(h.item, inf) then
                local req = inf.req or 0
                if G.canWear(w.class, math.max(req, w.level), inf, w.skills) then
                    for _ = 1, math.min(h.count or 1, 2) do
                        out[#out + 1] = {item = h.item, info = inf, req = req, link = h.link, h = h, bound = h.bound,
                                         later = req > w.level or G.skillNeed(w.skills, inf) == 'short'}   -- GEAR-05c
                    end
                end
            end
        end
    end
    table.sort(out, function(a, b)
        if a.item ~= b.item then return a.item < b.item end
        if a.h.place ~= b.h.place then return a.h.place < b.h.place end          -- the bags' copy first
        return tostring(a.h.bag) .. ':' .. tostring(a.h.slot) < tostring(b.h.bag) .. ':' .. tostring(b.h.slot)
    end)
    return out
end

local function slotLess(class)
    return function(a, b)
        local wa, wb = G.slotRank(a.slot, class), G.slotRank(b.slot, class)
        if wa ~= wb then return wa < wb end                -- GEAR-17a: a wand first; GEAR-17: then weapons
        if (a.gain or 0) ~= (b.gain or 0) then return (a.gain or 0) > (b.gain or 0) end   -- then the biggest
        if a.slot ~= b.slot then return a.slot < b.slot end
        return a.item < b.item
    end
end
-- The gain of a piece over what it replaces, as a share; math.huge for an empty slot.
local function share(score, base)
    if base == G.EMPTY then return math.huge end
    if base <= 0 then return score > base and math.huge or 0 end
    return (score - base) / base
end

-- GEAR-03, 04, 05, 07, 10, 14..19, BANK-21: a character's own gear decision. {w, worn, wear, learn, later, unknown,
-- keep, groups}; nil while the class is unknown.
function G.decide(key)
    key = key or me()
    local m = memoOf('decide')
    if m[key] ~= nil then return m[key] or nil end
    local w = G.wearer(key)
    if not w then m[key] = false; return nil end
    local d = {w = w, worn = {}, wear = {}, learn = {}, later = {}, unknown = {}, keep = {}, groups = {}}
    for slot = 1, 19 do
        local e = slotOf(w.equipped, slot)
        if e and e.item then d.worn[tostring(e.item)] = (d.worn[tostring(e.item)] or 0) + 1 end
    end
    local list = units(w, G.holdings(key))
    local fixed, hands = groupsOf(w)
    local results = {}
    for _, grp in ipairs(fixed) do results[#results + 1] = solve(w, grp, list) end
    -- the hands: with two forms to choose from, the better form is worn; what neither can weigh yet is kept
    local handRes
    for _, grp in ipairs(hands) do
        local r = solve(w, grp, list)
        if not handRes or r.total > handRes.total + 1e-9 then
            if handRes then for _, c in ipairs(handRes.unknown) do r.unknown[#r.unknown + 1] = c end end
            handRes = r
        else
            for _, c in ipairs(r.unknown) do handRes.unknown[#handRes.unknown + 1] = c end
        end
    end
    if handRes then
        -- GEAR-16a: a form change (a staff over the one-hander worn, or back) gains over what the hands score now, never
        -- "Fills your empty main hand" with a weapon in it
        local now, worn = 0, false
        for _, grp in ipairs(hands) do
            if grp ~= handRes.grp then
                for _, s in ipairs(grp.slots) do
                    local b = grp.base[s]
                    if b and b ~= G.EMPTY then now, worn = now + b, true end
                end
            end
        end
        for _, x in ipairs(handRes.wear) do
            local e = slotOf(w.equipped, x.slot)
            if worn and x.base == G.EMPTY and e and e.item and not isTool(e.item) then x.base = now end
        end
        results[#results + 1] = handRes
    end
    local seen = {}
    local function once(c) if seen[c] then return false end; seen[c] = true; return true end
    local function add(item, n) d.keep[item] = (d.keep[item] or 0) + n end
    for _, r in ipairs(results) do
        d.groups[r.grp.key] = r
        for _, x in ipairs(r.wear) do
            if once(x.c) then
                d.wear[#d.wear + 1] = {item = x.c.item, slot = x.slot, score = x.score, base = x.base,
                                       gain = share(x.score, x.base), paused = x.paused, place = x.c.h.place, h = x.c.h,
                                       tie = x.tie}
                add(x.c.item, 1)
            end
        end
        for _, x in ipairs(r.learn) do
            if once(x.c) then d.learn[#d.learn + 1] = {item = x.c.item, skill = x.skill, slot = x.slot}; add(x.c.item, 1) end
        end
        for _, x in ipairs(r.later) do
            if once(x.c) then
                local short = G.skillNeed(w.skills, x.c.info) == 'short'                      -- GEAR-05c
                d.later[#d.later + 1] = {item = x.c.item, req = x.c.req, prof = short and x.c.info.reqProf or nil,
                                         skill = short and x.c.info.reqSkill or nil}
                add(x.c.item, 1)
            end
        end
        -- GEAR-19: not weighed yet, kept up to the slot's count, never sold on a guess
        local per = {}
        for _, c in ipairs(r.unknown) do
            if (per[c.item] or 0) < #r.grp.slots and once(c) then
                per[c.item] = (per[c.item] or 0) + 1
                d.unknown[#d.unknown + 1] = {item = c.item}
                add(c.item, 1)
            end
        end
    end
    table.sort(d.wear, slotLess(w.class))
    m[key] = d
    return d
end

-- The characters whose gear is planned (OTHER-09: Resting ones are planned for nothing, the one logged in always), on
-- his side.
local function playing()
    local out = {}
    local mine = me()
    local side = (FS.ask('Characters', 'me') or {}).side
    for key, c in pairs(FS.ask('Characters', 'all') or {}) do
        if key == mine or (not c.resting and (not side or not c.side or c.side == side)) then out[#out + 1] = key end
    end
    table.sort(out)
    return out
end

-- MAIL-09 (the gear part): another playing character's spare that beats what this one will wear, never when this one
-- holds one (GEAR-28), never bound (MAIL-08), never to a resting character (MAIL-30); weighed after its own held pieces,
-- so its own upgrades go on first. {{item, from, slot, score, base, gain}}.
function G.remote(key)
    key = key or me()
    local m = memoOf('remote')
    if m[key] then return m[key] end
    m[key] = {}
    local d = G.decide(key)
    if not d or d.w.resting or not d.w.eqKnown then return m[key] end
    local w = d.w
    local mine = {}
    for _, h in ipairs(G.holdings(key)) do local id = FS.game.itemId(h.item); if id then mine[id] = true end end
    local list = {}
    for _, other in ipairs(playing()) do
        local od = other ~= key and G.decide(other)
        if od then
            local free, total = {}, {}
            for _, h in ipairs(G.holdings(other)) do
                if OWN[h.place] then
                    total[h.item] = (total[h.item] or 0) + (h.count or 1)
                    if not h.bound then free[h.item] = (free[h.item] or 0) + (h.count or 1) end
                end
            end
            for _, item in ipairs(keys(free)) do
                local spare = math.min(free[item], total[item] - (od.keep[item] or 0))
                local inf = G.info(item)
                local id = FS.game.itemId(item)
                if spare > 0 and G.isGear(item, inf) and not mine[id] and (inf.req or 0) <= w.level
                        and G.canWear(w.class, w.level, inf, w.skills) and not G.skillNeed(w.skills, inf) then
                    for u = 1, math.min(spare, 2) do
                        list[#list + 1] = {item = item, info = inf, req = inf.req or 0, later = false, owner = other,
                                           h = {place = 'remote', bag = other, slot = u}}
                    end
                end
            end
        end
    end
    if #list == 0 then return m[key] end
    local out = {}
    for _, gk in ipairs(keys(d.groups)) do
        local r = d.groups[gk]
        if r.final and not r.grp.paused then
            local cands = {}
            for i, c in ipairs(list) do
                local x = weigh(w, r.grp, c, i)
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
    table.sort(out, slotLess(w.class))
    m[key] = out
    return out
end

----------------------------------------------------------------------------------------------------------- words
local function pct(gain) return (gain and gain ~= math.huge) and math.floor(gain * 100 + 0.5) or nil end
local function slotWords(slot)
    local name = G.SLOT_NAME[slot] or 'gear'
    if slot == 11 or slot == 12 or slot == 13 or slot == 14 then return 'weaker ' .. name end
    return name
end
function G.upgradeText(x, whose)
    whose = whose or 'your'
    if x.base == G.EMPTY then return 'Fills ' .. whose .. ' empty ' .. (G.SLOT_NAME[x.slot] or 'slot') end
    if x.tie then return 'Upgrade for ' .. whose .. ' ' .. slotWords(x.slot) .. ': more armor' end          -- GEAR-03a
    local p = pct(x.gain)
    return 'Upgrade for ' .. whose .. ' ' .. slotWords(x.slot) .. ((p and p > 0) and (' (+' .. p .. '%)') or '')
end
local function shortName(key) return (FS.ask('Characters', 'char', key) or {}).name or tostring(key):match('^(.-)%-') or key end

------------------------------------------------------------------------------------------------- the items contract
-- What Gear keeps of a character's items (GEAR-01, 03, 07, 19, BANK-21, MAIL-09):
--   an upgrade to put on rides in the bags (taken from the bank), never sold, mailed or destroyed, and Bags gives it the
--   'wear' fate; a weapon waiting for its skill and a piece not weighed yet stay where they are; a piece for a later level
--   waits in the bank; a spare in the bags that another character will wear stays in the bags for the mail (a claim of
--   none in the bags, never banked or sold: Mail sends what this character does not keep).
function G.claims(key)
    key = key or me()
    local m = memoOf('claims')
    if m[key] then return m[key] end
    local out = {}
    m[key] = out
    local d = G.decide(key)
    if not d then return out end
    local n, order = {}, {}
    local function tally(item, rec)
        if not n[item] then n[item] = rec; rec.count = 0; order[#order + 1] = item end
        n[item].count = n[item].count + 1
    end
    for _, x in ipairs(d.wear) do
        tally(x.item, {where = x.paused and 'any' or 'bags', wear = (not x.paused) or nil,
                       why = x.paused and 'Your weapon: back on once the tool is put away (GEAR-03)'
                           or (G.upgradeText(x) .. ': put it on (GEAR-03)')})
    end
    for _, x in ipairs(d.learn) do
        tally(x.item, {where = 'any', why = 'An upgrade once you learn ' .. tostring(x.skill) .. ' (GEAR-07)'})
    end
    for _, x in ipairs(d.later) do
        local words = (x.prof and x.skill) and (x.prof .. ' ' .. x.skill) or ('level ' .. tostring(x.req))
        tally(x.item, {where = 'bank', why = 'For ' .. words .. ': waits in the bank (BANK-21)'})
    end
    for _, x in ipairs(d.unknown) do tally(x.item, {where = 'any', why = 'Not weighed yet: kept until it is (GEAR-19)'}) end
    for _, item in ipairs(order) do
        local r = n[item]
        local never = r.where == 'any' and {'sell', 'destroy'} or {'sell', 'mail', 'destroy'}
        out[#out + 1] = {item = item, count = r.count, where = r.where, never = never, why = r.why, wear = r.wear}
    end
    -- MAIL-09: this character's free spares another one will wear. BANK-22 (11-11): one that waits in the bank comes out
    -- for the mail (a claim of as many in the bags: the Bank row takes them out); once in the bags it is claimed for none
    -- there, so Mail sends it.
    local inBags, inBank = {}, {}
    for _, h in ipairs(G.holdings(key)) do
        if not h.bound and h.place == 'bags' then inBags[h.item] = (inBags[h.item] or 0) + (h.count or 1)
        elseif not h.bound and h.place == 'bank' then inBank[h.item] = (inBank[h.item] or 0) + (h.count or 1) end
    end
    local wants, wantOrder = {}, {}
    for _, other in ipairs(playing()) do
        if other ~= key then
            for _, x in ipairs(G.remote(other)) do
                if x.from == key and not n[x.item] and ((inBags[x.item] or 0) + (inBank[x.item] or 0)) > 0 then
                    local w = wants[x.item]
                    if not w then w = {n = 0, x = x, to = other}; wants[x.item] = w; wantOrder[#wantOrder + 1] = x.item end
                    w.n = w.n + 1
                end
            end
        end
    end
    for _, item in ipairs(wantOrder) do
        local w = wants[item]
        local to = shortName(w.to)
        if (inBags[item] or 0) >= w.n or (inBank[item] or 0) == 0 then
            out[#out + 1] = {item = item, count = 0, where = 'bags', never = {'sell', 'bank', 'destroy'},
                             why = G.upgradeText(w.x, to .. "'s") .. ': mailed to ' .. to .. ' (MAIL-09)'}
        else
            out[#out + 1] = {item = item, count = w.n, where = 'bags', never = {'sell', 'bank', 'destroy'},
                             why = G.upgradeText(w.x, to .. "'s") .. ': out of the bank for the mail to ' .. to .. ' (BANK-22)'}
        end
    end
    -- PROF-11: the parts this character holds for its planned pieces are kept for them, wherever they are
    local parts = {}
    for _, j in ipairs(G.craftJobs(key)) do
        for _, l in ipairs(j.lines or {}) do
            if (l.held or 0) > 0 then
                local e = parts[l.item]
                if not e then
                    e = {item = l.item, count = 0, where = 'any', never = {'sell', 'destroy'},
                         why = 'For ' .. tostring(j.name) .. ' (' .. j.for_ .. '): kept for the gear (PROF-11)'}
                    parts[l.item] = e
                    out[#out + 1] = e
                end
                e.count = e.count + l.held
            end
        end
    end
    return out
end
G:answer('claims', G.claims)

-- MAIL-09: what this character wants another one to mail it: one of each piece another holds that beats what it wears
-- (each names the one holding it: from). OTHER-18c: Mail asks this part in the game ('liveStock'), never the app's.
local function remoteStock(key)
    local out, n, order = {}, {}, {}
    for _, x in ipairs(G.remote(key)) do
        if not n[x.item] then n[x.item] = {x = x, count = 0}; order[#order + 1] = x.item end
        n[x.item].count = n[x.item].count + 1
    end
    for _, item in ipairs(order) do
        local x = n[item].x
        out[#out + 1] = {item = item, bags = n[item].count, bank = 0, get = {'mail'}, urgency = 'soon', from = x.from,
                         why = G.upgradeText(x) .. ': ' .. shortName(x.from) .. ' holds it (MAIL-09)'}
    end
    return out
end
G:answer('liveStock', function(key) return remoteStock(key or me()) end)
G:answer('stock', function(key)
    key = key or me()
    local out = remoteStock(key)
    -- PROF-11, PROF-20 (Tailoring's way): a crafter's parts for its learned pieces. In a city, on the crafter, they ride in
    -- the bags (the bank's taken out; a vendor's bought once Gold paid the whole craft, MONEY-24) with the recipe's tools
    -- from the bank (PROF-52); a part another of ours holds comes by its mail (MAIL-01; a vendor's each buys itself).
    local city = key == me() and FS.ask('Professions', 'inCity') == true
    local parts, porder = {}, {}
    local function add(item, nb, get, why)
        local e = parts[item]
        if not e then e = {item = item, bags = 0, bank = 0, get = get, urgency = 'soon', why = why}; parts[item] = e; porder[#porder + 1] = item end
        e.bags = e.bags + nb
        if get[2] and not e.get[2] then e.get = get end
    end
    for _, j in ipairs(G.craftJobs(key)) do
        if j.learned then
            local paid = (j.pocket or 0) <= 0 or (key == me() and FS.ask('Gold', 'funded', G.craftId(j)) == true)
            local why = 'For ' .. tostring(j.name) .. ': ' .. j.for_ .. ' (PROF-11)'
            for _, l in ipairs(j.lines or {}) do
                if l.how == 'mail' and (l.short or 0) > 0 then add(l.item, l.need, {'mail'}, why)
                elseif city then
                    local nb = (l.held or 0) + ((l.how == 'vendor' and paid) and (l.short or 0) or 0)
                    if nb > 0 then add(l.item, nb, (l.how == 'vendor' and paid) and {'bank', 'vendor'} or {'bank'}, why) end
                end
            end
            if city then
                for _, t in ipairs(j.tools or {}) do
                    if FS.ask('Professions', 'toolWhere', tostring(t), key) == 'bank' and not parts[tostring(t)] then
                        add(tostring(t), 1, {'bank'}, 'A tool for ' .. tostring(j.name) .. ' (PROF-52)')
                    end
                end
            end
        end
    end
    for _, item in ipairs(porder) do out[#out + 1] = parts[item] end
    return out
end)

-- Bags: a piece of gear Gear has judged and nobody keeps (GEAR-01, 18, 21): a spare, free to sell. Nothing about a piece
-- it cannot judge yet (not loaded, the worn gear not read).
G:answer('spare', function(item, key)
    key = key or me()
    item = tostring(item)
    local inf = G.info(item)
    if not G.isGear(item, inf) then return false end
    local d = G.decide(key)
    if not d or not d.w.eqKnown then return false end
    for _, c in ipairs(G.claims(key)) do if c.item == item then return false end end
    return true
end)

-- GEAR-03, GEAR-15, Q-ITEM-21: the slot a held piece goes in, checked again now; nil when it no longer is one to put on.
function G.slotFor(item, key)
    item = tostring(item)
    local d = G.decide(key)
    for _, x in ipairs(d and d.wear or {}) do
        if x.item == item and not x.paused then return x.slot, G.SLOT_NAME[x.slot] end
    end
end
G:answer('slotFor', G.slotFor)
G:answer('wear', function(key) local d = G.decide(key); return d and d.wear or {} end)
G:answer('learn', function(key) local d = G.decide(key); return d and d.learn or {} end)
G:answer('spec', function(key)
    local w = G.wearer(key)
    if not w then return nil end
    return {tree = w.tree, name = w.treeName, picked = w.picked, known = w.specKnown, style = w.style, mode = w.mode}
end)

-- QUEST-08: how much better a quest's reward is than what he wears where it goes, on his weights (an empty slot counts
-- 0); nil when it cannot be told (not gear, not for his class or level, the worn piece not weighed yet).
G:answer('rewardGain', function(link)
    local key = FS.game.itemKey(link)
    local inf = key and G.info(key)
    local w = G.wearer(me())
    if not (inf and inf.equip and w and w.eqKnown and G.isGear(key, inf)) then return nil end
    local slots = G.SLOT_OF[inf.equip]
    if (inf.req or 0) > w.level or not G.canWear(w.class, w.level, inf, w.skills) or G.skillNeed(w.skills, inf) then return nil end
    local best
    for _, slot in ipairs(slots) do
        local v = G.score(w, key, slot, link)
        local e = slotOf(w.equipped, slot)
        local worn = 0
        if e and e.item and not isTool(e.item) then worn = G.score(w, e.item, slot) end
        if v and worn then
            local gain = v - worn
            if not best or gain > best then best = gain end
        end
    end
    return best
end)

-- QUEST-29g (12-04, Thumpwell: "we can skip the class quests entirely if they only offer like a green uncommon item. if its
-- for like a class ability then yes stop everything and do it right then and there. if its a rare item and its fits
-- the spec we are in then sure we should probably do it. but i just ran all over the map for a dumb green weapon"):
-- a class quest's rare piece fits the spec he plays when he can wear it and, on his spec's weights, it beats what he wears
-- there (an empty slot takes it); nil while it cannot be told (the piece not loaded, his gear or spec not read: no weights)
function G.fitsMe(item)
    local key = tostring(item)
    local inf = G.info(key)
    local w = G.wearer(me())
    if not (inf and w and w.eqKnown) then return nil end
    if not (inf.equip and G.isGear(key, inf)) then return false end
    if w.mode ~= 'value' then return nil end
    if not G.canWear(w.class, math.max(w.level, inf.req or 0), inf, w.skills) then return false end
    local told
    for _, slot in ipairs(G.SLOT_OF[inf.equip] or {}) do
        local v = G.score(w, key, slot)
        local e = slotOf(w.equipped, slot)
        local worn = 0
        if e and e.item and not isTool(e.item) then worn = G.score(w, e.item, slot) end
        if v and worn then
            if v > worn then return true end
            told = true
        end
    end
    if told then return false end
    return nil
end
G:answer('fitsMe', G.fitsMe)

-- UI-37 (the item tooltip's "Upgrade for"): each playing character this piece beats what it wears, at its best slot: a
-- piece one of ours holds at any gain (it costs nothing to wear, GEAR-03), any other at the house's minimum upgrade
-- (GEAR-02: armor minUpgrade, weapons weaponMin); an empty slot takes anything. Never above a character's level plus
-- G.AHEAD, never what it cannot wear or still needs a skill for. {{key, slot, slotName, gain (1 = +100%), empty, ahead}},
-- the biggest gain first; nothing for what is not gear or not loaded.
function G.upgradeFor(item, link, held)
    item = tostring(item)
    local inf = G.info(item)
    if not (inf and inf.equip and G.isGear(item, inf)) then return {} end
    if held == nil then                                     -- the tooltip hands in whether one of ours holds it
        held = false
        for key in pairs(FS.ask('Characters', 'all') or {}) do
            if (FS.ask('Characters', 'count', item, nil, key) or 0) > 0 then held = true; break end
        end
    end
    local minGain = (inf.class == 2 and (G:setting('weaponMin') or 25) or (G:setting('minUpgrade') or 50)) / 100
    local out = {}
    for _, key in ipairs(playing()) do
        local w = G.wearer(key)
        local req = inf.req or 0
        if w and w.eqKnown and req <= w.level + G.AHEAD and G.canWear(w.class, math.max(w.level, req), inf, w.skills)
                and not G.skillNeed(w.skills, inf) then
            local best
            for _, slot in ipairs(G.SLOT_OF[inf.equip] or {}) do
                local v = G.score(w, item, slot, link)
                local e = slotOf(w.equipped, slot)
                local base = G.EMPTY
                if e and e.item and not isTool(e.item) then base = G.score(w, e.item, slot) end
                if v and base then
                    local gain = worth(v, base) - 1
                    if not best or gain > best.gain then
                        best = {key = key, slot = slot, slotName = slotWords(slot), gain = gain, empty = base == G.EMPTY or nil,
                                ahead = req > w.level or nil}
                    end
                end
            end
            if best and best.gain > 0 and (held or best.empty or best.gain >= minGain) then out[#out + 1] = best end
        end
    end
    table.sort(out, function(a, b) if a.gain ~= b.gain then return a.gain > b.gain end return a.key < b.key end)
    return out
end
G:answer('upgradeFor', G.upgradeFor)

------------------------------------------------------------------------------------------------------- Put on X
-- GEAR-03, GEAR-04 (11-13: "never vendor any gear upgrades already in my bag, you put a todo to actually equip it"): the
-- first piece to put on that is in the bags is the Quick button's, one a press: weapons first (a wand before them for a
-- wand class), then the biggest gain. Never in a fight (the armor cannot change then). FIGHT-15a (12-12, "probably should
-- wait for ammo"): a bow, crossbow or gun waits while the bags hold none of its ammo and the worn one still shoots.
local function putOnNext()
    local d = G.decide(me())
    if not d then return nil end
    for _, x in ipairs(d.wear) do
        if x.place == 'bags' and not x.paused and x.h
            and not (x.slot == 18 and FS.ask('Hunter', 'waitsForAmmo', x.item)) then return x end
    end
end
function G.refresh()
    local x = putOnNext()
    if x then
        G:need('puton', {words = 'Put on ' .. nameOf(x.item), quick = true, urgency = 'now',
                         why = G.upgradeText(x) .. ' (GEAR-03)', wait = FS.game.inCombat() and 'After the fight' or nil})
    else
        G:drop('puton')
    end
    -- GEAR-12: "Pick your spec" while no spec is known (none picked, no talents spent), once the weights can use one
    local w = G.wearer(me())
    if w and not w.specKnown and w.mode == 'value' and (w.level or 1) >= 10 then
        local names = FS.ask('Gear weights', 'specs', w.class) or {}
        local list = {}
        for i, n in ipairs(names) do list[#list + 1] = i .. ' ' .. n end
        G:need('spec', {words = 'Pick your gear spec in Settings', urgency = 'someday',
                        why = 'Gear is weighed for a spec, read from your talents once you spend some; until then nothing '
                            .. 'is bought (GEAR-09a, GEAR-12). Gear spec: ' .. table.concat(list, ', ')})
    else
        G:drop('spec')
    end
end

G:listen('Director.pressed', function(owner, key)
    if owner ~= 'Gear' then return end
    if tostring(key):find('^learn:') then G.learnPress(key); return end       -- PROF-13
    if key ~= 'puton' then return end
    bump()                                                    -- GEAR-10: weighed again at the moment of acting
    local x = putOnNext()
    if not x then                                             -- 11-30: never a silent press
        FS.game.say('Nothing to put on now: weighed again, it is no upgrade over what you wear (GEAR-10).')
        G.refresh()
        return
    end
    local name = nameOf(x.item)
    local s = FS.game.slotItem(x.h.bag, x.h.slot)
    if not s or s.item ~= x.item or s.locked then
        FS.game.say('Could not put on ' .. name .. ' (it moved).')
        return
    end
    local ok, why = FS.game.equipFromBag(x.h.bag, x.h.slot, x.slot)
    if ok and why == 'bind' then
        -- UI-10 (11-11: "it asks me if i want to bind this item to myself but the ok or cancel window quickly
        -- disappears"; his "yes", 11-29): the press that put it on is his answer to the game's bind box for it, given
        -- here inside his click (Q-ITEM-22); in the gamepad interface style the box stays his (OTHER-14f)
        local answered, no = FS.game.answerBind(x.slot)
        G.noteBind('answer', answered and ('yes, ' .. name) or ('left for him: ' .. tostring(no)))
        if answered then FS.game.say('Put on ' .. name .. ' (' .. (G.SLOT_NAME[x.slot] or 'gear') .. '): it is bound to you now.')
        else FS.game.say(name .. ' binds to you when worn: click Okay on the game\'s box to put it on.') end
    elseif ok then FS.game.say('Put on ' .. name .. ' (' .. (G.SLOT_NAME[x.slot] or 'gear') .. ').')
    else FS.game.say('Could not put on ' .. name .. ' (' .. tostring(why) .. ').') end
    if ok then G:after(G.WORN_CHECK, function() G.checkWorn(x, name) end, 'worn check') end
end)

-- UI-10b (11-30 later: "equipping items now make my spell bars look like this and it doesn't actually equip it"): a
-- moment after a put-on, the piece is looked for in its slot; not there, with no bind box up and a piece still on the
-- cursor, it goes back to its bag (the bars' empty grid goes with it) and a chat line says so, never "bound to you now"
-- for a piece left in hand.
G.WORN_CHECK = 1
function G.checkWorn(x, name)
    local worn = (FS.game.equipped() or {})[x.slot]
    if worn and tostring(worn.item) == tostring(x.item) then G.noteBind('worn', name); return end
    if FS.game.bindBoxUp() then G.noteBind('worn', 'not yet: its box is up'); return end
    if FS.game.cursorHas() then
        FS.game.clearCursor()
        G.noteBind('worn', 'not on: back in its bag from the cursor')
        FS.game.say(name .. ' did not go on: it is back in your bags. Put it on from your bags (the game asks first); '
            .. 'Send debug if this keeps happening.')
    else
        G.noteBind('worn', 'not on')
    end
    G.refresh()
end

-- UI-10a (11-20, Ironforge: "the equipping this item will bind to you button flashed then went away.... and repeated
-- that cycle many times"): the bind box's life (shown, hidden and by what, the pending equip answered or cancelled, each
-- equip call and its caller, a cursor clear or a sort meanwhile) is kept for Send debug: the adapter writes each to the
-- recorder, and the last ones stay here for Gear's debug.
G.BIND_KEEP = 40
G.bindTrace = {}
function G.noteBind(what, detail)
    local t = G.bindTrace
    t[#t + 1] = string.format('%.1f %s %s', FS.game.now(), tostring(what), tostring(detail or ''))
    while #t > G.BIND_KEEP do table.remove(t, 1) end
end

------------------------------------------------------------------------------------------- what a minute is worth
-- Gear's value in minutes (11-28: "gear has a need by value too because killing monsters faster has value"; ours,
-- adjustable): minutes saved = his minutes to the end of the next two levels (Pace's rate and the level bars) x the share
-- of his played time spent fighting (Pace's fights) x gain / (1 + gain), where gain is the piece's weighted score over
-- the weighted score of everything he wears. A piece for a later level counts from the level it is worn at.
function G.fightShare(key)
    key = key or me()
    local s = stateOf(key)
    if key == me() and s then
        local played = FS.ask('Pace', 'played') or 0
        local sum, first = 0, nil
        for _, f in ipairs(s.fights or {}) do
            if f.p >= played - G.SHARE_WINDOW then
                sum = sum + f.d
                if not first or f.p - f.d < first then first = f.p - f.d end
            end
        end
        if first and played - first >= G.SHARE_MIN then return math.min(1, sum / (played - first)), 'measured' end
    end
    -- not enough measured yet: his median fight over his kill-to-kill time in the field (Pace's cycle)
    local rec = FS.ask('Pace', 'record', key)
    local cycle = FS.ask('Pace', 'cycle', key)
    local list = {}
    for _, f in ipairs(rec and rec.fights or {}) do if (f.k or 0) >= 1 and not f.g and f.d then list[#list + 1] = f.d end end
    if cycle and cycle > 0 and #list > 0 then
        table.sort(list)
        return math.min(1, list[math.floor((#list + 1) / 2)] / cycle), 'cycle'
    end
    return nil
end
function G.horizon(key, fromLevel)
    key = key or me()
    local c = FS.ask('Characters', 'char', key) or {}
    local s = stateOf(key)
    local rate = FS.ask('Pace', 'rate', key)
    if rate and rate > 0 and s then s.rate = rate end
    rate = rate or (s and s.rate)
    local L = c.level
    if not (rate and rate > 0 and L) then return nil end
    local xp = 0
    for lvl = L, L + G.HORIZON do
        if lvl >= (fromLevel or L) and lvl < 60 then
            local bar
            if lvl == L then bar = math.max(0, (c.xpMax or 0) - (c.xp or 0))
            else bar = FS.ask('Pace', 'levelXp', lvl) or c.xpMax or 0 end
            xp = xp + bar
        end
    end
    return xp / rate * 60
end
-- What everything worn weighs, for the gain's share.
local function wornTotal(d)
    local t = 0
    for _, r in pairs(d.groups) do
        for _, s in ipairs(r.grp.slots) do
            local b = r.grp.base[s]
            if b and b ~= G.EMPTY and b > 0 then t = t + b end
        end
    end
    return t
end
function G.minutesOf(key, delta, req)
    local d = G.decide(key)
    if not d or not delta or delta <= 0 then return 0 end
    local h = G.horizon(key, math.max(req or 0, d.w.level))
    local f = G.fightShare(key)
    if not (h and f) then return 0 end
    local total = wornTotal(d)
    return h * f * delta / (total + delta)
end

G:listen('Pace.fight', function(rec)
    local s = G:charSaved()
    if not (s and type(rec) == 'table' and rec.d) then return end
    s.fights = s.fights or {}
    s.fights[#s.fights + 1] = {p = math.floor(FS.ask('Pace', 'played') or 0), d = math.floor(rec.d + 0.5)}
    while #s.fights > G.FIGHTS_KEEP do table.remove(s.fights, 1) end
end)

------------------------------------------------------------------------------------------------ gear from the house
-- GEAR-22 (with GEAR-02, 05, 07, 15, 16, 20, 22b, 23, 27, 28, 29; MONEY-17): the house's best piece for each slot of
-- every playing character ("having good gear for your level is very important and it makes the game way more fun",
-- 11-13). A cheap pass over the price feed first (the piece's kind, the buyer's own armor type and weapons, its slots,
-- at most 5 levels under and 2 over him, listed at the newest scans, better than what is worn by item level and
-- quality), a few hundred rows a pause; of each slot's best few items, the rolls best on his weights are kept for this
-- session; the picks are chosen again from them whenever anything they read changes (GEAR-31: nothing saved).
local cands, candTries, passCo, passSig = {}, 0, nil, nil
local passRetry = false
local kinds = {}
local function kindOf(id)
    local k = kinds[id]
    if k ~= nil then return k or nil end
    k = FS.game.itemKind(id)
    if not k then
        local inf = G.infoKnown(id)                                     -- GEAR-22c: nothing loaded for the pass
        k = inf and inf.class and {class = inf.class, sub = inf.sub, equip = inf.equip} or nil
    end
    kinds[id] = k or false
    return k
end
-- Every key the feed lists of an item class (Prices' `keys`, in no order); nothing while Prices is still building its
-- lists (11-29: the pass waits for `Prices.indexed`). Only when Prices does not answer at all is its data read here
-- directly (the one place Gear reads another module's data).
function G.feedKeys(cls)
    local k = FS.ask('Prices', 'keys', cls)
    if type(k) == 'table' then return k end
    if k == false then return nil end
    local d = type(FS.PriceData) == 'table' and FS.PriceData or nil
    local rows = d and d.markets and d.markets[FS.game.market()]
    if not rows then return {} end
    local idx
    for i, f in ipairs(d.fields or {}) do if f == 'cls' then idx = i end end
    local out = {}
    for key, row in pairs(rows) do
        local c = idx and row[idx]
        if c == false or c == nil or c == cls then out[#out + 1] = key end
    end
    table.sort(out)
    return out
end

-- A buyer as the pass sees it: the decision, and what it wears in each slot by GEAR-13's measure (an empty slot or a
-- tool: nothing; a piece not loaded yet: unknown, and the slot is skipped).
local function buyerOf(key)
    local d = G.decide(key)
    if not d then return nil end
    local w = d.w
    if w.resting or not w.specKnown or not w.eqKnown then return nil end
    local worn = {}
    for slot = 1, 19 do
        local e = slotOf(w.equipped, slot)
        if not e or not e.item then worn[slot] = G.EMPTY
        else
            local inf = G.info(e.item)
            if inf then worn[slot] = G.isGear(e.item, inf) and G.cheap(inf) or G.EMPTY end
        end
    end
    return {key = key, d = d, w = w, worn = worn, fits = {}, buckets = {}}
end
-- The slots a piece fits for this wearer: its chosen groups only (the hands of its style, GEAR-15, 16): {{gk, s, n}}. A
-- group held back by a tool in the hands takes nothing.
function G.fitGroups(d, inf)
    local out = {}
    for _, gk in ipairs(keys(d.groups)) do
        local r = d.groups[gk]
        if not r.grp.paused then
            for _, s in ipairs(r.grp.slots) do
                if r.grp.fit(inf, s) then out[#out + 1] = {gk = gk, s = s, n = #r.grp.slots} end
            end
        end
    end
    return out
end
function G.slotKey(gk, s) return gk:find('^hands') and ('hand' .. s) or gk end
local function wornAt(b, f)
    if f.n == 2 and not f.gk:find('^hands') then                    -- a ring or trinket: the weaker of its two
        local lo
        for _, s in ipairs(b.d.groups[f.gk].grp.slots) do
            local v = b.worn[s]
            if v == nil then return nil end
            if not lo or v < lo then lo = v end
        end
        return lo
    end
    return b.worn[f.s]
end
local function look(key, p, buyers)
    if type(p) ~= 'table' or (p.qty or 0) <= 0 then return end
    if p.cls and p.cls ~= 2 and p.cls ~= 4 then return end
    local id = FS.game.itemId(key)
    local k = id and kindOf(id)
    if not k or (k.class ~= 2 and k.class ~= 4) then return end
    local lvl0, ilvl, q = p.lvl, p.ilvl, p.q
    if not (lvl0 and ilvl and q) then
        local inf = G.infoKnown(id)                                     -- GEAR-22c: nothing loaded for the pass
        if not inf then return end
        lvl0, ilvl, q = lvl0 or inf.req or 0, ilvl or inf.ilvl or 0, q or inf.quality
    end
    if (q or 0) < 1 then return end                                   -- white or better
    local inf = {class = k.class, sub = k.sub, equip = k.equip, ilvl = ilvl, quality = q, req = lvl0}
    if not G.isGear(key, inf) then return end
    local cheapV = G.cheap(inf)
    local fk = tostring(k.class) .. ':' .. tostring(k.equip) .. ':' .. tostring(k.sub)
    for _, b in ipairs(buyers) do
        local lvl = b.w.level
        if lvl0 >= lvl - G.OUTGROWN and lvl0 <= lvl + G.AHEAD and G.ownType(b.w.class, math.max(lvl0, lvl), inf) then
            local fits = b.fits[fk]
            if not fits then fits = G.fitGroups(b.d, inf); b.fits[fk] = fits end
            for _, f in ipairs(fits) do
                local worn = wornAt(b, f)
                if worn ~= nil and (worn == G.EMPTY or cheapV > worn) and not blockOf(b.w, inf, f.s) then
                    local bk = G.slotKey(f.gk, f.s) .. (lvl0 > lvl and '|ahead' or '|now')
                    local bucket = b.buckets[bk] or {}
                    b.buckets[bk] = bucket
                    local e = bucket[id]
                    if not e then e = {id = id, cheap = cheapV, req = lvl0, price = math.huge, keys = {}, info = inf, slot = f.s}; bucket[id] = e end
                    if not e.keys[key] then
                        e.keys[key] = p.last or math.huge
                        if (p.last or math.huge) < e.price then e.price = p.last end
                    end
                end
            end
        end
    end
end
-- A bucket's candidates: the best few items (now: by the measure; ahead: the nearest levels), then of all their rolls
-- the best on his weights, the cheaper first. Returns the keys, and whether any roll was not loaded.
local function choose(b, bk, bucket)
    local ahead = bk:find('|ahead$') ~= nil
    local items = {}
    for _, e in pairs(bucket) do items[#items + 1] = e end
    table.sort(items, function(x, y)
        if ahead and x.req ~= y.req then return x.req < y.req end
        if x.cheap ~= y.cheap then return x.cheap > y.cheap end
        if x.price ~= y.price then return x.price < y.price end
        return x.id < y.id
    end)
    local rolls, missing = {}, false
    for i = 1, math.min(#items, G.CAND_ITEMS) do
        local e = items[i]
        for key, price in pairs(e.keys) do
            local v = G.score(b.w, key, e.slot)
            if v == nil then missing = true; v = 0 end
            rolls[#rolls + 1] = {key = key, req = e.req, v = e.cheap + v, price = price}
        end
    end
    table.sort(rolls, function(x, y)
        if ahead and x.req ~= y.req then return x.req < y.req end
        if x.v ~= y.v then return x.v > y.v end
        if x.price ~= y.price then return x.price < y.price end
        return x.key < y.key
    end)
    local out = {}
    for i = 1, math.min(#rolls, ahead and G.CAND_AHEAD or G.CAND_NOW) do out[#out + 1] = rolls[i].key end
    return out, missing
end
function G.candPass()
    local buyers = {}
    for _, key in ipairs(playing()) do
        local b = buyerOf(key)
        if b then buyers[#buyers + 1] = b end
    end
    if #buyers == 0 then return end
    local n, newest = 0, 0
    local rowKeys, rowAt = {}, {}                       -- 11-29: two plain values a key, no price table made
    for _, cls in ipairs({2, 4}) do
        local list = G.feedKeys(cls)
        if not list then                                -- Prices is building its lists: Prices.indexed starts it again
            G.passWaiting = true
            passSig = nil
            return
        end
        for _, key in ipairs(list) do
            n = n + 1
            if n % G.CAND_ROWS == 0 then coroutine.yield() end
            local qty, at = FS.ask('Prices', 'fields', key, nil, 'qty', 'at')
            if (tonumber(qty) or 0) > 0 then
                rowKeys[#rowKeys + 1] = key
                rowAt[#rowKeys] = at or false
                if (at or 0) > newest then newest = at end
            end
        end
    end
    local since = newest - G.CAND_FRESH
    for i, key in ipairs(rowKeys) do
        if i % G.CAND_ROWS == 0 then coroutine.yield() end
        local at = rowAt[i]
        if not at or at >= since then look(key, FS.ask('Prices', 'price', key), buyers) end
    end
    G.lastBuyers = buyers
    G.choosePass(buyers)
end
-- Each buyer's candidates from its buckets (the cheap part). 11-29 (his stutter: the whole feed was walked again up to 5
-- times after every change while rolls loaded): rolls the client had to load are chosen again a few seconds later, a few
-- times, from the buckets already found (Q-ITEM-02); the feed is walked again only when what the pass reads changes.
function G.choosePass(buyers)
    local missing = false
    for _, b in ipairs(buyers) do
        local list, setKeys = {}, {}
        for _, bk in ipairs(keys(b.buckets)) do
            coroutine.yield()
            local got, miss = choose(b, bk, b.buckets[bk])
            if miss then missing = true end
            for _, key in ipairs(got) do if not setKeys[key] then setKeys[key] = true; list[#list + 1] = key end end
        end
        cands[b.key] = list
    end
    if missing and candTries < G.TRIES then
        candTries = candTries + 1
        G:after(G.RETRY, function() G.startPass(true) end, 'house gear again')
    elseif not missing then
        candTries = 0
    end
end
-- What the pass depends on: the feed, and each buyer's class, level, spec, worn gear and weapon skills.
local function passSignature()
    local parts = {tostring(FS.ask('Prices', 'stamp'))}
    for _, key in ipairs(playing()) do
        local w = G.wearer(key)
        if w then
            parts[#parts + 1] = key .. ':' .. w.level .. ':' .. tostring(w.treeName) .. ':' .. tostring(w.specKnown)
            for slot = 1, 19 do
                local e = slotOf(w.equipped, slot)
                if e and e.item then parts[#parts + 1] = slot .. '=' .. tostring(e.item) end
            end
            parts[#parts + 1] = table.concat(keys(w.prof or {}), ',')
        end
    end
    return table.concat(parts, '|')
end
function G.startPass(rechoose)
    if not G:setting('house') then return end
    if passCo then return end
    local body
    passRetry = rechoose and G.lastBuyers and true or false
    if rechoose and G.lastBuyers then
        body = function() G.choosePass(G.lastBuyers) end       -- a retry: the buckets found, chosen again
    else
        -- 11-29: gear is bought at the house, in a town: the feed is walked there (and on entering one), not in the field
        if FS.ask('Travel', 'inTown') == false then G.passDeferred = true; return end
        local sig = passSignature()
        if sig == passSig then return end
        passSig = sig
        G.passDeferred = nil
        body = G.candPass
    end
    G.passWaiting = nil
    passCo = coroutine.create(body)
    G:task(function()
        if not passCo then return nil end
        local t0 = FS.game.ms()
        repeat
            local ok, err = coroutine.resume(passCo)
            if not ok then
                passCo = nil
                G.passError = tostring(err)
                return nil
            end
            if coroutine.status(passCo) == 'dead' then
                passCo = nil
                if G.passWaiting then return nil end    -- nothing chosen yet: nothing to weigh again
                -- GEAR-22c (11-30: each of the 5 retries made the crafted gear and the gold plan again, 130-300 ms a time
                -- in his game): the same candidates as before change nothing
                local cs = {}
                for _, ck in ipairs(keys(cands)) do cs[#cs + 1] = ck .. '=' .. table.concat(cands[ck], ',') end
                cs = table.concat(cs, ';')
                local same = cs == G.candsSig
                G.candsSig = cs
                if same and passRetry then return nil end
                bump()
                G.refresh()
                G.startCraft(true)                      -- GEAR-25: the crafts set against the new picks
                return nil
            end
        until FS.game.ms() - t0 >= G.PASS_MS
        return true
    end, {label = 'house gear'})
end

-- GEAR-28a (12-05, Brightwell's Stormwind visit: a Lesser Magic Wand bought as cheaper than making it, then a Shadow
-- Wand for the same slot 20 seconds later, and two waist cords the same way: "you just had me buy 2 wands"): the gear on
-- its way to a character, a copy each (two at most an item): a house buy still in the mail (Bought, not a flip), a piece
-- one of ours mailed (Mail, Job board). {{item, gear}}; gear is true for a house buy Gear made.
local function onTheWay(key)
    local out = {}
    local function add(item, n, gear)
        for _ = 1, math.min(tonumber(n) or 1, 2) do out[#out + 1] = {item = tostring(item), gear = gear} end
    end
    if key == me() then
        for _, e in ipairs(FS.ask('Bought', 'onTheWay') or {}) do
            if e.item and (e.count or 0) > 0 and not e.flip then add(e.item, e.count, e.by == 'Gear') end
        end
    end
    for _, src in ipairs({'Mail', 'Job board'}) do
        for _, e in ipairs(FS.ask(src, 'transit', key) or {}) do if e.item then add(e.item, e.count, false) end end
    end
    return out
end

-- GEAR-28, GEAR-29: the slots a wearer may not buy for, and whether anything it holds is not loaded yet (then nothing is
-- bought: decide nothing about an unloaded item, Q-ITEM-02).
local function covered(key, d)
    local cov = {}
    local w = d.w
    for _, x in ipairs(d.wear) do cov[x.slot] = true end           -- GEAR-28: a held piece covers its slot
    for _, x in ipairs(d.learn) do cov[x.slot] = true end
    for _, x in ipairs(G.remote(key)) do cov[x.slot] = true end    -- and one another character mails it
    local counted = {}
    local function cover(item)
        local inf = G.info(item)
        if not inf then return end
        counted[item] = (counted[item] or 0) + 1
        for _, f in ipairs(G.fitGroups(d, inf)) do
            if not cov[f.s] then cov[f.s] = true; return end
        end
    end
    for _, x in ipairs(d.later) do cover(x.item) end
    for _, x in ipairs(d.unknown) do cover(x.item) end
    local unloaded = false
    -- GEAR-28a: a piece on its way covers its slot as one held does, whatever its level (GEAR-29's rest may be over)
    for _, e in ipairs(onTheWay(key)) do
        local inf = G.info(e.item)
        if not inf then
            if e.gear then unloaded = true end
        elseif G.isGear(e.item, inf) then
            cover(e.item)
        end
    end
    local later = {}
    for _, h in ipairs(G.holdings(key)) do
        if OWN[h.place] then
            local inf = G.info(h.item)
            if not inf then unloaded = true
            elseif G.isGear(h.item, inf) and ((inf.req or 0) > w.level or G.skillNeed(w.skills, inf) == 'short')
                    and G.canWear(w.class, math.max(inf.req or 0, w.level), inf, w.skills) then
                later[h.item] = (later[h.item] or 0) + (h.count or 1)
            end
        end
    end
    for _, item in ipairs(keys(later)) do
        for _ = 1, math.min(later[item], 2) - (counted[item] or 0) do cover(item) end
    end
    -- GEAR-29 (11-15: "kept appearing on her todo after she bought 1. so now she has multiples"): a slot bought for rests
    -- until the wearer is 2 levels past that piece's level, worn, held, sold or lost since
    local s = stateOf(key)
    for _, b in pairs(s and s.bought or {}) do
        if type(b) == 'table' and w.level < (tonumber(b.req) or 0) + G.REST then
            for _, sl in ipairs(b.slots or {}) do cov[tonumber(sl) or sl] = true end
        end
    end
    return cov, unloaded
end
local function outgrownSlot(w, s)
    local e = slotOf(w.equipped, s)
    local inf = e and e.item and G.info(e.item)
    return inf ~= nil and (inf.req or 0) <= w.level - G.OUTGROWN
end
-- What one costs: the house's own check within the hour (AH-30), else the cheapest its last scan saw (a guess: Buying
-- checks it at the house before any buy). nil when none is listed.
-- OTHER-11af: the crafted gear pass's prices, looked up in its own slices before the picks read them ({co, p})
local passPrices = nil
local function priceOf(item)
    local pp = passPrices
    if pp and pp.co == coroutine.running() then
        local e = pp.p[item]
        if e then return e[1], e[2] end
        if e == false then return nil end
    end
    local c = FS.ask('House checks', 'check', item, G.LIVE)
    if type(c) == 'table' and c.low then return c.low, false end
    local p = FS.ask('Prices', 'price', item)
    if p and (p.qty or 0) > 0 and (p.last or 0) > 0 then return p.last, true end
    return nil
end
local function houseCands(key) return cands[key] or {} end
-- Of the pieces a slot could take, the best, then of those within 95% of it the cheapest (GEAR-22). Ahead, only the
-- nearest level the house has an upgrade for (GEAR-23: a piece far ahead would hold its slot for every level between).
local function best(list, skipId)
    local ok = {}
    for _, c in ipairs(list) do if not (skipId and c.id == skipId) then ok[#ok + 1] = c end end
    if #ok == 0 then return nil end
    local near
    for _, c in ipairs(ok) do if c.tier == 'ahead' and (not near or c.req < near) then near = c.req end end
    local pool, top = {}, nil
    for _, c in ipairs(ok) do if c.tier ~= 'ahead' or c.req == near then pool[#pool + 1] = c end end
    for _, c in ipairs(pool) do if not top or c.score > top then top = c.score end end
    local out
    for _, c in ipairs(pool) do
        if c.score >= top * G.ALMOST - 1e-9 then
            if not out or c.price < out.price or (c.price == out.price and (c.score > out.score
                    or (c.score == out.score and c.item < out.item))) then out = c end
        end
    end
    return out
end

-- The house's best piece for each slot of one wearer: {[slotKey] = pick}, pick = {key, slotKey, slot, item, id, score,
-- base, gain, price, guess, limit, req, tier ('gear' now, 'ahead' for a later level), weapon, wand, empty, unique}.
function G.picks(key)
    key = key or me()
    local m = memoOf('picks')
    if m[key] then return m[key] end
    m[key] = {}
    local d = G.decide(key)
    if not d then return m[key] end
    local w = d.w
    if w.resting or not w.specKnown or not w.eqKnown then return m[key] end     -- GEAR-09a: no spec, no buys
    local list = cands[key]
    if not list or #list == 0 then return m[key] end
    local cov, unloaded = covered(key, d)
    if unloaded then return m[key] end
    local minArmor, minWeapon = G:setting('minUpgrade') or 50, G:setting('weaponMin') or 25
    local holds = {}
    for _, h in ipairs(G.holdings(key)) do
        local id = FS.game.itemId(h.item)
        if id then holds[id] = (holds[id] or 0) + (h.count or 1) end
    end
    local spare = key == me() and (FS.ask('Gold', 'spendable') or 0) or (w.money or 0)
    -- a group of two slots that is not the hands (rings, trinkets) buys for its weaker slot only, one at a time
    local target = {}
    for _, gk in ipairs(keys(d.groups)) do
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
    -- OTHER-11x: what is on its way or was just bought, read once for the pass (two asks for each piece, ~290 pieces)
    local away = FS.ask('Bought', 'awaySet') or {}
    for _, item in ipairs(list) do
        local inf = G.info(item)
        local id = FS.game.itemId(item)
        local req = inf and (inf.req or 0)
        local onWay = away[tostring(item)] == true
        if inf and id and G.isGear(item, inf) and req >= w.level - G.OUTGROWN and req <= w.level + G.AHEAD
                and G.ownType(w.class, math.max(req, w.level), inf, w.skills) and not G.skillNeed(w.skills, inf)
                and not onWay then
            local weapon = inf.class == 2
            local ahead = req > w.level
            local old = false
            if not weapon then
                for _, f in ipairs(G.fitGroups(d, inf)) do if outgrownSlot(w, f.s) then old = true end end
            end
            local pieceCap = math.floor(spare * G.PIECE_SHARE)
            local cap = math.floor(spare * (weapon and G.WEAPON_SHARE or (old and G.OLD_SHARE or G.PIECE_SHARE)))
            local price, guess = priceOf(item)
            -- GEAR-27: a dual wielder's one-hander may be held once for the other hand; a unique one never twice
            local twice = w.dual and ONE_HAND_OFF[inf.equip or ''] and not inf.unique
            if price and price <= cap and (holds[id] or 0) <= (twice and 1 or 0) then
                for _, f in ipairs(G.fitGroups(d, inf)) do
                    local r = d.groups[f.gk]
                    local s = f.s
                    local base = r.final and r.final[s]
                    -- GEAR-22b: an outgrown slot's half, else a quarter (an empty slot stays a quarter)
                    local shareOk = weapon or not old or outgrownSlot(w, s) or price <= pieceCap
                    if base ~= nil and shareOk and not cov[s] and (target[f.gk] == nil or target[f.gk] == s)
                            and not needsDualWield(w, inf, s) then
                        local sc = G.score(w, item, s)                         -- never on a guess (GEAR-19)
                        local gain
                        if sc and base == G.EMPTY then gain = math.huge          -- GEAR-02: anything fills it
                        elseif sc and base <= 0 then gain = sc > base and math.huge or nil
                        elseif sc then gain = (sc - base) / base end
                        local need = weapon and math.min(minArmor, minWeapon) or minArmor     -- GEAR-02a: weapons 25%
                        if gain and (gain == math.huge or gain * 100 >= need - 1e-9) then
                            local sk = G.slotKey(f.gk, s)
                            if not bySlot[sk] then bySlot[sk] = {}; order[#order + 1] = sk end
                            table.insert(bySlot[sk], {key = key, slotKey = sk, slot = s, item = item, id = id, score = sc,
                                base = base, gain = gain, price = price, guess = guess, limit = cap, req = req,
                                tier = ahead and 'ahead' or 'gear', weapon = weapon or nil,
                                wand = G.isWandSlot(s, w.class) or nil, empty = base == G.EMPTY or nil,
                                unique = inf.unique or nil})
                        end
                    end
                end
            end
        end
    end
    -- GEAR-23: gear for his level first; a later level's only for a slot with no upgrade at this one
    local out = {}
    table.sort(order)
    for _, sk in ipairs(order) do
        local now, later = {}, {}
        for _, c in ipairs(bySlot[sk]) do if c.tier == 'gear' then now[#now + 1] = c else later[#later + 1] = c end end
        out[sk] = best(#now > 0 and now or later)
    end
    -- GEAR-27: one piece best for both hands is bought twice, unless it is unique: then the off hand takes its next best
    local mh, oh = out.hand16, out.hand17
    if mh and oh and mh.id == oh.id and mh.unique then
        local now, later = {}, {}
        for _, c in ipairs(bySlot.hand17) do if c.tier == 'gear' then now[#now + 1] = c else later[#later + 1] = c end end
        out.hand17 = best(#now > 0 and now or later, mh.id)
    end
    m[key] = out
    return out
end

-- GEAR-33: what a buy is for: "Buy X to wear (+N%, slot)", and when it is worn.
local function buyWords(b)
    local name = nameOf(b.item)
    local slot = b.count > 1 and 'both hands' or (G.SLOT_NAME[b.slot] or 'gear')
    local p = pct(b.gain)
    local size = b.empty and ('empty ' .. slot) or (p and ('+' .. p .. '%, ' .. slot)) or ('new, ' .. slot)
    local when = b.tier == 'ahead' and (' at ' .. b.req) or ''
    local words = string.format('Buy %s%s to wear%s (%s)', b.count > 1 and (b.count .. ' ') or '', name, when, size)
    local over = b.empty and ('fills your empty ' .. slot) or (p and string.format('+%d%% over your %s', p, slot))
        or ('better than nothing on your ' .. slot)
    local why
    if b.tier == 'ahead' then
        why = string.format('Getting ahead, for level %d: %s (GEAR-23)', b.req, over)
    else
        why = string.format('Gear for your level: %s, the best the house lists for it or the cheapest close to it (GEAR-22)', over)
    end
    return words, why
end

-- GEAR-22 for Buying: {{item, count, maxUnit, minutes, why, urgency, words, slot, slots, gain, req, weapon, wand, price}},
-- in the order the gold goes (a wand first, GEAR-17a; then weapons, then empty slots, then the most gained per gold). A
-- dual wielder's one-hander best for both hands is one buy of two (GEAR-27). maxUnit is the piece's share of his spare
-- gold (a quarter, a weapon or an outgrown slot half); Buying caps it at AH-43's 15% over the normal price, checks the
-- house first, and asks Gold with these minutes (its own `spend`), so the gold goes by value.
function G.houseBuys(key)
    key = key or me()
    local m = memoOf('buys')
    if m[key] then return m[key] end
    local picks = G.picks(key)
    local cp = G.craftPlan()
    local drop = cp.drop[key] or {}                 -- GEAR-25, 26: a slot one of our crafters fills is not bought
    local list, byItem = {}, {}
    for _, sk in ipairs(keys(picks)) do
        local p = picks[sk]
        local same = byItem[p.item]
        if drop[sk] then                                                       -- the craft won it
        elseif same and G.HANDS_SLOT[same.slots[1]] and G.HANDS_SLOT[p.slot] and not p.unique then
            same.count = same.count + 1
            same.slots[#same.slots + 1] = p.slot
            same.delta = same.delta + ((p.base == G.EMPTY or p.base <= 0) and p.score or (p.score - p.base))
            if p.gain < same.gain then same.gain = p.gain end
            same.empty = (same.empty and p.empty) or nil
        elseif not same then
            local b = copy(p)
            b.count, b.slots = 1, {p.slot}
            b.delta = (p.base == G.EMPTY or p.base <= 0) and p.score or (p.score - p.base)
            byItem[p.item] = b
            list[#list + 1] = b
        end
    end
    -- PROF-21: a crafted piece the house sells for less than its parts and fee is bought instead, at most that
    for _, j in ipairs(cp.buys[key] or {}) do
        if not byItem[j.item] then
            local b = {item = j.item, count = 1, slot = j.slot, slots = {j.slot}, delta = j.delta, gain = j.gain, empty = j.empty,
                       req = j.req, weapon = j.weapon, wand = j.wand, price = j.price, guess = j.guess, limit = j.maxUnit,
                       tier = 'gear', craftWhy = j.why}
            byItem[j.item] = b
            list[#list + 1] = b
        end
    end
    local function perGold(b) return b.delta / math.max(1, b.price * b.count) end
    table.sort(list, function(a, b)
        if (a.wand and 1 or 2) ~= (b.wand and 1 or 2) then return a.wand ~= nil end      -- GEAR-17a: a wand first
        if (a.weapon and 1 or 2) ~= (b.weapon and 1 or 2) then return a.weapon ~= nil end
        if (a.empty and 1 or 2) ~= (b.empty and 1 or 2) then return a.empty ~= nil end
        local ga, gb = perGold(a), perGold(b)
        if ga ~= gb then return ga > gb end
        return a.item < b.item
    end)
    local out = {}
    for i, b in ipairs(list) do
        local words, why = buyWords(b)
        out[i] = {item = b.item, count = b.count, maxUnit = b.limit, minutes = G.minutesOf(key, b.delta, b.req),
                  why = b.craftWhy or why, urgency = b.tier == 'ahead' and 'someday' or 'soon', words = words, slot = b.slot,
                  slots = b.slots, gain = b.gain ~= math.huge and b.gain or nil, empty = b.empty, req = b.req,
                  weapon = b.weapon, wand = b.wand, price = b.price, guess = b.guess, rank = i}
    end
    -- MONEY-24: the house parts of this crafter's gear crafts, once Gold paid the whole craft (paid already: funds)
    if key == me() then
        local parts = {}
        for _, j in ipairs(G.craftJobs(key)) do
            if j.learned and (j.pocket or 0) > 0 and FS.ask('Gold', 'funded', G.craftId(j)) then
                for _, l in ipairs(j.lines) do
                    if l.how == 'house' and (l.short or 0) > 0 then
                        local e = parts[l.item]
                        if e then e.count = e.count + l.short
                        else
                            e = {item = l.item, count = l.short, maxUnit = FS.ask('Buying', 'limit', l.item, true) or l.unit,
                                 part = true, funds = true, urgency = 'soon',
                                 why = 'A part for ' .. tostring(j.name) .. ': ' .. j.for_ .. ' (PROF-11)'}
                            parts[l.item] = e
                            out[#out + 1] = e
                        end
                    end
                end
            end
        end
    end
    m[key] = out
    return out
end
G:answer('houseBuys', G.houseBuys)
G:answer('picks', G.picks)
G:answer('candidates', function(key) return cands[key or me()] end)
G:answer('minutes', function(delta, req, key) return G.minutesOf(key or me(), delta, req) end)

---------------------------------------------------------------------------------------------------- crafted gear
-- GEAR-24..26, GEAR-30, PROF-11..13, PROF-21, AH-55 (ArthasForever2's Rules/Prof.lua P.gearPlan; 11-07: "my paladin
-- needs items to wear like immediately... before craft to level"; 11-13: "look first if i can craft items for way cheaper
-- first ... or if its cheaper to just buy at the auction"; "and yes buy for slots my crafter can't cover absolutely").
-- What every playing crafter's recipes make (learned, or PROF-13: one a trainer of its side teaches its profession's
-- leveler now) is weighed for every playing wearer against what it will wear (its held upgrades on, GEAR-03): a piece of
-- its own armor type at or under its level (no level cutoff below, GEAR-20a) that clears the minimum upgrade (GEAR-02,
-- 02a) is a pick. GEAR-30: the best piece a wearer and slot, whoever makes it (the cheaper on a tie). GEAR-25: against
-- the house's pick for that slot, the craft wins when about as good (within 10%) and no dearer, or better; otherwise the
-- house's piece, and the craft leaves the plan. GEAR-26: the house's pick for a slot a craft wins is dropped. PROF-21: a
-- craft whose own piece the house sells for less than its parts and fee is bought instead, at most that; made again once
-- the house asks more or had none this visit (AH-55). GEAR-28: a piece the wearer holds or has on its way, or a spare any
-- of ours holds (MAIL-09 mails it), is never made. A crafted piece for another character is a Job board job on the
-- crafter (PROF-23's way) and mailed once made (MAIL-09; BANK-22 takes it from the bank). PROF-11: the parts of the
-- planned pieces are kept from the skill routes (Craft routes and Crafting Mode read `keptAll` / `kept`). MONEY-02c,
-- PROF-04d: nothing is made while the 150 push runs. Worked out in slices of 3 ms a frame, a second after what it reads
-- changed (the house pass's way); the asks read the last plan.
G.ALIKE = 0.90                -- GEAR-25: a crafted piece within 10% is about as good (ours)
G.CRAFT_SETTLE = 1            -- changes within a second are one pass (ours, as Craft routes')
local NO_PLAN = {crafts = {}, jobs = {}, learn = {}, waiting = {}, buys = {}, drop = {}, kept = {}, gearAt = {}, list = {},
                 all = {}}
local craftLast, craftCo, craftQueued, craftAgain = nil, nil, false, false
local craftSlice
local craftSigs = {}

local function craftTick()
    if craftSlice and coroutine.running() and FS.game.ms() - craftSlice >= G.PASS_MS then coroutine.yield() end
end
local function idKey(item) local id = FS.game.itemId(item); return id and tostring(id) or tostring(item) end
local function lower(s) return tostring(s or ''):lower() end
function G.craftPlan() return craftLast or NO_PLAN end
-- The Gold id of a craft's parts (MONEY-24: one ask a whole craft).
function G.craftId(j) return 'gear:craft:' .. tostring(j.item) .. ':' .. tostring(j.wearer) .. ':' .. tostring(j.slotKey) end
function G.learnId(j) return 'gear:learn:' .. tostring(j.prof) .. ':' .. tostring(j.name) end
-- A crafter's planned pieces, learned or to learn (none while the push runs).
function G.craftJobs(c)
    local p = G.craftPlan()
    return p.all[c or me()] or {}
end

-- MONEY-02c (11-21: "pause their crafting and send gold"; 11-29: in Crafting Mode every resource goes to the push), PROF-04d:
-- while Crafting Mode runs a legacy push no gear is made for anyone, as Tailoring's bags and crafts to sell wait; it
-- resumes when the mode ends. Its reason, or nothing.
function G.craftPaused()
    local cr = FS.ask('Crafting', 'crafter')
    if cr then return 'the legacy push: ' .. shortName(cr) .. "'s crafts come first (MONEY-02c)" end
    return nil
end

-- PROF-13, PROF-12: a recipe of Forever's list a trainer teaches the profession's leveler: its lesson, and the skill it
-- is learned at; nothing when no trainer of his side teaches it at his level.
local function lessonOf(lessons, r, level)
    local L = lessons.byItem[tostring(r.id)] or lessons.byName[lower(r.name)]
    if not (L and L.category ~= 'used' and #(L.npcs or {}) > 0 and (L.level or 0) <= level) then return nil end
    local base = r.orange or L.skill
    if not base then return nil end
    -- DATA-13b: the trainers that teach it to him (a trainer's own read wins; one that refused it is passed), from the
    -- skill the first of them asks
    local npcs, at = FS.ask('Craft routes', 'teachersOf', L, base)
    if not npcs then return L, base end
    if #npcs == 0 then return nil end
    local T = {}
    for k, v in pairs(L) do T[k] = v end
    T.npcs = npcs
    return T, at
end

-- A crafter's recipes that make gear: the learned ones of its windows' books (reagents and tools as the window read
-- them), and PROF-13: those a trainer teaches its profession's leveler now (the skill reached; parts from Forever's
-- recipe list). PROF-12: those it reaches by leveling go to `future`. Each: {crafter, prof, spell, name, item, info,
-- learned, fee, lesson, parts = {{item, count}}, tools}.
local function recipesOf(c, level, out, future)
    local books = FS.ask('Professions', 'books', c) or {}
    for _, prof in ipairs(keys(books)) do
        local book = books[prof]
        if type(book) == 'table' then
            local inBook = {}
            for spell, e in pairs(book) do
                if type(spell) == 'number' and type(e) == 'table' then
                    craftTick()
                    if e.name then inBook[lower(e.name)] = e end
                    if e.item then inBook['#' .. idKey(e.item)] = e end
                    if e.learned and e.item and type(e.reagents) == 'table' and #e.reagents > 0 then
                        local item = idKey(e.item)
                        local inf = G.info(item)
                        if inf and G.isGear(item, inf) then
                            local parts = {}
                            for _, g in ipairs(e.reagents) do
                                parts[#parts + 1] = {item = idKey(g.item or g[1]), count = tonumber(g.count or g[2]) or 1}
                            end
                            out[#out + 1] = {crafter = c, prof = prof, spell = spell, name = e.name, item = item, info = inf,
                                             learned = true, fee = 0, parts = parts, tools = e.tools}
                        end
                    end
                end
            end
            if FS.ask('Craft routes', 'levels', c, prof) then
                local skill = FS.ask('Professions', 'skill', prof, c) or 0
                local lessons = FS.ask('Craft routes', 'lessons', prof, c) or {byName = {}, byItem = {}}
                for _, r in ipairs(FS.ask('Craft routes', 'recipes', prof) or {}) do
                    craftTick()
                    if r.kind == 'item' and r.id then
                        local item = tostring(r.id)
                        local e = inBook['#' .. item] or inBook[lower(r.name)]
                        local L, at = nil, nil
                        if not (e and e.learned) then L, at = lessonOf(lessons, r, level) end
                        if L then
                            local inf = G.info(item)
                            if inf and G.isGear(item, inf) then
                                local x = {crafter = c, prof = prof, spell = r.spell, name = r.name, item = item, info = inf,
                                           learned = false, fee = L.cost or 0, lesson = L, parts = r.parts, at = at}
                                if at <= skill then out[#out + 1] = x else future[#future + 1] = x end
                            end
                        end
                    end
                end
            end
        end
    end
end

-- PROF-51: a learned recipe's tools must be the crafter's own (bags, worn, bank) or on their way to it.
local TOOL_OK = {bags = true, worn = true, bank = true, mail = true}
local function toolsOk(c, tools)
    for _, t in ipairs(tools or {}) do
        if not TOOL_OK[FS.ask('Professions', 'toolWhere', tostring(t), c) or ''] then return false end
    end
    return true
end

-- Where a piece goes for a wearer and what it gains over what will be worn: {slotKey, slot, score, base, gain, weapon,
-- wand, empty}, or nil when it is no upgrade worth making (GEAR-02, 02a), not his to wear (GEAR-05, 05b, 05c, 06), above
-- his level, a weapon skill he lacks (GEAR-07), for a slot already covered (GEAR-28, 29) or not weighed yet (GEAR-19).
-- The hands only with a known spec (GEAR-09a: the spec sets the weapon style).
local function craftUp(W, inf, item, minArmor, minWeapon)
    local d, w = W.d, W.d.w
    if (inf.req or 0) > w.level or G.skillNeed(w.skills, inf) then return nil end
    if not G.ownType(w.class, w.level, inf, w.skills) then return nil end
    local weapon = inf.class == 2
    local need = weapon and math.min(minArmor, minWeapon) or minArmor
    local best
    for _, f in ipairs(G.fitGroups(d, inf)) do
        local s = f.s
        if not W.cov[s] and not (G.HANDS_SLOT[s] and not w.specKnown) and not blockOf(w, inf, s)
                and not needsDualWield(w, inf, s) then
            local r = d.groups[f.gk]
            local base = r.final and r.final[s]
            local sc = base ~= nil and G.score(w, item, s) or nil
            if sc then
                local gain
                if base == G.EMPTY then gain = math.huge
                elseif base <= 0 then gain = sc > base and math.huge or nil
                else gain = (sc - base) / base end
                if gain and (gain == math.huge or gain * 100 >= need - 1e-9) and (not best or gain > best.gain) then
                    best = {slotKey = G.slotKey(f.gk, s), slot = s, score = sc, base = base, gain = gain, weapon = weapon or nil,
                            wand = G.isWandSlot(s, w.class) or nil, empty = base == G.EMPTY or nil}
                end
            end
        end
    end
    return best
end

-- A piece's parts for its crafter, against what it holds (the pool, used up in plan order): each {item, need, held,
-- short, how ('vendor' | 'house' | 'mail': another of ours holds it, MAIL-01), unit}; what it all costs (held parts at what
-- they would fetch, PROF-15, never above buying them again) and the gold it takes (the rest bought, and the fee). nil
-- when a part nothing holds, sells or lists (the piece cannot be made).
local function costOf(cx, j, pool)
    local c = j.crafter
    local total, pocket, lines = j.learned and 0 or (j.fee or 0), j.learned and 0 or (j.fee or 0), {}
    for _, p in ipairs(j.parts or {}) do
        local k = idKey(p.item)
        local need = tonumber(p.count) or 1
        local own = pool and (pool[k] or 0) or ((cx.held[c] or {})[k] or 0)
        local use = math.min(own, need)
        if pool then pool[k] = own - use end
        local line = {item = k, need = need, held = use}
        total = total + use * cx.worth(k)
        local rest = need - use
        if rest > 0 then
            local b = cx.base(k)
            if b and b.how == 'vendor' then line.how, line.unit = 'vendor', b.cost          -- MAIL-06: each buys its own
            elseif cx.others(c, k) >= rest then line.how, line.unit = 'mail', cx.worth(k)
            elseif b then line.how, line.unit = b.how, b.cost
            else return nil end
            line.short = rest
            total = total + rest * line.unit
            if line.how ~= 'mail' then pocket = pocket + rest * line.unit end
        end
        lines[#lines + 1] = line
    end
    return math.floor(total + 0.5), math.floor(pocket + 0.5), lines
end

-- What the pass reads of the account, once: each character's counts (bags and bank) and free (not bound) counts, the
-- parts' prices.
local function accountOf(chars)
    local cx = {held = {}, free = {}, holds = {}, spare = {}, chars = chars, bases = {}, worths = {}}
    for _, c in ipairs(chars) do
        local t, f, hb = {}, {}, {}
        for _, h in ipairs(G.holdings(c)) do
            local k = idKey(h.item)
            hb[k] = true
            if h.place ~= 'worn' then
                t[k] = (t[k] or 0) + (h.count or 1)
                if not h.bound then f[k] = (f[k] or 0) + (h.count or 1); cx.spare[k] = true end
            end
        end
        for _, src in ipairs({'Mail', 'Job board'}) do                       -- GEAR-28: on its way by mail
            for _, t2 in ipairs(FS.ask(src, 'transit', c) or {}) do if t2.item then hb[idKey(t2.item)] = true end end
        end
        cx.held[c], cx.free[c], cx.holds[c] = t, f, hb
    end
    cx.base = function(k)
        local v = cx.bases[k]
        if v == nil then v = FS.ask('Craft routes', 'base', k) or false; cx.bases[k] = v end
        return v or nil
    end
    cx.worth = function(k)
        local v = cx.worths[k]
        if v == nil then
            v = FS.ask('House prices', 'usual', k) or FS.ask('House prices', 'vendorPrice', k) or 0
            local b = cx.base(k)
            if b and b.cost and b.cost < v then v = b.cost end                 -- PROF-15: never above buying it again
            cx.worths[k] = v
        end
        return v
    end
    cx.others = function(c, k)
        local n = 0
        for _, o in ipairs(chars) do if o ~= c then n = n + ((cx.free[o] or {})[k] or 0) end end
        return n
    end
    return cx
end

local function gearOrder(a, b)                         -- GEAR-17, 17a: a wand, then weapons, then the biggest gain
    local ra, rb = a.wand and 0 or (a.weapon and 1 or 2), b.wand and 0 or (b.weapon and 1 or 2)
    if ra ~= rb then return ra < rb end
    if a.gain ~= b.gain then return a.gain > b.gain end
    if a.wearer ~= b.wearer then return a.wearer < b.wearer end
    return a.item < b.item
end

function G.craftPass()
    local chars = playing()
    local cx = accountOf(chars)
    local minArmor, minWeapon = G:setting('minUpgrade') or 50, G:setting('weaponMin') or 25
    local wearers = {}
    for _, c in ipairs(chars) do
        craftTick()
        local d = G.decide(c)
        if d and d.w.eqKnown and not d.w.resting then
            local cov, unloaded = covered(c, d)
            if not unloaded then wearers[#wearers + 1] = {key = c, d = d, cov = cov} end
        end
    end
    local cands, future = {}, {}
    for _, c in ipairs(chars) do
        recipesOf(c, (FS.ask('Characters', 'char', c) or {}).level or 1, cands, future)
    end
    local candItems = {}                                     -- OTHER-11q: what a recipe of ours makes (craftInputs)
    for _, cand in ipairs(cands) do candItems[idKey(cand.item)] = true end
    G.candItems = candItems
    -- GEAR-30: the best piece a wearer and slot, whoever makes it
    local best = {}
    for _, cand in ipairs(cands) do
        craftTick()
        if not cx.spare[cand.item] and (not cand.learned or toolsOk(cand.crafter, cand.tools)) then
            local it = FS.ask('Item data', 'item', tonumber(cand.item))
            local bop = it and (it.bind == 1 or (it.bind == nil and it.bound)) -- bound when picked up: its crafter's only
            local cost, made = nil, true
            for _, W in ipairs(wearers) do
                if made and not cx.holds[W.key][cand.item] and not (bop and W.key ~= cand.crafter)
                        and not (W.key == me() and (FS.ask('Bought', 'transit', cand.item) or 0) > 0) then
                    local up = craftUp(W, cand.info, cand.item, minArmor, minWeapon)
                    if up then
                        if cost == nil then
                            cost = costOf(cx, cand)
                            if not cost then made = false end
                        end
                        if made then
                            best[W.key] = best[W.key] or {}
                            local cur = best[W.key][up.slotKey]
                            if not cur or up.score > cur.up.score + 1e-9 or (math.abs(up.score - cur.up.score) <= 1e-9
                                    and (cost < cur.cost or (cost == cur.cost and (cand.crafter < cur.cand.crafter
                                    or (cand.crafter == cur.cand.crafter and tostring(cand.spell) < tostring(cur.cand.spell)))))) then
                                best[W.key][up.slotKey] = {cand = cand, up = up, cost = cost}
                            end
                        end
                    end
                end
            end
        end
    end
    -- PROF-12: the skill at which a leveler's next trainer recipe makes an upgrade for one of ours
    local gearAt = {}
    for _, cand in ipairs(future) do
        craftTick()
        if not cx.spare[cand.item] then
            for _, W in ipairs(wearers) do
                if not cx.holds[W.key][cand.item] then
                    local up = craftUp(W, cand.info, cand.item, minArmor, minWeapon)
                    if up then
                        gearAt[cand.crafter] = gearAt[cand.crafter] or {}
                        local cur = gearAt[cand.crafter][cand.prof]
                        local delta = (up.base == G.EMPTY or up.base <= 0) and up.score or (up.score - up.base)
                        local mins = G.minutesOf(W.key, delta, cand.info.req)
                        if not cur or cand.at < cur.skill or (cand.at == cur.skill and mins > cur.minutes) then
                            gearAt[cand.crafter][cand.prof] = {skill = cand.at, item = cand.item, name = cand.name,
                                wearer = W.key, gain = up.gain ~= math.huge and up.gain or nil, minutes = mins}
                        end
                    end
                end
            end
        end
    end
    -- GEAR-25, GEAR-26, PROF-21, AH-55: each craft against the house
    local plan = {crafts = {}, jobs = {}, learn = {}, waiting = {}, buys = {}, drop = {}, kept = {}, gearAt = gearAt,
                  list = {}, all = {}, paused = G.craftPaused(), at = FS.game.time()}
    -- OTHER-11y (12-03: slices of 45-120 ms in his Ironforge crafting, Prices and House checks in each): each wearer's
    -- house picks worked out in a slice of its own
    -- OTHER-11af (12-06, his Stormwind reload: 7 frames of 40-63 ms in a row, each wearer's picks asking the house's
    -- check and the price of 89-132 pieces in its one slice): each piece's price is looked up once for the pass, a few a
    -- slice, before the picks read them
    local pp = {}
    for _, W in ipairs(wearers) do
        for _, item in ipairs(houseCands(W.key)) do
            if pp[item] == nil then
                craftTick()
                local p, guess = priceOf(item)
                pp[item] = p and {p, guess} or false
            end
        end
    end
    passPrices = {co = coroutine.running(), p = pp}
    local picksOf = {}
    for _, W in ipairs(wearers) do
        craftTick()
        picksOf[W.key] = G.picks(W.key)
    end
    passPrices = nil
    local byCrafter = {}
    for _, W in ipairs(wearers) do
        local picks = picksOf[W.key]
        for _, sk in ipairs(keys(best[W.key] or {})) do
            craftTick()
            local b = best[W.key][sk]
            local h0 = picks[sk]
            local h = h0
            if h and FS.ask('Buying', 'passed', h.item) then h = nil end            -- AH-55: the house had none
            local same, guess = priceOf(b.cand.item)                                -- PROF-21: the piece itself
            if same and FS.ask('Buying', 'passed', b.cand.item) then same = nil end -- AH-55
            local buyIt = same ~= nil and same < b.cost
            local cost = buyIt and same or b.cost
            local houseWins, vs = false, nil
            if h and h.tier == 'gear' then
                local alike = b.up.score >= h.score * G.ALIKE - 1e-9 and h.score >= b.up.score * G.ALIKE - 1e-9
                if alike then houseWins = cost > h.price else houseWins = h.score > b.up.score end
                vs = alike and ("alike and no dearer than the house's " .. nameOf(h.item))
                    or ("better than the house's " .. nameOf(h.item))
            end
            if not houseWins then
                if h0 then plan.drop[W.key] = plan.drop[W.key] or {}; plan.drop[W.key][sk] = true end
                local up, cand = b.up, b.cand
                local whose = (W.key == cand.crafter) and 'your' or (shortName(W.key) .. "'s")
                local delta = (up.base == G.EMPTY or up.base <= 0) and up.score or (up.score - up.base)
                local j = {crafter = cand.crafter, wearer = W.key, prof = cand.prof, spell = cand.spell, name = cand.name,
                           item = cand.item, learned = cand.learned, fee = cand.fee, lesson = cand.lesson, parts = cand.parts,
                           tools = cand.tools, slot = up.slot, slotKey = sk, gain = up.gain, score = up.score, base = up.base,
                           empty = up.empty, weapon = up.weapon, wand = up.wand, req = cand.info.req or 0, delta = delta,
                           cost = b.cost, minutes = G.minutesOf(W.key, delta, cand.info.req),
                           for_ = G.upgradeText({base = up.base, gain = up.gain, slot = up.slot}, whose)}
                if buyIt then
                    j.maxUnit, j.price, j.guess = math.max(1, b.cost - 1), same, guess
                    j.why = j.for_ .. string.format(': cheaper at the house (%s) than making it (%s) (PROF-21)', money(same), money(b.cost))
                    plan.buys[W.key] = plan.buys[W.key] or {}
                    table.insert(plan.buys[W.key], j)
                else
                    j.why = j.for_ .. ': made by ' .. ((W.key == cand.crafter) and 'you' or shortName(cand.crafter))
                        .. ', ' .. (vs or 'the house has no better piece for it') .. ' (GEAR-24, 25, 26)'
                    byCrafter[cand.crafter] = byCrafter[cand.crafter] or {}
                    table.insert(byCrafter[cand.crafter], j)
                end
            end
        end
    end
    -- each crafter's pieces in GEAR-17's order; its held parts go to them in that order (PROF-11: kept for them)
    for _, c in ipairs(keys(byCrafter)) do
        local list = byCrafter[c]
        table.sort(list, gearOrder)
        local pool = {}
        for k, n in pairs(cx.held[c] or {}) do pool[k] = n end
        local kept = {}
        local ok = {}
        for _, j in ipairs(list) do
            craftTick()
            local cost, pocket, lines = costOf(cx, j, pool)
            if cost then
                j.pocket, j.lines = pocket, lines
                local said = {}                                     -- UI-04: what each part is and where it comes from
                for _, l in ipairs(lines) do
                    if l.held > 0 then kept[l.item] = (kept[l.item] or 0) + l.held end
                    local from = (l.short or 0) <= 0 and 'held'
                        or (l.how == 'mail' and 'mailed by one of yours') or (tostring(l.how) .. ' ' .. money(l.unit or 0))
                    said[#said + 1] = string.format('%d %s (%s)', l.need, nameOf(l.item), from)
                end
                if #said > 0 then j.why = j.why .. '. Parts: ' .. table.concat(said, ', ') end
                ok[#ok + 1] = j
                plan.list[#plan.list + 1] = j
            end
        end
        if plan.paused then
            plan.waiting[c] = ok
        else
            plan.all[c] = ok
            plan.kept[c] = kept
            for _, j in ipairs(ok) do
                if not j.learned then
                    plan.learn[c] = plan.learn[c] or {}
                    table.insert(plan.learn[c], j)
                elseif j.wearer == c then
                    plan.crafts[c] = plan.crafts[c] or {}
                    table.insert(plan.crafts[c], j)
                else
                    plan.jobs[c] = plan.jobs[c] or {}
                    table.insert(plan.jobs[c], j)
                end
            end
        end
    end
    return plan
end

-- A plan's signatures: what Professions, the Job board, Gold, Buying and the routes read of it.
local function sigsOf(p)
    local function jobs(t, withPocket)
        local out = {}
        for _, c in ipairs(keys(t)) do
            for _, j in ipairs(t[c]) do
                out[#out + 1] = c .. '>' .. tostring(j.wearer) .. ':' .. tostring(j.item)
                    .. (withPocket and (':' .. tostring(j.pocket) .. ':' .. string.format('%.1f', j.minutes or 0)) or '')
            end
        end
        return table.concat(out, ',')
    end
    local kept = {}
    for _, c in ipairs(keys(p.kept)) do
        for _, k in ipairs(keys(p.kept[c])) do kept[#kept + 1] = c .. ':' .. k .. '=' .. p.kept[c][k] end
    end
    local drop = {}
    for _, c in ipairs(keys(p.drop)) do drop[#drop + 1] = c .. ':' .. table.concat(keys(p.drop[c]), '/') end
    return {crafts = jobs(p.crafts) .. '|' .. jobs(p.learn) .. '|' .. tostring(p.paused), jobs = jobs(p.jobs),
            spend = jobs(p.all, true), buys = jobs(p.buys, true) .. '|' .. table.concat(drop, ','),
            kept = table.concat(kept, ',')}
end

-- What a pass reads, cheaply (11-29: the 15 s freeze from whole-feed scans; nothing is worked out again that did not
-- move): each playing character's level, spec, worn pieces, the gear it holds and the parts the last plan's recipes take,
-- its books (skill and learned count), the price stamp, the spare gold, Crafting Mode. The house's answers (a check, a
-- pass, the picks) always work it out again.
local craftInputSig
local partsSeen = {}
local function craftInputs()
    local parts = {}
    -- OTHER-11q (12-02, "keep going": each junk sale moved his spendable gold a few silver, and every piece of crafted gear
    -- was worked out again, ~3 MB of throwaway a sale): the gold counts in whole gold
    parts[#parts + 1] = tostring(FS.ask('Prices', 'stamp')) .. '|' .. tostring(FS.ask('Crafting', 'crafter'))
        .. '|' .. tostring(math.floor((FS.ask('Gold', 'spendable') or 0) / 10000))
        .. '|' .. tostring(G:setting('minUpgrade')) .. '/' .. tostring(G:setting('weaponMin'))
    for _, c in ipairs(playing()) do
        local w = G.wearer(c)
        parts[#parts + 1] = c .. ':' .. tostring(w and w.level) .. ':' .. tostring(w and w.treeName) .. ':'
            .. tostring(w and w.specKnown)
        -- OTHER-11q (12-02, "keep going": a sale press of junk gear made all the crafted gear again): of the pieces held, only
        -- what the pass weighs counts: the worn, what Gear keeps (to wear, learn, wait for, weigh), the parts, and what a
        -- recipe of ours makes; a piece nothing keeps, makes or uses goes without working anything out again
        local kept
        if G.candItems then
            kept = {}
            for _, x in ipairs(G.claims(c) or {}) do kept[idKey(x.item)] = true end
        end
        for _, h in ipairs(G.holdings(c)) do
            local k = idKey(h.item)
            local inf = h.place == 'worn' and true or G.info(h.item)
            if partsSeen[k] or inf == true or (inf and G.isGear(h.item, inf)
                    and (not kept or kept[k] or G.candItems[k])) then
                parts[#parts + 1] = h.place .. k .. 'x' .. tostring(h.count) .. (h.bound and 'b' or '')
            end
        end
        for prof, book in pairs(FS.ask('Professions', 'books', c) or {}) do
            if type(book) == 'table' then
                local n = 0
                for spell, e in pairs(book) do
                    if type(spell) == 'number' and type(e) == 'table' and e.learned then n = n + 1 end
                end
                parts[#parts + 1] = prof .. tostring(book._skill) .. '/' .. n
                    .. (FS.ask('Craft routes', 'levels', c, prof) and 'L' or '')
            end
        end
        for _, src in ipairs({'Mail', 'Job board'}) do parts[#parts + 1] = tostring(#(FS.ask(src, 'transit', c) or {})) end
    end
    return table.concat(parts, ',')
end

function G.startCraft(force)
    if force then craftInputSig = nil end
    -- 11-29 (his field stutter: every cloth looted made the crafted gear again): nothing is crafted in the field (PROF-01a),
    -- so once there is a plan, it is made again in a town
    if craftLast and FS.ask('Travel', 'inTown') == false then G.craftDeferred = true; return end
    G.craftDeferred = nil
    if craftCo then craftAgain = true; return end
    if craftQueued then return end
    craftQueued = true
    G:after(G.CRAFT_SETTLE, function()
        craftQueued = false
        craftAgain = false
        local sig = craftInputs()
        if sig == craftInputSig and craftLast then G.craftRows(); return end
        craftInputSig = sig
        craftCo = coroutine.create(G.craftPass)
        G:task(function()
            if not craftCo then return nil end
            craftSlice = FS.game.ms()
            local ok, res = coroutine.resume(craftCo)
            if not ok then
                craftCo = nil
                craftInputSig = nil
                G.craftError = tostring(res)
                return nil
            end
            if coroutine.status(craftCo) ~= 'dead' then return true end
            craftCo = nil
            craftLast = res or craftLast
            for _, list in pairs(craftLast.all) do                  -- the parts its pieces take: read again when they move
                for _, j in ipairs(list) do for _, pt in ipairs(j.parts or {}) do partsSeen[idKey(pt.item)] = true end end
            end
            G.craftDone(craftLast)
            if craftAgain then craftAgain = false; G.startCraft() end
            return nil
        end, {label = 'crafted gear'})
    end, 'crafted gear')
end

-- A plan landed: each reader hears of it only when what it reads changed.
function G.craftDone(p)
    local s = sigsOf(p)
    local any = false
    for k, v in pairs(s) do
        if craftSigs[k] ~= v then any = true end
    end
    if not any then G.craftRows(); return end
    local old = craftSigs
    craftSigs = s
    memo.buys, memo.claims = nil, nil
    G.craftRows()
    if old.crafts ~= s.crafts then G:announce('crafts') end                       -- Professions' executor rows
    if old.spend ~= s.spend or old.buys ~= s.buys then G:announce('spendChanged') end   -- Gold, Buying
    if old.kept ~= s.kept then G:announce('kept') end                              -- Craft routes (PROF-11)
    if old.jobs ~= s.jobs then G:announce('jobs') end                              -- the Job board (GEAR-24)
    G:announce('changed')
end

----------------------------------------------------------------------------------------------- crafted gear's rows
-- PROF-13: a recipe for a picked piece is learned at the trainer first: in a town with a trainer that teaches it (within
-- reach, or on the capital's map he stands on) a Soon row, at that trainer's open window a Now row his press learns it
-- with; its fee asked of Gold. MONEY-02c: while the push runs, one quiet line says what waits.
local function trainerHere(npcs)
    local npc = FS.game.craftNpc and FS.game.craftNpc()
    if npc and FS.game.craftTrainerShown and FS.game.craftTrainerShown() then
        for _, n in ipairs(npcs or {}) do if n == npc then return true end end
    end
    return false
end
local function trainerInTown(npcs)
    if FS.ask('Travel', 'inTown') ~= true then return nil end
    local here = FS.ask('Travel', 'here')
    local best, bestYd
    for _, id in ipairs(npcs or {}) do
        local n = FS.ask('World', 'npc', id)
        if n and n.map then
            local near = FS.ask('Travel', 'near', n) or (here and here.map == n.map and FS.game.CAPITALS and FS.game.CAPITALS[n.map])
            local yd = near and (FS.ask('Travel', 'yards', n) or 1e9)
            if yd and (not bestYd or yd < bestYd) then best, bestYd = n, yd end
        end
    end
    return best and {map = best.map, x = best.x, y = best.y, name = best.name, npc = best.id} or nil
end
local craftShown = {}
function G.craftRows()
    local p = G.craftPlan()
    local seen = {}
    local mine = me()
    for _, j in ipairs(p.learn[mine] or {}) do
        local key = 'learn:' .. tostring(j.prof) .. ':' .. tostring(j.name)
        local L = j.lesson or {}
        local at = trainerHere(L.npcs)
        local place = (not at) and trainerInTown(L.npcs) or nil
        if at or place then
            seen[key] = true
            local paid = (j.fee or 0) <= 0 or FS.ask('Gold', 'funded', G.learnId(j)) == true
            G:need(key, {words = string.format('Learn %s (%s)', tostring(j.name), money(j.fee or 0))
                             .. (place and place.name and (' · ' .. place.name) or ''),                -- DATA-13b
                         urgency = at and 'now' or 'soon', place = place,
                         wait = (not paid) and 'Waits for gold: ' .. money(j.fee or 0) or nil,
                         why = j.for_ .. ': ' .. tostring(j.name) .. ' is learned at the ' .. tostring(j.prof)
                             .. ' trainer before any craft for skill (PROF-13)'})
        end
    end
    local wait = p.waiting[mine]
    if wait and #wait > 0 then
        seen.paused = true
        G:need('paused', {words = string.format('Make %d %s of gear for your characters', #wait, #wait == 1 and 'piece' or 'pieces'),
                          urgency = 'someday', wait = 'Waits for ' .. tostring(p.paused),
                          why = 'GEAR-24: ' .. wait[1].for_ .. ' (' .. tostring(wait[1].name) .. ')'})
    end
    for key in pairs(craftShown) do if not seen[key] then G:drop(key) end end
    craftShown = seen
end

-- His press on a learn row: at the trainer's window, the lesson is bought (Q-SPELL-06: one service, by its name).
function G.learnPress(key)
    for _, j in ipairs(G.craftPlan().learn[me()] or {}) do
        if 'learn:' .. tostring(j.prof) .. ':' .. tostring(j.name) == key then
            if not (FS.game.craftTrainerShown and FS.game.craftTrainerShown()) then
                FS.game.say('Talk to a ' .. tostring(j.prof) .. ' trainer: ' .. tostring(j.name) .. ' is learned there.')
                return
            end
            for _, sv in ipairs(FS.game.craftTrainerServices() or {}) do
                if lower(sv.name) == lower(j.name) and sv.category == 'available' then
                    if (sv.cost or 0) > FS.game.money() then FS.game.say('Not enough gold to learn ' .. tostring(j.name) .. '.'); return end
                    -- TRAIN-05c (12-09): the press buys it, unless the game once blocked it
                    if not FS.ask('Professions', 'lessonBuyBlocked') then
                        local done, no = FS.game.buyCraftLesson(sv.i)
                        if done then
                            FS.game.say('Learned ' .. tostring(j.name) .. ' (' .. money(sv.cost or 0) .. '): ' .. j.for_ .. '.')
                            return
                        end
                        if not no then FS.game.say('The trainer did not teach ' .. tostring(j.name) .. ' just now.'); return end
                    end
                    -- TRAIN-05a (12-01): the game lets only his own click on Train buy a lesson
                    FS.game.say('Click ' .. tostring(j.name) .. " in the trainer's list, then Train (" .. money(sv.cost or 0)
                        .. '): ' .. j.for_ .. '.')
                    return
                end
            end
            FS.game.say('This trainer does not teach ' .. tostring(j.name) .. ' to you now.')
            return
        end
    end
end

------------------------------------------------------------------------------------------------ crafted gear's asks
-- The executor's crafts (Services/Professions.lua): a crafter's own pieces, "Make 1 X", in a city (PROF-01a), on his
-- press; the parts come out of the bank or from a vendor once Gold paid them (stock, MONEY-24).
G:answer('crafts', function(k)
    local out, by = {}, {}
    for _, j in ipairs(G.craftPlan().crafts[k or me()] or {}) do
        local r = by[j.item]                                     -- GEAR-27: one piece for both hands is made twice
        if r then r.count = r.count + 1
        else
            r = {key = 'gear:' .. j.item, item = j.item, spell = j.spell, prof = j.prof, count = 1, urgency = 'soon', why = j.why}
            by[j.item] = r
            out[#out + 1] = r
        end
    end
    return out
end)
-- PROF-23's way (the Job board): a piece a crafter makes for another character is a 'make' job on that crafter, "Make 1
-- X for Ashgrove"; once made, MAIL-09 mails it (BANK-22 takes it out of the bank). {[crafter] = {jobs}}.
G:answer('makeJobs', function()
    local out = {}
    for c, list in pairs(G.craftPlan().jobs) do
        out[c] = {}
        local by = {}
        for _, j in ipairs(list) do
            local k = tostring(j.item) .. '>' .. tostring(j.wearer)
            if by[k] then by[k].count = by[k].count + 1
            else
                by[k] = {kind = 'make', item = j.item, count = 1, prof = j.prof, spell = j.spell, name = j.name, to = j.wearer,
                         gear = true, why = j.why}
                out[c][#out[c] + 1] = by[k]
            end
        end
    end
    return out
end)
-- PROF-11: what a crafter's planned pieces take of what it holds, kept from the skill routes.
G:answer('keptAll', function(c) return G.craftPlan().kept[c or me()] or {} end)
G:answer('kept', function(c, item) return ((G.craftPlan().kept[c or me()] or {})[idKey(item)]) or 0 end)
-- PROF-12: the skill a leveler reaches a wearable piece at, and the minutes that piece saves: {skill, item, name, wearer,
-- gain, minutes}, or nothing.
G:answer('gearAt', function(c, prof) return (G.craftPlan().gearAt[c or me()] or {})[prof] end)
G:answer('crafted', function() return G.craftPlan().list end)
-- MONEY-24, PROF-13: the crafter's gold asks: a piece's bought parts as one ask, a recipe's fee.
G:answer('spend', function(k)
    if k and k ~= me() then return {} end
    local out, said = {}, {}
    for _, j in ipairs(G.craftJobs(me())) do
        if not j.learned and (j.fee or 0) > 0 then
            local id = G.learnId(j)                               -- one lesson, whatever it makes for how many
            if said[id] then said[id].minutes = said[id].minutes + (j.minutes or 0)
            else
                said[id] = {id = id, cost = j.fee, minutes = j.minutes or 0, words = 'Learn ' .. tostring(j.name),
                            why = j.for_ .. ' (PROF-13)'}
                out[#out + 1] = said[id]
            end
        elseif j.learned and (j.pocket or 0) > 0 then
            out[#out + 1] = {id = G.craftId(j), cost = j.pocket, minutes = j.minutes, words = 'Parts for ' .. tostring(j.name),
                             why = j.for_ .. ': a whole craft (MONEY-24)'}
        end
    end
    return out
end)
-- UI-10a: while the game's bind box waits for his answer the bags are never sorted.
G:answer('moving', function() return FS.game.bindBoxUp and FS.game.bindBoxUp() or false end)

-- GEAR-29: a gear buy landing is kept with the slots it was bought for and its level, so the slot rests (Buying tells
-- each purchase); the record goes once the rest is over and nothing of it is held.
G:listen('Buying.bought', function(b)
    if type(b) ~= 'table' or b.by ~= 'Gear' or not b.item then return end
    local s = G:charSaved()
    if not s then return end
    local key = tostring(b.item)
    local pick
    for _, x in ipairs(G.houseBuys(me())) do if x.item == key then pick = x end end
    local inf = G.info(key)
    s.bought = s.bought or {}
    local rec = s.bought[key] or {slots = {}, n = 0}
    rec.n, rec.at = (rec.n or 0) + (b.n or 1), FS.game.time()
    rec.req = (pick and pick.req) or (inf and inf.req) or rec.req or 0
    local have = {}
    for _, sl in ipairs(rec.slots) do have[sl] = true end
    for _, sl in ipairs(pick and pick.slots or (inf and G.SLOT_OF[inf.equip or '']) or {}) do
        if not have[sl] and #rec.slots < rec.n then rec.slots[#rec.slots + 1] = sl; have[sl] = true end
    end
    s.bought[key] = rec
    bump()
end)
local function forgetBought()
    local s = G:charSaved()
    local w = G.wearer(me())
    if not (s and s.bought and w) then return end
    local held = {}
    for _, h in ipairs(G.holdings(me())) do held[h.item] = true end
    for _, e in ipairs(onTheWay(me())) do held[e.item] = true end       -- GEAR-28a: in the mail is held
    for _, k in ipairs(keys(s.bought)) do
        local rec = s.bought[k]
        if type(rec) ~= 'table' or (w.level >= (tonumber(rec.req) or 0) + G.REST and not held[k]) then s.bought[k] = nil end
    end
end

------------------------------------------------------------------------------------------------------ the reads
-- GEAR-09a: the talent tree with the most points, read at this character's login and when talents change.
function G.readTalents()
    local s = G:charSaved()
    if not s then return end
    local pts = FS.game.talentPoints()
    if not pts then return end
    local tree, most = nil, 0
    for i = 1, 3 do if (pts[i] or 0) > most then tree, most = i, pts[i] end end
    local old = s.spec and s.spec.tree
    s.spec = tree and {tree = tree, points = most, at = FS.game.time()} or nil
    if old ~= tree then bump(); G.soon() end
end
-- GEAR-07: the weapon skills he knows.
function G.readWeapons()
    local s = G:charSaved()
    local k = s and FS.game.weaponSkills()
    if not k then return end
    s.weapons = k
    bump()
    G.soon()
end

local queued = false
-- OTHER-11h (12-01, his Stormwind visit: 'Gear.changed' said 42 times in five minutes as house items loaded, and every
-- one made the bags' claims again, Enchanting's 60 ms step with them): said only when what Gear keeps changed (its
-- claims: what is worn, kept, waits, is mailed), which is all the bags, the vendor and Enchanting read of it
local claimsSig
local function claimsSignature()
    local parts = {}
    for _, c in ipairs(G.claims(me()) or {}) do
        parts[#parts + 1] = table.concat({tostring(c.item), tostring(c.count), tostring(c.where), tostring(c.wear),
                                          tostring(c.mail), tostring(c.why)}, '~')
    end
    return table.concat(parts, '|')
end
G.claimsSignature = claimsSignature
function G.soon()
    if queued then return end
    queued = true
    G:task(function()
        queued = false
        forgetBought()
        G.refresh()
        G.startPass()
        G.startCraft()
        local sig = claimsSignature()
        if sig ~= claimsSig then claimsSig = sig; G:announce('changed') end
        return nil
    end, {label = 'gear'})
end
local function changed() bump(); G.soon() end

-- The saved tooltip reads stay small: past their cap they are dropped and read again as pieces are seen.
G.def.beforeSave = function(m)
    local s = m:saved()
    local n = 0
    for _ in pairs(s and s.flags or {}) do n = n + 1 end
    if n > G.FLAGS_KEEP then s.flags = {} end
    local k = s and s.stats                                    -- OTHER-11ag: the kept stats the same way
    n = 0
    for _ in pairs(type(k) == 'table' and type(k.items) == 'table' and k.items or {}) do n = n + 1 end
    if n > G.STATS_KEEP then s.stats, statsStore = nil, nil end
end

G.def.init = function(m)
    local b = m:imported()                          -- ArthasForever2's gear buys, by character (GEAR-29)
    local chars = m:charsSaved()
    for key, rec in pairs(b and b.gearBought or {}) do
        local v = type(rec) == 'table' and (rec.v or rec) or nil
        if chars and type(v) == 'table' then
            chars[key] = chars[key] or {}
            chars[key].bought = chars[key].bought or v
        end
    end
end

-- 11-29 (his city stutter): a bags read that moved none of this module's kind of item changes nothing here
for _, e in ipairs({'Characters.bags', 'Characters.bank', 'Characters.equipped', 'Characters.skills', 'Characters.levelUp',
                    'Bought.changed', 'Core.ready'}) do
    G:listen(e, function() if e == 'Characters.bags' and not FS.bagsTouched(FS.bagsIs.gear) then return end; changed() end)
end
G:listen('Core.settingChanged', function(name) if name == 'Gear' or name == 'Characters' then changed() end end)
-- GEAR-05c: a profession's rise that reaches a piece's ask weighs the gear again; only then (a craft's every point
-- weighing everything again would stutter his crafting)
G:listen('Professions.skillUp', function(prof, rank, before)
    rank, before = tonumber(rank), tonumber(before) or 0
    if not (prof and rank) then return end
    for _, f in pairs((G:saved() or {}).flags or {}) do
        local rs = type(f) == 'table' and f.rp == prof and tonumber(f.rs)
        if rs and rs > before and rs <= rank then changed(); return end
    end
end)
G:listen('Hunter.ammoWait', function() G.refresh() end)            -- FIGHT-15a: a waiting bow or gun's ammo came or went
-- Q-ITEM-02: a piece the client sends later is weighed then. 11-28 (his first session: 1,500 items arrived after a
-- login and every one emptied the gear's memory and weighed everything again, 77 times): the pieces are weighed once
-- the burst has been quiet G.ITEMS_QUIET seconds, and while it lasts at most once every G.ITEMS_EVERY seconds.
G.ITEMS_QUIET, G.ITEMS_EVERY = 1.5, 5
local itemsAt, itemsFirst, itemsQueued = 0, nil, false
local function itemsSettled()
    itemsQueued = false
    local t = FS.game.now()
    if t - itemsAt < G.ITEMS_QUIET and t - (itemsFirst or t) < G.ITEMS_EVERY then
        itemsQueued = true
        G:after(G.ITEMS_QUIET, itemsSettled, 'items loaded')
        return
    end
    itemsFirst = nil
    triedLines = {}; kinds = {}
    changed()
    G.startCraft(true)                                -- a recipe's piece the client had not loaded is weighed now
end
local function itemArrived(id)
    id = tonumber(id)
    if not (id and waiting[id]) then return end                        -- 11-29: not one Gear is waiting for
    waiting[id] = nil
    itemsAt = FS.game.now()
    itemsFirst = itemsFirst or itemsAt
    if itemsQueued then return end
    itemsQueued = true
    G:after(G.ITEMS_QUIET, itemsSettled, 'items loaded')
end
G:listen('GET_ITEM_INFO_RECEIVED', itemArrived)
G:listen('ITEM_DATA_LOAD_RESULT', function(id, ok) if ok ~= false then itemArrived(id) end end)
G:listen('Item data.loaded', itemArrived)
-- 11-29: Prices has its weapon and armor lists: the house pass that waited for them runs.
G:listen('Prices.indexed', function() if G.passWaiting then G.startPass() end end)
G:listen('Travel.town', function(inTown)
    if inTown and G.passDeferred then G.startPass() end
    if inTown and G.craftDeferred then G.startCraft() end
end)
-- The gold changed: the picks' shares of the spare gold are worked out again (nothing else moved), and the crafts set
-- against them.
-- OTHER-11x (12-02, his Stormwind visit: Buying's rows, the gold plan and Gear's picks worked each other out again in a
-- loop, Gear's ~88 ms a time in his game): the picks read only the gold he may spend (in whole gold, as the crafted gear
-- does, OTHER-11q), so a gold plan that leaves it keeps them
local spendSeen
G:listen('Gold.plan', function()
    local sp = math.floor((FS.ask('Gold', 'spendable') or 0) / 10000)
    if sp ~= spendSeen then spendSeen = sp; memo.picks, memo.buys = nil, nil end
    G.startCraft()
end)
-- The crafted gear's other inputs: a window read, the routes (who levels what), Crafting Mode (MONEY-02c), the house's
-- answers (AH-55: none listed, PROF-21: its price).
for _, e in ipairs({'Professions.read', 'Craft routes.built', 'Crafting.changed', 'Professions.trainer'}) do
    G:listen(e, function() G.startCraft() end)
end
for _, e in ipairs({'House checks.checked', 'Buying.note', 'AUCTION_HOUSE_CLOSED', 'Bought.changed'}) do
    G:listen(e, function() G.startCraft(true) end)
end
-- PROF-13: the learn rows follow where he stands and the trainer he talks to.
for _, e in ipairs({'Travel.town', 'TRAINER_SHOW', 'TRAINER_CLOSED'}) do
    G:listen(e, function() G:after(0.2, G.craftRows, 'gear learn rows') end)
end
G:listen('Characters.spells', function() G:after(1, G.readWeapons, 'weapon skills') end)
-- Q-EVT-03: the client answers late at login.
local bindTraced = false
G:listen('PLAYER_ENTERING_WORLD', function()
    G:after(2, G.readWeapons, 'weapon skills')
    G:after(3, G.readTalents, 'talents')
    if not bindTraced and FS.game.traceBind then bindTraced = true; FS.game.traceBind(G.noteBind) end   -- UI-10a
end)
for _, e in ipairs({'CHARACTER_POINTS_CHANGED', 'PLAYER_TALENT_UPDATE'}) do
    G:listen(e, function() G:after(0.5, G.readTalents, 'talents') end)
end
G:listen('PLAYER_REGEN_DISABLED', function() G.refresh() end)
G:listen('PLAYER_REGEN_ENABLED', function() G.refresh() end)

G:answer('debug', function()
    local w = G.wearer(me())
    local d = G.decide(me())
    local out = {spec = w and {tree = w.tree, name = w.treeName, picked = w.picked, known = w.specKnown, mode = w.mode,
                               style = w.style}, wear = {}, later = {}, unknown = {}, learn = {}, buys = {},
                 share = G.fightShare(), horizon = G.horizon(), candidates = #(cands[me()] or {}), passError = G.passError}
    for _, x in ipairs(d and d.wear or {}) do out.wear[#out.wear + 1] = nameOf(x.item) .. ' -> ' .. tostring(x.slot) .. ' ' .. tostring(pct(x.gain)) end
    for _, x in ipairs(d and d.later or {}) do out.later[#out.later + 1] = nameOf(x.item) .. ' at ' .. tostring(x.req) end
    for _, x in ipairs(d and d.unknown or {}) do out.unknown[#out.unknown + 1] = nameOf(x.item) end
    for _, x in ipairs(d and d.learn or {}) do out.learn[#out.learn + 1] = nameOf(x.item) .. ' needs ' .. tostring(x.skill) end
    for _, b in ipairs(G.houseBuys(me())) do out.buys[#out.buys + 1] = (b.words or ('Buy ' .. nameOf(b.item))) .. ' ' .. tostring(b.price) .. 'c, ' .. string.format('%.1f', b.minutes or 0) .. ' min' end
    -- GEAR-24..26, PROF-11..13, 21: the crafted gear (each piece, its maker and wearer, how), PROF-12's skills; UI-10a
    local cp = G.craftPlan()
    out.crafted, out.gearAt = {}, {}
    for _, j in ipairs(cp.list) do
        local how = j.maxUnit and 'bought (PROF-21)' or (j.learned and 'made' or 'learn first')
        out.crafted[#out.crafted + 1] = string.format('%s by %s for %s (%s, +%s%%): %s, cost %dc, gold %dc', nameOf(j.item),
            shortName(j.crafter), shortName(j.wearer), G.SLOT_NAME[j.slot] or '?', tostring(pct(j.gain)), how, j.cost or 0,
            j.pocket or 0)
    end
    for _, c in ipairs(keys(cp.buys)) do
        for _, j in ipairs(cp.buys[c]) do
            out.crafted[#out.crafted + 1] = string.format('%s for %s: bought, the house %dc under making it %dc (PROF-21)',
                nameOf(j.item), shortName(c), j.price or 0, j.cost or 0)
        end
    end
    for c, t in pairs(cp.gearAt) do
        for prof, g in pairs(t) do
            out.gearAt[#out.gearAt + 1] = string.format('%s %s %d: %s for %s (%.1f min)', shortName(c), prof, g.skill,
                tostring(g.name), shortName(g.wearer), g.minutes or 0)
        end
    end
    out.craftPaused, out.craftError, out.bindTrace = cp.paused, G.craftError, G.bindTrace
    return out
end)
