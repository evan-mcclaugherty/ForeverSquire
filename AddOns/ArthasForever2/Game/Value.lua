-- Value: gear values (GEAR-10, 13, 14; 11-18: "do it i don't like pawn"). Every gear piece a playing character wears
-- or holds, the spares the others hold that it could wear, the house's candidates and the crafters' products are
-- weighed for each character with OneForAll's stat weights (another author's addon: its Gear Value, by class, talent
-- tree and level, from SimGear Forever's data), and the values become facts (score[char|item]) that Rules/Gear.lua
-- reads. Rules never read OneForAll, so the tests plan what the game plans (the gloves, docs/history/REDESIGN.md why 5).
-- Also read here: each character's spec as OneForAll sees it (gearSpec, at its own login), whether its weights are
-- there (gearWeights), a piece's stats and weapon speed (stats), and the weapon skills known (proficiency, GEAR-07).
-- The weights are tables, so another character's pieces are weighed on its own tree and level from this login.
local _, NS = ...
local G, U = NS.Game, NS.U
local P = {jobs = {}, next = 1, tries = {}, done = {}}
NS.Value = P

P.PER_FRAME = 20        -- pieces weighed a frame: a sum of a few stats each (Pawn read a tooltip on each: 2 a frame)
P.QUIET = 2             -- seconds after a change before the pieces are weighed again
P.RETRY = 3             -- Q-ITEM-02: a piece still loading is asked again every 3 s, 5 times
P.TRIES = 5
-- Q-ITEM-12: GetItemStats answers with the *_SHORT keys; the five for GEAR-13's fallback.
P.STAT = {ITEM_MOD_STRENGTH_SHORT = 'str', ITEM_MOD_AGILITY_SHORT = 'agi', ITEM_MOD_STAMINA_SHORT = 'sta',
    ITEM_MOD_INTELLECT_SHORT = 'int', ITEM_MOD_SPIRIT_SHORT = 'spi'}
-- The spells that are the weapon skills (read on Tidwell 2026-11-09 with IsPlayerSpell).
P.SKILL_SPELLS = {[196] = 'One-Handed Axes', [197] = 'Two-Handed Axes', [198] = 'One-Handed Maces',
    [199] = 'Two-Handed Maces', [200] = 'Polearms', [201] = 'One-Handed Swords', [202] = 'Two-Handed Swords',
    [227] = 'Staves', [1180] = 'Daggers', [15590] = 'Fist Weapons', [264] = 'Bows', [266] = 'Guns',
    [5011] = 'Crossbows', [2567] = 'Thrown', [5009] = 'Wands', [674] = 'Dual Wield'}
-- A weapon's speed against the kind's normal speed (SimGear's, as OneForAll weighs it): {normal, slowest, fastest}.
P.SPEED_KIND = {twoHand = {3.3, 2.8, 3.9}, oneHand = {2.4, 1.5, 2.9}, dagger = {1.7, 1.3, 1.9}, ranged = {2.8, 2.0, 3.2}}
-- Facts whose change can change a score (never the kinds P.scan writes: no loop). The house pieces
-- (gearCands) are written by the pass that P.scan starts, and P.scan then weighs them: it starts no new pass
-- while nothing it reads has moved.
P.WATCH = {identity = true, equipped = true, bags = true, bank = true, mailbox = true, transit = true,
    settings = true, iteminfo = true, gearCands = true, gearSpec = true, gearWeights = true}

---------------------------------------------------------------------------------------------------
-- OneForAll's weights (GEAR-10). Read, never changed (its settings are its own).

-- Its namespace (it publishes it as the global OneForAll), when its weights are there.
function P.ofa()
    local o = rawget(_G, 'OneForAll')
    if type(o) == 'table' and type(o.GEAR_WEIGHTS) == 'table' and type(o.GEAR_STAT_KEYS) == 'table' then return o end
    return nil
end
function P.ready() return P.ofa() ~= nil end

-- A table's signature (a custom set's weights), so a change weighs again.
local function sigOf(t)
    local keys = U.keys(t or {})
    local parts = {}
    for i, k in ipairs(keys) do parts[i] = tostring(k) .. '=' .. tostring(t[k]) end
    return table.concat(parts, ',')
end

