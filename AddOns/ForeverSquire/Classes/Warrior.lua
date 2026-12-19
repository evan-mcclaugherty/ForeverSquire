-- ForeverSquire class module: Warrior (squire/spec/characters.md).
-- FIGHT-44: a warrior's stance macros, made and kept as character macros for every ability that has a use for one, as
-- he learns it: the ability's stance first when he is not in one it works in, the enemy under the cursor before his
-- target, auto-attack after a strike. A Protection warrior's home is Defensive Stance: Sunder Armor takes him back.
local _, FS = ...
local W = FS.module('Warrior', {
    job = 'Stance macros: each ability in its own stance, on the enemy under the cursor else the target.',
    saved = {version = 1, limit = 20000},
})

local B, D, Z = 'Battle Stance', 'Defensive Stance', 'Berserker Stance'
W.STANCES = {B, D, Z}
W.NUMBER = {[B] = 1, [D] = 2, [Z] = 3}              -- a stance's [stance:N] while the stance bar has not said it
W.HOME = {[1] = B, [2] = Z, [3] = D}                -- the stance each talent tree lives in (Arms, Fury, Protection)
-- FIGHT-44a: the stances each ability works in while its own tooltip names none (Classic's; Thunder Clap Forever's, its
-- guides: Battle or Defensive); none listed: any stance. aim: 'mouseover' (the enemy under the cursor, else the target),
-- 'retarget' (the enemy under the cursor becomes the target: a charge lands on it), none (the target). attack: auto-attack
-- after it. home: takes a Protection warrior back to Defensive Stance. alt: the ability used instead in that stance.
-- targetAfter: the enemy under the cursor becomes his target after it (FIGHT-44c: a shot that pulls).
W.PLAN = {
    {spell = 'Charge', stances = {B}, aim = 'retarget', attack = true},
    {spell = 'Intercept', stances = {Z}, aim = 'retarget', attack = true},
    {spell = 'Sunder Armor', aim = 'mouseover', attack = true, home = true},
    {spell = 'Revenge', stances = {D}, attack = true},
    {spell = 'Taunt', stances = {D}, aim = 'mouseover'},
    {spell = 'Rend', stances = {B, D}, aim = 'mouseover', attack = true},
    {spell = 'Shield Bash', stances = {B, D}, aim = 'mouseover', alt = {spell = 'Pummel', stance = Z}},
    {spell = 'Hamstring', stances = {B, Z}, aim = 'mouseover'},
    {spell = 'Overpower', stances = {B}, attack = true},
    {spell = 'Thunder Clap', stances = {B, D}},
    {spell = 'Mocking Blow', stances = {B}, aim = 'mouseover'},
    {spell = 'Shield Block', stances = {D}},
    {spell = 'Disarm', stances = {D}, aim = 'mouseover'},
    {spell = 'Retaliation', stances = {B}},
    {spell = 'Execute', stances = {B, Z}, aim = 'mouseover', attack = true},
    {spell = 'Shield Wall', stances = {D}},
    {spell = 'Concussion Blow', aim = 'mouseover'},
    {spell = 'Berserker Rage', stances = {Z}},
    {spell = 'Whirlwind', stances = {Z}},
    {spell = 'Recklessness', stances = {Z}},
    {spell = 'Shoot Bow', aim = 'mouseover', targetAfter = true, attack = true},     -- FIGHT-44c
    {spell = 'Shoot Gun', aim = 'mouseover', targetAfter = true, attack = true},
}
W.DELAY = 1                                          -- seconds after a change before the macros are looked at

local function me() return FS.ask('Characters', 'me') or {} end
local function isWarrior() return me().class == 'WARRIOR' end
local last = {}                                      -- the last look, for the debug

-- The stance a warrior's spec lives in (the Gear spec: his Settings pick, else his talents); nil while none is known.
function W.home()
    local spec = FS.ask('Gear', 'spec')
    local tree = type(spec) == 'table' and spec.known and tonumber(spec.tree)
    return tree and W.HOME[tree] or nil
end

-- FIGHT-44a: the stances an ability works in: what its tooltip said (kept once read), else the plan's; nil: any.
local function stancesOf(p, id)
    local kept = W:saved()
    kept.stances = kept.stances or {}
    if not kept.stances[p.spell] and id then
        local read = FS.game.spellStances(id, W.STANCES)
        if read then kept.stances[p.spell] = read end
    end
    if kept.stances[p.spell] then return kept.stances[p.spell], 'game' end
    return p.stances, p.stances and 'plan' or 'any'
