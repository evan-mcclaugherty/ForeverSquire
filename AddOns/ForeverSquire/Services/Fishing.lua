-- ForeverSquire service: Fishing (squire/spec/professions.md; ArthasForever2's Rules/Fight.lua FIGHT-43 and Rules/Skill.lua
-- SKILL-07, SKILL-08, 08a, 08c, with Rules/Prof.lua's P.SPECIAL_RANKS for PROF-09, 09a).
-- One fisherman, picked in Settings (SKILL-07). He carries a stack of the best lure his Fishing can use that a vendor sells,
-- topped off at any vendor that sells it (FIGHT-43, 43b); each character with Fishing keeps the lures at its own best level,
-- and a lower one goes to the character it is still the best for, else it is sold. The Fishing ranks no trainer gives say
-- where they are got (PROF-09, 09a). The Stranglethorn tournament is the fisherman's (SKILL-08).
local _, FS = ...
local F = FS.module('Fishing', {
    job = 'The fisherman: his lures, the Fishing ranks no trainer gives, and the fishing tournament.',
    saved = {version = 1, limit = 20000},
    settings = {
        {key = 'fisherman', default = false, scope = 'character',
         words = 'Fisherman: this character (one for the account; his lures and the tournament, SKILL-07)'},
    },
})
-- FIGHT-43: the lures and their bonus until a tooltip says (ArthasForever2's F.LURES); the Fishing each needs is read from
-- its tooltip ("Requires Fishing (n)"): never guessed.
F.LURES = {[6529] = 25, [6530] = 50, [6811] = 50, [6532] = 75, [7307] = 75, [6533] = 100}
-- PROF-09, 09a: his guide's Fishing ranks (ArthasForever2's numbers); map spots in percent.
F.RANKS = {
    [150] = {word = 'Expert', level = 20, skill = 125, text = 'Expert Fishing: a book in Booty Bay',
             why = 'No trainer teaches Expert Fishing: the book "Expert Fishing - The Bass and You" from Old Man Heming on the '
                 .. 'Booty Bay docks (level 20, Fishing 125). Fish Mystral Lake (Stonetalon) or Dustwallow Marsh with a lure on (PROF-09)',
             place = {name = 'Booty Bay docks', map = 1434, x = 27.6, y = 77.2}},
    [225] = {word = 'Artisan', level = 35, skill = 225, text = "Artisan Fishing: Nat Pagle's quest", npcs = {A = 12919, H = 12919},
             why = 'No trainer teaches Artisan Fishing: Nat Pagle\'s quest "Nat Pagle, Angler Extreme" in Dustwallow Marsh '
                 .. '(level 35, Fishing 225). Fish Feralas or Dustwallow Marsh (PROF-09)',
             place = {name = 'Nat Pagle', map = 1445, x = 58.6, y = 60.2}},
}
-- SKILL-08: the Stranglethorn Fishing Extravaganza (Classic: Sundays 2 to 4 pm realm time, Q-OTHER-11): 40 Speckled
-- Tastyfish to Riggle Bassbait in Booty Bay; 150 Fishing; prep rows from 3 days before, "be on the coast" within 1 h
-- (times ours; 11-29: was 6 h, "its not for hours"). SKILL-08c: 10 Draughts of Water Walking in the bags, kept between
-- tournaments. SKILL-08d (11-29, "i'm in crafting mode so how the hell does fishing come up"): in Crafting Mode the
-- fisherman's rows, ranks and buys all wait; what he holds is still kept.
F.TOURNEY = {title = 'fishing extravaganza', wday = 0, hour = 14, hours = 2, skill = 150, fish = 40, fishName = 'Speckled Tastyfish',
             prep = 3 * 86400, coast = 3600, draught = '8827', draughts = 10,
             place = {name = 'Booty Bay', map = 1434, x = 26.8, y = 76.5}}

local syncing = false
local shouted                -- SKILL-08b: the tournament whose 40 fish were said

local function me() return FS.game.me() end
local function charOf(key) return FS.ask('Characters', 'char', key) or {} end
local function short(key) return charOf(key).name or tostring(key or ''):match('^(.-)%-') or tostring(key) end
local function nameOf(item) return FS.ask('Item data', 'name', FS.game.itemId(item)) or tostring(item) end
local function count(item, where, key) return FS.ask('Characters', 'count', tostring(item), where, key) or 0 end
local function fishingOf(key) return FS.ask('Professions', 'skill', 'Fishing', key) or 0 end

-------------------------------------------------------------------------------------------------- the fisherman
function F.fisherman() return F:saved().fisherman end
local function sync()
    syncing = true
    local v = F.fisherman() == me()
    if FS.setting(F.name, 'fisherman') ~= v then FS.setSetting(F.name, 'fisherman', v) end
    syncing = false
end
F.def.init = function(m)
    local s = m:saved()
    if s.fishermanFrom then return end
    -- SKILL-07: ArthasForever2's fisherman (its settings wait, read-only, in the import), carried over once
    local db = FS.saved.db and FS.saved.db()
    local set = db and type(db.imported) == 'table' and db.imported.Settings and db.imported.Settings.settings
    local acct = set and set.account and set.account.v
    if type(acct) == 'table' then
        if type(acct.fisherman) == 'string' then s.fisherman = acct.fisherman end
        s.fishermanFrom = 'ArthasForever2'
    end
end

-- Every playing character with Fishing ({char, fishing}): the fisherman first, then the most Fishing.
function F.fishers()
    local fm, out = F.fisherman(), {}
    for _, c in ipairs(FS.ask('Craft routes', 'playing') or {}) do
        local f = fishingOf(c)
        if f > 0 then out[#out + 1] = {char = c, fishing = f} end
    end
    table.sort(out, function(a, b)
        if (a.char == fm) ~= (b.char == fm) then return a.char == fm end
        if a.fishing ~= b.fishing then return a.fishing > b.fishing end
        return a.char < b.char
    end)
    return out
end

------------------------------------------------------------------------------------------------------ the lures
local function lureNeed(item)
    local id = FS.game.itemId(item)
    if not id then return nil end
    local s = F:saved()
    s.need = s.need or {}
    local v = s.need[tostring(id)]
    if v == nil then
        local r = FS.game.itemSkillNeed(id)
        if r == nil then return nil end                              -- the tooltip not loaded yet: no guess
        v = (r and r.prof == 'Fishing' and r.n) or 0
        s.need[tostring(id)] = v
    end
    return v
end
function F.bonusOf(item)
    local id = FS.game.itemId(item) or 0
    local l = FS.ask('Item data', 'learned', tostring(id))
    return (l and tonumber(l.lure)) or F.LURES[id]
end
local function usable(item, fishing)
    local need = lureNeed(item)
    return need ~= nil and need <= (fishing or 0)
end
local function vendorSold(item) return FS.ask('World', 'vendorPrice', tostring(item)) ~= nil end
-- The best lure a fisher could use: among the lures it holds and those a vendor sells.
function F.bestFor(key, fishing)
    local best = 0
    for id in pairs(F.LURES) do
        local item = tostring(id)
        if usable(item, fishing) and (count(item, nil, key) > 0 or vendorSold(item)) then best = math.max(best, F.bonusOf(item) or 0) end
    end
    return best
end
-- FIGHT-43: the lure the fisherman buys: the best a vendor sells, when it is his best; its stack.
function F.buy(key)
    if F.fisherman() ~= key then return nil end
    local fishing = fishingOf(key)
    if fishing <= 0 then return nil end
    local best = F.bestFor(key, fishing)
    if best <= 0 then return nil end
    local ids = {}
    for id in pairs(F.LURES) do ids[#ids + 1] = id end
    table.sort(ids)
    local buy
    for _, id in ipairs(ids) do
        local item = tostring(id)
        if usable(item, fishing) and F.bonusOf(item) == best and vendorSold(item) then buy = item end
    end
    local it = buy and FS.ask('Item data', 'item', tonumber(buy))
    local stack = it and it.stack
    if not (stack and stack > 0) then return nil end                 -- Q-ITEM-25: no count on a guess
    return buy, stack, best
end
-- A lure this character does not keep goes to the fisher it is still the best for (the fisherman first, else a lower
-- fisherman alt); with nobody, nothing (the selling rules take it).
local function lureTarget(item, key)
    local b = F.bonusOf(item)
    if not b then return nil end
    for _, f in ipairs(F.fishers()) do
        if f.char ~= key and usable(item, f.fishing) and F.bestFor(f.char, f.fishing) == b then return f.char end
    end
end
-- This character's lures: {[item] = {count, keep (at his own best), to (the fisher it goes to)}}.
local function lures(key)
    local fishing = fishingOf(key)
    local best = fishing > 0 and F.bestFor(key, fishing) or 0
    local out = {}
    for _, where in ipairs({'bags', 'bank'}) do
        for _, c in pairs(FS.ask('Characters', where, key) or {}) do
            for _, e in pairs(type(c) == 'table' and c.items or {}) do
                if F.bonusOf(e.item) then
                    local k = tostring(e.item)
                    local x = out[k] or {count = 0, bags = 0}
                    out[k] = x
                    x.count = x.count + (e.count or 1)
                    if where == 'bags' and not e.bound then x.bags = x.bags + (e.count or 1) end
                end
            end
        end
    end
    for item, x in pairs(out) do
        if best > 0 and usable(item, fishing) and F.bonusOf(item) == best then x.keep = true
        else x.to = lureTarget(item, key) end
    end
    return out
end

-------------------------------------------------------------------------------------------------- the tournament
-- SKILL-08, 08a: the next tournament (his clock): the calendar's own window, else Sunday 2 pm on the realm's clock.
function F.tourney()
    local h = FS.ask('Calendar', 'holiday', F.TOURNEY.title)
    if h and h.start and h.finish then return h.start, h.finish end
    local T = F.TOURNEY
    local now = FS.game.time()
    local off = FS.ask('Calendar', 'realmOffset') or 0
    local day = math.floor((now + off) / 86400)
    local sunday = day - (day + 4) % 7                                   -- 1970-01-01 was a Thursday
    for k = 0, 1 do
        local s = (sunday + 7 * k + T.wday) * 86400 + T.hour * 3600 - off
        if s + T.hours * 3600 > now then return s, s + T.hours * 3600 end
    end
end
local function inText(secs)
    if secs >= 86400 then return 'in ' .. math.floor(secs / 86400 + 0.5) .. ' days' end
    if secs >= 3600 then return 'in ' .. math.floor(secs / 3600 + 0.5) .. ' h' end
    return 'in ' .. math.max(1, math.floor(secs / 60 + 0.5)) .. ' min'
end
local function prepping()
    if F.fisherman() ~= me() then return false end
    local start, finish = F.tourney()
    local now = FS.game.time()
    return start ~= nil and start - now <= F.TOURNEY.prep and now < finish, start, finish
end

-------------------------------------------------------------------------------------------------- the contract
F:answer('stock', function(key)
    key = key or me()
    local out = {}
    if FS.ask('Crafting', 'on') == true then return out end               -- SKILL-08d: no lures or draughts bought
    local buy, stack, best = F.buy(key)
    if buy then
        out[#out + 1] = {item = buy, bags = stack, get = {'vendor'}, urgency = 'soon',
                         why = 'A stack of ' .. nameOf(buy) .. ' for fishing (+' .. tostring(best) .. ', FIGHT-43)'}
    end
    -- FIGHT-43: the lures this character holds that go to that fisher (asked by this character's Mail)
    if key ~= me() then
        for item, x in pairs(lures(me())) do
            if x.to == key and x.bags > 0 then
                out[#out + 1] = {item = item, bags = count(item, nil, key) + x.bags, bank = 0, get = {'mail'}, urgency = 'soon',
                                 why = 'A fishing lure for ' .. short(key) .. ' (FIGHT-43)'}
            end
        end
    end
    -- SKILL-08c: from the prep rows on, 10 Draughts of Water Walking in the fisherman's bags, topped off as they are used
    if key == me() and prepping() then
        out[#out + 1] = {item = F.TOURNEY.draught, bags = F.TOURNEY.draughts, get = {'bank', 'vendor'}, urgency = 'soon',
                         why = 'Draught of Water Walking for the fishing tournament: ' .. F.TOURNEY.draughts .. ', topped off (SKILL-08c)'}
    end
    return out
end)
F:answer('claims', function(key)
    key = key or me()
    local out = {}
    local buy, stack = F.buy(key)
    for item, x in pairs(lures(key)) do
        if x.keep then
            -- FIGHT-43b: the stack he buys is the stock's; the claim holds only what is beyond it
            local n = x.count - ((item == buy) and stack or 0)
            if n > 0 then out[#out + 1] = {item = item, count = n, where = 'bags', never = {'sell'}, why = 'Your fishing lures (FIGHT-43)'} end
        elseif x.to and key == me() then
            out[#out + 1] = {item = item, count = 0, where = 'bags', never = {'sell', 'bank'},
                             why = 'A fishing lure for ' .. short(x.to) .. ': mailed to it (FIGHT-43)'}
        end
    end
    -- SKILL-08c: between tournaments the draughts held (up to 10) are kept, never sold
    if F.fisherman() == key then
        local held = count(F.TOURNEY.draught, nil, key)
        if held > 0 then
            out[#out + 1] = {item = F.TOURNEY.draught, count = math.min(held, F.TOURNEY.draughts), where = 'bags', never = {'sell'},
                             why = 'Draught of Water Walking for the fishing tournament: ' .. F.TOURNEY.draughts .. ' kept (SKILL-08c)'}
        end
    end
    return out
end)

---------------------------------------------------------------------------------------------------- the rows
local function placeOf(sp, key)
    local side = charOf(key).side == 'H' and 'H' or 'A'
    local npc = sp.npcs and sp.npcs[side]
    local n = npc and FS.ask('World', 'npc', npc)
    if n and n.map then return {map = n.map, x = n.x, y = n.y, name = n.name, npc = npc} end
    return sp.place
end
-- PROF-09, 09a: at the cap a Fishing rank no trainer teaches is pointed at, however far; the fisherman's alone.
function F.rankOf(key)
    key = key or me()
    if F.fisherman() ~= key then return nil end
    -- 11-29 (his rule): a secondary never levels in Crafting Mode, so its rank rows wait (edited by the crafting worker)
    if FS.ask('Crafting', 'on') == true then return nil end
    local s, m = FS.ask('Professions', 'skill', 'Fishing', key)
    local sp = s and m and m < 300 and F.RANKS[m]
    if not sp then return nil end
    local lessons = FS.ask('Craft routes', 'lessons', 'Fishing', key)
    local byName = lessons and lessons.byName or {}
    if byName[(sp.word .. ' Fisherman'):lower()] or byName[(sp.word .. ' Fishing'):lower()] then return nil end
    if s < sp.skill or (charOf(key).level or 1) < sp.level then return nil end
    return sp
end
local function crafting() return FS.ask('Crafting', 'on') == true end
function F.update()
    local key = me()
    if crafting() then                                                     -- SKILL-08d
        for _, k in ipairs({'rank', 'tourney', 'tourneySkill', 'tourneyCoast', 'tourneyPrep'}) do F:drop(k) end
        return
    end
    local sp = F.rankOf(key)
    if sp then F:need('rank', {words = sp.text, urgency = 'soon', place = placeOf(sp, key), why = sp.why}) else F:drop('rank') end
    -- SKILL-08
    local on, start, finish = prepping()
    local T = F.TOURNEY
    local now = FS.game.time()
    F:drop('tourneySkill'); F:drop('tourneyCoast'); F:drop('tourneyPrep')
    if not on then F:drop('tourney'); return end
    local goal = string.format('Catch %d %s on the coast and hand them to Riggle Bassbait in Booty Bay', T.fish, T.fishName)
    if now >= start then
        local caught = 0
        for _, c in pairs(FS.ask('Characters', 'bags') or {}) do
            for _, e in pairs(type(c) == 'table' and c.items or {}) do
                if nameOf(e.item) == T.fishName then caught = caught + (e.count or 1) end
            end
        end
        if caught >= T.fish then
            -- SKILL-08b: the moment the bags hold 40, said once with the alarm clock
            if shouted ~= start then
                shouted = start
                FS.game.say('Fishing tournament: ' .. caught .. ' ' .. T.fishName .. '! Run to Riggle Bassbait on the Booty Bay docks.')
                FS.game.alarm()
            end
            F:need('tourney', {words = 'Run to Riggle Bassbait on the Booty Bay docks', urgency = 'now', place = T.place,
                               why = string.format('%d %s in your bags: hand them in before anyone else (SKILL-08b)', caught, T.fishName)})
        else
            F:need('tourney', {words = string.format('Fishing tournament: %d of %d Tastyfish', caught, T.fish), urgency = 'now',
                               place = T.place, why = goal .. '; it ends ' .. inText(finish - now) .. ' (SKILL-08)'})
        end
        return
    end
    F:drop('tourney')
    local when = inText(start - now)
    if fishingOf(key) < T.skill and FS.ask('Crafting', 'on') ~= true then   -- 11-29: no leveling in Crafting Mode
        F:need('tourneySkill', {words = 'Fishing to ' .. T.skill .. ' for the tournament', urgency = 'soon',
                                why = string.format('The fishing tournament is %s and needs %d Fishing; you have %d (SKILL-08)',
                                    when, T.skill, fishingOf(key))})
    end
    if start - now <= T.coast then
        F:need('tourneyCoast', {words = 'Be on the Stranglethorn coast', urgency = 'now', place = T.place,
                                why = 'The fishing tournament starts ' .. when .. '. ' .. goal .. ' (SKILL-08)'})
    else
        F:need('tourneyPrep', {words = 'Fishing tournament ' .. when, urgency = 'soon',
                               why = goal .. '. Go to Booty Bay, Stranglethorn Vale (SKILL-08)'})
    end
end

------------------------------------------------------------------------------------------ fishing as a money maker
-- FARM-26 (11-09: "Fishing and cooking are welcome as money makers"). Farming ranks the spots (FARM-07..12); a fishing
-- spot he measured (3 timed catches and 2 minutes) is Farming's own. Here, the estimates, marked as estimates:
-- * a water he fished too little to measure: his own catches there a catch, at his catch pace;
-- * the fishing pools of pfQuest's data (the Drops plug's `pools`) in a zone his Fishing lands every catch in (the
--   water's skill: ArthasForever2's Data/NodeData.lua, VMaNGOS's skill_fishing_base_level + 95), each catch giving the
--   pool's items at their chances.
-- His catch pace: his own fishing loots' seconds between catches (5 timed catches or more), else a catch every 20 s
-- (ours) until they say. Never the other side's home lands (FARM-09).
F.CATCH_SECONDS = 20         -- seconds a catch until his own catches say (ours)
F.MEASURE_CATCHES = 5        -- timed catches before his own pace is used (ours)
F.WATER = {['Alterac Mountains'] = 225, ['Arathi Highlands'] = 225, Ashenvale = 150, Azshara = 300, ['Burning Steppes'] = 425,
    Darkshore = 75, ['Deadwind Pass'] = 425, Desolace = 225, ['Dun Morogh'] = 25, Durotar = 25, Duskwood = 150,
    ['Dustwallow Marsh'] = 225, ['Eastern Plaguelands'] = 425, ['Elwynn Forest'] = 25, Felwood = 300, Feralas = 300,
    ['Hillsbrad Foothills'] = 150, ['Loch Modan'] = 75, Moonglade = 300, Mulgore = 25, ['Redridge Mountains'] = 150,
    Silithus = 425, ['Silverpine Forest'] = 75, ['Stonetalon Mountains'] = 150, ['Stranglethorn Vale'] = 225,
    ['Swamp of Sorrows'] = 225, Tanaris = 300, Teldrassil = 25, ['The Barrens'] = 75, ['The Hinterlands'] = 300,
    ['Thousand Needles'] = 225, ['Tirisfal Glades'] = 25, ["Un'Goro Crater"] = 300, ['Western Plaguelands'] = 300,
    Westfall = 75, Wetlands = 150, Winterspring = 425}

-- His seconds a catch: the account's fishing loots (Farming's spots of kind 'fish'), else ours; and whether measured.
function F.catchSeconds()
    local timed, secs = 0, 0
    for _, s in pairs(FS.ask('Farming', 'spotsOf', 'fish') or {}) do timed, secs = timed + (s.timed or 0), secs + (s.secs or 0) end
    if timed >= F.MEASURE_CATCHES and secs > 0 then return secs / timed, true end
    return F.CATCH_SECONDS, false
end
local function fishingRank(key, who)
    return (who and who.kinds and who.kinds.fish) or FS.ask('Characters', 'skill', 'Fishing', key) or 0
end
-- FARM-09: a zone of the other side's home lands, by its FarmData area.
local function keptOut(who, area)
    local k = who and who.keepOut
    if not k then k = FS.ask('Farming', 'keepOut', who and who.side) or {} end
    return area ~= nil and k[area] == true
end
local function perHourOf(item, units)
    local v = FS.ask('Farming', 'perHour', tostring(item), units)
    if v then return v end
    local it = FS.ask('Item data', 'item', FS.game.itemId(item))
    return units * (it and it.sellPrice or 0)
end

-- `farmSpots (key, who)`: the fishing estimates for gold.
F:answer('farmSpots', function(key, who)
    key = key or me()
    local rank = fishingRank(key, who)
    if rank <= 0 then return {} end
    local each = F.catchSeconds()
    local catches = 3600 / math.max(1, each)
    local out = {}
    -- his own water, too little fished to be measured: what each catch brought him there
    for k, s in pairs(FS.ask('Farming', 'spotsOf', 'fish') or {}) do
        if (s.loots or 0) > 0 and not ((s.timed or 0) >= 3 and (s.secs or 0) >= 120) then
            local total, best, bestV = (s.coin or 0) / s.loots * catches, nil, 0
            for item, n in pairs(s.items or {}) do
                local v = perHourOf(item, catches * n / s.loots)
                total = total + v
                if v > bestV then best, bestV = item, v end
            end
            if total > 0 then
                out[#out + 1] = {key = k, kind = 'fish', zone = s.zone, name = 'Fishing', best = best, perHour = total,
                                 place = s.map and (s.np or 0) > 0 and {map = s.map, x = s.sx / s.np, y = s.sy / s.np} or nil,
                                 label = 'Fish in ' .. tostring(s.zone), catches = s.loots}
            end
        end
    end
    -- the data's pools in waters his Fishing lands every catch in
    for _, p in ipairs(FS.ask('Drops', 'pools') or {}) do
        local water = p.zone and F.WATER[p.zone]
        if water and rank >= water and p.map and not keptOut(who, p.area) then
            local total, best, bestV = 0, nil, 0
            for i = 1, #p.items - 1, 2 do
                local v = perHourOf(p.items[i], catches * (p.items[i + 1] or 0) / 100)
                total = total + v
                if v > bestV then best, bestV = tostring(p.items[i]), v end
            end
            if total > 0 then
                out[#out + 1] = {key = 'fish:pool:' .. p.name .. ':' .. p.zone, kind = 'fish', zone = p.zone, name = p.name,
                                 best = best, perHour = total, place = {map = p.map, x = p.x, y = p.y},
                                 label = 'Fish ' .. p.name .. ' in ' .. p.zone}
            end
        end
    end
    return out
end)

-- `farmWhere (item, count, key, who)`: the pools that give an item, in waters his Fishing lands; units an hour.
F:answer('farmWhere', function(item, count, key, who)
    key = key or me()
    local rank = fishingRank(key, who)
    if rank <= 0 then return {} end
    local catches = 3600 / math.max(1, (F.catchSeconds()))
    local out = {}
    for _, p in ipairs(FS.ask('Drops', 'pools') or {}) do
        local water = p.zone and F.WATER[p.zone]
        if water and rank >= water and p.map then
            for i = 1, #p.items - 1, 2 do
                if tostring(p.items[i]) == tostring(item) and (p.items[i + 1] or 0) > 0 then
                    out[#out + 1] = {text = 'Fish ' .. p.name .. ' in ' .. p.zone, kind = 'fish', name = p.name, zone = p.zone,
                                     place = {map = p.map, x = p.x, y = p.y}, perHour = catches * p.items[i + 1] / 100,
                                     far = keptOut(who, p.area) or nil}
                end
            end
        end
    end
    return out
end)

------------------------------------------------------------------------------------------------ cooking to sell
-- FARM-26 with PROF-42, 43, 43a and buys-need-sales-proof (11-19: "that should be collected from our own data with a
-- higher value of probability"): a dish the cook knows is made to sell only when our own scans saw it sell (10 sales on 3
-- days, AH-59c, Craft routes' `confirmed`), valued at their median after the house's 5%; its parts at their usual price
-- (PROF-42, gathered and fished ones too: what they would sell for), a vendor's at its price; a part with no price at all
-- leaves the dish out. It must make 1s a craft and clear its parts by 30% (PROF-43, 43a). A batch is a fifth of a day's
-- sales, at most 20 (PROF-43). It is made from what he holds (his catch, the bank) and what a vendor sells, the vendor's
-- parts bought only once Gold pays them; never on the house (a buy to resell needs more than a guess). The product goes
-- to the house by the selling rules.
F.COOK_MIN, F.COOK_MARGIN = 100, 0.30
F.COOK_SHARE, F.COOK_MOST = 0.2, 20
F.CUT = 0.05
local function vendorUnit(item)
    local v = FS.ask('World', 'vendorPrice', tostring(item))
    if type(v) == 'table' then
        if v.faction and (v.rank or 0) > 3 then return nil end                 -- PROF-60b: at a reputation is no source
        return v.unit
    end
    return tonumber(v)
end
local cookMemo = {}
function F.cookToSell(key)
    key = key or me()
    local t = FS.game.now()
    if cookMemo.key == key and cookMemo.at and t - cookMemo.at < 5 then return cookMemo.list end
    local out = {}
    local book = FS.ask('Professions', 'book', 'Cooking', key)
    for spell, r in pairs(type(book) == 'table' and book or {}) do
        if type(spell) == 'number' and type(r) == 'table' and r.learned and r.item and type(r.reagents) == 'table' then
            local ok, median = FS.ask('Craft routes', 'confirmed', r.item)
            local proof = ok and FS.ask('Prices', 'salesProof', tostring(r.item))
            if ok and median and proof then
                local qty = math.max(1, tonumber(r.qty) or 1)
                local net = math.floor(median * (1 - F.CUT)) * qty
                local parts, priced, vendorCost, lim = 0, true, 0, nil
                for _, g in ipairs(r.reagents) do
                    local n = g.count or 1
                    local v = vendorUnit(g.item)
                    local u = v or FS.ask('House prices', 'usual', tostring(g.item))
                    if not u then priced = false; break end
                    parts = parts + u * n
                    if v then vendorCost = vendorCost + v * n
                    else
                        local held = count(g.item, nil, key)
                        lim = math.min(lim or math.huge, math.floor(held / n))
                    end
                end
                local profit = net - parts
                if priced and profit >= F.COOK_MIN and profit >= parts * F.COOK_MARGIN then
                    local perDay = proof.perDay or ((proof.units or 0) / 7)
                    local batch = math.min(F.COOK_MOST, math.floor((perDay or 0) * F.COOK_SHARE))
                    if batch >= 1 then
                        out[#out + 1] = {spell = spell, item = tostring(r.item), name = r.name or nameOf(r.item), qty = qty,
                                         net = net, parts = parts, profit = profit, perDay = perDay, batch = batch,
                                         make = math.max(0, math.min(batch, lim or batch)), vendorCost = vendorCost,
                                         reagents = r.reagents}
                    end
                end
            end
        end
    end
    table.sort(out, function(a, b) if a.profit ~= b.profit then return a.profit > b.profit end return a.item < b.item end)
    cookMemo = {key = key, at = t, list = out}
    return out
end
local function cookFunded(e) return e.vendorCost <= 0 or FS.ask('Gold', 'funded', 'cook:' .. e.item) == true end
-- PROF-41b: a craft to sell waits while Crafting Mode holds the character (the 150 push's crafts first).
local function paused(key) return FS.ask('Crafting', 'holds', key) == true end
F:answer('cookToSell', function(key) return F.cookToSell(key) end)
-- The executor's craft (Services/Professions.lua): a batch to sell, in a city, made on his press.
F:answer('crafts', function(key)
    key = key or me()
    local out = {}
    if paused(key) then return out end
    for _, e in ipairs(F.cookToSell(key)) do
        if e.make >= 1 and cookFunded(e) then
            out[#out + 1] = {key = 'cook:' .. e.item, item = e.item, spell = e.spell, prof = 'Cooking', count = e.make,
                urgency = 'soon', why = string.format('To sell: about %s profit a craft; our scans saw it sell %.1f a day (FARM-26, AH-59c)',
                    FS.ask('House prices', 'money', e.profit) or tostring(e.profit), e.perDay or 0)}
        end
    end
    return out
end)
-- Its vendor parts once Gold pays them (the profit's minutes): one gold ask a dish.
F:answer('spend', function(key)
    if (key and key ~= me()) or paused(me()) then return {} end
    local out = {}
    for _, e in ipairs(F.cookToSell(me())) do
        if e.make >= 1 and e.vendorCost > 0 then
            out[#out + 1] = {id = 'cook:' .. e.item, cost = e.vendorCost * e.make,
                             minutes = FS.ask('Gold', 'minutes', e.profit * e.make) or 0,
                             words = 'Cook ' .. e.make .. ' ' .. tostring(e.name) .. ' to sell', why = 'FARM-26: its vendor parts'}
        end
    end
    return out
end)
-- The batch's parts ride in the bags in a city: the held ones from the bank, the vendor's bought once paid; the held ones
-- are kept from a sale meanwhile (the lures' stock and claims above come first).
local lureStock, lureClaims = F.answers.stock, F.answers.claims
F:answer('claims', function(key)
    key = key or me()
    local out = lureClaims(key) or {}
    for _, e in ipairs(F.cookToSell(key)) do
        if e.make >= 1 then
            for _, g in ipairs(e.reagents) do
                if not vendorUnit(g.item) then
                    out[#out + 1] = {item = tostring(g.item), count = e.make * (g.count or 1), where = 'any', never = {'sell'},
                                     why = 'Cooked to sell: ' .. e.make .. ' ' .. tostring(e.name) .. ' (FARM-26)'}
                end
            end
        end
    end
    return out
end)
F:answer('stock', function(key)
    key = key or me()
    local out = lureStock(key) or {}
    if key == me() and FS.ask('Professions', 'inCity') and not paused(key) then
        for _, e in ipairs(F.cookToSell(key)) do
            if e.make >= 1 and cookFunded(e) then
                for _, g in ipairs(e.reagents) do
                    out[#out + 1] = {item = tostring(g.item), bags = e.make * (g.count or 1), get = vendorUnit(g.item) and {'bank', 'vendor'}
                        or {'bank'}, urgency = 'soon', why = 'Cooked to sell: ' .. e.make .. ' ' .. tostring(e.name) .. ' (FARM-26)'}
                end
            end
        end
    end
    return out
end)

F:listen('Core.ready', function()
    sync(); F.update()
    -- what Professions, Gold and Bags re-read when the dishes change
    F:announce('crafts'); F:announce('spendChanged')
end)
for _, ev in ipairs({'Professions.read', 'Characters.bags', 'Characters.bank'}) do
    F:listen(ev, function() cookMemo = {} end)
end
F:listen('Core.settingChanged', function(name, k, value)
    if name ~= F.name or k ~= 'fisherman' or syncing then return end
    local s = F:saved()
    if value == true then s.fisherman = me() elseif s.fisherman == me() then s.fisherman = nil end
    sync()
    F.update()
end)
-- The Settings page's pick of another character (or none) as the fisherman (added by the crafting worker, 11-29).
F:listen('Settings.fisherman', function(key) F:saved().fisherman = key; sync(); F.update() end)
for _, ev in ipairs({'Characters.bags', 'Characters.profSkills', 'Characters.levelUp', 'Professions.skillUp', 'Travel.changed',
                     'Calendar.read', 'PLAYER_ENTERING_WORLD', 'Crafting.changed'}) do
    F:listen(ev, F.update)
end
F:answer('fisherman', F.fisherman)
F:answer('fishers', F.fishers)
F:answer('tourney', function() return F.tourney() end)
F:answer('debug', function()
    local buy, stack, best = F.buy(me())
    local start = F.tourney()
    return {fisherman = F.fisherman(), buy = buy, stack = stack, best = best, tourney = start}
end)

-- Find (UI-14c, the blueprint's "a profession trainer and its ranks: Training, and that profession's module"): a rank no
-- trainer gives, asked as "<rank> fishing": where it is got, the skill and level it waits for (PROF-09, 09a).
F:answer('find', function(words)
    for _, sp in pairs(F.RANKS) do
        if words == (sp.word .. ' Fishing'):lower() then
            return {{kind = 'rank', name = sp.text, words = sp.text, text = (tostring(sp.text):gsub('^[^:]*: ', '')),
                     skill = sp.skill, level = sp.level, why = sp.why, place = placeOf(sp, me())}}
        end
    end
end)
