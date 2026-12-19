-- Field (the reader): poison on the weapons out in the world, written as the 'field' fact (docs/history/FACTS.md)
-- that Rules/Field.lua reads:
--   field[char] = {armed, armedBy ('fight'|'dungeon'), hands = {main = {slot, weapon, on}, off = {...}},
--                  skip = {main = true}, last = {main = key, off = key}}
-- FIELD-05: armed by the first fight out of a town (an attack or a kill: either starts a fight,
-- PLAYER_REGEN_DISABLED); any town resets it, and the hands skipped with it.
-- FIELD-06: entering a dungeon arms it at once (Q-MAP-02: PLAYER_ENTERING_WORLD and
-- ZONE_CHANGED_NEW_AREA, with IsInInstance; Q-MAP-01: no position inside, none needed here).
-- FIELD-07: each hand is read on UNIT_INVENTORY_CHANGED and on a 1 s ticker (Q-SPELL-10: a poison
-- running out by time fires nothing); the fact changes only when a hand's weapon or poison does.
-- Also here: the poison row's press (NS.Act), and /af poisons, /af poisons why; the AFK alarm (OTHER-12, /af afk).
-- OTHER-08: a warrior's and a paladin's hands are read too (a weapon stone is a temporary enchant, Q-SPELL-10), and
-- the stone's button in the missing-buffs bar is pressed here.
local _, NS = ...
local G, U = NS.Game, NS.U
local Fd = {}
NS.Field = Fd

Fd.TICK = 1                 -- seconds between looks at the hands (Q-SPELL-10)
local WORD = NS.FieldRule.WORD

local function me() return G.charKey() end
local function rogue()
    local _, class = G.call('UnitClass', 'player')
    return class == 'ROGUE'
end
Fd.rogue = rogue
-- The classes whose hands are read: a rogue's poisons, and the weapon stones of the classes that take them
-- (OTHER-08, Rules/Fight.lua F.melee: a shaman's imbues and a druid's forms leave a stone nothing to do).
Fd.HANDS_FOR = {ROGUE = true, WARRIOR = true, PALADIN = true}
local function handsWatched()
    local _, class = G.call('UnitClass', 'player')
    return Fd.HANDS_FOR[class or ''] or false
end

-- The fact as it is (never nil), and a change merged into it (other parts of 'field' are kept).
function Fd.get()
    return NS.store and NS.store:get('field', me()) or {}
end
local function put(change)
    if not NS.store then return false end
    local f = U.copy(Fd.get())
    change(f)
    return NS.store:set('field', me(), f)
end

-- The weapon in a hand: a weapon (class 2), not a shield or an off-hand frill, nor a fishing pole
-- (sub 20: never poisoned; a fight with one in hand asks nothing). nil when the hand holds none.
local function weaponIn(slot)
    local id = G.call('GetInventoryItemID', 'player', slot)
    if not id then return nil end
    local _, _, _, _, _, class, sub = G.call('C_Item.GetItemInfoInstant', id)
    if class == nil then _, _, _, _, _, class, sub = G.call('GetItemInfoInstant', id) end
    if class ~= 2 or sub == 20 then return nil end
    return id
end

-- Each hand as the game shows it now (Q-SPELL-10: a poison is a temporary enchant; GetWeaponEnchantInfo
-- gives hasMain, mainMs, mainCharges, _, hasOff, offMs, offCharges): {main = {slot, weapon, on, charges,
-- seconds}, off = ...}, only hands with a weapon. nil when the client cannot say (never a guess).
function Fd.hands()
    if type(_G.GetWeaponEnchantInfo) ~= 'function' then return nil end
    local hasMain, mainMs, mainCharges, _, hasOff, offMs, offCharges = G.call('GetWeaponEnchantInfo')
    local out = {}
    for _, h in ipairs(NS.FieldRule.HANDS) do
        local id = weaponIn(h.slot)
        if id then
            local main = h.hand == 'main'
            local ms = main and mainMs or offMs
            out[h.hand] = {slot = h.slot, weapon = tostring(id), on = (main and hasMain or (not main and hasOff)) and true or false,
                charges = main and mainCharges or offCharges, seconds = type(ms) == 'number' and math.floor(ms / 1000) or nil}
        end
    end
    return out
end

-- FIELD-07: the hands into the fact, only when a weapon or its poison (or stone) changed (not the time left).
function Fd.read()
    if not NS.store or not handsWatched() then return false end
    local live = Fd.hands()
    if not live then return false end
    local hands = {}
    for hand, h in pairs(live) do hands[hand] = {slot = h.slot, weapon = h.weapon, on = h.on} end
    if U.deepEqual(Fd.get().hands or {}, hands) then return false end
    return put(function(f) f.hands = hands end)
end

