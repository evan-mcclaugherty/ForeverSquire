-- ForeverSquire class module: Spell macros (squire/spec/characters.md).
-- FIGHT-45 (12-05: "go through all my priest spells again and make macros ... for beneficial spells i can cast on me and
-- others its a mouseover first ... then for harmful spells check mouseover first then current target?"): each spell he
-- has on his action bars becomes a character macro in its place, aimed by what the game says of the spell: a friend's
-- spell at the friend under the cursor, else his friendly target, else himself; a harmful one at the enemy under the
-- cursor, else his target (his target never changed); a spell either way at whoever is under the cursor, else his
-- target, else himself; a spell for the dead at the dead friend under the cursor, else his target; his wand's Shoot as
-- FIGHT-44c's shots (the enemy under the cursor becomes his target, the wand keeps on it). A spell with no range (on
-- himself or around him) gets none. Kept up as the rule changes, made the way FIGHT-44b's are (his own changes left as
-- he made them, once each in place of the spell, never in a fight). For the classes in M.CLASSES.
-- FIGHT-45a (12-07, "WHAT About all his maccros", of the warlock Corwin Grimsby): the warlock's spells too, the same
-- way; the spells the game aims by itself stay the spell: Health Funnel (always his demon) and Rain of Fire (placed on
-- the ground).
-- FIGHT-45b (12-07, "can you add a macro for my pet attack for current target or mousever as well? that way i can send
-- him to another mob to get aggro"): a class with a pet (M.PET) gets a "Pet Attack" character macro: the pet at the
-- enemy under the cursor, else his target, his own target never changed. Made once and kept up the same way (his own
-- changes left as he made them; deleted, never made again); it has no spell's place, so it is never put on his bars for
-- him (FIGHT-45: he places it): a chat line says where it is.
-- FIGHT-45c (12-07, "we need for macros for paladin as well", of Lenna Tidwell): the paladin's spells too, the same
-- way; Redemption, the paladin's Resurrection, at the dead.
-- FIGHT-45d (12-09, "the resurection macro needs to change because i can't click on dead bodies on the ground with it
-- after someone releases"): a released friend's body is no unit the macro can aim at, so a spell for the dead ends on
-- no target at all ([@none]): the game's targeting hand comes up and he clicks the body.
-- FIGHT-45e (12-09, "dispell magic is a macro spell for both unfriendy and friendly"): Forever's client calls Dispel Magic
-- neither helpful nor harmful (his saved answer: help false, harm false, range 30), so it got no macro at all; the
-- spells FIGHT-45 names as working either way (M.EITHER) get the either-way macro whatever the game says of them.
-- FIGHT-45f (12-13, "sacrifice is for me only, no macro needed": the Voidwalker's Sacrifice, "Unlimited range", made a
-- mouseover macro): Sacrifice stays the spell (M.ITSELF); a macro of ours for a spell that now stays the spell, on his
-- bars as we made it, is taken off: the spell goes back in its place and the macro is deleted (when the game will not
-- hand the spell over, the macro stays and a chat line says to drag the spell there).
local _, FS = ...
local M = FS.module('Spell macros', {
    job = 'Mouseover macros: each spell on your bars aimed at the one under the cursor, else your target, else you.',
    saved = {version = 1, limit = 20000},
})
M.CLASSES = {PRIEST = true, WARLOCK = true, PALADIN = true}               -- FIGHT-45a: the warlock's; 45c: the paladin's
M.ITSELF = {['Health Funnel'] = true, ['Rain of Fire'] = true,           -- FIGHT-45a: aimed by the game itself
            Sacrifice = true}                                             -- FIGHT-45f: his own shield
M.PET = {WARLOCK = true, HUNTER = true}                                   -- FIGHT-45b: the classes with a pet to send
M.PET_MACRO = 'Pet Attack'                                                -- FIGHT-45b: its macro's name
M.PET_BODY = '/petattack [@mouseover,harm,nodead][]'                      -- the enemy under the cursor, else his target
M.EITHER = {['Dispel Magic'] = true, Penance = true}    -- FIGHT-45e: either way, whatever the game says
M.DEAD = {Resurrection = true, Redemption = true}   -- spells for a dead friend (Classic's; ours; 45c: the paladin's)
M.SHOTS = {Shoot = true}                      -- the wand's shot (FIGHT-44c)
-- FIGHT-45g (12-16, Brightwell healing as Discipline: "mouseover first if exists then just myself for all the healing
-- spells ... sometimes i accidentally target someone and don't realize it and then all my heals just go to that one
-- target by mistake"; "the damage spells don't need macros ... i ended up having to just target them and then click"):
-- a healer class's friendly spells never go to his target: the friend under the cursor, else himself; a spell either
-- way (Penance, Dispel Magic) at whoever is under the cursor, else an enemy target, else himself; harmful spells and the
-- wand's Shoot stay the spell (on his target), their macros taken off FIGHT-45f's way.
M.HEALER = {PRIEST = true}
M.NAME = 16                                   -- letters a macro's name is cut to (the game's macro window takes 16)
M.DELAY = 1                                   -- seconds after a change before the bars are looked at

local function me() return FS.ask('Characters', 'me') or {} end
local function spells() return M.CLASSES[me().class or ''] == true end
local function ours() return spells() or M.PET[me().class or ''] == true end
local last = {}

-- The macro's text for a spell and what the game says of it ({help, harm, range}), or nil when the spell alone does.
function M.body(spell, aim, class)
    if M.ITSELF[spell] then return nil end
    local healer = M.HEALER[class or me().class or ''] == true                          -- FIGHT-45g
    local head = '#showtooltip ' .. spell .. '\n'
    if M.SHOTS[spell] then
        if healer then return nil end
        return head .. '/cast [@mouseover,harm,nodead][] ' .. spell .. '\n/target [@mouseover,harm,nodead]'
    end
    if not aim then return nil end
    local on
    if M.DEAD[spell] then
        on = '[@mouseover,help,dead][help,dead][@none]'                -- FIGHT-45d: else the hand, for a body
    elseif (aim.range or 0) <= 0 then
        return nil
    elseif (aim.help and aim.harm) or M.EITHER[spell] then
        on = healer and '[@mouseover,exists,nodead][harm,nodead][@player]' or '[@mouseover,exists,nodead][exists,nodead][@player]'
    elseif aim.help then
        on = healer and '[@mouseover,help,nodead][@player]' or '[@mouseover,help,nodead][help,nodead][@player]'
    elseif aim.harm then
        if healer then return nil end
        on = '[@mouseover,harm,nodead][]'
    else
        return nil
    end
    return head .. '/cast ' .. on .. ' ' .. spell
end

-- What the game says of a spell, kept for the character once it answers.
local function aimOf(c, spell, id)
    if c.aims[spell] then return c.aims[spell] end
    if not id then return nil end
    local a = FS.game.spellAim(id)
    if a and (a.help or a.harm or a.range ~= nil) then c.aims[spell] = a end
    return a
end

local function firstLine(body) return (tostring(body or ''):match('^([^\n]*)') or ''):gsub('%s+$', '') end
function M.nameOf(spell) return spell:sub(1, M.NAME) end
-- FIGHT-44b: the character macro kept for a spell: the one named for it, else the first whose text starts with
-- "#showtooltip <spell>".
function M.find(macros, spell)
    local name = M.nameOf(spell)
    for _, m in ipairs(macros) do if m.char and m.name == name then return m end end
    for _, m in ipairs(macros) do if m.char and firstLine(m.body) == '#showtooltip ' .. spell then return m end end
    return nil
end

local pending, scheduled = false, false
function M.update()
    if not ours() then return end
    if FS.game.inCombat() then pending = true; return end
    pending = false
    local c = M:charSaved()
    c.written, c.placed, c.aims, c.ids = c.written or {}, c.placed or {}, c.aims or {}, c.ids or {}
    -- the spells on his bars (the spell itself), by name: their slots
    local slots = FS.game.actionSlots()
    local onBars = {}
    for slot, a in pairs(slots) do
        if a.kind == 'spell' and a.id then
            local n = FS.game.spellName(a.id)
            if n then
                onBars[n] = onBars[n] or {id = a.id, slots = {}}
                table.insert(onBars[n].slots, slot)
            end
        end
    end
    -- the spells to keep: those on his bars, and those made before (kept up as the rule changes)
    local names, seen = {}, {}
    if spells() then                                                      -- FIGHT-45b: a hunter's is the pet's alone
        for n in pairs(onBars) do names[#names + 1] = n; seen[n] = true end
        for n in pairs(c.written) do if not seen[n] then names[#names + 1] = n; seen[n] = true end end
    end
    table.sort(names)
    local macros = FS.game.macros()
    local made, changed, his, full, put, undo = {}, {}, {}, {}, {}, {}
    local look = {spells = {}}
    for _, spell in ipairs(names) do
        local id = (onBars[spell] and onBars[spell].id) or c.ids[spell]
        local aim = aimOf(c, spell, id)
        local body = M.body(spell, aim)
        local row = {aim = aim and ((aim.help and 'help ' or '') .. (aim.harm and 'harm ' or '') .. 'range ' .. tostring(aim.range))
                     or 'unread'}
        look.spells[spell] = row
        if body then
            c.ids[spell] = id
            local m = M.find(macros, spell)
            if m and m.body == body then
                row.state = 'kept'
                c.written[spell] = body
            elseif m and c.written[spell] and m.body ~= c.written[spell] then
                row.state = 'his own'                                         -- he changed it himself: left as he made it
                his[#his + 1] = spell
            elseif m then
                FS.game.editMacro(m.index, m.name, m.icon, body)
                c.written[spell] = body
                row.state = 'changed'
                changed[#changed + 1] = spell
            elseif c.placed[spell] or not onBars[spell] then
                row.state = 'gone'                                            -- he took ours away: not made again
            elseif FS.game.macroRoom() > 0 then
                FS.game.makeMacro(M.nameOf(spell), body)
                c.written[spell] = body
                row.state = 'made'
                made[#made + 1] = spell
                macros = FS.game.macros()                                    -- a new macro can move the others' numbers
            else
                row.state = 'no room'
                full[#full + 1] = spell
            end
        else
            row.state = 'the spell itself'
            local m = c.written[spell] and M.find(macros, spell)                                 -- FIGHT-45f
            if m and m.body == c.written[spell] and c.ids[spell] then undo[#undo + 1] = spell end
        end
    end
    local back, stuck = {}, {}
    for _, spell in ipairs(undo) do                                                              -- FIGHT-45f
        local m = M.find(FS.game.macros(), spell)
        local ok = true
        for slot, a in pairs(m and FS.game.actionSlots() or {}) do
            if a.kind == 'macro' and a.id == m.index and not FS.game.placeSpell(c.ids[spell], slot) then ok = false end
        end
        if ok then
            if m then FS.game.deleteMacro(m.index) end
            c.written[spell], c.placed[spell] = nil, nil
            look.spells[spell].state = 'back to the spell'
            back[#back + 1] = spell
        else
            stuck[#stuck + 1] = spell
        end
    end
    look.back = back
    if #back > 0 then
        FS.game.say('Mouseover macros: ' .. table.concat(back, ', ') .. (#back > 1 and ' need none; the spells are back on '
            .. 'your bars and their macros deleted.' or ' needs none; the spell is back on your bars and the macro deleted.'))
    end
    if #stuck > 0 and not c.toldStuck then
        c.toldStuck = true
        FS.game.say('Mouseover macros: ' .. table.concat(stuck, ', ') .. ' needs no macro: drag the spell from your '
            .. 'spellbook onto your bar in place of its macro.')
    end
    look.pet = M.petMacro(c, FS.game.macros(), full)
    -- once each, the macro goes where the spell itself sits on his bars
    macros = FS.game.macros()
    for _, spell in ipairs(names) do
        local m = c.written[spell] and not c.placed[spell] and M.find(macros, spell)
        if m and onBars[spell] then
            table.sort(onBars[spell].slots)
            for _, slot in ipairs(onBars[spell].slots) do FS.game.placeMacro(m.index, slot) end
            c.placed[spell] = true
            put[#put + 1] = spell
        end
    end
    look.made, look.changed, look.his, look.full, look.put = made, changed, his, full, put
    last = look
    local parts = {}
    if #made > 0 then parts[#parts + 1] = 'made ' .. table.concat(made, ', ') end
    if #changed > 0 then parts[#parts + 1] = 'updated ' .. table.concat(changed, ', ') end
    if #put > 0 then parts[#parts + 1] = 'on your bars where the spell was: ' .. table.concat(put, ', ') end
    if #parts > 0 then
        FS.game.say('Mouseover macros: ' .. table.concat(parts, '; ') .. ' (your character macros).')
    end
    if #full > 0 and not c.toldFull then
        c.toldFull = true
        FS.game.say('No room for the ' .. table.concat(full, ', ') .. ' macro' .. (#full > 1 and 's' or '') ..
            ': your character macros are full.')
    elseif #full == 0 then
        c.toldFull = nil
    end
end

-- FIGHT-45b: the "Pet Attack" macro, made once and kept up; never placed for him. Its state, for the debug.
function M.petMacro(c, macros, full)
    if not M.PET[me().class or ''] then return nil end
    local name, body = M.PET_MACRO, M.PET_BODY
    local m
    for _, x in ipairs(macros) do if x.char and x.name == name then m = x; break end end
    if m and m.body == body then
        c.pet = body
        return 'kept'
    elseif m and c.pet and m.body ~= c.pet then
        return 'his own'                                                  -- he changed it himself: left as he made it
    elseif m then
        FS.game.editMacro(m.index, m.name, m.icon, body)
        c.pet = body
        return 'changed'
    elseif c.pet then
        return 'gone'                                                     -- he took ours away: not made again
    elseif FS.game.macroRoom() <= 0 then
        full[#full + 1] = name
        return 'no room'
    end
    local made = FS.game.makeMacro(name, body, FS.game.petAttackIcon()) or FS.game.makeMacro(name, body)
    if not made then return 'not made' end
    c.pet = body
    FS.game.say('Pet Attack macro made: your pet attacks the enemy under your cursor, else your target (your own target '
        .. 'stays). Drag it from your character macros (/macro, the character tab) onto a bar or key.')
    return 'made'
end

local function soon()
    if scheduled or not ours() then return end
    scheduled = true
    M:after(M.DELAY, function() scheduled = false; M.update() end, 'macros')
end
M.soon = soon
for _, e in ipairs({'Core.ready', 'Characters.spells'}) do M:listen(e, soon) end
M:listen('PLAYER_REGEN_ENABLED', function() if pending then soon() end end)
-- a spell put on his bars becomes its macro
M:listen('ACTIONBAR_SLOT_CHANGED', function()
    if FS.game.inCombat() then pending = ours(); return end                 -- after the fight
    soon()
end)

M:answer('debug', function() return last end)