end

local function has(list, x) for _, v in ipairs(list or {}) do if v == x then return true end end return false end

-- The macro's text for an ability, or nil when a macro adds nothing to the spell itself.
-- ctx: {known = {[spell] = true}, num = {[stance] = N}, home = stance or nil, ids = {[spell] = id}}
function W.body(p, ctx)
    local allowed = stancesOf(p, ctx.ids[p.spell])
    local knownStances = {}
    for _, s in ipairs(W.STANCES) do if ctx.known[s] then knownStances[#knownStances + 1] = s end end
    local alt = p.alt and ctx.known[p.alt.spell] and ctx.known[p.alt.stance] and p.alt or nil
    local lines = {'#showtooltip ' .. p.spell}
    local switch = false
    if allowed then
        local inside, outside = {}, false
        for _, s in ipairs(knownStances) do
            if has(allowed, s) or (alt and alt.stance == s) then inside[#inside + 1] = s else outside = true end
        end
        if outside then
            local to = (ctx.home and has(allowed, ctx.home) and ctx.known[ctx.home]) and ctx.home or nil
            if not to then
                for _, s in ipairs(W.STANCES) do if has(allowed, s) and ctx.known[s] then to = s; break end end
            end
            if not to then return nil end                                   -- no stance it works in is known yet
            local nums = {}
            for _, s in ipairs(inside) do nums[#nums + 1] = tostring(ctx.num[s]) end
            lines[#lines + 1] = '/cast [nostance:' .. table.concat(nums, '/') .. '] ' .. to
            switch = true
        end
    elseif p.home and ctx.home == D and ctx.known[D] then
        lines[#lines + 1] = '/cast [nostance:' .. ctx.num[D] .. '] ' .. D        -- FIGHT-44: Sunder takes a tank home
        switch = true
    end
    if p.aim == 'retarget' then lines[#lines + 1] = '/target [@mouseover,harm,nodead]' end
    local on = p.aim == 'mouseover' and '[@mouseover,harm,nodead][] ' or ''
    if alt then
        local n = ctx.num[alt.stance]
        local altOn = p.aim == 'mouseover' and ('[stance:' .. n .. ',@mouseover,harm,nodead][stance:' .. n .. '] ')
            or ('[stance:' .. n .. '] ')
        lines[#lines + 1] = '/cast ' .. altOn .. alt.spell .. '; ' .. on .. p.spell
    else
        lines[#lines + 1] = '/cast ' .. on .. p.spell
    end
    if p.targetAfter then lines[#lines + 1] = '/target [@mouseover,harm,nodead]' end
    if p.attack then lines[#lines + 1] = '/startattack' end
    if not (switch or p.aim or p.attack or alt) then return nil end
    return table.concat(lines, '\n')
end

-- FIGHT-44b: the character macro kept for an ability: the one named for it, else the first whose text starts with
-- "#showtooltip <ability>".
local function firstLine(body) return (tostring(body or ''):match('^([^\n]*)') or ''):gsub('%s+$', '') end
function W.find(macros, spell)
    for _, m in ipairs(macros) do if m.char and m.name == spell then return m end end
    for _, m in ipairs(macros) do if m.char and firstLine(m.body) == '#showtooltip ' .. spell then return m end end
    return nil
end

local pending, scheduled, waitingForBar = false, false, false

-- FIGHT-44, 44b: every ability he knows made or kept up, then put where the spell (or a General copy) sits on his bars.
function W.update()
    if not isWarrior() then return end
    if FS.game.inCombat() then pending = true; return end
    pending = false
    local who = me()
    local s = who.spells or {}
    local ctx = {known = s.known or {}, ids = s.ids or {}, home = W.home(), num = {}}
    local bar = FS.game.stances() or {}
    for _, st in ipairs(W.STANCES) do ctx.num[st] = bar[st] or W.NUMBER[st] end
    local c = W:charSaved()
    c.written, c.placed = c.written or {}, c.placed or {}
    local macros = FS.game.macros()
    local made, changed, his, full, put = {}, {}, {}, {}, {}
    local look = {home = ctx.home, stances = ctx.num, plan = {}}
    local mine = {}
    for _, p in ipairs(W.PLAN) do
        if ctx.known[p.spell] then
            local body = W.body(p, ctx)
            local _, source = stancesOf(p, ctx.ids[p.spell])
            local row = {source = source}
            look.plan[p.spell] = row
            if body then
                local m = W.find(macros, p.spell)
                if m and m.body == body then
                    row.state = 'kept'
                    c.written[p.spell] = body
                elseif m and c.written[p.spell] and m.body ~= c.written[p.spell] then
                    row.state = 'his own'                                     -- he changed it himself: left as he made it
                    his[#his + 1] = p.spell
                elseif m then
                    FS.game.editMacro(m.index, m.name, m.icon, body)
                    c.written[p.spell] = body
                    row.state = 'changed'
                    changed[#changed + 1] = p.spell
                elseif FS.game.macroRoom() > 0 then
                    FS.game.makeMacro(p.spell, body)
                    c.written[p.spell] = body
                    row.state = 'made'
                    made[#made + 1] = p.spell
                    macros = FS.game.macros()                                -- a new macro can move the others' numbers
                else
                    row.state = 'no room'
                    full[#full + 1] = p.spell
                end
                if row.state ~= 'no room' then mine[#mine + 1] = p.spell end
            else
                row.state = 'the spell itself'
            end
        end
    end
    -- FIGHT-44b: once each, his macro goes where the spell itself or a General-tab copy sits on his bars
    macros = FS.game.macros()
    local byIndex, generalByName, charByName = {}, {}, {}
    for _, m in ipairs(macros) do
        byIndex[m.index] = m
        local by = m.char and charByName or generalByName
        by[m.name] = by[m.name] or m
    end
    local slots = FS.game.actionSlots()
    waitingForBar = false
    for _, spell in ipairs(mine) do
        local m = W.find(macros, spell)
        if m and not c.placed[spell] then
            local on, spots = false, {}
            for slot, a in pairs(slots) do
                if a.kind == 'macro' then
                    local held = byIndex[a.id]
                    if held and held.name ~= a.text then held = nil end
                    -- a slot the game names by the macro's name alone: his own character macro first
                    if not held and a.text then held = charByName[a.text] or generalByName[a.text] end
                    if held and held.index == m.index then
                        on = true
                    elseif held and not held.char and firstLine(held.body) == '#showtooltip ' .. spell then
                        spots[#spots + 1] = slot
                    end
                elseif a.kind == 'spell' and a.id and FS.game.spellName(a.id) == spell then
                    spots[#spots + 1] = slot
                end
            end
            if on then
                c.placed[spell] = true
            elseif #spots > 0 then
                table.sort(spots)
                for _, slot in ipairs(spots) do FS.game.placeMacro(m.index, slot) end
                c.placed[spell] = true
                put[#put + 1] = spell
            else
                waitingForBar = true                                          -- put on his bars when the spell is
            end
        end
    end
    look.made, look.changed, look.his, look.full, look.put = made, changed, his, full, put
    last = look
    local parts = {}
    if #made > 0 then parts[#parts + 1] = 'made ' .. table.concat(made, ', ') end
    if #changed > 0 then parts[#parts + 1] = 'updated ' .. table.concat(changed, ', ') end
    if #put > 0 then parts[#parts + 1] = 'on your bars where the spell was: ' .. table.concat(put, ', ') end
    if #parts > 0 then
        FS.game.say('Warrior macros: ' .. table.concat(parts, '; ') .. ' (your character macros).')
    end
    if #full > 0 and not c.toldFull then
        c.toldFull = true
        FS.game.say('No room for the ' .. table.concat(full, ', ') .. ' macro' .. (#full > 1 and 's' or '') ..
            ': your character macros are full.')
    elseif #full == 0 then
        c.toldFull = nil
    end
end

local function soon()
    if scheduled or not isWarrior() then return end
    scheduled = true
    W:after(W.DELAY, function() scheduled = false; W.update() end, 'macros')
end
W.soon = soon
for _, e in ipairs({'Core.ready', 'Characters.spells'}) do W:listen(e, soon) end
W:listen('PLAYER_REGEN_ENABLED', function() if pending then soon() end end)
W:listen('ACTIONBAR_SLOT_CHANGED', function() if waitingForBar and not FS.game.inCombat() then soon() end end)

W:answer('debug', function() return last end)