-- FIELD-14: a sleeping bag in the bags (its name says so) and whether it is off its cooldown, written only
-- when either changes: {item, ready}.
function Fd.sleepBag()
    local store = NS.store
    local bags = store and store:get('bags', me())
    for bag, c in pairs(bags or {}) do
        if type(c) == 'table' then
            for slot, it in pairs(c.items or {}) do
                local id = U.itemId(it.item)
                local info = id and store:get('iteminfo', tostring(id))
                if info and tostring(info.name or ''):find('Sleeping Bag', 1, true) then return it.item, id end
            end
        end
    end
end
-- FIELD-14a: the bag's buff, Well-Rested (11-17, his screenshot: "Experience gains increased by 3%", three
-- stacks, 82 minutes): its stacks and whether under 10 minutes are left; {0} when it is not on.
Fd.RESTED = 'Well-Rested'
Fd.RESTED_LOW = 600
function Fd.rested()
    local hasNew = type(C_UnitAuras) == 'table' and type(C_UnitAuras.GetAuraDataByIndex) == 'function'
    local now = G.call('GetTime') or 0
    for i = 1, 40 do
        local name, count, expires
        if hasNew then
            local d = G.call('C_UnitAuras.GetAuraDataByIndex', 'player', i, 'HELPFUL')
            if type(d) ~= 'table' then break end
            name, count, expires = d.name, d.applications, d.expirationTime
        else
            local n, _, c, _, _, e = G.call('UnitBuff', 'player', i)
            if not n then break end
            name, count, expires = n, c, e
        end
        if name == Fd.RESTED then
            local left = (tonumber(expires) or 0) > 0 and (expires - now) or nil
            return math.max(1, tonumber(count) or 1), left ~= nil and left < Fd.RESTED_LOW
        end
    end
    return 0, false
end
function Fd.readSleep()
    if not NS.store then return false end
    local item, id = Fd.sleepBag()
    local ready = false
    if id then
        local start, duration = G.call('C_Container.GetItemCooldown', id)
        if start == nil then start, duration = G.call('GetItemCooldown', id) end
        if G.secret(start, duration) then return false end                  -- OTHER-14n: read again later
        local left = (tonumber(start) or 0) > 0 and ((start + (duration or 0)) - (G.call('GetTime') or 0)) or 0
        ready = left <= 0
    end
    local stacks, low = 0, false
    if item then stacks, low = Fd.rested() end
    local want = item and {item = item, ready = ready, stacks = stacks, low = low or nil} or nil
    if U.deepEqual(Fd.get().sleep, want) then return false end
    return put(function(f) f.sleep = want end)
end