-- GEAR-10a (11-21, OneForAll 6.2.13: "The Gear Value uses new stat weights for every class and spec (from Geared
-- Forever)"; every value we had kept was on the old weights, and only a level up would have weighed it again): a
-- fingerprint of OneForAll's weights, its stat names and ratings, taken once per load of them; a new one weighs every
-- piece again.
local fpCache = {}
function P.fingerprint(o)
    o = o or P.ofa()
    if not o then return nil end
    if fpCache.of == o.GEAR_WEIGHTS and fpCache.keys == o.GEAR_STAT_KEYS and fpCache.rating == o.GEAR_RATING then
        return fpCache.sig
    end
    local h, n = 7, 0
    local function mix(s)
        s = tostring(s)
        for i = 1, #s do h = (h * 31 + s:byte(i)) % 2147483629 end
        n = n + 1
    end
    local function walk(t, depth)
        if type(t) ~= 'table' or depth > 6 then mix(t); return end
        local keys = {}
        for k in pairs(t) do keys[#keys + 1] = k end
        table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
        for _, k in ipairs(keys) do
            mix(k)
            local v = t[k]
            if type(v) == 'number' then mix(string.format('%.6g', v)) else walk(v, depth + 1) end
        end
    end
    walk(o.GEAR_WEIGHTS, 0); walk(o.GEAR_STAT_KEYS, 0); walk(type(o.GEAR_RATING) == 'table' and o.GEAR_RATING or {}, 0)
    fpCache = {of = o.GEAR_WEIGHTS, keys = o.GEAR_STAT_KEYS, rating = o.GEAR_RATING, sig = string.format('%x', h)}
    return fpCache.sig
end

-- GEAR-09a: the spec OneForAll weighs the character logged in with: its Gear Planner's pick, else the talent tree with
-- the most points (its own read of the talents), else none (its leveling curve). Written for this character; the
-- others keep what was read at their last login.
function P.readSpec()
    local store = NS.store
    if not store then return end
    local o = P.ofa()
    local had = store:get('gearWeights', 'account')
    local sig = o and P.fingerprint(o) or nil                                         -- GEAR-10a
    if not (had and had.loaded == (o ~= nil) and had.sig == sig) then
        store:set('gearWeights', 'account', {loaded = o ~= nil, sig = sig})
    end
    if not o then return end
    local me = G.charKey()
    local id = store:get('identity', me)
    local class = id and id.class and tostring(id.class):upper()
    local data = class and o.GEAR_WEIGHTS[class]
    if type(data) ~= 'table' then return end
    local db = rawget(_G, 'OneForAllCharDB')
    local pick = type(db) == 'table' and db.gearSpec or nil
    local fact = {}
    if pick == 'custom' and type(db.gearCustom) == 'table' then
        -- as OneForAll counts them (6.2.5): only the stats its editor shows (GEAR_CUSTOM_STATS), when it lists them
        local shown
        if type(o.GEAR_CUSTOM_STATS) == 'table' and #o.GEAR_CUSTOM_STATS > 0 then
            shown = {}
            for _, st in ipairs(o.GEAR_CUSTOM_STATS) do if type(st) == 'table' and st[1] then shown[st[1]] = true end end
        end
        local w = {}
        for k, v in pairs(db.gearCustom) do if type(v) == 'number' and (not shown or shown[k]) then w[k] = v end end
        fact.custom, fact.customSig, fact.name = w, sigOf(w), 'Custom'
    else
        local tree = (type(pick) == 'number' and type(data.specs) == 'table' and data.specs[pick]) and pick or nil
        if not tree and type(o.TalentPointsPerTree) == 'function' then
            local ok, pts = pcall(o.TalentPointsPerTree)
            if ok and type(pts) == 'table' then
                local best = 0
                for i = 1, 3 do
                    local n = tonumber(pts[i]) or 0
                    if n > best then tree, best = i, n end
                end
            end
        end
        fact.tree = tree
        local spec = tree and type(data.specs) == 'table' and data.specs[tree]
        fact.name = type(spec) == 'table' and spec.name or 'Leveling'
    end
    local old = store:get('gearSpec', me)
    if not (old and old.tree == fact.tree and old.name == fact.name and old.customSig == fact.customSig) then
        store:set('gearSpec', me, fact)
    end
end

-- A leveling curve's weights at a level. The interpolation follows OneForAll's curveAt (GPL-3.0) and is not
-- included in this public copy.
local function curveAt(curve, level) return nil end

-- The weights for a class, tree (nil: the leveling curve) and level, or a custom set; nil without OneForAll.
local wcache = {}
function P.weights(class, level, tree, custom, customSig)
    local o = P.ofa()
    if not o then return nil end
    local key = tostring(class) .. ':' .. tostring(tree) .. ':' .. tostring(level) .. ':' .. tostring(customSig)
        .. ':' .. tostring(P.fingerprint(o))                                         -- GEAR-10a
    if wcache[key] then return wcache[key] end
    local w
    if custom then
        w = {}
        for k, v in pairs(custom) do w[k] = v end
        w.dpsmelee, w.dpsoh = w.dpsmelee or 0, w.dpsoh or 0
    else
        local data = o.GEAR_WEIGHTS[class]
        if type(data) ~= 'table' then return nil end
        local spec = tree and type(data.specs) == 'table' and data.specs[tree] or nil
        if spec and (level or 1) >= 60 and type(spec.raid) == 'table' then
            w = {}
            for k, v in pairs(spec.raid) do w[k] = v end
        else
            local curves = type(data.curves) == 'table' and data.curves or {}
            w = curveAt(curves[spec and spec.curve or 'Leveling'] or curves.Leveling, level or 1)
            if not w then return nil end
        end
        -- Forever has one hit and one crit rating for melee and spells
        w.hit = math.max(w.hit or 0, w.shit or 0)
        w.crit = math.max(w.crit or 0, w.scrit or 0)
    end
    wcache[key] = w
    return w
end

-- A piece's value in a slot on those weights, from its stats fact: each stat by its weight (ratings per 1 %), weapon
-- DPS by the hand's own weight (an off hand's own, else half the main hand's), spell power at the better of its
-- damage and healing weights, one hit and one crit, and the weapon's speed. nil without its stats.
function P.of(st, slot, W, info)
    local o = P.ofa()
    if not (o and W and type(st) == 'table' and type(st.mods) == 'table') then return nil end
    local KEYS, RATING = o.GEAR_STAT_KEYS, type(o.GEAR_RATING) == 'table' and o.GEAR_RATING or {}
    local mods = st.mods
    local wand = info and info.class == 2 and info.sub == 19
    local total, dpsValue = 0, 0
    for k, v in pairs(mods) do
        local s = KEYS[k]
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
                local val = RATING[s] and v / RATING[s] or v
                if slot == 17 and s == 'dps' and wk ~= 'dpsoh' then val = val * 0.5 end
                total = total + val * w
                if s == 'dps' then dpsValue = dpsValue + val * w end
            end
        end
    end
    -- GEAR-13b (11-19: OneForAll called the Ironforge Greathammer a 1.7% downgrade, its 42 Fire damage blast counted as
    -- nothing; "yes do what you recommend"): a weapon's "Chance on hit" damage counts as firing once a minute, as weapon
    -- DPS on the hand's own weight
    local proc = tonumber(st.proc)
    if proc and proc > 0 and (slot == 16 or slot == 17 or slot == 18) then
        local wk = (slot == 17 and W.dpsoh and 'dpsoh') or ((slot == 16 or slot == 17) and W.dpsmelee and 'dpsmelee')
            or (wand and W.dpswand and 'dpswand') or 'dps'
        local w = W[wk] or 0
        local val = proc * (tonumber(st.ppm) or P.PROC_PER_MIN) / 60                -- GEAR-13c: measured, once trusted
        if slot == 17 and wk ~= 'dpsoh' then val = val * 0.5 end
        total = total + val * w
    end
    local sp = tonumber(st.speed)
    local wsp = (slot == 16 and W.speed) or (slot == 17 and W.speedoh) or 0
    if wsp ~= 0 and mods.ITEM_MOD_DAMAGE_PER_SECOND_SHORT and sp then
        total = total + (wsp > 0 and sp * wsp or -wsp * math.max(0, 4 - sp))
    end
    local pct = (slot == 16 and W.spdmh) or (slot == 17 and W.spdoh) or (slot == 18 and W.spdrg)
    if pct and pct ~= 0 and dpsValue > 0 and sp then
        local kind = 'ranged'
        if slot ~= 18 then
            kind = (info and info.equip == 'INVTYPE_2HWEAPON' and 'twoHand')
                or (info and info.class == 2 and info.sub == 15 and 'dagger') or 'oneHand'
        end
        local k = P.SPEED_KIND[kind]
        total = total + dpsValue * pct / 100 * (math.min(math.max(sp, k[2]), k[3]) - k[1])
    end
    return math.floor(total * 100 + 0.5) / 100
end

---------------------------------------------------------------------------------------------------
-- The facts.

-- An item string the client can answer for a key (Q-ITEM-04): a roll as a bonus id, a negative
-- one as a Classic suffix.
function P.linkOf(key)
    local id, roll = tostring(key):match('^(%d+):(%-?%d+)$')
    local str
    if id then
        roll = tonumber(roll)
        if roll < 0 then str = 'item:' .. id .. ':0:0:0:0:0:' .. roll
        else str = 'item:' .. id .. string.rep(':', 12) .. '1:' .. roll end
    else
        str = 'item:' .. tostring(key)
    end
    local _, link = G.call('C_Item.GetItemInfo', str)
    return link
end

-- GEAR-07: the weapon skills this character knows. Never written when the client knows none yet
-- (at login the spells may not be in): unknown blocks nothing, "none" would block every weapon.
function P.readProficiency()
    local weapons, any = {}, false
    for id, name in pairs(P.SKILL_SPELLS) do
        local yes = G.call('IsPlayerSpell', id)
        if yes == nil then yes = G.call('C_SpellBook.IsSpellKnown', id) end
        if yes then
            weapons[name] = true
            if name ~= 'Dual Wield' then any = true end
        end
    end
    if any then NS.store:set('proficiency', G.charKey(), {weapons = weapons}) end
end

-- A weapon's speed from its tooltip (GetItemStats has no speed), nil when none is read.
function P.speedOf(id)
    local data = G.call('C_TooltipInfo.GetItemByID', id)
    local label = rawget(_G, 'SPEED') or 'Speed'
    for _, line in ipairs(type(data) == 'table' and data.lines or {}) do
        local right = tostring(line.rightText or '')
        local v = right:match('(%d+[%.,]%d+)')
        if v and right:find(label, 1, true) then return tonumber((v:gsub(',', '.'))) end
    end
    return nil
end

-- GEAR-13b: a weapon's "Chance on hit: ... N (school) damage" from its tooltip: the damage (a range's middle), and
-- whether a tooltip was there to read.
P.PROC_PER_MIN = 1
function P.procOf(id)
    local data = G.call('C_TooltipInfo.GetItemByID', id)
    if type(data) ~= 'table' or type(data.lines) ~= 'table' then return nil, false end
    local trig = rawget(_G, 'ITEM_SPELL_TRIGGER_ONPROC') or 'Chance on hit:'
    for _, line in ipairs(data.lines) do
        local left = tostring(line.leftText or '')
        if left:find(trig, 1, true) then
            local lo, hi = left:match('(%d+) to (%d+)')
            if lo then return (tonumber(lo) + tonumber(hi)) / 2, true end
            local n = left:match('(%d+) %a* ?[Dd]amage')
            if n then return tonumber(n), true end
        end
    end
    return nil, true
end

