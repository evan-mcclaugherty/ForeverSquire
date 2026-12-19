-- ForeverSquire mode: Farming (squire/spec/farming.md).
-- Farms one picked spot at a time (his pick on the Make Money board), for gold an hour or for the materials a plan
-- needs. It asks the method modules (Gathering, Mob drops) where gold and materials come from (`farmSpots`, `farmWhere`)
-- and every module what it wants farmed (`farmWants`); it keeps the farm log (what each loot brought, from where) and
-- measures each spot, so what he earned there replaces the data's estimate (FARM-03). A farm session measures its own
-- gold an hour (the loot's worth and the coin over the minutes), kept per spot (`rate`). Ported from ArthasForever2's
-- Rules/Farm.lua and Game/Farm.lua, with their rule ids.
local _, FS = ...
-- FARM-50 (11-29: "the farming mode should have literally nothing to do with leveling or crafting. nothing." ...
-- "obviously except getting fight ready, etc, bag space or whatever"): in Farming mode the leveling and crafting modules'
-- rows are not shown at all, and what they stock is neither bought nor taken out of the bank. What keeps him farming
-- stays: the fight kit (food and drink, ammo, poisons, conjures, totems), repairs and junk at a vendor, bag room, the bank,
-- the mail, selling the loot at the house, a death.
-- FARM-55 (11-29): Craft routes' claims count while farming: the crafters' share is mailed, his own banked, never sold
local HIDES = {Crafting = true, Professions = true, ['Job board'] = true, Tailoring = true,
               Training = true, Fishing = true, Camping = true, ['First Aid'] = true, Cooking = true, Potions = true,
               ['Experience food'] = true, Library = true, Quests = true, ['Class kit'] = true, Leveling = true,
               Dungeons = true, Party = true, Pace = true, Gear = true, Enchanting = true, ['Crafts to sell'] = true,
               ["Merchant's Favor"] = true, Buying = true, Gathering = true}
-- FARM-50b (11-29: "farming in crafting mode would farm gold or resources or items what what crafting needs"): on the
-- switch's Crafting side the job board stays (its jobs needs of their own while he farms: materials and gold to the crafter)
local HIDES_CRAFTING = {}
for k, v in pairs(HIDES) do if k ~= 'Job board' then HIDES_CRAFTING[k] = v end end
local function hides() return FS.ask('Director', 'goal') == 'Crafting' and HIDES_CRAFTING or HIDES end
local F = FS.module('Farming', {
    job = 'Farm one picked spot at a time for gold an hour, and measure what it brings.',
    saved = {version = 1, limit = 300000},
    mode = {shows = {now = true, steps = true, soon = 'town', way = 'near'}, hides = hides},
    settings = {
        {key = 'pickHours', default = 2, min = 1, max = 12, step = 1,
         words = 'Hours a farm pick lasts after it was picked or last looted at (FARM-06)'},
    },
})

-- Numbers. "Ours" are ArthasForever2's own, adjustable.
F.CUT = 0.05                 -- Q-AH-04: the faction house keeps 5%
F.FAST_DAYS, F.SLOW_DAYS = 1, 3   -- FARM-07: full price when the listings clear in a day, half within 3, else the vendor's
F.LEVEL_BELOW, F.LEVEL_ABOVE = 4, 0   -- FARM-08: mobs from 4 under his level to his own
F.TOO_HIGH = 2               -- a mob more than 2 over is listed last (ours)
F.MIN_LOOTS, F.MIN_SECONDS = 3, 120   -- FARM-03: a spot is measured after 3 timed loots and 2 minutes (ours)
F.GAP = 180                  -- seconds between two loots that still count as farming (ours)
F.GUIDE_LOOTS, F.UNDER_GUIDE = 20, 0.5   -- FARM-10
F.RECENT = 2 * 3600          -- FARM-11: the last 2 hours (ours)
F.HERE_WEIGHT = 2            -- FARM-12: the zone he is in counts double
F.FAR_TRIP = 20              -- FARM-09: a place Travel cannot time (another continent, unknown), minutes (ours)
F.SESSION = 60               -- minutes of farming a trip is spread over (ours)
F.FALL_FLOOR = 0.5           -- FARM-16: a falling price discounted by its fall, never under half (ours)
F.TOP = 12                   -- spots the board lists (ours)
F.WAYS = 5                   -- FARM-27: ways shown for one item (ours)
F.CAST_AGE = 10              -- Q-LOOT-06: the last cast matched to a loot window within 10 s
F.SEEN_AGE = 600             -- units seen are kept 10 minutes (ours)
F.LOGOUT_GAP = 300           -- FARM-05: a session last noted longer ago than this at login ended at a logout (ours)
F.HEARTH = {[8690] = true}   -- Hearthstone's spell (Q-SPELL-14)
F.PICK_REFRESH = 600         -- FARM-06: a loot in the picked zone keeps the pick, once in 10 minutes at most
F.RATE_MINUTES = 3           -- FARM-28: minutes before an hourly rate and a pace are shown (ours)
F.MEASURED_MINUTES = 10      -- a spot's sessions count as its measured gold an hour from 10 minutes (ours)
F.AT_SPOT = 150              -- yards from a spot that count as there (ArthasForever2's GP.AT_SPOT)
F.CHAT_WAIT = 10             -- FARM-25: a pickup waits this long for the plans that count it
F.SPOTS_KEEP = 60            -- seconds the ranked spots stand before they are worked out again (ours)
F.LOG_KEEP = 300             -- FARM-11: loots kept a character for its last 2 hours (ours)

F.VERB = {mob = 'Kill', skin = 'Skin', herb = 'Pick', mine = 'Mine', fish = 'Fish'}
-- FARM-15: only a place he can go back to is a spot: a mob, its skin, a node or a water; never a chest, a clam, a
-- disenchant or a bag opened ('other', 'item').
F.PLACE_KIND = {mob = true, skin = true, herb = true, mine = true, fish = true}
-- Q-LOOT-06: the gathering a cast is, by the spell's name.
F.GATHER = {['Herb Gathering'] = 'herb', ['Mining'] = 'mine', ['Skinning'] = 'skin', ['Fishing'] = 'fish',
            ['Pick Pocket'] = 'pickpocket'}
-- FARM-09: the other faction's home zones are never suggested (FarmData area ids).
F.KEEP_OUT = {A = {[14] = true, [215] = true, [85] = true, [130] = true, [17] = true},
              H = {[12] = true, [1] = true, [141] = true, [40] = true, [38] = true, [148] = true, [44] = true}}
F.SKILL_KIND = {Mining = 'mine', Herbalism = 'herb', Skinning = 'skin', Fishing = 'fish'}

local function now() return FS.game.now() end
local function clock() return FS.game.time() end
local function me() return FS.game.me() end
local function mine() return F:charSaved() end
local function account() return F:saved() end
local function itemName(item)
    local n = FS.ask('Item data', 'name', FS.game.itemId(item) or item)
    return n or ('item ' .. tostring(item))
end
local function money(c)
    c = math.floor(c or 0)
    local g, s, cc = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
    if g > 0 then return string.format('%dg %ds', g, s) end
    if s > 0 then return string.format('%ds %dc', s, cc) end
    return cc .. 'c'
end
F.money = money

------------------------------------------------------------------------------------------- what an item is worth
-- FARM-07, FARM-16: one unit at the house's net as far as the house takes it (full when the listings clear in a day,
-- half within 3 days), else the vendor's price. A listing of ours that came back unsold counts as more stock ahead; a
-- falling price is discounted by its fall. Returns copper, how ('fast', 'slow', 'flooded', 'unsold', 'grey',
-- 'unpriced'), the units the house takes an hour, and the days to clear.
local function vendorOf(item)
    local v = FS.ask('House prices', 'vendorPrice', tostring(item))
    if v then return v end
    local it = FS.ask('Item data', 'lean', FS.game.itemId(item))                   -- OTHER-11y: no load
    return it and it.sellPrice or 0
end
-- FARM-16: the house's sales are split between the characters holding it to sell.
local function split(item, memo)
    local k = 'split:' .. tostring(item)
    if memo and memo[k] then return memo[k] end
    local n = 0
    for key in pairs(FS.ask('Characters', 'all') or {}) do
        if (FS.ask('Characters', 'count', tostring(item), nil, key) or 0) > 0 then n = n + 1 end
    end
    n = math.max(1, n)
    if memo then memo[k] = n end
    return n
end
function F.worth(item, memo)
    item = tostring(item)
    local vendor = vendorOf(item)
    local it = FS.ask('Item data', 'lean', FS.game.itemId(item))                   -- OTHER-11y: its quality, no load
    if it and it.quality == 0 then return vendor, 'grey' end
    local usual = FS.ask('House prices', 'usual', item)
    if not usual then return vendor, 'unpriced' end
    local perDay = FS.ask('House prices', 'perDay', item)
    if not perDay or perDay <= 0 then return vendor, 'unsold' end
    local p = FS.ask('Prices', 'price', item, FS.ask('House checks', 'market')) or {}
    local listed = p.qty or p.listings or 0
    local days = listed / perDay
    local rec = FS.ask('Selling', 'record', item) or {}
    days = days * (1 + (rec.streak or 0))
    local fall = 1
    if (p.trend or 0) < 0 then fall = math.max(F.FALL_FLOOR, 1 + p.trend / 100) end
    local net = math.floor(usual * (1 - F.CUT) * fall)
    local take = perDay / 24 / split(item, memo)
    if days <= F.FAST_DAYS then return math.max(vendor, net), 'fast', take, days end
    if days <= F.SLOW_DAYS then return math.max(vendor, math.floor(net / 2)), 'slow', take, days end
    return vendor, 'flooded', take, days
end

-- Copper an hour from `perHour` of an item an hour: the house takes no more an hour than it sells; the rest goes at the
-- vendor's price.
function F.rateOf(item, perHour, memo)
    item = tostring(item)
    local w = memo and memo[item]
    if not w then
        local v, how, take = F.worth(item, memo)
        w = {v = v, how = how, take = take, vendor = vendorOf(item)}
        if memo then memo[item] = w end
    end
    if (w.how == 'fast' or w.how == 'slow') and w.take and perHour > w.take then
        return w.take * w.v + (perHour - w.take) * w.vendor
    end
    return perHour * w.v
end

--------------------------------------------------------------------------------------------------------- who farms
-- {key, level, side 'A'|'H', skills = {Mining = rank, ...}, kinds = {mine = rank, ...}, keepOut = {[area] = true}}.
function F.who(key)
    key = key or me()
    local c = FS.ask('Characters', 'char', key) or {}
    local skills, kinds = {}, {}
    for prof, kind in pairs(F.SKILL_KIND) do
        local rank = FS.ask('Characters', 'skill', prof, key)
        if rank and rank > 0 then skills[prof] = rank; kinds[kind] = rank end
    end
    local side = c.side or (key == me() and FS.game.side()) or 'A'
    return {key = key, level = c.level or 1, side = side, skills = skills, kinds = kinds, keepOut = F.KEEP_OUT[side] or {}}
end

-- The other side's zones by name (FarmData area ids, named by the Drops plug).
local keepOutNames = {}
local function keepOutName(side, zone)
    if not zone then return false end
    local set = keepOutNames[side]
    if not set then
        set = {}
        for area in pairs(F.KEEP_OUT[side] or {}) do
            local z = FS.ask('Drops', 'zone', area)
            if z and z.name then set[z.name] = true end
        end
        keepOutNames[side] = set
    end
    return set[zone] == true
end
F.keepOutName = keepOutName

------------------------------------------------------------------------------------------------ the farm log
-- FARM-02, FARM-03, FARM-15: every loot window from a place he can go back to is recorded with where it came from (the
-- mob, the node, the skin, the water), the zone and spot, the coin, the items and the seconds since the last loot
-- (Q-LOOT-05..08). Kept summed by spot for the account (each spot's measure), and each character's last 2 hours of
-- loots (FARM-11).
local seen, looted, cast, lastAt, open = {}, {}, nil, nil, nil
local pending, said = {}, {}

local function noteUnit(unit)
    local u = FS.game.unitSeen(unit)
    if u then seen[u.guid] = {name = u.name, level = u.level, at = now()} end
end

-- Where a loot window's loot comes from: {kind, id, name, level}.
function F.source(guid)
    local recent = cast and now() - (cast.at or 0) <= F.CAST_AGE and cast or nil
    if FS.game.fishingLoot() or (recent and recent.kind == 'fish') then return {kind = 'fish', id = 0, name = 'Fishing'} end
    local gk, id = FS.game.guidInfo(guid)
    if gk == 'Creature' or gk == 'Vehicle' then
        local s = seen[guid]
        -- FARM-15a: a pocket picked is neither the mob's drop nor its skin: the session only, and the corpse next is its own
        if recent and recent.kind == 'pickpocket' then
            cast = nil
            return {kind = 'pickpocket', id = id, name = (s and s.name) or recent.target, level = s and s.level}
        end
        local skin = (recent and recent.kind == 'skin') or looted[guid] ~= nil          -- Q-LOOT-07
        if not skin then looted[guid] = now() end
        return {kind = skin and 'skin' or 'mob', id = id, name = (s and s.name) or (recent and recent.target),
                level = s and s.level}
    end
    if gk == 'GameObject' then
        local kind = recent and (recent.kind == 'herb' or recent.kind == 'mine') and recent.kind or 'other'
        return {kind = kind, id = id, name = recent and recent.target or nil}
    end
    return {kind = 'item', id = 0}                                                       -- Q-LOOT-07: no place
end

function F.spotKey(kind, npc, name, zone)
    kind = kind == 'skin' and 'mob' or kind
    if kind == 'herb' or kind == 'mine' then return kind .. ':' .. tostring(name or '?') .. ':' .. tostring(zone or '?') end
    return kind .. ':' .. tostring(npc or 0) .. ':' .. tostring(zone or '?')
end

-- The spot's sums: {kind, npc, name, zone, map, sx, sy, np, loots, timed, secs, coin, items, skins, lv, ln, at}.
local function addToSpot(rec)
    local a = account()
    a.spots = a.spots or {}
    local key = F.spotKey(rec.kind, rec.npc, rec.name, rec.zone)
    local s = a.spots[key]
    local kind = rec.kind == 'skin' and 'mob' or rec.kind
    if not s then
        s = {kind = kind, npc = rec.npc, zone = rec.zone, map = rec.place and rec.place.map, sx = 0, sy = 0, np = 0,
             loots = 0, timed = 0, secs = 0, coin = 0, items = {}, skins = {}, lv = 0, ln = 0}
        a.spots[key] = s
    end
    if rec.name and rec.name ~= '' and not s.name then s.name = rec.name end
    if rec.kind == 'skin' then
        for _, it in ipairs(rec.items or {}) do s.skins[it.item] = (s.skins[it.item] or 0) + (it.count or 1) end
    else
        s.loots = s.loots + 1
        if rec.secs and rec.secs > 0 and rec.secs <= F.GAP then s.timed, s.secs = s.timed + 1, s.secs + rec.secs end
        s.coin = s.coin + (rec.money or 0)
        for _, it in ipairs(rec.items or {}) do s.items[it.item] = (s.items[it.item] or 0) + (it.count or 1) end
        if (rec.level or 0) > 0 then s.lv, s.ln = s.lv + rec.level, s.ln + 1 end
    end
    local p = rec.place
    if p and p.x and p.y and p.map == s.map then s.sx, s.sy, s.np = s.sx + p.x, s.sy + p.y, s.np + 1 end
    s.at = rec.at
    return key
end

local function keepRecent(rec, key)
    local s = mine()
    s.recent = s.recent or {}
    local items = {}
    for _, it in ipairs(rec.items or {}) do items[it.item] = (items[it.item] or 0) + (it.count or 1) end
    s.recent[#s.recent + 1] = {at = rec.at, key = key, items = items}
    local cut = clock() - F.RECENT
    while #s.recent > 0 and (s.recent[1].at < cut or #s.recent > F.LOG_KEEP) do table.remove(s.recent, 1) end
end

F:listen('PLAYER_TARGET_CHANGED', function() noteUnit('target') end)
F:listen('UPDATE_MOUSEOVER_UNIT', function() noteUnit('mouseover') end)
-- 11-29 (Idlewood's Wetlands trip: 32 ore picks logged, not one herb, his bags full of herbs, 70s an hour): a cast
-- whose target is a herb or ore node by name is that pick whatever the spell is called (a druid gathers in form); the
-- spell names of the last gathering casts are kept for Send debug (F.CASTS_KEPT).
-- FARM-15b (11-29: "5. yes"): the run rates measured before herb picks were counted are let go once (the Wetlands trip
-- counted 67s an hour with every herb missing)
F.HERB_FIX = 1795977515      -- 11-29 11:38, when herb picks began to count
F:listen('Core.ready', function()
    local a = account()
    if a.herbFixDone then return end
    for k, r in pairs(a.rates or {}) do
        if tostring(k):find('^run:') and (tonumber(r.at) or 0) < F.HERB_FIX then a.rates[k] = nil end
    end
    a.herbFixDone = true
end)
F.CASTS_KEPT = 10
local castNames = {}
F:listen('UNIT_SPELLCAST_SENT', function(unit, target, _, spellId)
    if unit ~= 'player' then return end
    -- OTHER-14r (12-03, Lenna's taint log: "An attempt to compare a secret value was blocked because of taint from
    -- ForeverSquire - Modes/Farming.lua:288"): the cast's target name can be a secret: read as nothing
    target = FS.game.str(target)
    local name = FS.game.spellName(spellId)
    local kind = name and F.GATHER[name] or nil
    if not kind and target then
        local n = FS.ask('Drops', 'node', target)
        if n and (n.kind == 'herb' or n.kind == 'mine') then kind = n.kind end
    end
    cast = {kind = kind, target = target, at = now()}
    if kind == 'herb' or kind == 'mine' then
        castNames[#castNames + 1] = string.format('%s on %s (%s)', tostring(name), tostring(target), kind)
        while #castNames > F.CASTS_KEPT do table.remove(castNames, 1) end
    end
end)
F:answer('castNames', function() return castNames end)
F:listen('PLAYER_ENTERING_WORLD', function()
    local t = now()
    for g, s in pairs(seen) do if t - (s.at or 0) > F.SEEN_AGE then seen[g] = nil end end
    looted = {}                                                                         -- Q-LOOT-07: a session's
end)

F:listen('LOOT_OPENED', function()
    noteUnit('target')
    local items = {}
    for _, l in ipairs(FS.game.lootItems() or {}) do
        if l.item then items[#items + 1] = {item = l.item, count = l.count or 1} end
    end
    open = {at = now(), money = FS.game.money(), items = items, src = F.source(FS.game.lootSource()),
            pos = FS.game.position() or {}}
end)

F:listen('LOOT_CLOSED', function()
    local o = open
    open = nil
    if not o then return end
    local coin = math.max(0, FS.game.money() - (o.money or 0))                           -- Q-LOOT-08
    if #o.items == 0 and coin == 0 then return end
    local s, p = o.src or {kind = 'item'}, o.pos or {}
    if s.kind == 'pickpocket' then                                                       -- FARM-15a: the session only
        F.toSession({money = coin > 0 and coin or nil, items = o.items})
        for _, it in ipairs(o.items) do pending[it.item] = now() end
        return
    end
    if not F.PLACE_KIND[s.kind or ''] then return end                                    -- FARM-15
    local dt
    if s.kind ~= 'skin' then                                                             -- a skin is the mob's own time
        dt = lastAt and math.floor(o.at - lastAt + 0.5) or nil
        if dt and (dt <= 0 or dt > F.GAP) then dt = nil end
        lastAt = o.at
    end
    local rec = {at = clock(), char = me(), kind = s.kind, npc = s.id, name = s.name, level = s.level,
                 money = coin > 0 and coin or nil, secs = dt, items = #o.items > 0 and o.items or nil,
                 place = p.map and p.x and {map = p.map, x = math.floor(p.x * 100 + 0.5) / 100,
                                            y = math.floor(p.y * 100 + 0.5) / 100} or nil,
                 zone = p.zone, sub = p.sub ~= '' and p.sub or nil}
    local key = addToSpot(rec)
    keepRecent(rec, key)
    F.spotsAt, F.wantsList = nil, nil
    F:announce('looted', rec)
    if not F.session() then F.autoStart(rec) end                                        -- FARM-29
    F.toSession(rec)
    F.keepPick(rec)
    for _, it in ipairs(o.items) do pending[it.item] = now() end                         -- FARM-25
    F.changed()
end)

-------------------------------------------------------------------------------------------- measured spots
-- FARM-03, FARM-08, FARM-10: a measured spot for a character, or nil: a mob in its level range, a node or water of a
-- gathering skill it has; a skin counts for one who skins.
function F.measuredFor(key, s, who, memo)
    if not (s.timed >= F.MIN_LOOTS and s.secs >= F.MIN_SECONDS) then return nil end
    local level = s.ln > 0 and math.floor(s.lv / s.ln + 0.5) or nil
    if s.kind == 'mob' and level and (level > who.level + F.LEVEL_ABOVE or level < who.level - F.LEVEL_BELOW) then return nil end
    if s.kind ~= 'mob' and not who.kinds[s.kind] then return nil end
    if keepOutName(who.side, s.zone) then return nil end
    local each = s.secs / s.timed
    local hours = each * s.loots / 3600
    if hours <= 0 then return nil end
    local function rateOf(items)
        local total, best, bestV = 0, nil, 0
        for item, n in pairs(items) do
            local v = F.rateOf(item, n / hours, memo)
            total = total + v
            if v > bestV then best, bestV = item, v end
        end
        return total, best, bestV
    end
    local itemsV, best, bestV = rateOf(s.items)
    local skinV, skinBest, skinBestV = 0, nil, 0
    if who.kinds.skin then skinV, skinBest, skinBestV = rateOf(s.skins) end
    local perHour = s.coin / hours + itemsV + skinV
    if perHour <= 0 then return nil end
    local under
    if s.kind == 'mob' and s.loots >= F.GUIDE_LOOTS then                                    -- FARM-10
        local u = FS.ask('Drops', 'unit', s.npc)
        local drops = u and u.drops or {}
        local top, chance = nil, 0
        for i = 1, #drops - 1, 2 do if (drops[i + 1] or 0) > chance then top, chance = tostring(drops[i]), drops[i + 1] end end
        if top and (s.items[top] or 0) < s.loots * chance / 100 * F.UNDER_GUIDE then under = top end
    end
    local place = s.map and s.np > 0 and {map = s.map, x = s.sx / s.np, y = s.sy / s.np} or nil
    return {key = key, kind = s.kind, npc = s.npc, name = s.name, zone = s.zone, level = level, place = place,
            perHour = perHour, measured = 'loot', loots = s.loots, best = (skinBestV > bestV) and skinBest or best,
            underGuide = under}
end

-------------------------------------------------------------------------------------------------- the spots
-- How a spot reads: "Kill Defias Thug in Westfall", "Fish in Stranglethorn Vale".
function F.label(r)
    local verb = F.VERB[r.kind] or 'Farm'
    local where = r.zone or '?'
    if r.kind == 'fish' then return 'Fish in ' .. where end
    local name = r.name or (r.level and ('level ' .. r.level .. ' mobs')) or 'mobs'
    return verb .. ' ' .. name .. ' in ' .. where
end

local function here() return FS.ask('Travel', 'here') or {} end
local function tripOf(place, zone)
    if place and place.map and place.x then
        local m = FS.ask('Travel', 'minutes', place)
        if m then return m end
    end
    local h = here()
    if zone and (zone == h.zone or zone == h.sub) then return 0 end
    return F.FAR_TRIP
end

-- A spot's sessions (his own measure): copper an hour once 10 minutes are known, else nil.
function F.rate(key)
    local r = account().rates
    if key then
        local e = r and r[key]
        if e and (e.minutes or 0) >= F.MEASURED_MINUTES then return math.floor(e.copper * 60 / e.minutes + 0.5) end
        return nil
    end
    local best                                                    -- no key: his farming rate, the best spot measured
    for k in pairs(r or {}) do
        local v = F.rate(k)
        if v and (not best or v > best) then best = v end
    end
    return best
end

-- FARM-03, FARM-07..12: the spots for a character, best first. Each: {key, kind, npc, name, zone, place, perHour,
-- measured ('session'|'loot') or estimate, best, trip, score, here, label, by}.
function F.spots(key)
    key = key or me()
    local h = here()
    if key == me() and F.spotsAt and now() - F.spotsAt < F.SPOTS_KEEP and F.spotsMap == h.map then return F.spotsList end
    local who = F.who(key)
    local memo = {}
    F.memo = memo                       -- the method modules' worth asks share it while the spots are worked out
    local out, seenKey = {}, {}
    for k, s in pairs(account().spots or {}) do
        local row = F.measuredFor(k, s, who, memo)
        if row then out[#out + 1] = row; seenKey[k] = true end
    end
    for _, name in ipairs(FS.answering('farmSpots')) do
        for _, e in ipairs(FS.ask(name, 'farmSpots', key, who) or {}) do
            if e.key and not seenKey[e.key] and (e.perHour or 0) > 0 then         -- FARM-03: what he earned replaces it
                local c = {}
                for kk, v in pairs(e) do c[kk] = v end
                c.estimate, c.by = true, name
                out[#out + 1] = c
                seenKey[e.key] = true
            end
        end
    end
    for _, r in ipairs(out) do
        local m = F.rate(r.key)
        if m then r.perHour, r.measured, r.estimate = m, 'session', nil end
        r.trip = tripOf(r.place, r.zone)
        r.score = r.perHour * F.SESSION / (F.SESSION + r.trip)
        r.here = (r.zone ~= nil and (r.zone == h.zone or r.zone == h.sub)) or nil
        if r.here then r.score = r.score * F.HERE_WEIGHT end                     -- FARM-12
        r.label = r.label or F.label(r)
    end
    F.memo = nil
    table.sort(out, function(a, b)
        if a.score ~= b.score then return a.score > b.score end
        return a.key < b.key
    end)
    if key == me() then F.spotsList, F.spotsAt, F.spotsMap = out, now(), h.map end
    return out
end

------------------------------------------------------------------------------------- where an item comes from
-- FARM-11, FARM-12, FARM-14: where an item comes from for a character that needs `count`: his own loot of the last 2
-- hours first however few kills, then what the account's loot measured and the method modules' ways, quickest first
-- with the trip counted, the zone he is in counting double; mobs far over his level and the other side's lands last.
-- Each row: {text, kind, zone, place, perHour (units an hour), measured, recent, here, far, tooHigh, minutes, by}.
function F.where(item, count, key)
    key = key or me()
    item = tostring(item)
    local who = F.who(key)
    local h = here()
    local out, seenSpot = {}, {}
    local recent = {}
    for _, r in ipairs(key == me() and (mine().recent or {}) or {}) do
        if r.items and r.items[item] and r.at >= clock() - F.RECENT then recent[r.key] = true end
    end
    for k, s in pairs(account().spots or {}) do
        local n = (s.items[item] or 0) + (s.skins[item] or 0)
        local isRecent = recent[k] ~= nil
        if n > 0 and (s.timed > 0 or isRecent) and F.PLACE_KIND[s.kind] then
            local each = s.timed > 0 and s.secs / s.timed or 40
            local hours = math.max(each * s.loots / 3600, 0.01)
            local verb = (s.skins[item] or 0) > 0 and 'Skin' or (F.VERB[s.kind] or 'Kill')
            local level = s.ln > 0 and math.floor(s.lv / s.ln + 0.5) or nil
            local text = s.kind == 'fish' and ('Fish in ' .. tostring(s.zone))
                or (verb .. ' ' .. tostring(s.name or (level and ('level ' .. level .. ' mobs')) or 'mobs') .. ' in ' .. tostring(s.zone))
            out[#out + 1] = {text = text, kind = s.kind, zone = s.zone, level = level, measured = true, recent = isRecent or nil,
                             place = s.map and s.np > 0 and {map = s.map, x = s.sx / s.np, y = s.sy / s.np} or nil,
                             perHour = n / hours, by = 'Farming'}
            seenSpot[tostring(s.name) .. '|' .. tostring(s.zone)] = true
        end
    end
    for _, name in ipairs(FS.answering('farmWhere')) do
        for _, e in ipairs(FS.ask(name, 'farmWhere', item, count, key, who) or {}) do      -- units an hour, no gold
            if not seenSpot[tostring(e.name) .. '|' .. tostring(e.zone)] then
                local c = {}
                for kk, v in pairs(e) do c[kk] = v end
                c.by = name
                out[#out + 1] = c
            end
        end
    end
    for _, o in ipairs(out) do
        o.trip = tripOf(o.place, o.zone)
        o.minutes = o.trip + (count or 1) / math.max(o.perHour or 0, 0.01) * 60
        o.here = (o.zone ~= nil and (o.zone == h.zone or o.zone == h.sub)) or nil
        o.rank = o.here and o.minutes / F.HERE_WEIGHT or o.minutes               -- FARM-12
        if o.far then o.text = o.text .. (who.side == 'H' and ' (Alliance land)' or ' (Horde land)') end
    end
    table.sort(out, function(a, b)
        local la, lb = (a.far and 2 or 0) + (a.tooHigh and 1 or 0), (b.far and 2 or 0) + (b.tooHigh and 1 or 0)
        if la ~= lb then return la < lb end
        if (a.recent or false) ~= (b.recent or false) then return a.recent == true end   -- FARM-11
        if a.rank ~= b.rank then return a.rank < b.rank end
        return a.text < b.text
    end)
    return out
end

------------------------------------------------------------------------------------------ what we need to farm
-- FARM-01: the plans' wants this character gathers or kills for, apart from farming for gold. Every module that wants
-- something farmed answers `farmWants (key)`: {{item, count, why}}. FARM-18: green or "Scarce" is bought at the house
-- while it has a price, never farmed. FARM-20: what another character holds comes by mail. FARM-17: an ask is at most
-- an hour of its quickest way, never days. FARM-22, FARM-23: a character that only gathers gathers for the others, and
-- one with the profession gathers for those without it. Each: {item, name, count, need (all of it), why, for, ways, by}.
local function buyOnly(item)
    local it = FS.ask('Item data', 'item', FS.game.itemId(item))
    if not it then return true end                                                  -- Q-ITEM-02: decide nothing
    local learned = FS.ask('Item data', 'learned', tostring(item))
    if (it.quality or 0) < 2 and not (learned and learned.scarce) then return false end
    return FS.ask('House prices', 'usual', tostring(item)) ~= nil
end
local asked
-- FARM-20: what the other characters hold beyond what they want farmed themselves comes by mail.
local function othersHold(item, key)
    local n = 0
    for k in pairs(FS.ask('Characters', 'all') or {}) do
        if k ~= key and not FS.ask('Characters', 'resting', k) then
            local held = FS.ask('Characters', 'count', tostring(item), nil, k) or 0
            if held > 0 then
                for _, w in ipairs(asked(k)) do if w.item == tostring(item) then held = held - w.count end end
                n = n + math.max(0, held)
            end
        end
    end
    return n
end
F.GATHERING = {Herbalism = true, Mining = true, Skinning = true}
F.PRIMARY = {Alchemy = true, Blacksmithing = true, Enchanting = true, Engineering = true, Leatherworking = true,
             Tailoring = true, Jewelcrafting = true, Herbalism = true, Mining = true, Skinning = true}
-- FARM-22: a character whose primary professions are only gathering ones (at least one).
function F.isGatherer(key)
    local any = false
    for name, s in pairs(FS.ask('Characters', 'skills', key) or {}) do
        if F.PRIMARY[name] and type(s) == 'table' and (s.rank or 0) > 0 then
            if not F.GATHERING[name] then return false end
            any = true
        end
    end
    return any
end

-- PROF-22 (quest-crafts-done, 11-15: "Blacksmithing quest supplying the front and gearing redridge need to be done even
-- i buy them in the ah because its cheaper"): a quest in his log asking for something one of ours makes gets made. The
-- materials its crafts still need that nothing sells (no vendor, no house price), or that the house sells while his gold
-- does not cover them (MONEY-22), are farmed by the maker: {{item, count, why}} for that maker. A part one of our
-- recipes makes is followed to its own parts, two deep. Making the craft and buying at the house are Quests' (PROF-22's
-- other half); once Quests answers `farmWants` itself, this steps aside.
F.QUEST_DEPTH = 2
local function lowerName(s) return tostring(s or ''):lower() end
local function makerOf(item)
    for _, r in ipairs(FS.ask('Recipe data', 'madeBy', item) or {}) do
        for _, c in ipairs(FS.ask('Craft routes', 'playing') or {me()}) do
            if FS.ask('Professions', 'knowsRecipeFor', item, c, r.prof) == true then return c, r end
        end
    end
end
function F.questCrafts(key)
    for _, name in ipairs(FS.answering('farmWants')) do if name == 'Quests' then return {} end end
    local out, spend = {}, FS.ask('Gold', 'spendable') or 0
    local function part(item, n, maker, depth, why)
        item = tostring(item)
        n = n - (FS.ask('Characters', 'count', item, nil, maker) or 0)
        if n <= 0 then return end
        local b = FS.ask('Craft routes', 'base', item)
        if b and b.how == 'vendor' then return end                                 -- a vendor sells it: bought there
        if b and b.how == 'house' and (b.cost or 0) * n <= spend then spend = spend - (b.cost or 0) * n; return end
        local m, r = makerOf(tonumber(item))
        if m == maker and r and depth < F.QUEST_DEPTH then
            local crafts = math.ceil(n / math.max(1, r.c or 1))
            for _, g in ipairs(r.r or {}) do part(g[1], crafts * (g[2] or 1), maker, depth + 1, why) end
            return
        end
        out[#out + 1] = {item = item, count = n, why = why .. (b and ', the house while your gold does not cover it (MONEY-22)'
            or ', nothing sells it (PROF-22)'), by = 'Quests'}
    end
    for _, e in ipairs(FS.ask('Quests', 'log') or {}) do
        local q = not e.complete and FS.ask('Quest data', 'quest', e.id)
        for _, id in ipairs(q and q.i or {}) do
            local maker, r = makerOf(id)
            if maker == key and r then
                local name, need, have = itemName(id), q.ic and q.ic[id], nil
                for _, o in ipairs(e.objs or {}) do
                    if lowerName(o.name) == lowerName(name) then need, have = o.need or need, o.have; if o.done then need = 0 end end
                end
                have = have or (FS.ask('Characters', 'count', tostring(id), nil, me()) or 0)
                local missing = (need or 0) - have
                if missing > 0 then
                    local crafts = math.ceil(missing / math.max(1, r.c or 1))
                    for _, g in ipairs(r.r or {}) do
                        part(g[1], crafts * (g[2] or 1), maker, 1, string.format('For the quest %s: %d %s to make', tostring(e.title), missing, name))
                    end
                end
            end
        end
    end
    return out
end

-- MONEY-22: the house buys Gold leaves unpaid that Farming can farm (Gold marks them `gathered`, FARM-19: every buy of
-- that material), his own only (Gold plans the character playing).
local function shortPurse(key)
    if key ~= me() then return {} end
    local out, by = {}, {}
    for _, a in ipairs(FS.ask('Gold', 'plan') or {}) do
        if a.gathered and a.item and (a.count or 0) > 0 then
            local e = by[a.item]
            if not e then
                e = {item = tostring(a.item), count = 0, by = 'Gold',
                     why = 'The house has it, but the gold does not cover it: gathered or farmed instead (MONEY-22)'}
                by[a.item] = e
                out[#out + 1] = e
            end
            e.count = e.count + a.count
        end
    end
    return out
end

local askedPass                    -- one F.wants() pass asks each character once
function asked(key)
    if askedPass and askedPass[key] then return askedPass[key] end
    local out, n = {}, {}
    local function add(w, by)
        if w.item and (w.count or 0) > 0 then
            local item = tostring(w.item)
            out[#out + 1] = {item = item, count = w.count, why = w.why, by = by}
            n[item] = (n[item] or 0) + w.count
        end
    end
    for _, name in ipairs(FS.answering('farmWants')) do
        for _, w in ipairs(FS.ask(name, 'farmWants', key) or {}) do add(w, name) end
    end
    for _, w in ipairs(F.questCrafts(key)) do add(w, 'Quests') end
    -- a short purse's buy the plans already ask farmed is the same need: only what goes beyond them is added
    for _, w in ipairs(shortPurse(key)) do
        local extra = w.count - (n[w.item] or 0)
        if extra > 0 then add({item = w.item, count = extra, why = w.why}, 'Gold') end
    end
    if askedPass then askedPass[key] = out end
    return out
end

-- Whether this character would farm an item: not bought only (FARM-18) and some way of his reaches it (Gold asks it of a
-- material it leaves unpaid, MONEY-22).
function F.farms(item, key)
    item = tostring(item)
    if buyOnly(item) then return false end
    return #F.where(item, 1, key or me()) > 0
end

F.WANTS_KEEP = 30           -- seconds his wants stand, unless his bags change or he loots (ours)
function F.wants(key)
    key = key or me()
    if key == me() and F.wantsList and now() - F.wantsAt < F.WANTS_KEEP then return F.wantsList end
    askedPass = {}                     -- set again at every pass, so an error never leaves an old one standing
    local by, out = {}, {}
    local function add(w, forKey)
        local e = by[w.item .. '|' .. tostring(forKey)]
        if not e then
            e = {item = w.item, name = itemName(w.item), need = 0, why = w.why, by = w.by, forChar = forKey}
            by[w.item .. '|' .. tostring(forKey)] = e
            out[#out + 1] = e
        end
        e.need = e.need + w.count
    end
    for _, w in ipairs(asked(key)) do add(w, nil) end
    if key == me() then
        -- FARM-22, FARM-23: the others' wants of what this character gathers
        local who = F.who(key)
        local gatherer = F.isGatherer(key)
        for k in pairs(FS.ask('Characters', 'all') or {}) do
            if k ~= key and not FS.ask('Characters', 'resting', k) then
                for _, w in ipairs(asked(k)) do
                    local kind = FS.ask('Gathering', 'gives', w.item)
                    local prof = kind == 'mine' and 'Mining' or kind == 'herb' and 'Herbalism' or nil
                    if prof and who.skills[prof] and (gatherer or not FS.ask('Characters', 'skill', prof, k)) then add(w, k) end
                end
            end
        end
    end
    local kept = {}
    for _, e in ipairs(out) do
        if not buyOnly(e.item) then                                                    -- FARM-18
            local n = e.need - othersHold(e.item, e.forChar or key)                     -- FARM-20
            if n > 0 then
                e.need = n
                e.ways = F.where(e.item, n, key)
                local best = e.ways[1]
                -- FARM-17: doable now: no more than an hour of its quickest way
                local most = best and math.max(1, math.floor(best.perHour or 1)) or n
                e.count = math.min(n, most)
                kept[#kept + 1] = e
            end
        end
    end
    table.sort(kept, function(a, b)
        if (a.forChar == nil) ~= (b.forChar == nil) then return a.forChar == nil end       -- his own first
        if a.count ~= b.count then return a.count < b.count end                          -- PROF-71: the easiest first
        return a.item < b.item
    end)
    askedPass = nil
    if key == me() then F.wantsList, F.wantsAt = kept, now() end
    return kept
end

---------------------------------------------------------------------------------------------------- the pick
-- FARM-06, FARM-13: what he picked, while it lasts (pickHours from the pick or its last loot in its zone).
function F.picked()
    local p = mine() and mine().pick
    if type(p) ~= 'table' then return nil end
    if clock() - (p.at or 0) > F:setting('pickHours') * 3600 then
        mine().pick = nil
        return nil
    end
    return p
end

local function placeOf(p)
    return p and p.map and p.x and {map = p.map, x = p.x, y = p.y, name = p.name} or nil
end

function F.pickSpot(spot)
    if not spot then return false end
    local p = spot.place
    mine().pick = {kind = 'spot', key = spot.key, label = spot.label or F.label(spot), zone = spot.zone,
                   place = placeOf(p and {map = p.map, x = p.x, y = p.y, name = spot.zone}), perHour = spot.perHour,
                   estimate = spot.estimate, measured = spot.measured, item = spot.best, at = clock()}
    mine().noAuto = nil
    F.changed(true)
    FS.game.say('Farm: ' .. tostring(mine().pick.label) .. (spot.perHour and (' (about ' .. money(spot.perHour) .. ' an hour'
        .. (spot.estimate and ', an estimate' or '') .. ')') or '') .. '.')
    return true
end

function F.pickWant(want, way)
    if not (want and way) then return false end
    local p = way.place
    mine().pick = {kind = 'item', key = 'item:' .. want.item, item = want.item, name = want.name, count = want.count,
                   label = way.text, zone = way.zone, place = placeOf(p and {map = p.map, x = p.x, y = p.y, name = way.zone}),
                   perHour = way.perHour, forChar = want.forChar, at = clock()}
    mine().noAuto = nil
    F.changed(true)
    FS.game.say(string.format('Farm: %s for %d %s.', tostring(way.text), want.count, tostring(want.name)))
    return true
end

-- FARM-32: a run of the run planner picked (Services/RunPlan.lua): its zone and area, the trip there, and its first plan
-- item counted down by the session (FARM-28). `run` is the run as the planner gave it, kept for its mid-run checks.
F.KIND_WORDS = {both = 'herbs and ore', herb = 'herbs', mine = 'ore'}
function F.pickRun(run)
    if not (run and run.zone and run.place) then return false end
    local first = run.plan and run.plan[1]
    local p = run.place
    local keep = {key = run.key, zone = run.zone, kinds = run.kinds, goal = run.goal, nodes = run.nodes, spots = run.spots,
                  spotCount = run.spotCount, lap = run.lap, minutes = run.minutes, place = run.place, radius = run.radius,
                  nodesExpected = run.nodesExpected, gold = run.gold, center = run.center, plan = run.plan, skillTo = run.skillTo,
                  kills = run.kills}                                     -- FARM-52: the fights the run counts on
    mine().pick = {kind = 'run', key = run.key, label = string.format('Gather %s%s in %s', F.KIND_WORDS[run.kinds or 'both']
                       or 'herbs and ore', (run.kills and #run.kills > 0) and ' and kill' or '', tostring(run.zone)), zone = run.zone,
                   place = placeOf({map = p.map, x = p.x, y = p.y, name = run.zone}),
                   perHour = run.minutes and run.minutes > 0 and math.floor((run.gold or 0) * 60 / run.minutes) or nil,
                   estimate = not run.measured or nil, item = first and first.item or nil, count = first and first.need or nil,
                   name = first and itemName(first.item) or nil, run = keep, at = clock()}
    mine().noAuto = nil
    F.changed(true)
    return true
end

-- FARM-52 (11-29: "when i'm farming can you add icons to the mobs i'm supposed to kill ... or is it just anything i
-- kill?"): the mobs the pick counts on: a mob spot's own mob, a run's fights worth their time (nothing else is worth the
-- time of a fight there). {[npc id] = {text, perKill}}.
function F.killNpcs()
    local p = F.picked()
    local out = {}
    if not p then return out end
    if p.kind == 'spot' then
        local npc = tonumber(tostring(p.key or ''):match('^mob:(%d+):'))
        if npc then out[npc] = {text = 'Farm this' .. (p.perHour and (': about ' .. money(p.perHour) .. ' an hour') or ''),
                                name = p.name} end
    elseif p.kind == 'run' and p.run then
        for _, k in ipairs(p.run.kills or {}) do
            local npc = tonumber(k.npc)
            if npc then out[npc] = {text = 'Worth killing: about ' .. money(k.perKill or 0), perKill = k.perKill, name = k.name} end
        end
    end
    return out
end
F:answer('killNpcs', F.killNpcs)

function F.unpick()
    if mine() then mine().pick = nil end
    F.changed(true)
end

-- FARM-06: a loot in the picked zone keeps the pick.
function F.keepPick(rec)
    local p = F.picked()
    if not p or not rec.zone or rec.zone ~= p.zone or clock() - (p.at or 0) < F.PICK_REFRESH then return end
    p.at = clock()
end

------------------------------------------------------------------------------------------------- the session
-- FARM-04, FARM-05, FARM-28, FARM-29: a session times the farming and counts what it brings; it stops by itself at a
-- hearth, in a city (a capital or a town with a bank, once it has been out of one) and at a logout. In the character's
-- saved section, so a reload keeps it (Q-SV-04).
function F.session() local s = mine() and mine().session; return type(s) == 'table' and s or nil end

local function inTown() return FS.ask('Travel', 'inTown') == true end
local bankSpots
-- FARM-05: a city is a capital, or a town with a bank (PROF-01a).
local function inCity()
    local h = here()
    if not h.map or h.instance then return false end
    if FS.game.CAPITALS[h.map] then return true end
    if not inTown() then return false end
    if not bankSpots then
        bankSpots = {}
        -- World's bank spots: the guide's bankers and the banks he met (with no NPC too), so a bank he found counts
        local spots = FS.ask('World', 'spots', 'bank')
        if spots then
            for _, b in ipairs(spots) do
                if b.map and b.x then bankSpots[#bankSpots + 1] = {map = b.map, x = b.x, y = b.y} end
            end
        else
            for _, id in ipairs(FS.ask('World', 'places', 'bank') or {}) do
                local n = FS.ask('World', 'npc', id)
                if n and n.map and n.x then bankSpots[#bankSpots + 1] = {map = n.map, x = n.x, y = n.y} end
            end
        end
    end
    local reach = FS.setting('Travel', 'townYards') or 150
    for _, b in ipairs(bankSpots) do
        local d = FS.ask('Travel', 'yards', b)
        if d and d <= reach then return true end
    end
    return false
end

-- A bank or house he meets is recorded by World at once (it says `World.places`): the city test reads it again.
F:listen('World.places', function() bankSpots = nil end)

function F.goalFor(pick, base)
    if not (pick and (pick.kind == 'item' or pick.kind == 'run') and pick.item) then return nil end
    local n = pick.count
    for _, e in ipairs(F.wants()) do if e.item == pick.item and e.forChar == pick.forChar then n = e.count; break end end
    if not n or n <= 0 then return nil end
    return {item = pick.item, name = pick.name or itemName(pick.item), count = n, base = base or 0}
end
function F.got(s)
    local g = s and s.goal
    if not g then return nil end
    return math.max(0, ((s.loot or {})[g.item] or 0) - (g.base or 0))
end

function F.start(how)
    if F.session() then return false end
    local pick = F.picked()
    local t = clock()
    local goal = F.goalFor(pick)
    mine().session = {start = t, last = t, coin = 0, loot = {}, loots = 0, wasOut = not inTown(), zone = here().zone,
                      key = pick and pick.key, label = pick and pick.label, goal = goal}
    mine().noAuto = nil
    local what = goal and string.format(' Counting %s: 0 of %d.', tostring(goal.name), goal.count) or ''
    FS.game.say((how == 'auto' and 'Farm session started with your first kill here.' or 'Farm session started.') .. what
        .. ' It stops at a hearth, in a city or at logout; Stop ends it too.')
    F:announce('session', mine().session)
    F.changed()
    return true
end

-- FARM-29: with a farm pick followed, the first kill (or skin, herb, ore, catch) in its zone, out of a town, starts the
-- session and counts in it; a session he stopped himself does not start again by itself until he picks again.
function F.autoStart(rec)
    local p = F.picked()
    if not (p and p.zone and rec and rec.zone == p.zone and F.PLACE_KIND[rec.kind or '']) or inTown() then return false end
    if mine().noAuto and mine().noAuto == tostring(p.key) .. '|' .. tostring(p.at) then return false end
    return F.start('auto')
end

function F.toSession(rec)
    local s = F.session()
    if not s then return end
    s.loots = s.loots + 1
    s.coin = s.coin + (rec.money or 0)
    local parts = {}
    for _, it in ipairs(rec.items or {}) do
        s.loot[it.item] = (s.loot[it.item] or 0) + (it.count or 1)
        if #parts < 3 then parts[#parts + 1] = '+' .. (it.count or 1) .. ' ' .. itemName(it.item) end
    end
    if (rec.money or 0) > 0 then parts[#parts + 1] = money(rec.money) end
    if #parts > 0 then s.lastText = table.concat(parts, ', ') end
    s.last = clock()
    -- FARM-28: the goal's count said at each pickup of it; once at the goal, a chat line (no sound: OTHER-12)
    local g = s.goal
    if g then
        local hit = false
        for _, it in ipairs(rec.items or {}) do if it.item == g.item then hit = true end end
        if hit then
            local got = F.got(s)
            if got >= g.count and not g.done then
                g.done = true
                FS.game.say(string.format('Done: %d %s for your plans (%d min). Press the farm row for the next batch, or hearth home.',
                    g.count, tostring(g.name), math.max(0, math.floor((clock() - (s.start or clock())) / 60 + 0.5))))
            elseif not g.done then
                FS.game.say(string.format('%s: %d of %d (%d to go).', tostring(g.name), got, g.count, g.count - got))
            end
        end
    end
end

-- What a session made: minutes, the loot's worth (FARM-07), the coin.
function F.summary(s, ending)
    local minutes = math.max(0, ((ending or clock()) - (s.start or 0)) / 60)
    local worth, memo = 0, {}
    for item, n in pairs(s.loot or {}) do worth = worth + (F.worth(item, memo) or 0) * n end
    return {minutes = minutes, worth = math.floor(worth), coin = s.coin or 0, loots = s.loots or 0}
end

function F.stop(reason, at)
    local s = F.session()
    if not s then return nil end
    local sum = F.summary(s, at)
    mine().session = nil
    -- the spot's own measure: its sessions' copper over their minutes
    if s.key and sum.minutes > 0 then
        local a = account()
        a.rates = a.rates or {}
        local r = a.rates[s.key] or {minutes = 0, copper = 0, n = 0}
        r.minutes, r.copper, r.n, r.at = r.minutes + sum.minutes, r.copper + sum.worth + sum.coin, r.n + 1, clock()
        r.label = s.label
        a.rates[s.key] = r
        F.spotsAt = nil
    end
    -- FARM-29: stopped by his own hand, the pick does not start a session again by itself
    local p = reason == 'stopped' and F.picked()
    mine().noAuto = p and (tostring(p.key) .. '|' .. tostring(p.at)) or nil
    local parts = {string.format('Farm session ended%s: %d min.', reason and (' (' .. reason .. ')') or '', math.floor(sum.minutes + 0.5)),
                   string.format('Loot worth about %s, %s in coin.', money(sum.worth), money(sum.coin))}
    local left = {}
    for _, e in ipairs(F.wants()) do left[e.item] = e.count end
    local t = {}
    for item, n in pairs(s.loot or {}) do
        if left[item] then t[#t + 1] = n .. ' ' .. itemName(item) .. ' (' .. left[item] .. ' more to go)' end
    end
    table.sort(t)
    if #t > 0 then parts[#parts + 1] = 'For your plans: ' .. table.concat(t, ', ') .. '.' end
    FS.game.say(table.concat(parts, ' '))
    F:announce('session', nil, s, sum)
    F.changed()
    return sum
end

-- FARM-28: at the goal, a press sets the next batch (what the plans still ask), or ends the session when they ask no more.
function F.nextBatch()
    local s = F.session()
    if not (s and s.goal) then return nil end
    local g = s.goal
    local nxt = F.goalFor(F.picked() or {kind = 'item', item = g.item, name = g.name, count = g.count}, (s.loot or {})[g.item] or 0)
    if not nxt then
        FS.game.say(tostring(g.name) .. ': enough for your plans.')
        F.stop('done')
        return nil
    end
    s.goal = nxt
    FS.game.say(string.format('Next batch: %d %s.', nxt.count, tostring(nxt.name)))
    F.changed()
    return nxt
end

-- FARM-46: the item he farms now: the session's goal while it is short, else an item pick's while the plans still ask.
function F.target()
    local s, p = F.session(), F.picked()
    if s and s.goal then
        if (F.got(s) or 0) >= (s.goal.count or 0) then return nil end
        return {item = s.goal.item, name = s.goal.name}
    end
    if p and (p.kind == 'item' or p.kind == 'run') and p.item and F.goalFor(p) then return {item = p.item, name = p.name} end
    -- FARM-47d (11-29, "are these not linked?": "Currently farming: nothing now" mid-run): a run without one item farms
    -- its node kinds
    if p and p.kind == 'run' and p.run and type(p.run.nodes) == 'table' and #p.run.nodes > 0 then
        local set, names = {}, {}
        for i, n in ipairs(p.run.nodes) do
            set[n] = true
            if i <= 3 then names[#names + 1] = n end
        end
        return {nodes = set, name = table.concat(names, ', ') .. (#p.run.nodes > 3 and ' ...' or ''),
                key = 'run:' .. table.concat(p.run.nodes, ','), center = p.run.center, radius = p.run.radius}
    end
    return nil
end

--------------------------------------------------------------------------------------------- the rows it shows
local function atSpot(p)
    local place = p and p.place
    if place then
        local d = FS.ask('Travel', 'yards', place)
        return d ~= nil and d <= F.AT_SPOT
    end
    local h = here()
    return p ~= nil and p.zone ~= nil and p.zone == h.zone
end

local function coords(place)
    if not (place and place.x) then return '' end
    return string.format(' %d, %d', math.floor(place.x + 0.5), math.floor(place.y + 0.5))
end

-- JOURNEY-19l (12-07, "yes farming should too"): the farm row never waits for the town's errands (was CITY-16: greyed
-- "In a town: the town's errands first"); they are the Quick button's, whenever he likes.

-- FARM-54 (11-29: "can you give me more information about what i'm farming for mobs wise in this and the nodes that are
-- worth the most ... is this an ore farming route or a monster farming route? both?"): what the picked place pays, kept a
-- minute: its nodes by worth a pick (his own picks once 10, else the data's chances) and its mobs of his band by worth a
-- kill; and what kind of run it is.
F.INFO_KEEP = 60
F.INFO_RETRY = 10
F.KILL_PACE = 35                 -- seconds a fight until Pace has measured his (the run planner's guess)
local infoMemo, mobsMemo = {}, {}
F.MOBS_KEEP = 300                -- a map's mobs of his band, worked out once in 5 minutes (the drop data's scan is dear)
function F.info()
    local p = F.picked()
    if not p then return nil end
    local h = here()
    local map = (h and h.map and p.zone and h.zone == p.zone) and h.map or (p.place and p.place.map)
    if not map then return nil end
    local key = tostring(p.key) .. '|' .. tostring(map)
    if infoMemo.key == key and clock() - infoMemo.at < (infoMemo.keep or F.INFO_KEEP) then return infoMemo.out end
    local only
    if p.kind == 'run' and p.run and type(p.run.nodes) == 'table' then
        only = {}
        for _, n in ipairs(p.run.nodes) do only[n] = true end
    end
    local nodes = {}
    for name, v in pairs(FS.ask('Gathering', 'values', map) or {}) do
        if (not only or only[name]) and (v.value or 0) > 0 then nodes[#nodes + 1] = {name = name, value = v.value} end
    end
    table.sort(nodes, function(a, b) if a.value ~= b.value then return a.value > b.value end return a.name < b.name end)
    local level = FS.game.level() or 1
    local mk = tostring(map) .. '|' .. level
    local mobs = mobsMemo.key == mk and clock() - mobsMemo.at < F.MOBS_KEEP and mobsMemo.list or nil
    if not mobs then
    mobs = {}
    for _, u in ipairs(FS.ask('Drops', 'units', level - 4, level + 2) or {}) do
        if u.map == map then
            local per, d = 0, u.drops or {}
            for i = 1, #d - 1, 2 do
                if (d[i + 1] or 0) >= 2 then per = per + d[i + 1] / 100 * (FS.ask('Farming', 'worth', tostring(d[i])) or 0) end
            end
            if per > 0 then mobs[#mobs + 1] = {name = u.name, npc = u.npc, l1 = u.l1, l2 = u.l2, perKill = per} end
        end
    end
    table.sort(mobs, function(a, b) if a.perKill ~= b.perKill then return a.perKill > b.perKill end return a.name < b.name end)
    mobsMemo = {key = mk, at = clock(), list = mobs}
    end
    local pace = FS.ask('Pace', 'cycle')
    pace = (type(pace) == 'number' and pace > 0) and pace or F.KILL_PACE
    local kills = p.kind == 'run' and p.run and p.run.kills or nil
    local kind
    if p.kind == 'run' then kind = (kills and #kills > 0) and 'herbs, ore and kills' or (F.KIND_WORDS[p.run and p.run.kinds or 'both'] or 'herbs and ore')
    elseif tostring(p.key or ''):find('^mob:') then kind = 'kills'
    else kind = 'gathering' end
    local out = {nodes = nodes, mobs = mobs, pace = pace, kills = kills, kind = kind, perHour = p.perHour, estimate = p.estimate}
    -- the map's spots still building (or another map's): asked again in F.INFO_RETRY s, never on every ask (the city stutter)
    infoMemo = {key = key, at = clock(), out = out, keep = (#nodes == 0 and only) and F.INFO_RETRY or F.INFO_KEEP}
    return out
end
local function listWords(list, n, fmt)
    local out = {}
    for i, e in ipairs(list) do if i <= n then out[#out + 1] = fmt(e) end end
    return table.concat(out, ', ')
end
function F.infoRows()
    local info = F.info()
    if not info then return {} end
    local rows = {}
    if #info.nodes > 0 then
        rows[#rows + 1] = {key = 'info:nodes', wait = 'What the nodes here pay',
            words = 'Best nodes: ' .. listWords(info.nodes, 3, function(e) return string.format('%s %s', e.name, money(e.value)) end),
            why = 'A pick of each, at what it sells for (your own picks once you have 10 of a node, Scarce finds in them; '
                .. 'else the data): ' .. listWords(info.nodes, 8, function(e) return string.format('%s %s', e.name, money(e.value)) end)
                .. ' (FARM-54)'}
    end
    local fights
    if info.kills and #info.kills > 0 then
        fights = 'Worth killing: ' .. listWords(info.kills, 3, function(e) return string.format('%s ~%s', tostring(e.name), money(e.perKill or 0)) end)
    elseif info.kind == 'kills' then
        fights = 'Kill: ' .. listWords(info.mobs, 1, function(e) return string.format('%s ~%s', e.name, money(e.perKill)) end)
    else
        local best = info.mobs[1]
        fights = 'Worth killing: none here' .. (best and string.format(' (best: %s ~%s a kill)', best.name, money(best.perKill)) or '')
    end
    rows[#rows + 1] = {key = 'info:mobs', wait = 'What the mobs here pay', words = fights,
        why = string.format('This is a %s run. Your band here, a kill (drops of 2%% and up at what they sell for): %s. A fight takes '
            .. 'about %d s. On the route: the mobs along it paying half the best one\'s kill or more, the HUD leads to their '
            .. 'camps with the nodes and a gold coin marks them (FARM-51a, FARM-52a, FARM-54)',
            tostring(info.kind), #info.mobs > 0 and listWords(info.mobs, 6, function(e) return string.format('%s %d-%d %s', e.name,
                e.l1 or 0, e.l2 or 0, money(e.perKill)) end) or 'none with loot that sells', math.floor(info.pace + 0.5))}
    return rows
end

function F.pickRow()
    local p = F.picked()
    if not p then return nil end
    local s = F.session()
    local place = p.place
    local row = {key = 'pick', place = place}
    if s then
        local sum = F.summary(s)
        local mins = sum.minutes
        local g, got = s.goal, F.got(s)
        local rate = mins >= F.RATE_MINUTES and (sum.worth + sum.coin) * 60 / mins or nil
        if g then
            row.words = got >= g.count and string.format('Done: %d %s · press for more', g.count, tostring(g.name))
                or string.format('%s: %d of %d, %d to go', tostring(g.name), got, g.count, g.count - got)
        else
            row.words = string.format('Farming %d min: %s', math.floor(mins + 0.5), money(sum.worth + sum.coin))
                .. (rate and (' (~' .. money(rate >= 100 and math.floor(rate / 100) * 100 or rate) .. ' an hour)') or '')
        end
        local why = {tostring(p.label), string.format('%d min · %s loot + %s coin', math.floor(mins + 0.5), money(sum.worth), money(sum.coin))}
        if rate then why[#why + 1] = '~' .. money(rate >= 100 and math.floor(rate / 100) * 100 or rate) .. ' an hour' end
        if p.perHour then                                                  -- FARM-54: the plan against what it makes
            why[#why + 1] = 'planned about ' .. money(p.perHour) .. ' an hour' .. (p.estimate and ' (an estimate from the data)' or '')
        end
        why[#why + 1] = 'Last: ' .. tostring(s.lastText or 'nothing looted yet')
        if g and got < g.count and got >= 2 and mins >= F.RATE_MINUTES then
            why[#why + 1] = '~' .. math.max(1, math.ceil((g.count - got) / (got / mins))) .. ' min to go'
        end
        row.why = table.concat(why, ' · ')
    else
        local there = atSpot(p)
        if p.kind == 'run' then row.words = (there and 'Start the run: ' or '') .. tostring(p.label)      -- FARM-32
        else row.words = (there and 'Start farming: ' or 'Farm ') .. tostring(p.label) end
        local how = p.perHour and string.format('about %s an hour%s', money(p.perHour),
            p.estimate and ' (an estimate from the drop data)' or ' (measured)') or nil
        local why = {p.kind == 'run' and ('You picked a run (FARM-32)' .. (p.item and string.format(': %d %s for your plans first',
                         p.count or 0, tostring(p.name)) or ''))
                     or p.kind == 'item' and string.format('You picked %s to farm: %d for your plans', tostring(p.name), p.count or 0)
                     or 'You picked this spot to farm for gold'}
        if how then why[#why + 1] = how end
        if p.zone then why[#why + 1] = tostring(p.zone) .. coords(place) end
        local trip = place and FS.ask('Travel', 'minutes', place)
        if trip and not there then why[#why + 1] = string.format('about %d min from here', math.ceil(trip)) end
        if there then why[#why + 1] = 'A press starts the session; your first loot here starts it too' end
        row.why = table.concat(why, ' · ')
        row.minutes = trip
    end
    return row
end

-- Farming in control with no pick: what a press would pick (no place: nothing leads on an estimate), and the board.
F.suggested = {}
function F.suggestions()
    local out = {}
    F.suggested = {}
    -- FARM-50: on the Leveling side farming is for gold; FARM-50b: on the Crafting side the push's farm list comes first
    -- (what its next stretches need gathered or farmed), then gold
    local wants = {}
    local forPush = FS.ask('Director', 'goal') == 'Crafting'
    if forPush then
        for _, e in ipairs(F.wants() or {}) do
            if e.by == 'Craft routes' and e.ways and e.ways[1] then wants[#wants + 1] = e end
        end
    end
    local w = wants[1]
    local way = w and w.ways and w.ways[1]
    if way then
        local crafter = FS.ask('Crafting', 'crafter')
        local whose = crafter and (tostring(crafter):match('^(.-)%-') or tostring(crafter)) or nil
        F.suggested.want = {want = w, way = way}
        out[#out + 1] = {key = 'suggest:want', words = string.format('Gather %d %s for the push: %s', w.count, tostring(w.name), way.text),
            why = string.format('For %s push (FARM-50b): %d needed; about %s an hour there · %s%s · %d min from here. A press picks it.%s',
                whose and (whose .. "'s") or 'the', w.need, tostring(math.floor((way.perHour or 0) + 0.5)),
                tostring(way.zone or '?'), coords(way.place), math.ceil(way.trip or 0), #wants > 1 and string.format(
                    ' Then %d more for the push.', #wants - 1) or '')}
    end
    local best = F.spots()[1]
    if best then
        F.suggested.spot = best
        out[#out + 1] = {key = 'suggest:spot', words = 'Farm for gold: ' .. best.label,
            why = string.format('About %s an hour (%s) · %s%s · %d min from here. A press picks it.', money(best.perHour),
                best.estimate and 'an estimate from the drop data' or 'measured', tostring(best.zone or '?'),
                coords(best.place), math.ceil(best.trip or 0))}
    end
    out[#out + 1] = {key = 'board', words = 'Open the Make Money board', why = 'Every spot for gold, best first'}
    return out
end

local function inControl() return FS.ask('Director', 'mode') == 'Farming' end

-- The rows: the mode's steps while Farming leads; otherwise his pick is his own Now errand (asked), so it leads in any mode.
function F.changed(spotsToo)
    if spotsToo then F.spotsAt, F.wantsList = nil, nil end
    local row = F.pickRow()
    -- MODE-03a (12-03, Lenna in a party: "in party mode you are having her farm?": the gold spot she picked at 14:04,
    -- Kill Pesterhide Hyena in Thousand Needles, led the party's To do and its arrow): Party took over from Farming
    -- (MODE-03), so while Party is in control the pick waits, kept, and leads again once the party ends
    if row and not inControl() and FS.ask('Director', 'mode') ~= 'Party' then
        F:need('pick', {words = row.words, why = row.why, urgency = 'now', place = row.place, minutes = row.minutes,
                        wait = row.wait, asked = true})
    else
        F:drop('pick')
    end
    F:announce('steps')
    local t = F.target()
    local tk = t and (t.item or t.key) or false
    if tk ~= F.targetWas then F.targetWas = tk; F:announce('target', t) end
    F:announce('board')
end

-- FARM-56 (11-29: "repairing, selling junk, auction house for what i just gathered, and bank should be included in
-- farming mode, with directions, and icons popping up"): the bags full out in the world, a row leads to the nearest
-- auction house of his side (a city: its bank, mailbox and vendors there too); in the town every errand is a stop.
function F.townRow()
    if inTown() or (FS.ask('Characters', 'free') or 1) > 0 then return nil end
    local slots = 0                                                              -- the bags read (none: not yet)
    for _, c in pairs(FS.ask('Characters', 'bags') or {}) do
        if type(c) == 'table' and (c.family or 0) == 0 and not c.reagent then slots = slots + (c.size or 0) end
    end
    if slots <= 0 then return nil end
    local h = here()
    if not h.map or h.instance then return nil end
    local side = FS.game.side()
    local list = {}
    for _, p in ipairs(FS.ask('World', 'spots', 'house') or {}) do
        if p.map and p.x and p.side and p.side ~= 'AH' and tostring(p.side):find(side, 1, true) then list[#list + 1] = p end
    end
    local best = FS.ask('Travel', 'nearest', list)
    if not best then return nil end
    local town = FS.game.mapName(best.map) or 'the city'
    return {key = 'town', words = 'Bags full: to ' .. town .. ' to sell and bank',
            place = {map = best.map, x = best.x, y = best.y, name = best.name or 'Auction House', npc = best.npc},
            why = 'Your bags are full. In ' .. town .. ': what your crafters use is mailed to them, what you keep is banked, '
                .. 'the rest goes to the auction house; junk to a vendor and repairs on the way, each a numbered stop '
                .. '(FARM-55, FARM-56). Then back to your farm.'}
end

local wasFull
F:listen('Characters.bags', function()                                         -- FARM-56: full, or room again
    local full = (FS.ask('Characters', 'free') or 1) <= 0
    if full ~= wasFull then wasFull = full; F:announce('steps') end
end)

F:answer('steps', function()
    local row = F.pickRow()
    local town = F.townRow()                                                     -- FARM-56
    if row then
        local out = {}
        if town then out[#out + 1] = town end
        out[#out + 1] = row
        for _, r in ipairs(F.infoRows()) do out[#out + 1] = r end            -- FARM-54
        return out
    end
    if town then
        local out = {town}
        for _, r in ipairs(F.suggestions() or {}) do out[#out + 1] = r end
        return out
    end
    return F.suggestions()
end)

-- His press on a row of ours (inside his click).
F:listen('Director.pressed', function(owner, key)
    if owner ~= 'Farming' then return end
    if key == 'pick' then
        local s = F.session()
        if s and s.goal and (F.got(s) or 0) >= s.goal.count then F.nextBatch(); return end
        if s then
            local sum = F.summary(s)
            FS.game.say(string.format('Farming %d min: loot worth about %s, %s in coin.', math.floor(sum.minutes + 0.5),
                money(sum.worth), money(sum.coin)))
            return
        end
        local p = F.picked()
        if p and atSpot(p) then F.start() end
    elseif key == 'suggest:want' and F.suggested.want then
        F.pickWant(F.suggested.want.want, F.suggested.want.way)
    elseif key == 'suggest:spot' and F.suggested.spot then
        F.pickSpot(F.suggested.spot)
    elseif key == 'board' then
        F:announce('openBoard')
    end
end)

------------------------------------------------------------------------------------- the board's picks and Stop
-- The Make Money board shows `board`; a pick there is 'Money board.pick' (kind, key, way), Stop 'Money board.stop'.
F.board = {}
function F.boardData()
    local spots = {}
    for i, r in ipairs(F.spots()) do
        if i > F.TOP then break end
        spots[i] = r
    end
    local wants = {}                                                    -- FARM-50: the board is for gold only
    for _, w in ipairs(wants) do
        local ways = {}
        for i, way in ipairs(w.ways or {}) do if i <= F.WAYS then ways[i] = way end end
        w.ways = ways
    end
    F.board = {spots = spots, wants = wants}
    return {spots = spots, wants = wants, pick = F.picked(), session = F.session() and F.pickRow() or nil,
            cooks = FS.ask('Fishing', 'cookToSell')}                                    -- FARM-26
end

F:listen('Money board.pick', function(kind, key, way)
    if kind == 'spot' then
        for _, r in ipairs(F.board.spots or {}) do if r.key == key then F.pickSpot(r); return end end
        for _, r in ipairs(F.spots()) do if r.key == key then F.pickSpot(r); return end end
    elseif kind == 'item' then
        for _, w in ipairs(F.board.wants or {}) do
            if w.item == key then F.pickWant(w, w.ways and w.ways[way or 1]); return end
        end
    end
end)

-- FARM-04a: Stop ends the session (its summary said) and drops the pick.
local function stopAll()
    if F.session() then F.stop('stopped') end
    if F.picked() then F.unpick() end
end
F:listen('Money board.stop', stopAll)
-- FARM-32: a run's Go in the run planner picks it (a session under way for another pick ends first).
F:listen('Run planner.go', function(run)
    local p = F.picked()
    if F.session() and not (p and p.key == run.key) then F.stop('a new run') end
    F.pickRun(run)
end)
F:listen('Companion.stop', function() if inControl() then stopAll() end end)

-------------------------------------------------------------------------------------------- when things change
-- FARM-05: a hearth, a city (once the session has been out of one) and a logout stop it; a questing town never does.
F:listen('UNIT_SPELLCAST_SUCCEEDED', function(unit, _, spellId)
    if unit == 'player' and F.HEARTH[tonumber(spellId) or -1] and F.session() then F.stop('hearth') end
end)
F:listen('Travel.changed', function()
    local s = F.session()
    if s then
        if inCity() then
            if s.wasOut then F.stop('in a city'); return end
        elseif not inTown() then
            s.wasOut = true
        end
    end
    FS.queue(F, 'changed', F.changed, true)                                                       -- OTHER-11v
end)
F:listen('PLAYER_LOGOUT', function() local s = F.session(); if s then s.last = clock() end end)
F:listen('Director.mode', function() F.changed() end)
F:listen('Characters.levelUp', function() F.changed(true) end)
F:listen('Characters.profSkills', function() F.changed(true) end)

-- FARM-25: how many the plans still need, said once per change; the login line lists them.
function F.pickupChat()
    if not next(pending) then return end
    local left = {}
    for _, e in ipairs(F.wants()) do left[e.item] = (left[e.item] or 0) + e.need end
    local s = F.session()
    local goalItem = s and s.goal and s.goal.item
    for item, at in pairs(pending) do
        local n, was = left[item] or 0, said[item]
        if item == goalItem then
            pending[item] = nil                              -- FARM-28: the session's goal says its own count
        elseif was ~= nil and n ~= was then
            FS.game.say(n > 0 and string.format('%s: %d more for your plans.', itemName(item), n)
                or string.format('%s: enough for your plans.', itemName(item)))
            said[item], pending[item] = n, nil
        elseif was == nil and n > 0 then
            FS.game.say(string.format('%s: %d more for your plans.', itemName(item), n))
            said[item], pending[item] = n, nil
        elseif now() - at > F.CHAT_WAIT then
            pending[item] = nil
        end
    end
end
F:listen('Characters.bags', function() F.wantsList = nil; F.pickupChat() end)

-- A module whose wants changed says so ('<Module>.farmWants'): they are asked again at once.
F:listen('Core.ready', function()
    for _, name in ipairs(FS.answering('farmWants')) do
        F:listen(name .. '.farmWants', function() F.wantsList = nil; F.changed() end)
    end
end)
-- MONEY-22: Gold's plan is made again at every change of his money; the wants follow only when what it leaves to be
-- gathered changes. PROF-22: the quest log's crafts.
local purseSig
F:listen('Gold.plan', function()
    local t = {}
    for _, w in ipairs(shortPurse(me())) do t[#t + 1] = w.item .. ':' .. w.count end
    table.sort(t)
    local sig = table.concat(t, ',')
    if sig == purseSig then return end
    purseSig = sig
    F.wantsList = nil
    F.changed()
end)
F:listen('Quests.logChanged', function() F.wantsList = nil end)
F:listen('Professions.read', function() F.wantsList = nil end)

local loginSaid = false
F:listen('Core.ready', function()
    F:after(3, function()
        -- FARM-05: a session last noted long ago ended at the logout, at that note (a reload keeps it)
        local s = F.session()
        if s and clock() - (s.last or 0) > F.LOGOUT_GAP then F.stop('logout', s.last) end
        if not loginSaid then
            loginSaid = true
            local t = {}
            for _, e in ipairs(F.wants()) do
                t[#t + 1] = e.count .. ' ' .. tostring(e.name)
                said[e.item] = (said[e.item] or 0) + e.need
            end
            if #t > 0 then FS.game.say('To gather or farm for your plans: ' .. table.concat(t, ', ') .. '.') end
        end
        F.changed()
    end, 'login')
end)

-- ArthasForever2's farm log, should the app carry it (squire_convert LOGS 'farm' -> 'Farming'; not carried today):
-- folded once into the spots' sums, so his measured spots stand from the first day. Its places are 0-1, ours percent;
-- a record with no zone takes its map's name.
F.def.init = function(m)
    local b = m:imported()
    local log = b and b['log:farm']
    if type(log) ~= 'table' then return end
    local names = FS.ask('Quest data', 'mapNames') or {}
    for _, r in ipairs(log) do
        if type(r) == 'table' and F.PLACE_KIND[r.kind or ''] then
            local p = type(r.place) == 'table' and r.place or nil
            local rec = {at = r.at, char = r.char, kind = r.kind, npc = r.npc, name = r.name, level = r.level, money = r.money,
                         secs = r.secs, items = r.items, zone = r.zone or (p and names[p.map]), sub = r.sub,
                         place = p and p.map and p.x and {map = p.map, x = p.x * 100, y = (p.y or 0) * 100} or nil}
            if rec.zone then addToSpot(rec) end
        end
    end
end

------------------------------------------------------------------------------------------------------------ asks
F:answer('worth', function(item) return (F.worth(item, F.memo)) end)
F:answer('perHour', function(item, units) return F.rateOf(item, units or 1, F.memo) end)
F:answer('spots', F.spots)
F:answer('where', F.where)
F:answer('wants', F.wants)
F:answer('farms', function(item, key) return F.farms(item, key) end)
F:answer('pick', function() return F.picked() end)
F:answer('session', function() return F.session() end)
F:answer('target', F.target)
-- A spot's measured gold an hour (his sessions there, once 10 minutes are known); with no spot, his best: what Gold may
-- read as his farming rate.
F:answer('rate', F.rate)
-- FARM-09: the other side's home zones (FarmData area ids) for a side, never suggested; the spots of one kind for the
-- method modules' estimates of what he did not measure yet (Fishing's own catches).
F:answer('keepOut', function(side) return F.KEEP_OUT[side or FS.game.side() or 'A'] or {} end)
F:answer('spotsOf', function(kind)
    local out = {}
    for k, s in pairs(account().spots or {}) do if s.kind == kind then out[k] = s end end
    return out
end)
F:answer('board', F.boardData)
F:answer('measured', function(key) local a = account().spots; return a and a[key] end)
F:answer('debug', function()
    local p, s = F.picked(), F.session()
    local n = 0
    for _ in pairs(account().spots or {}) do n = n + 1 end
    return {pick = p and {key = p.key, label = p.label, at = p.at}, session = s and {start = s.start, loots = s.loots,
            coin = s.coin, key = s.key, goal = s.goal}, spots = n, rates = account().rates, rate = F.rate(),
            recent = #(mine().recent or {}), casts = castNames}
end)