-- Armed for every class (FIELD-11's experience food waits for the first fight too); the hands only a rogue's.
function Fd.arm(by)
    if not NS.store or Fd.get().armed then return false end
    put(function(f) f.armed, f.armedBy = true, by end)
    pcall(Fd.read)                                   -- the hands as they are now
    pcall(Fd.readFed)
    return true
end

---------------------------------------------------------------------------------------------------
-- FIELD-11: Well Fed, read from the buffs (Q-SPELL-17: C_UnitAuras.GetAuraDataByIndex, else UnitBuff, 1..40 to
-- the first empty). The eating aura is named for the food's use ("Food", "Nutritious Food", ...): while it is
-- on, nothing is asked. Written only when fed, eating or dead change.
Fd.EATING = {Food = true, Drink = true, Refreshment = true, ['Nutritious Food'] = true, ['Nutritious Drink'] = true}
-- The player's buff names, or nil when the client has no way to say (never a guess).
function Fd.buffs()
    local hasNew = type(C_UnitAuras) == 'table' and type(C_UnitAuras.GetAuraDataByIndex) == 'function'
    if not hasNew and type(_G.UnitBuff) ~= 'function' then return nil end
    local out = {}
    for i = 1, 40 do
        local name
        if hasNew then
            local data = G.call('C_UnitAuras.GetAuraDataByIndex', 'player', i, 'HELPFUL')
            name = type(data) == 'table' and data.name or nil
        else
            name = G.call('UnitBuff', 'player', i)
        end
        if not name then break end
        out[#out + 1] = name
    end
    return out
end
-- fed, eating, dead, the buff that counted as Well Fed, and the names read; nil when the buffs cannot be read.
function Fd.fedState()
    local list = Fd.buffs()
    if not list then return nil end
    local fed, eating, by = false, false, nil
    for _, name in ipairs(list) do
        if Fd.EATING[name] then eating = true
        elseif name:find('Well Fed', 1, true) then fed, by = true, name end
    end
    local dead = G.call('UnitIsDeadOrGhost', 'player') and true or false
    return fed, eating, dead, by, list
end

-- FIELD-11a (11-17: "every time i kill something now it flashes for a second that i need to eat something"):
-- the buffs are never read in a fight (nothing is eaten there), and Well Fed gone must still be gone 1.5 s later
-- before it is written: one read that missed it never flashes the row. What a missed read saw is kept in the
-- saved observations ('FIELD-11a'), to learn why it missed.
Fd.CONFIRM = 1.5
local lostAt, lostNames
function Fd.readFed()
    if not NS.store then return false end
    if G.inCombat and G.inCombat() then return false end
    local fed, eating, dead, _, names = Fd.fedState()
    if fed == nil then return false end
    local f = Fd.get()
    if f.fed == true and fed == false and not dead then
        local t = G.clock()
        if not lostAt then lostAt, lostNames = t, names; return false end
        if t - lostAt < Fd.CONFIRM then return false end
    elseif lostAt and fed then
        -- it came back: that read missed it; what it saw is kept
        if NS.store.observe then pcall(NS.store.observe, NS.store, 'FIELD-11a', table.concat(lostNames or {}, ', ')) end
        Fd.missed = (Fd.missed or 0) + 1
    end
    if fed or dead or f.fed ~= true then lostAt, lostNames = nil, nil end
    if f.fed == fed and (f.eating or false) == eating and (f.dead or false) == dead then return false end
    -- OTHER-14 (11-27, his stutter report: 40 of 177 plan builds from this fact, a mage drinking after his fights): eating
    -- only hides the experience food lines (FIELD-11..13); with none of them in the plan, its start changes nothing and
    -- is not written (so its end, never written either, needs nothing)
    if f.fed == fed and (f.dead or false) == dead and eating and not (f.eating or false) and not Fd.foodLines() then
        return false
    end
    lostAt, lostNames = nil, nil
    return put(function(x) x.fed, x.eating, x.dead = fed, eating or nil, dead or nil end)
end

-- Whether the plan holds an experience food line of this character's (FIELD-11, FIELD-12, FIELD-13).
Fd.FOOD_LINES = {['FIELD-11'] = true, ['FIELD-12'] = true, ['FIELD-13'] = true}
function Fd.foodLines()
    local plan, me = NS.plan, G.charKey()
    for _, r in ipairs(type(plan) == 'table' and plan.reminders or {}) do
        if Fd.FOOD_LINES[r.rule or ''] and (r.char == nil or r.char == me) then return true end
    end
    return false
end

-- FIELD-05: a fight out of a town arms it; one in a town arms nothing. The town is CITY-06's one
-- meaning (NS.Pos.town: never a dungeon, FIELD-03).
function Fd.fight()
    if NS.Pos and NS.Pos.town() then return false end
    return Fd.arm('fight')
end

-- FIELD-06: inside a dungeon, raid or battleground it is armed at once (Q-MAP-02).
function Fd.dungeon()
    local inside, kind = G.call('IsInInstance')
    if inside and kind and kind ~= 'none' then return Fd.arm('dungeon') end
    return false
end

-- Any town resets it: the next field waits for its first fight, and skipped hands are asked again.
function Fd.reset()
    local f = Fd.get()
    if not f.armed and not (f.skip and next(f.skip)) then return false end
    return put(function(x) x.armed, x.armedBy, x.skip = nil, nil, nil end)
end

-- FIELD-08: Skip leaves a hand bare until the next town; last time's pick is marked in the chooser.
function Fd.skip(hand)
    return put(function(f) f.skip = f.skip or {}; f.skip[hand] = true end)
end
function Fd.setLast(hand, item)
    return put(function(f) f.last = f.last or {}; f.last[hand] = item end)
end
function Fd.last(hand)
    local l = Fd.get().last
    return l and l[hand]
end
function Fd.skipped(hand)
    local s = Fd.get().skip
    return s and s[hand] or false
end

-- The level, with Q-EVT-02's lag after a level-up covered by the identity fact.
local function level()
    local id = NS.store and NS.store:get('identity', me())
    return math.max(G.call('UnitLevel', 'player') or 1, id and id.level or 1)
end

-- The poisons in the bags now, for the chooser: {{item, id, name, count, line, icon}} in
-- NS.FieldRule.usable's order (each line's best rank first), only ranks this level can use.
function Fd.held()
    local count = {}
    for _, bag in ipairs(NS.Readers.bagIds()) do
        for slot = 1, (G.call('C_Container.GetContainerNumSlots', bag) or 0) do
            local info = G.call('C_Container.GetContainerItemInfo', bag, slot)
            if type(info) == 'table' and info.itemID then
                count[info.itemID] = (count[info.itemID] or 0) + (info.stackCount or 1)
            end
        end
    end
    local out = {}
    for _, p in ipairs(NS.FieldRule.usable(level())) do
        local n = count[p.id] or 0
        if n > 0 then
            local name = G.call('C_Item.GetItemNameByID', p.id) or (G.call('C_Item.GetItemInfo', p.id))
            local _, _, _, _, icon = G.call('C_Item.GetItemInfoInstant', p.id)
            out[#out + 1] = {item = tostring(p.id), id = p.id, name = name, count = n, line = p.line, icon = icon}
        end
    end
    return out
end

-- The hands to poison now, main hand first: a weapon in it, nothing on it, not skipped (FIELD-08).
function Fd.bare()
    local live = Fd.hands() or {}
    local out = {}
    for _, h in ipairs(NS.FieldRule.HANDS) do
        local st = live[h.hand]
        if st and not st.on and not Fd.skipped(h.hand) then
            out[#out + 1] = {hand = h.hand, slot = h.slot, word = h.word, weapon = st.weapon}
        end
    end
    return out
end

---------------------------------------------------------------------------------------------------
-- /af poisons why: what the reminder sees now, in one line, so a missed fall-off can be read from chat
-- (her copy too): armed or not, where, each hand, the poisons in the bags, the row.

local function minutes(s)
    if not s then return '' end
    if s >= 120 then return math.floor(s / 60) .. ' min' end
    return s .. ' s'
end

function Fd.why()
    if not rogue() then return 'Poisons: not a rogue, nothing to remind.' end
    local f = Fd.get()
    local parts = {}
    if f.armed then
        parts[#parts + 1] = f.armedBy == 'dungeon' and 'armed (in a dungeon)' or 'armed (a fight out of a town)'
    else
        parts[#parts + 1] = 'not armed: no fight out of a town since the last town or login'
    end
    local pos = NS.Pos and NS.Pos.read() or {}
    local town = NS.Pos and NS.Pos.town(pos)
    if pos.instance then parts[#parts + 1] = 'in a dungeon (' .. tostring(pos.instance) .. ', never a town)'
    elseif town then parts[#parts + 1] = 'in a town: ' .. tostring(town)
    else parts[#parts + 1] = 'on your journey (no town)' end
    if level() < NS.FieldRule.LEVEL then parts[#parts + 1] = 'below level ' .. NS.FieldRule.LEVEL .. ': poisons come later' end
    local live = Fd.hands()
    if not live then
        parts[#parts + 1] = 'weapons: the game does not say'
    else
        for _, h in ipairs(NS.FieldRule.HANDS) do
            local st = live[h.hand]
            local text
            if not st then text = 'no weapon'
            elseif st.on then
                local left = {}
                if st.charges and st.charges > 0 then left[#left + 1] = st.charges .. ' charges' end
                if st.seconds then left[#left + 1] = minutes(st.seconds) end
                text = 'poisoned' .. (#left > 0 and (' (' .. table.concat(left, ', ') .. ')') or '')
            else text = 'bare' end
            if st and Fd.skipped(h.hand) then text = text .. ', skipped till the next town' end
            parts[#parts + 1] = h.word .. ': ' .. text
        end
    end
    local held = Fd.held()
    local list = {}
    for _, p in ipairs(held) do list[#list + 1] = tostring(p.name or p.item) .. ' ' .. p.count end
    parts[#parts + 1] = 'in your bags: ' .. (#list > 0 and table.concat(list, ', ') or 'none')
    local row
    for _, r in ipairs(NS.errands and NS.errands.rows or {}) do
        if r.kind == 'poison' or r.kind == 'poison-none' then row = r; break end
    end
    if row then parts[#parts + 1] = 'the row: "' .. tostring(row.title) .. '"' .. (row.grey and ' (greyed)' or '')
    else parts[#parts + 1] = 'no row' end
    return 'Poisons: ' .. table.concat(parts, '; ') .. '.'
end

---------------------------------------------------------------------------------------------------
-- The rows' presses (UI-09: the chooser's buttons are the secure ones; the row only opens it). Never
-- in combat (Q-SEC-13, Q-SEC-18): a press during a fight opens the chooser after it.

NS.Act.kind('poison', {
    label = function(row)
        local s = row.steps and row.steps[1]
        local hand = s and s.hands and s.hands[1]
        return 'Choose a poison: ' .. (WORD[hand or ''] or 'your weapon'), 'ready'
    end,
    press = function()
        if not (NS.Poisons and NS.Poisons.open) then return 'nothing', 'The poison chooser is not loaded.' end
        return NS.Poisons.open()
    end,
})
NS.Act.kind('poison-none', {
    label = function(row) return row.title or 'No poison in your bags', 'grey' end,
    press = function() return 'grey', 'No poison in your bags: made on your next visit to a town.' end,
})

-- FIELD-11: the food is used by his own click on the big button (Q-SEC-12); the row only aims it.
local function eatAt(row)
    for _, s in ipairs(row.steps or {}) do
        local _, place, bag, slot = NS.Act.parse(s.stack)
        local it = place == 'bags' and NS.Act.slot(bag, slot)
        if it and it.key == s.item and not it.locked then return s, bag, slot end
    end
end
NS.Act.kind('eat', {
    label = function(row) return row.title, 'ready' end,
    secure = function(row)
        local _, bag, slot = eatAt(row)
        if bag then return {type = 'item', item = bag .. ' ' .. slot} end
    end,
    press = function(row, secured)
        if secured then return 'secure' end
        if not eatAt(row) then return 'skip', 'The food is not in your bags' end
        return 'secure', 'Press the big button: the game wants your own click to eat'
    end,
})
NS.Act.kind('sleep', {                                   -- FIELD-14: unfurled by his own click (Q-SEC-12)
    label = function(row) return row.title, 'ready' end,
    secure = function(row)
        local _, bag, slot = eatAt(row)
        if bag then return {type = 'item', item = bag .. ' ' .. slot} end
    end,
    press = function(row, secured)
        if secured then return 'secure' end
        if not eatAt(row) then return 'skip', 'The sleeping bag is not in your bags' end
        return 'secure', 'Click it again: the game wants your own click'
    end,
})
NS.Act.kind('eat-none', {
    label = function(row) return row.title or 'No experience food in your bags', 'grey' end,
    press = function() return 'grey', 'No experience food in your bags: a stack comes on your next town visit.' end,
})

-- OTHER-08: a weapon stone goes on by his click on the bar's secure button, as a poison does (Q-SEC-18: a macro that
-- uses the item, then the weapon's slot; the game takes it only from his click, never in combat, Q-SEC-13). Never
-- with a counter open (UI-41: the use would sell, store or attach the stone instead).
local function stoneOf(row)
    local s = row and row.steps and row.steps[1]
    if not (s and s.item) or NS.Act.count(tostring(s.item)) <= 0 then return nil end
    local info = NS.Act.info(s.item)
    if not (info and info.name) then return nil end
    return s, info.name, tonumber(s.slot or row.slot) or 16
end
Fd.stoneOf = stoneOf
NS.Act.kind('stone', {
    label = function(row) return row.title, 'ready' end,
    secure = function(row)
        local s, name, slot = stoneOf(row)
        if not s or NS.Act.counterOpen() then return nil end
        return {type = 'macro', macrotext = '/use ' .. name .. '\n/use ' .. slot}
    end,
    press = function(row, secured)
        if secured then return 'secure' end
        local where = NS.Act.counterOpen()
        if where then return 'skip', 'Close the ' .. where .. ' first: using the stone now would not put it on' end
        if not stoneOf(row) then return 'skip', 'The stone is not in your bags' end
        return 'secure', 'Click it again: the game wants your own click'
    end,
})

-- OTHER-08 (11-17: "yes armor kits should also get a click button"): an armor kit goes on a bare piece by his click,
-- as a stone does: the secure macro uses the kit, then the piece's slot (the item-targeting cursor takes the slot).
-- The worn gear is read again after it (a permanent enchant changes the piece's link).
NS.Act.kind('kit', {
    label = function(row) return row.title, 'ready' end,
    secure = function(row)
        local s, name = stoneOf(row)
        local slot = s and tonumber(s.slot or row.slot)
        if not slot or NS.Act.counterOpen() then return nil end
        return {type = 'macro', macrotext = '/use ' .. name .. '\n/use ' .. slot}
    end,
    press = function(row, secured)
        if secured then
            -- OTHER-08a: that piece is passed over while the kit goes on; the button moves on to the next bare piece
            local s = row and row.steps and row.steps[1]
            local slot = tonumber(s and s.slot or row.slot)
            if slot and NS.store then
                local me = G.charKey()
                local eq = NS.store:get('equipped', me) or {}
                local kit = s and s.item and tostring(s.item)
                local before = kit and NS.Act.count(kit) or 0
                local pend = U.copy(NS.store:get('kitPending', me) or {})
                pend[slot] = {at = G.now(), item = eq[slot] and eq[slot].item, kit = kit, before = before}
                NS.store:set('kitPending', me, pend)
                -- a kit gone from the bags after his click: that piece has it, as long as it is worn (whatever its link says)
                local function check(last)
                    local cur = U.copy(NS.store:get('kitPending', me) or {})
                    local p = cur[slot]
                    if type(p) == 'table' and p.kit and not p.done and NS.Act.count(p.kit) < (p.before or 0) then
                        p.done = true
                        NS.store:set('kitPending', me, cur)
                    elseif last and type(p) == 'table' and p.kit and not p.done and not p.refused then
                        -- OTHER-08b: 8 s on, the kit still in the bags: the game did not take it on that piece
                        p.refused = G.now()
                        NS.store:set('kitPending', me, cur)
                        if NS.Craft and NS.Craft.note then pcall(NS.Craft.note, 'refused', 'armor kit on slot ' .. tostring(slot)) end
                    end
                end
                if C_Timer and C_Timer.After then
                    C_Timer.After(3, function() pcall(check) end)
                    C_Timer.After(8, function() pcall(check, true) end)
                end
            end
            if NS.Readers and NS.Readers.soon then
                NS.Readers.soon('equipped', 1.5)
                if C_Timer and C_Timer.After then C_Timer.After(5, function() NS.Readers.soon('equipped', 0) end) end
            end
            return 'secure'
        end
        local where = NS.Act.counterOpen()
        if where then return 'skip', 'Close the ' .. where .. ' first: using the kit now would not put it on' end
        if not stoneOf(row) then return 'skip', 'The kit is not in your bags' end
        return 'secure', 'Click it again: the game wants your own click'
    end,
})

---------------------------------------------------------------------------------------------------
-- OTHER-12: the AFK alarm, the only sound the addon makes. Forever logs an idle character out 30 minutes
-- after the last input; the AFK flag comes at 5, so 25 minutes after the flag (Q-OTHER-04: PLAYER_FLAGS_CHANGED,
-- its unit 'player' or nil, and UnitIsAFK). In the last 30 s it sounds every 3 s, 10 times, until the flag
-- clears (ours, adjustable, as the old addon's Alerts.lua). Nothing is written: no fact, no plan.
-- /af afk turns it off and on again (settings.account.afkAlarm = false is off; the old addon's off carries over).
Fd.AFK = {logoutAfterFlag = 25 * 60, warnBefore = 30, every = 3, times = 10}
Fd.afk = {since = nil, sounded = 0}

function Fd.alarmOn()
    local acct = NS.store and NS.store:get('settings', 'account')
    return not (type(acct) == 'table' and acct.afkAlarm == false)
end
-- Q-OTHER-04: the alarm clock, SOUNDKIT.ALARM_CLOCK_WARNING_3, else its id 12889, on the Master channel.
function Fd.alarmSound()
    return (type(SOUNDKIT) == 'table' and SOUNDKIT.ALARM_CLOCK_WARNING_3) or 12889
end

-- The flag as the game says it now: away starts the count (once), back clears it.
function Fd.afkFlags()
    local afk = G.call('UnitIsAFK', 'player') and true or false
    local a = Fd.afk
    if afk and not a.since then a.since, a.sounded = G.clock(), 0
    elseif not afk and a.since then a.since, a.sounded = nil, 0 end
    return afk
end

-- Seconds left before the idle logout, nil when not away.
function Fd.afkLeft()
    if not Fd.afk.since then return nil end
    return Fd.AFK.logoutAfterFlag - (G.clock() - Fd.afk.since)
end

-- One look (the 1 s ticker): sound i (0..9) is due once 30 - 3i seconds are left.
function Fd.afkCheck()
    local a, R = Fd.afk, Fd.AFK
    local left = Fd.afkLeft()
    if not left or left > R.warnBefore or a.sounded >= R.times then return false end
    if left > R.warnBefore - a.sounded * R.every then return false end
    if not Fd.alarmOn() then return false end
    a.sounded = a.sounded + 1
    G.call('PlaySound', Fd.alarmSound(), 'Master')
    G.say(string.format('AFK: logged out in %d s. Move to stay in.', math.max(0, math.floor(left))))
    return true
end

-- The ticker's look: the flag polled too, so a missed event never leaves the count running or unstarted.
function Fd.afkTick()
    Fd.afkFlags()
    return Fd.afkCheck()
end

NS.commands = NS.commands or {}
NS.commands.afk = function()
    if not NS.store then return end
    local on = not Fd.alarmOn()
    local acct = U.copy(NS.store:get('settings', 'account') or {})
    if on then acct.afkAlarm = nil else acct.afkAlarm = false end      -- on is the default: nothing kept
    NS.store:set('settings', 'account', acct)
    G.say(on and 'AFK alarm on: ten sounds in the last 30 s before an idle logout.' or 'AFK alarm off. /af afk turns it on again.')
end

-- /af poisons opens the chooser; /af poisons why says what the reminder sees.
NS.commands.poisons = function(rest)
    if tostring(rest or ''):lower():find('why', 1, true) then G.say(Fd.why()); return end
    if not rogue() then G.say('Poisons are a rogue\'s.'); return end
    if not (NS.Poisons and NS.Poisons.open) then G.say('The poison chooser is not loaded.'); return end
    local _, words = NS.Poisons.open()
    if type(words) == 'string' and words ~= '' then G.say(words) end
end

---------------------------------------------------------------------------------------------------
-- Events.

G.on('PLAYER_REGEN_DISABLED', function() Fd.fight() end)      -- FIELD-05: the first fight (Q-SEC-14: before the lock)
-- FIELD-06 (Q-MAP-02). A fresh login starts clean, as a town does (the old addon's reminder lived only
-- for the session); a /reload keeps it (Q-EVT-04: every loading screen fires this too).
G.on('PLAYER_ENTERING_WORLD', function(_, isLogin)
    if isLogin == true then pcall(Fd.reset) end
    Fd.dungeon()
end)
G.on('ZONE_CHANGED_NEW_AREA', function() Fd.dungeon() end)
G.on('UNIT_INVENTORY_CHANGED', function(_, unit) if unit == 'player' then Fd.read() end end)   -- Q-SPELL-10
-- FIELD-11: Well Fed coming and going, eating, dying (dying takes Well Fed away)
G.on('UNIT_AURA', function(_, unit) if unit == 'player' then pcall(Fd.readFed); pcall(Fd.readSleep) end end)
G.on('PLAYER_REGEN_ENABLED', function() pcall(Fd.readFed) end)                 -- FIELD-11a: the first look after a fight
G.on('BAG_UPDATE_COOLDOWN', function() pcall(Fd.readSleep) end)                -- FIELD-14
G.on('BAG_UPDATE_DELAYED', function() pcall(Fd.readSleep) end)
for _, e in ipairs({'PLAYER_DEAD', 'PLAYER_ALIVE', 'PLAYER_UNGHOST'}) do G.on(e, function() pcall(Fd.readFed) end) end
G.on('PLAYER_EQUIPMENT_CHANGED', function(_, slot)
    if slot == nil or slot == 16 or slot == 17 then Fd.read() end
end)
-- OTHER-12 (Q-OTHER-04): the AFK flag; its unit may be 'player' or nil. Every loading screen looks too.
G.on('PLAYER_FLAGS_CHANGED', function(_, unit) if unit == 'player' or unit == nil then pcall(Fd.afkFlags) end end)
G.on('PLAYER_ENTERING_WORLD', function() pcall(Fd.afkFlags) end)
G.on('PLAYER_LOGIN', function()
    pcall(Fd.readFed)
    pcall(Fd.readSleep)
    if C_Timer and C_Timer.NewTicker then
        C_Timer.NewTicker(Fd.TICK, function() pcall(Fd.read); pcall(Fd.readFed); pcall(Fd.afkTick) end)
        C_Timer.NewTicker(5, function() pcall(Fd.readSleep) end)           -- FIELD-14: its cooldown ends by time
    end
end)

-- Any town resets it (FIELD-05): the 'where' fact naming a town (never inside a dungeon, FIELD-03).
NS.onLoad = NS.onLoad or {}
table.insert(NS.onLoad, function(store)
    store:onChange(function(kind)
        if kind ~= 'where' then return end
        local w = store:get('where', me())
        if w and w.town and not w.instance then pcall(Fd.reset) end
    end)
end)

---------------------------------------------------------------------------------------------------
-- SKILL-08b (11-22: "in the fishing tournament will you alert me the second i have the 40 winning fish? like a very
-- obvious alert even with a sound or something and pop up"): while the tournament is on (Rules/Skill.lua S.tourney),
-- each bag change counts the Speckled Tastyfish in the bags, by name (our data has no number for it); at 40 the game's
-- own raid warning in mid-screen, the alarm clock on the Master channel three times, the taskbar flashing and a big box
-- that stays until pressed or until the fish leave the bags (turned in). Every 15 s the warning and sound come again
-- until then. /af fishalert shows it now, to try it.
Fd.FISH_NAME = 'Speckled Tastyfish'
Fd.FISH_AGAIN = 15         -- seconds between the reminders while the box is up (ours)
Fd.fish = {}

local function fishName(info)
    if type(info) ~= 'table' then return nil end
    if info.itemName then return info.itemName end
    if info.itemID then
        local n = G.call('C_Item.GetItemInfo', info.itemID) or G.call('GetItemInfo', info.itemID)
        if n then return n end
    end
    return info.hyperlink and info.hyperlink:match('%[(.-)%]') or nil
end
function Fd.tastyfish()
    local n = 0
    for b = 0, 5 do
        for s = 1, (G.call('C_Container.GetContainerNumSlots', b) or 0) do
            local info = G.call('C_Container.GetContainerItemInfo', b, s)
            if fishName(info) == Fd.FISH_NAME then n = n + (info.stackCount or 1) end
        end
    end
    return n
end
local function goal() return NS.Skill and NS.Skill.TOURNEY and NS.Skill.TOURNEY.fish or 40 end

-- The tournament's window now: start, finish (nil when not known).
function Fd.tourneyNow()
    local S, s = NS.Skill, NS.store
    if not (S and S.tourney and s and NS.Rules and NS.Rules.context) then return nil end
    local view = s:view(G.now())
    local ctx = NS.Rules.context(view, me(), me(), {id = 'SKILL-08'}, {holdingsOf = function() return {} end})
    return S.tourney(ctx)
end

local box
local function showBox(n, test)
    if not box then
        box = CreateFrame('Frame', 'ArthasForever2FishAlert', UIParent, 'BackdropTemplate')
        box:SetSize(560, 170)
        box:SetPoint('TOP', UIParent, 'TOP', 0, -140)
        box:SetFrameStrata('FULLSCREEN_DIALOG')
        if box.SetBackdrop then
            box:SetBackdrop({bgFile = 'Interface\\DialogFrame\\UI-DialogBox-Background', edgeFile = 'Interface\\DialogFrame\\UI-DialogBox-Gold-Border',
                tile = true, tileSize = 32, edgeSize = 32, insets = {left = 11, right = 12, top = 12, bottom = 11}})
        end
        box.title = box:CreateFontString(nil, 'OVERLAY', 'GameFontNormalHuge')
        box.title:SetPoint('TOP', 0, -24)
        box.text = box:CreateFontString(nil, 'OVERLAY', 'GameFontHighlightLarge')
        box.text:SetPoint('TOP', box.title, 'BOTTOM', 0, -14)
        box.text:SetWidth(500)
        box.ok = CreateFrame('Button', nil, box, 'UIPanelButtonTemplate')
        box.ok:SetSize(160, 28)
        box.ok:SetPoint('BOTTOM', 0, 20)
        box.ok:SetText('Got it')
        box.ok:SetScript('OnClick', function() Fd.fish.dismissed = true; box:Hide() end)
        box.t = 0
        box:SetScript('OnUpdate', function(self, dt)                      -- the border pulses while it is up
            self.t = (self.t or 0) + (dt or 0)
            self:SetAlpha(0.75 + 0.25 * math.abs(math.sin(self.t * 4)))
        end)
    end
    box.title:SetText(string.format('|cffffd100%d SPECKLED TASTYFISH!|r', n))
    box.text:SetText((test and '(A try: /af fishalert) ' or '') .. 'Run to Riggle Bassbait on the Booty Bay docks and hand '
        .. 'them in now: the first one in wins.')
    box:Show()
end
Fd.fishBox = function() return box end

local function shout(n, test)
    local text = string.format('%d Speckled Tastyfish: to Riggle Bassbait, NOW!', n)
    local rw = rawget(_G, 'RaidWarningFrame')
    if rw and type(rawget(_G, 'RaidNotice_AddMessage')) == 'function' then
        local info = rawget(_G, 'ChatTypeInfo')
        pcall(RaidNotice_AddMessage, rw, text, info and info.RAID_WARNING or {r = 1, g = 0.2, b = 0.2})
    end
    G.call('FlashClientIcon')
    local sound = Fd.alarmSound()
    G.call('PlaySound', sound, 'Master')
    if C_Timer and C_Timer.After then
        C_Timer.After(1.2, function() G.call('PlaySound', sound, 'Master') end)
        C_Timer.After(2.4, function() G.call('PlaySound', sound, 'Master') end)
    end
    G.say(text .. (test and ' (a try)' or ''))
end

-- One look (each bag change, and the 1 s ticker while the box is up).
function Fd.fishCheck()
    local f = Fd.fish
    local start, finish = Fd.tourneyNow()
    local now = G.now()
    if not (start and finish and now >= start and now < finish) then return false end
    local n = Fd.tastyfish()
    if n < goal() then
        if f.at and box and box:IsShown() then box:Hide() end              -- handed in: the box goes
        f.at, f.dismissed = nil, nil
        return false
    end
    if not f.at then
        f.at, f.last, f.dismissed = G.clock(), G.clock(), nil
        showBox(n)
        shout(n)
        return true
    end
    if not f.dismissed and G.clock() - (f.last or 0) >= Fd.FISH_AGAIN then
        f.last = G.clock()
        shout(n)
        return true
    end
    return false
end

NS.commands = NS.commands or {}
NS.commands.fishalert = function()
    showBox(goal(), true)
    shout(goal(), true)
end

G.on('BAG_UPDATE_DELAYED', function() pcall(Fd.fishCheck) end)
G.on('PLAYER_LOGIN', function()
    if C_Timer and C_Timer.NewTicker then
        C_Timer.NewTicker(1, function() if Fd.fish.at then pcall(Fd.fishCheck) end end)
    end
end)