-- A piece's stats from its link (Q-ITEM-12): every stat the client gives (OneForAll's weights read them), the five
-- for GEAR-13's fallback, and a weapon's speed. The item's own stats: its key's link carries no enchant.
function P.readStats(key, link)
    local had = NS.store:get('stats', key)
    local hid = U.itemId(key)
    local hinfo = hid and NS.store:get('iteminfo', tostring(hid))
    -- GEAR-13b: a weapon's stats read before the blast was looked for are read once more
    if had and had.mods and not (hinfo and hinfo.class == 2 and had.procRead == nil) then
        -- GEAR-13c: the measured rate rides on the stats
        if hinfo and hinfo.class == 2 and had.proc and P.measuredPpm and P.measuredPpm(key) ~= had.ppm then
            local c = U.copy(had)
            c.ppm = P.measuredPpm(key)
            NS.store:set('stats', key, c)
            return c
        end
        return had
    end
    local t = G.call('C_Item.GetItemStats', link)
    if type(t) ~= 'table' then t = G.call('GetItemStats', link) end
    if type(t) ~= 'table' then return nil end
    local out = {mods = {}}
    for k, v in pairs(t) do
        if type(v) == 'number' then
            out.mods[k] = v
            local s = P.STAT[k]
            if s then out[s] = v end
        end
    end
    local id = U.itemId(key)
    local info = id and NS.store:get('iteminfo', tostring(id))
    if info and info.class == 2 then
        out.speed = P.speedOf(id)
        local proc, read = P.procOf(id)                                        -- GEAR-13b
        out.proc, out.procRead = proc, read and true or false
        out.ppm = proc and P.measuredPpm and P.measuredPpm(key) or nil              -- GEAR-13c
    end
    NS.store:set('stats', key, out)
    return out
end

-- The playing characters (Resting ones are planned for nothing, OTHER-09), the one logged in always.
local function playing(store)
    local me, out = G.charKey(), {}
    for _, c in ipairs(U.keys(store.db.facts.identity)) do
        local s = store:get('settings', c)
        if c == me or not (s and s.resting) then out[#out + 1] = c end
    end
    return out
end

local ONE_HAND_OFF = {INVTYPE_WEAPON = true, INVTYPE_WEAPONOFFHAND = true}

-- A character's weighing: its wearer (Rules/Gear.lua), the weights for its tree and level, and their signature.
local function weigher(view, c)
    local w = NS.Gear.wearer(view, c)
    if not (w and w.mode == 'value' and w.scale) then return nil end
    local tree, custom, customSig = NS.Gear.valueSpec(view, c, w.class)
    local W = P.weights(w.class, w.level, tree, custom, customSig)
    if not W then return nil end
    return {w = w, W = W, scale = w.scale}
end

-- QUEST-06d: how much better a quest's reward is than what this character wears where it goes: its value on his
-- weights (OneForAll's, GEAR-09) less the worn piece's (an empty slot counts 0); nil when it cannot be told (no
-- weights, not gear, not for his class or level, the worn piece not weighed yet).
P.EQUIP_SLOTS = {INVTYPE_HEAD = {1}, INVTYPE_NECK = {2}, INVTYPE_SHOULDER = {3}, INVTYPE_CHEST = {5}, INVTYPE_ROBE = {5},
    INVTYPE_WAIST = {6}, INVTYPE_LEGS = {7}, INVTYPE_FEET = {8}, INVTYPE_WRIST = {9}, INVTYPE_HAND = {10},
    INVTYPE_FINGER = {11, 12}, INVTYPE_TRINKET = {13, 14}, INVTYPE_CLOAK = {15}, INVTYPE_WEAPON = {16, 17},
    INVTYPE_SHIELD = {17}, INVTYPE_2HWEAPON = {16}, INVTYPE_WEAPONMAINHAND = {16}, INVTYPE_WEAPONOFFHAND = {17},
    INVTYPE_HOLDABLE = {17}, INVTYPE_RANGED = {18}, INVTYPE_RANGEDRIGHT = {18}, INVTYPE_THROWN = {18}, INVTYPE_RELIC = {18}}
-- `above`: levels over him its level may be (QUEST-08: a slot a reward fills within 2 levels); none: his own level only.
function P.rewardGain(link, info, above)
    local store = NS.store
    if not (store and link and info and info.equip) then return nil end
    local slots = P.EQUIP_SLOTS[info.equip]
    if not slots then return nil end
    local view = store:view()
    local x = weigher(view, G.charKey())
    if not x then return nil end
    local lv = (x.w.level or 1) + (tonumber(above) or 0)
    if (info.req or 0) > lv or not NS.Gear.canWear(x.w.class, lv, info, x.w.skills)
        or NS.Gear.skillNeed(x.w.skills, info) then return nil end                            -- GEAR-05c
    local id = U.itemId(link)
    local st = id and P.readStats(tostring(id), link)
    if not st then return nil end
    local best
    for _, slot in ipairs(slots) do
        local v = P.of(st, slot, x.W, info)
        local eq = x.w.equipped and x.w.equipped[slot]
        local worn = 0
        if eq and eq.item then worn = NS.Gear.score(view, x.w, eq.item, slot) end
        if v and worn then
            local gain = v - worn
            if not best or gain > best then best = gain end
        end
    end
    return best
end

-- Every piece to weigh: each playing character's own gear (worn, bags, bank, mail, on its way) on
-- its own weights, and the others' free spares it could wear now (MAIL-09). A piece already weighed
-- on the same weights is not weighed again.
-- OTHER-14 (11-27, his stutter report: "gear scan" 25-53 ms a call, 54 calls in 16 minutes): the scan runs in slices of
-- P.SCAN_MS a frame (P.stepScan, from the weighing's own frame), a pause each character and every few pieces.
P.SCAN_MS = 4
P.SCAN_STEP = 8             -- pieces between pauses (ours)
local function pause()
    if P.scanCo and coroutine.running() == P.scanCo then coroutine.yield() end
end
function P.scan()
    if not NS.store then return end
    if G.inCombat() then P.waiting = true; return end     -- never in combat (OTHER-11)
    if P.scanCo then P.scanAgain = true; return end
    P.scanCo = coroutine.create(P.scanBody)
    P.stepScan()
end
function P.stepScan()
    local co = P.scanCo
    if not co or G.inCombat() then return end
    local clock = rawget(_G, 'debugprofilestop')
    local start = clock and clock() or 0
    repeat
        local ok, err = coroutine.resume(co)
        if not ok then
            P.scanCo = nil
            if G.trace then pcall(G.trace, 'gear scan failed', tostring(err)) end
            return
        end
        if coroutine.status(co) == 'dead' then
            P.scanCo = nil
            if P.scanAgain then P.scanAgain = nil; P.soon(0.5) end
            return
        end
    until not clock or clock() - start >= P.SCAN_MS
end
function P.scanBody()
    local store = NS.store
    if not store then return end
    pcall(P.readSpec)
    local view = store:view()
    local chars = playing(store)
    local holds, who = {}, {}
    for _, c in ipairs(chars) do
        holds[c] = NS.Planner.holdings(view, c)
        who[c] = weigher(view, c)
        pause()
    end
    pcall(P.readProficiency)
    local jobs, seen, missing = {}, {}, false
    local function gearInfo(key)
        local info = NS.Gear.infoOf(view, key)
        if info and NS.Gear.isGear(key, info) then return info end
    end
    local function add(c, key, link, info)
        local k = c .. '|' .. key
        if seen[k] then return end
        seen[k] = true
        local x = who[c]
        -- GEAR-13: without OneForAll's weights the fallback score reads the piece's stats
        if not x then pcall(P.readStats, key, link); return end
        local off = (x.w.dual and ONE_HAND_OFF[info.equip or '']) and true or nil
        local had = (not P.forgotten or P.done[k]) and store:get('score', k)
        local st = info.class == 2 and store:get('stats', key)
        local stale = info.class == 2 and (not (st and st.procRead ~= nil)            -- GEAR-13b: once
            or (st and st.proc and st.ppm ~= P.measuredPpm(key)))                       -- GEAR-13c: a new measure
        if had and had.scale == x.scale and (not off or had.offScale == x.scale) and not stale then return end
        jobs[#jobs + 1] = {key = k, char = c, item = key, link = link, scale = x.scale, W = x.W, info = info, off = off}
    end
    for _, c in ipairs(chars) do
        pause()
        for hn, h in ipairs(holds[c]) do
            if hn % P.SCAN_STEP == 0 then pause() end
            local info = gearInfo(h.item)
            if info then
                -- the item's own stats: its key's link (an enchant on the worn piece is left out, as OneForAll does)
                local link = P.linkOf(h.item) or h.link
                if not link then
                    -- not in this client's cache yet (another character's piece): asked for (Q-ITEM-02)
                    local id = U.itemId(h.item)
                    if id then G.call('C_Item.RequestLoadItemDataByID', id); missing = true end
                else
                    add(c, h.item, link, info)
                    -- the others it could go to by mail: unbound, wearable now
                    if not h.bound and h.place ~= 'worn' and h.place ~= 'transit' then
                        for _, o in ipairs(chars) do
                            local oid = o ~= c and store:get('identity', o)
                            local oc = oid and oid.class and tostring(oid.class):upper()
                            local osk = oc and store:get('skills', o)                                  -- GEAR-05c
                            if oc and (info.req or 0) <= (oid.level or 1) and NS.Gear.canWear(oc, oid.level or 1, info, osk)
                                and not NS.Gear.skillNeed(osk, info) then
                                add(o, h.item, link, info)
                            end
                        end
                    end
                end
            end
        end
    end
    -- GEAR-22: the house pieces the cheap pass kept for each character (P.candidates below) are weighed for it
    for _, c in ipairs(chars) do
        pause()
        local cands = store:get('gearCands', c)
        for kn, key in ipairs(type(cands) == 'table' and cands.items or {}) do
            if kn % P.SCAN_STEP == 0 then pause() end
            local id = U.itemId(key)
            local info = gearInfo(key)
            if not info then
                if id and not store:get('iteminfo', tostring(id)) and NS.Readers and NS.Readers.readInfo then
                    NS.Readers.readInfo(id)                       -- read when the client sends it (Q-ITEM-02)
                end
            else
                -- GEAR-05b: a piece read before its class line was: its tooltip once more ("Classes: Rogue")
                local f = id and store:get('item', tostring(id))
                if id and NS.Readers and NS.Readers.readFlags and (type(f) ~= 'table' or (f.v or 1) < (NS.Readers.FLAGS_V or 1)) then
                    pcall(NS.Readers.readFlags, id)
                    info = gearInfo(key) or info
                end
                local link = P.linkOf(key)
                if not link then
                    if id then G.call('C_Item.RequestLoadItemDataByID', id); missing = true end
                else
                    add(c, key, link, info)
                end
            end
        end
    end
    P.candidates(view, chars)
    -- GEAR-24, PROF-12: what each playing crafter's learned recipes make is weighed for every playing
    -- character who could wear it now (any level under it: GEAR-20a, the upgrade minimum decides), so a piece nobody holds yet
    -- can still be planned.
    -- CRATE-19: and what an unlearned recipe makes when a vendor seen sells that recipe for Merchant's Favor (its
    -- gear binds on pickup: the crafter's own, Rules/Prof.lua's gear plan)
    local favorTaught = {}
    for _, npc in ipairs(U.keys(store.db.facts.favorCost or {})) do
        local costs = store:get('favorCost', npc)
        for key, c in pairs(type(costs) == 'table' and costs or {}) do
            local info = type(c) == 'table' and c.recipe and store:get('iteminfo', tostring(U.itemId(key) or key))
            local taught = info and info.name and tostring(info.name):gsub('^[^:]+:%s*', '')
            if taught then favorTaught[taught:lower()] = true end
        end
    end
    for _, maker in ipairs(chars) do
        for _, list in pairs(store:get('recipes', maker) or {}) do
            pause()
            if type(list) == 'table' then
                local rn = 0
                for _, r in pairs(list) do
                    rn = rn + 1
                    if rn % P.SCAN_STEP == 0 then pause() end
                    if type(r) == 'table' and r.item and (r.learned or favorTaught[tostring(r.name or ''):lower()]) then
                        local id = U.itemId(r.item)
                        if id and not store:get('iteminfo', tostring(id)) then
                            if NS.Readers and NS.Readers.readInfo then NS.Readers.readInfo(id) end
                        end
                        local info = gearInfo(r.item)
                        if info then
                            local link = P.linkOf(r.item)
                            if not link then
                                if id then G.call('C_Item.RequestLoadItemDataByID', id); missing = true end
                            else
                                for _, o in ipairs(chars) do
                                    local oid = store:get('identity', o)
                                    local oc = oid and oid.class and tostring(oid.class):upper()
                                    local lvl = oid and oid.level or 1
                                    local req = info.req or 0
                                    -- GEAR-20a (11-17): a craft has no level cutoff (Brawler's Leather Boots, 17, for Bumblewit at 24)
                                    local osk = oc and store:get('skills', o)                          -- GEAR-05c
                                    if oc and req <= lvl and NS.Gear.canWear(oc, lvl, info, osk)
                                        and not NS.Gear.skillNeed(osk, info) then
                                        add(o, r.item, link, info)
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    P.jobs, P.next = jobs, 1
    -- pieces the client had to load: looked at again a few seconds later, a few times (Q-ITEM-02)
    if missing and (P.loadTries or 0) < P.TRIES then
        P.loadTries = (P.loadTries or 0) + 1
        P.soon(P.RETRY)
    elseif not missing then
        P.loadTries = 0
    end
end

---------------------------------------------------------------------------------------------------
---------------------------------------------------------------------------------------------------
-- House pieces worth weighing (GEAR-22). The price feed lists every piece the scans saw (per key: lvl, ilvl, q,
-- cls, last, qty, at); thousands of green rolls lie in a level's window (2,800 for a level 15, 11-13) and each
-- roll's stats are a client read. So a cheap pass first, a few hundred rows a frame and never in
-- combat (OTHER-11): the client's instant kind of each piece (Q-ITEM-01: GetItemInfoInstant, nothing loaded),
-- the buyer's own armor type and weapons (GEAR-05, GEAR-06, GEAR-07), the slots of its style (GEAR-15, GEAR-16),
-- at most 5 levels under it (GEAR-20), listed at its last scan, better than what is worn by item level and
-- quality (GEAR-13's measure). Of each slot's best few items, the rolls best for the spec's stats (Q-ITEM-12)
-- become the character's candidates (gearCands), and P.scan weighs them on OneForAll's weights. The rules choose (Rules/Gear.lua).
P.CAND_ITEMS = 6         -- items a slot looked at closely, the best by item level and quality (ours)
P.CAND_NOW = 6           -- of their rolls, weighed a slot (the old addon weighed 8 a slot, ours)
P.CAND_AHEAD = 4         -- and for a later level, the nearest levels first (GEAR-23, MONEY-17: no level cap)
P.CAND_ROWS = 400        -- feed rows looked at a frame
P.CAND_FRESH = 2 * 86400 -- listed at a scan at most 2 days older than the feed (ours)

local kinds = {}
-- An item's class, subclass and slot without loading it (Q-ITEM-01), else its read info; nil: asked next pass.
local function kindOf(id)
    local k = kinds[id]
    if k ~= nil then return k or nil end
    local _, _, _, equip, _, cls, sub = G.call('C_Item.GetItemInfoInstant', id)
    if cls then
        k = {class = cls, sub = sub, equip = (equip ~= '' and equip) or nil}
    else
        local info = NS.store:get('iteminfo', tostring(id))
        if not info then return nil end
        k = {class = info.class, sub = info.sub, equip = info.equip}
    end
    kinds[id] = k
    return k
end

-- What a buyer's candidates depend on, read cheaply: its class and level, spec and OneForAll's read of it, what it
-- wears (and whether each piece is loaded), the weapon skills it knows, Resting. The same: no new pass.
local function sigOf(view, c)
    local id = view:get('identity', c) or {}
    local st = view:get('settings', c) or {}
    local gs = view:get('gearSpec', c) or {}
    local gw = view:get('gearWeights', 'account') or {}
    local eq = view:get('equipped', c)
    local parts = {c, tostring(id.class), tostring(id.level), tostring(st.spec), tostring(st.resting),
        tostring(gs.tree), tostring(gs.customSig), tostring(gw.loaded), tostring(gw.sig), tostring(eq ~= nil)}
    for slot = 1, 19 do
        local e = eq and eq[slot]
        if e and e.item then
            parts[#parts + 1] = slot .. '=' .. tostring(e.item) .. (NS.Gear.infoOf(view, e.item) and '' or '?')
        end
    end
    local prof = view:get('proficiency', c)
    local weapons = {}
    for k in pairs(type(prof) == 'table' and type(prof.weapons) == 'table' and prof.weapons or {}) do weapons[#weapons + 1] = k end
    table.sort(weapons)
    parts[#parts + 1] = table.concat(weapons, ',')
    return table.concat(parts, '|')
end

-- A buyer as the pass sees it: its gear decision, and what it wears in each slot by GEAR-13's measure (an
-- empty slot or a tool: nothing; a piece not loaded yet: unknown, and the slot is skipped).
local function buyerOf(view, c, hold)
    local GR = NS.Gear
    local d = GR.buyer(view, c, hold)
    if not d then return nil end
    local w = d.w
    local worn = {}
    for slot = 1, 19 do
        local e = w.equipped[slot]
        if not e or not e.item then
            worn[slot] = GR.EMPTY
        else
            local info = GR.infoOf(view, e.item)
            if info then worn[slot] = GR.isGear(e.item, info) and GR.cheap(info) or GR.EMPTY end
        end
    end
    local x = weigher(view, c)
    return {char = c, d = d, w = w, W = x and x.W or nil, worn = worn, fits = {}, buckets = {}}
end

-- What is worn where a piece goes, by the same measure: the weaker of a ring's or trinket's two slots.
local function wornAt(b, f)
    if f.n == 2 and not f.gk:find('^hands') then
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

-- One feed row, for every buyer: a piece that beats what is worn joins its slot's bucket ('now' or 'ahead').
-- A row without its levels and quality (an old scan's) takes them from the item's read info, when there is one.
local function look(key, p, buyers, since)
    if type(p) ~= 'table' or (p.qty or 0) <= 0 then return end                -- listed at its last scan
    if since and p.at and p.at < since then return end
    if p.cls and p.cls ~= 2 and p.cls ~= 4 then return end
    local id = U.itemId(key)
    local k = id and kindOf(id)
    if not k or (k.class ~= 2 and k.class ~= 4) then return end
    local GR = NS.Gear
    local lvl0, ilvl, q = p.lvl, p.ilvl, p.q
    if not (lvl0 and ilvl and q) then
        local known = NS.store:get('iteminfo', tostring(id))
        if not known then return end
        lvl0, ilvl, q = lvl0 or known.req or 0, ilvl or known.ilvl or 0, q or known.quality
    end
    if (q or 0) < 1 then return end                                            -- white or better
    local info = {class = k.class, sub = k.sub, equip = k.equip, ilvl = ilvl, quality = q, req = lvl0}
    if not GR.isGear(key, info) then return end
    local cheap = GR.cheap(info)
    local fk = tostring(k.class) .. ':' .. tostring(k.equip) .. ':' .. tostring(k.sub)
    for _, b in ipairs(buyers) do
        local lvl = b.w.level
        if lvl0 >= lvl - GR.OUTGROWN and GR.ownType(b.w.class, math.max(lvl0, lvl), info) then
            local fits = b.fits[fk]
            if not fits then fits = GR.fitGroups(b.d, info); b.fits[fk] = fits end
            for _, f in ipairs(fits) do
                local worn = wornAt(b, f)
                if worn ~= nil and (worn == GR.EMPTY or cheap > worn) and not GR.blockOf(b.w, info, f.s) then
                    local bk = GR.slotKey(f.gk, f.s) .. (lvl0 > lvl and '|ahead' or '|now')
                    local bucket = b.buckets[bk]
                    if not bucket then bucket = {}; b.buckets[bk] = bucket end
                    local e = bucket[id]
                    if not e then e = {id = id, cheap = cheap, req = lvl0, price = math.huge, keys = {}, info = info}; bucket[id] = e end
                    if not e.keys[key] then
                        e.keys[key] = p.last or math.huge
                        if (p.last or math.huge) < e.price then e.price = p.last end
                    end
                end
            end
        end
    end
end

-- A roll's worth for the buyer by its stats (Q-ITEM-12): on OneForAll's weights where it is worn, else the
-- spec's GEAR-13 weights; nil when not loaded.
local function rollWorth(key, b, info)
    local link = P.linkOf(key)
    if not link then return nil end
    local t = G.call('C_Item.GetItemStats', link)
    if type(t) ~= 'table' then t = G.call('GetItemStats', link) end
    if type(t) ~= 'table' then return nil end
    if b.W then
        local slots = NS.Gear.SLOT_OF[info and info.equip or ''] or {16}
        return P.of({mods = t}, slots[1], b.W, info) or 0
    end
    local v = 0
    for k, n in pairs(t) do
        local s = P.STAT[k]
        if s and type(n) == 'number' and b.w.weights then v = v + n * (b.w.weights[s] or 0) end
    end
    return v
end

-- A bucket's candidates: the best few items (now: by the measure; ahead: the nearest levels), then of all
-- their rolls the best for the spec, the cheaper first. Returns the keys, and whether any was not loaded.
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
    for i = 1, math.min(#items, P.CAND_ITEMS) do
        local e = items[i]
        for key, price in pairs(e.keys) do
            local v = rollWorth(key, b, e.info)
            if v == nil then
                missing = true
                G.call('C_Item.RequestLoadItemDataByID', e.id)
                v = 0
            end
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
    for i = 1, math.min(#rolls, ahead and P.CAND_AHEAD or P.CAND_NOW) do out[#out + 1] = rolls[i].key end
    return out, missing
end

-- The pass itself, run a slice a frame by P.work (a coroutine): every feed row, then each buyer's buckets.
function P.candPass(buyers, prices, since)
    local n = 0
    for key, p in pairs(prices) do
        n = n + 1
        if n % P.CAND_ROWS == 0 then coroutine.yield() end
        look(key, p, buyers, since)
    end
    local missing = false
    for _, b in ipairs(buyers) do
        local set = {}
        for _, bk in ipairs(U.keys(b.buckets)) do
            coroutine.yield()                       -- a bucket a frame: its rolls ask the client for their stats
            local keys, miss = choose(b, bk, b.buckets[bk])
            if miss then missing = true end
            for _, key in ipairs(keys) do set[key] = true end
        end
        NS.store:set('gearCands', b.char, {items = U.keys(set)})
    end
    -- rolls the client had to load: chosen again a few seconds later, a few times (Q-ITEM-02)
    if missing and (P.candTries or 0) < P.TRIES then
        P.candTries = (P.candTries or 0) + 1
        P.candSig = nil
        P.soon(P.RETRY)
    elseif not missing then
        P.candTries = 0
    end
end

-- Start the pass when a buyer's level, spec, weapons or worn gear changed, or the feed did (a reload).
function P.candidates(view, chars)
    local store = NS.store
    local ref = store and store.refs and store.refs.prices
    local prices = ref and ref.data
    if type(prices) ~= 'table' or not NS.Gear or not NS.Gear.buyer then return end
    local sigs = {tostring(ref.stamp)}
    for _, c in ipairs(chars) do sigs[#sigs + 1] = sigOf(view, c) end
    local sig = table.concat(sigs, '#')
    if sig == P.candSig then return end
    P.candSig = sig
    local cache = {}
    local function hold(c)
        local h = cache[c]
        if not h then h = NS.Planner.holdings(view, c); cache[c] = h end
        return h
    end
    local buyers = {}
    for _, c in ipairs(chars) do
        local b = buyerOf(view, c, hold)
        if b then buyers[#buyers + 1] = b end
    end
    if #buyers == 0 then return end
    local since = tonumber(ref.stamp) and (tonumber(ref.stamp) - P.CAND_FRESH) or nil
    P.candJob = coroutine.create(function() P.candPass(buyers, prices, since) end)
end

---------------------------------------------------------------------------------------------------
-- GEAR-29: what a gear buy was for. Game/House.lua marks every buy in recentBuys with its want's rule (SELL-20);
-- a house gear piece (GEAR-22) or a crafted piece bought instead of made (Prof's gear plan, PROF-21) is kept
-- here with the slots it was bought for and its level: the slot rests until the wearer is 2 levels past it,
-- whatever happens to the piece (Rules/Gear.lua), and it is never disenchanted (PROF-47, Rules/Disenchant.lua).
-- Dropped once its rest is over and nothing of it is held.
local function gearWant(me, key)
    for _, w in ipairs(NS.plan and NS.plan.wants or {}) do
        if w.char == me and w.items and w.items[1] == key and (w.rule == 'GEAR-22'
                or (w.rule == 'PROF-01' and w.equipSlot and (w.tier == 'gear' or w.tier == 'ahead'))) then
            return w
        end
    end
end

function P.noteBought()
    local store = NS.store
    if not store or P.noting then return end
    P.noting = true
    local me = G.charKey()
    local bought = store:get('gearBought', me)
    local out = U.copy(type(bought) == 'table' and bought or {})
    local changed = false
    local recent = store:get('recentBuys', me)
    for _, key in ipairs(U.keys(type(recent) == 'table' and recent or {})) do
        local r = recent[key]
        local rec = out[key]
        if type(r) == 'table' and r.at and (not rec or (rec.last or 0) < r.at) then
            local w = gearWant(me, key)
            if w then
                rec = rec or {slots = {}, n = 0, at = r.at}
                rec.n, rec.last = (rec.n or 0) + 1, r.at
                -- the slots the want named, then any other the piece fits (a dual wielder's second copy: the other hand)
                local info = store:get('iteminfo', tostring(U.itemId(key)))
                local slots = {}
                for _, s in ipairs(w.gearSlots or {w.equipSlot}) do slots[#slots + 1] = s end
                for _, s in ipairs(info and NS.Gear.SLOT_OF[info.equip or ''] or {}) do slots[#slots + 1] = s end
                local have = {}
                for _, s in ipairs(rec.slots) do have[s] = true end
                for _, s in ipairs(slots) do
                    if not have[s] and #rec.slots < rec.n then rec.slots[#rec.slots + 1] = s; have[s] = true end
                end
                rec.req = w.gearReq or (info and info.req) or rec.req or 0
                out[key] = rec
                changed = true
            end
        end
    end
    -- the rest is over and nothing of it is held: forgotten
    local id = store:get('identity', me)
    local level = id and id.level or 1
    local held = {}
    for _, h in ipairs(NS.Planner.holdings(store:view(), me)) do held[h.item] = true end
    for _, key in ipairs(U.keys(out)) do
        local rec = out[key]
        if type(rec) ~= 'table' or (level >= (rec.req or 0) + NS.Gear.REST and not held[key]) then out[key] = nil; changed = true end
    end
    if changed then store:set('gearBought', me, out) end
    P.noting = nil
end


-- One piece weighed and written: its stats (read once), its value where it is worn and, for a dual wielder's
-- one-hander, in the off hand. A piece still loading is asked for and weighed again in a few seconds (Q-ITEM-02).
function P.run(j)
    local st = P.readStats(j.item, j.link)
    local slots = NS.Gear.SLOT_OF[j.info and j.info.equip or ''] or {16}
    local v = st and P.of(st, slots[1], j.W, j.info)
    if v == nil then
        local n = (P.tries[j.key] or 0) + 1
        P.tries[j.key] = n
        if n <= P.TRIES then
            local id = U.itemId(j.item)
            if id then G.call('C_Item.RequestLoadItemDataByID', id) end
            P.soon(P.RETRY)
        end
        return
    end
    local off = j.off and P.of(st, 17, j.W, j.info) or nil
    P.tries[j.key] = nil
    P.done[j.key] = true
    NS.store:set('score', j.key, {value = v, scale = j.scale, off = off, offScale = (off ~= nil) and j.scale or nil})
end

-- A few pieces a frame, never in combat; and a slice of the house pieces' pass (GEAR-22).
function P.work()
    if P.candJob and not G.inCombat() then
        local ok, err = coroutine.resume(P.candJob)
        if not ok then P.candJob = nil; G.say('the house gear pass failed: ' .. tostring(err))
        elseif coroutine.status(P.candJob) == 'dead' then P.candJob = nil end
    end
    if P.next > #P.jobs or G.inCombat() then return end
    local n = 0
    while P.next <= #P.jobs and n < P.PER_FRAME do
        local j = P.jobs[P.next]
        P.next = P.next + 1
        pcall(P.run, j)
        n = n + 1
    end
end

-- A scan soon: once a burst of changes has settled. One timer at a time for each delay, so a burst
-- (a login loads hundreds of items, Q-ITEM-03) scans once.
-- UI-46a (11-18: a 466 ms frame and 3 ms of every frame on Ashgrove, disenchanting and opening mail in Ironforge):
-- no rescan while he casts (each disenchant changes the bags) or has the mailbox or bank open; it runs once he stops.
P.pending = {}
function P.busy()
    if G.call('UnitCastingInfo', 'player') then return true end
    local R = NS.Readers
    return (R and (R.mailOpen or R.bankOpen)) and true or false
end
function P.soon(delay)
    delay = delay or P.QUIET
    if P.pending[delay] or not (C_Timer and C_Timer.After) then return end
    P.pending[delay] = true
    C_Timer.After(delay, function()
        P.pending[delay] = nil
        if P.busy() then P.soon(delay) else pcall(P.scan) end
    end)
end

-- Its spec changed (talents spent or reset, its Gear Planner's pick): read again, and weighed again.
function P.specChanged()
    pcall(P.readSpec)
    P.soon(0.5)
end

P.frame = CreateFrame('Frame')
P.frame:SetScript('OnUpdate', function()
    if P.scanCo then pcall(P.stepScan) end                 -- OTHER-14: the scan's slices
    P.work()
end)

NS.onLoad = NS.onLoad or {}
table.insert(NS.onLoad, function(store)
    store.db.facts.pawn = nil              -- Pawn's facts (11-18: Pawn dropped); its scores are weighed again (GEAR-10)
    store:onChange(function(kind) if P.WATCH[kind] then P.soon() end end)
    -- GEAR-29: a gear buy landing is recorded at once, while the plan that asked for it is still the plan
    store:onChange(function(kind)
        if kind == 'recentBuys' or kind == 'identity' then pcall(P.noteBought) end
    end)
end)
-- At login OneForAll is loaded: its spec for this character is read, and its Gear Planner's spec pick followed.
G.on('PLAYER_LOGIN', function()
    pcall(P.readSpec)
    local o = P.ofa()
    local gv = o and type(o.GearValue) == 'table' and o.GearValue
    if gv and type(gv.SetSpec) == 'function' and hooksecurefunc then
        pcall(hooksecurefunc, gv, 'SetSpec', function() P.specChanged() end)
    end
end)
-- Q-EVT-03: the client answers late at login: weighed again 10 s after entering the world.
G.on('PLAYER_ENTERING_WORLD', function() pcall(P.readSpec); P.soon(10) end)
G.on('PLAYER_REGEN_ENABLED', function() if P.waiting then P.waiting = nil; P.soon(1) end end)

---------------------------------------------------------------------------------------------------
-- GEAR-13c (11-19: "you can also keep track of the procs of weapons with enchants or abilities in the combat log to see
-- what the proc rate is?"; "2. yes"): while a weapon whose blast was read (GEAR-13b) is worn, its swings and its blasts
-- are counted from the combat log; from 20 blasts (or 500 swings) the rate measured replaces the once a minute. Light:
-- the combat log is listened to only while such a weapon is worn, counted in memory, saved when the fight ends.
NS.Store.KINDS.procSeen = 'item key'   -- {swings, procs, spell, speed}: a worn weapon's swings and blasts counted
P.PROC_TRUST = 20       -- blasts before the measured rate is used (ours)
P.PROC_SWINGS = 500     -- or this many swings: a blast that rarely fires (ours)
P.PROC_AFTER = 0.5      -- a blast lands within half a second of a hit (ours)
P.track, P.seen = {}, {}
-- Damage of his own that is no weapon's blast: his spells and weapon imbues, poisons, seals.
P.NOT_PROC = {'Windfury', 'Flametongue', 'Frostbrand', 'Rockbiter', 'Poison', 'Lightning Shield', 'Seal of', 'Judgement'}
local function ownDamage(name)
    name = tostring(name or '')
    local sp = NS.store and NS.store:get('spells', G.charKey())
    if sp and sp.known and sp.known[name] then return true end
    for _, w in ipairs(P.NOT_PROC) do if name:find(w, 1, true) then return true end end
    return false
end

-- The measured blasts a minute of swinging, once trusted; nil before.
function P.measuredPpm(key)
    local f = NS.store and NS.store:get('procSeen', tostring(key))
    if type(f) ~= 'table' then return nil end
    -- GEAR-13e: from the damage meter: its blasts (damage over the tooltip's blast) a minute of fighting
    local secs, dmg, proc = tonumber(f.secs), tonumber(f.dmg), tonumber(f.proc)
    if secs and secs > 0 and dmg and proc and proc > 0 then
        if dmg / proc < P.PROC_TRUST and secs < P.PROC_SWINGS * (tonumber(f.speed) or 3) then return nil end
        return math.floor(dmg / proc / (secs / 60) * 20 + 0.5) / 20
    end
    local swings, procs, speed = tonumber(f.swings) or 0, tonumber(f.procs) or 0, tonumber(f.speed)
    if not speed or speed <= 0 or swings <= 0 then return nil end
    if procs < P.PROC_TRUST and swings < P.PROC_SWINGS then return nil end
    return math.floor(procs / (swings * speed / 60) * 20 + 0.5) / 20
end

local cleu
function P.retrack()
    if not NS.store then return end
    local eq = NS.store:get('equipped', G.charKey()) or {}
    local t = {}
    for _, slot in ipairs({16, 17}) do
        local e = eq[slot]
        local st = e and e.item and NS.store:get('stats', e.item)
        if type(st) == 'table' and (tonumber(st.proc) or 0) > 0 then
            local seen = NS.store:get('procSeen', e.item)
            t[slot] = {key = e.item, proc = st.proc, speed = tonumber(st.speed), spell = type(seen) == 'table' and seen.spell or nil}
        end
    end
    P.track = t
    P.me = G.call('UnitGUID', 'player')
    -- Q-SEC-21 (11-19, 12 BugGrabber errors at a reload, and the "UNKNOWN()" forbids in the craft trace since 20:43):
    -- Forever's client forbids an addon to register COMBAT_LOG_EVENT_UNFILTERED (ADDON_ACTION_FORBIDDEN, "UNKNOWN()"),
    -- pcall or not: nothing listens; GEAR-13b's once a minute stands. P.onCombatLog stays for a client that allows it.
    if P.COMBAT_LOG and not cleu and type(rawget(_G, 'CreateFrame')) == 'function' then
        cleu = CreateFrame('Frame')
        cleu:SetScript('OnEvent', function() pcall(P.onCombatLog) end)
    end
    if cleu then
        if next(t) then pcall(cleu.RegisterEvent, cleu, 'COMBAT_LOG_EVENT_UNFILTERED')
        else pcall(cleu.UnregisterEvent, cleu, 'COMBAT_LOG_EVENT_UNFILTERED') end
    end
end
P.COMBAT_LOG = false          -- Q-SEC-21: forbidden on Forever

local function count(t, what)
    local s = P.seen[t.key]
    if not s then s = {swings = 0, procs = 0}; P.seen[t.key] = s end
    s[what] = s[what] + 1
    s.spell, s.speed = t.spell, t.speed
end

-- One combat log line: his swings by hand, and a tracked weapon's blast (its spell learned from the first one: damage
-- of no spell of his, within half a second of a hit, about the tooltip's number, a crit counted).
function P.onCombatLog()
    local _, sub, _, src, _, _, _, _, _, _, _, a12, a13, _, a15, _, _, _, _, _, a21 = CombatLogGetCurrentEventInfo()
    if src == nil or src ~= P.me then return end
    if sub == 'SWING_DAMAGE' or sub == 'SWING_MISSED' then
        local off = (sub == 'SWING_DAMAGE' and a21) or (sub == 'SWING_MISSED' and a13)
        local t = P.track[off and 17 or 16]
        if t then count(t, 'swings') end
        if sub == 'SWING_DAMAGE' then P.lastHit = G.clock() end
    elseif sub == 'SPELL_DAMAGE' or sub == 'SPELL_MISSED' then
        for _, t in pairs(P.track) do
            if t.spell and t.spell == a12 then count(t, 'procs'); return end
        end
        if sub ~= 'SPELL_DAMAGE' or not P.lastHit or G.clock() - P.lastHit > P.PROC_AFTER then return end
        local amount = tonumber(a15) or 0
        for _, t in pairs(P.track) do
            if not t.spell and amount >= t.proc * 0.5 and amount <= t.proc * 2.2 and not ownDamage(a13) then
                t.spell = a12
                count(t, 'procs')
                return
            end
        end
    end
end

-- Saved when the fight ends (and at logout), so nothing is written mid-fight.
function P.flushProcs()
    if not NS.store or next(P.seen) == nil then return end
    for key, s in pairs(P.seen) do
        local old = NS.store:get('procSeen', key) or {}
        NS.store:set('procSeen', key, {swings = (tonumber(old.swings) or 0) + s.swings, procs = (tonumber(old.procs) or 0) + s.procs,
            spell = s.spell or old.spell, speed = s.speed or old.speed})
    end
    P.seen = {}
end
-- 11-28 ("drop as much as we can"): the proc tester no longer runs (GEAR-13c/d/e retired); rates already measured
-- are still read by P.measuredPpm
NS.onLoad = NS.onLoad or {}
table.insert(NS.onLoad, function(s)
    s:onChange(function(kind) if kind == 'equipped' or kind == 'stats' then pcall(P.retrack) end end)
end)

G.on('SPELLS_CHANGED', function() P.soon() end)      -- a weapon skill learned (GEAR-07)
G.on('CHARACTER_POINTS_CHANGED', function() P.specChanged() end)  -- GEAR-09a: talents spent or reset
G.on('PLAYER_TALENT_UPDATE', function() P.specChanged() end)


---------------------------------------------------------------------------------------------------
-- GEAR-13d, a read-out (11-20: "i just installed Details! damage meter addon, can we get data from that while it runs?"):
-- Forever closes the combat log to addons (Q-SEC-21), but Blizzard's own damage meter (C_DamageMeter, what Details! reads
-- here) gives each fight's length and each of his spells' damage once the fight is over. After each fight its numbers
-- are kept (the last 10) for Send debug, to learn whether a weapon's blast shows there: then blasts a minute can be
-- counted (its damage over the blast's size) without the combat log. Read only; never during a fight (the numbers are
-- secret then).
P.FIGHTS_KEPT = 10
P.fights = {}
local function secret(v)
    local f = rawget(_G, 'issecretvalue')
    return type(f) == 'function' and f(v) and true or false
end
function P.readFight()
    local DM = rawget(_G, 'C_DamageMeter')
    if type(DM) ~= 'table' or type(DM.GetCombatSessionFromType) ~= 'function' then
        P.fights[#P.fights + 1] = {at = G.now(), note = 'no C_DamageMeter'}
        return
    end
    local E = rawget(_G, 'Enum')
    local dmType = E and E.DamageMeterType and E.DamageMeterType.DamageDone or 0
    local me = G.call('UnitGUID', 'player')
    local rec = {at = G.now(), sessions = {}}
    for _, st in ipairs({0, 1, 2}) do
        local ok, s = pcall(DM.GetCombatSessionFromType, st, dmType)
        if ok and type(s) == 'table' then
            local sess = {type = st, dur = not secret(s.durationSeconds) and s.durationSeconds or 'secret', spells = {}}
            local ok2, src = false, nil
            if type(DM.GetCombatSessionSourceFromType) == 'function' and me then
                ok2, src = pcall(DM.GetCombatSessionSourceFromType, st, dmType, me)
            end
            for i, sp in ipairs(ok2 and type(src) == 'table' and src.combatSpells or {}) do
                if i > 12 then break end
                local id = sp.spellID
                if secret(id) then sess.spells[#sess.spells + 1] = {secret = true}
                else
                    local keys = {}
                    if i == 1 then for k in pairs(sp) do keys[#keys + 1] = tostring(k) end table.sort(keys) end
                    sess.spells[#sess.spells + 1] = {id = id, name = G.call('C_Spell.GetSpellName', id) or G.call('GetSpellInfo', id),
                        total = not secret(sp.totalAmount) and sp.totalAmount or 'secret', keys = i == 1 and table.concat(keys, ',') or nil}
                end
            end
            rec.sessions[#rec.sessions + 1] = sess
        end
    end
    P.fights[#P.fights + 1] = rec
    while #P.fights > P.FIGHTS_KEPT do table.remove(P.fights, 1) end
end


---------------------------------------------------------------------------------------------------
-- GEAR-13e (11-20, his first fights on Ashgrove: the Ironforge Greathammer's blast shows in the damage meter as
-- "Firebolt", 517 damage in 325 s of fighting, about 2.3 blasts a minute against GEAR-13b's once): a worn weapon's blast
-- rate is measured from the damage meter (GEAR-13d) where the combat log is closed (Q-SEC-21). After each fight, what
-- the meter's whole session (Overall, type 0) gained since the last look: the seconds fought, and the blast's damage.
-- Blasts a minute = its damage / the tooltip's blast / minutes fought (crits and resists counted in). The blast is
-- learned from a fight with one damage of no spell of his (P.NOT_PROC, his spellbook, swings); a fight with none
-- fired no blast and counts its time. Used from 20 blasts (GEAR-13c); settled at 100: counting stops ("once we
-- 'establish' a proc rate maybe we don't have to keep the proc tester running anymore?").
P.PROC_DONE = 100       -- blasts that settle a weapon's rate (ours)
P.OVERALL = 0           -- the meter's whole session (read 11-20: type 0's seconds only grow)
P.AUTO_ATTACK = 6603
P.lastOverall = nil

-- The meter's whole session now: {dur, spells = {[id] = damage}, names = {[id] = name}}; nil in a fight (its numbers
-- are secret then) or with no meter.
function P.readOverall()
    local DM = rawget(_G, 'C_DamageMeter')
    if type(DM) ~= 'table' or type(DM.GetCombatSessionFromType) ~= 'function'
        or type(DM.GetCombatSessionSourceFromType) ~= 'function' then return nil end
    if G.call('UnitAffectingCombat', 'player') then return nil end
    local E = rawget(_G, 'Enum')
    local dmType = E and E.DamageMeterType and E.DamageMeterType.DamageDone or 0
    local me = G.call('UnitGUID', 'player')
    if not me then return nil end
    local ok, s = pcall(DM.GetCombatSessionFromType, P.OVERALL, dmType)
    if not ok or type(s) ~= 'table' or secret(s.durationSeconds) or type(s.durationSeconds) ~= 'number' then return nil end
    local out = {dur = s.durationSeconds, spells = {}, names = {}}
    local ok2, src = pcall(DM.GetCombatSessionSourceFromType, P.OVERALL, dmType, me)
    for _, sp in ipairs(ok2 and type(src) == 'table' and type(src.combatSpells) == 'table' and src.combatSpells or {}) do
        if secret(sp.spellID) or secret(sp.totalAmount) then return nil end
        local id = tonumber(sp.spellID)
        if id then
            out.spells[id] = (out.spells[id] or 0) + (tonumber(sp.totalAmount) or 0)
            out.names[id] = G.call('C_Spell.GetSpellName', id) or G.call('GetSpellInfo', id)
        end
    end
    return out
end

function P.meterProcs()
    local now = P.readOverall()
    if not now then return end
    local last = P.lastOverall
    P.lastOverall = now
    if not (last and NS.store) or now.dur <= last.dur then return end          -- the first look, or the meter reset
    local secs = now.dur - last.dur
    local function gained(id) return math.max(0, (now.spells[id] or 0) - (last.spells[id] or 0)) end
    local cands = {}
    for id in pairs(now.spells) do
        local name = now.names[id]
        if id ~= P.AUTO_ATTACK and gained(id) > 0 and name ~= 'Attack' and not ownDamage(name) then cands[#cands + 1] = id end
    end
    local unknown = 0
    for _, t in pairs(P.track) do
        local seen = NS.store:get('procSeen', t.key)
        if not (type(seen) == 'table' and seen.spell) then unknown = unknown + 1 end
    end
    local changed = false
    for _, t in pairs(P.track) do
        local seen = NS.store:get('procSeen', t.key)
        seen = type(seen) == 'table' and seen or {}
        local proc = tonumber(t.proc) or 0
        if proc > 0 and (tonumber(seen.dmg) or 0) / proc < P.PROC_DONE then
            local spell, ok = tonumber(seen.spell), seen.spell ~= nil
            if not ok then
                if #cands == 1 and unknown == 1 then spell, ok = cands[1], true      -- learned
                elseif #cands == 0 then ok = true end                               -- no blast fired
            end
            if ok then
                local before = P.measuredPpm(t.key)
                NS.store:set('procSeen', t.key, {secs = (tonumber(seen.secs) or 0) + secs,
                    dmg = (tonumber(seen.dmg) or 0) + (spell and gained(spell) or 0), proc = proc, speed = t.speed,
                    spell = spell, spellName = spell and now.names[spell] or seen.spellName,
                    swings = seen.swings, procs = seen.procs})
                if P.measuredPpm(t.key) ~= before then changed = true end
            end
        end
    end
    if changed and P.soon then P.soon() end                                       -- the weapon's value again
end

-- GEAR-13e (11-20: "i'd like to be able to see it, i'll be interested in looking at a list of proc rates"): a weapon's
-- blast as measured: {spell, rate (a minute), blasts, secs, state = 'learning'|'used'|'settled'}, or nil.
function P.procInfo(key)
    local f = NS.store and NS.store:get('procSeen', tostring(key))
    local secs, proc = type(f) == 'table' and tonumber(f.secs), type(f) == 'table' and tonumber(f.proc)
    if not (secs and proc and proc > 0) then return nil end
    local blasts = (tonumber(f.dmg) or 0) / proc
    local state = blasts >= P.PROC_DONE and 'settled' or (P.measuredPpm(key) and 'used' or 'learning')
    return {spell = f.spellName, rate = secs > 0 and blasts / (secs / 60) or 0, blasts = blasts, secs = secs, state = state}
end

-- Every weapon measured, by name: procInfo's with {item, name}.
function P.procList()
    local out = {}
    local data = NS.store and NS.store.db and NS.store.db.facts and NS.store.db.facts.procSeen or {}
    for key in pairs(data) do
        local i = P.procInfo(key)
        if i then
            local id = U.itemId(key)
            local info = id and NS.store:get('iteminfo', tostring(id))
            i.item, i.name = key, info and info.name or U.itemName(key)
            out[#out + 1] = i
        end
    end
    table.sort(out, function(a, b) return a.name < b.name end)
    return out
end
