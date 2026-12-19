-- ForeverSquire foundation: the game adapter, the player and the units around him (squire/spec/leveling.md).
-- Like Game.lua, this file touches WoW; every module reads the game through what it names here.
local _, FS = ...
local Game = FS.game
local call = Game.call

-- OTHER-14n: Forever's client can hand an addon a "secret" value (a fight's numbers): a secret is read as nothing.
local function secret(v)
    local f = rawget(_G, 'issecretvalue')
    return type(f) == 'function' and f(v) == true
end
local function num(v) if type(v) == 'number' and not secret(v) then return v end end
-- OTHER-14r (12-03, Lenna's taint log: "An attempt to compare a secret value was blocked because of taint from
-- ForeverSquire - GamePlayer.lua:13 str()"): the secret check before any compare
local function str(v) if type(v) == 'string' and not secret(v) and v ~= '' then return v end end
Game.num, Game.str = num, str

-- The character's own facts, read now.
function Game.player()
    local _, raceFile, raceId = call('UnitRace', 'player')
    local _, classFile, classId = call('UnitClass', 'player')
    return {name = Game.name(), realm = Game.realm(), key = Game.me(), side = Game.side(),
            level = num(call('UnitLevel', 'player')), xp = num(call('UnitXP', 'player')),
            xpMax = num(call('UnitXPMax', 'player')),
            rested = num(call('GetXPExhaustion')) or 0,               -- Q-OTHER-24: nil when none is left
            money = num(call('GetMoney')), race = str(raceFile), raceId = num(raceId), class = str(classFile),
            classId = num(classId), zone = str(call('GetRealZoneText')), sub = str(call('GetSubZoneText'))}
end
function Game.level() return num(call('UnitLevel', 'player')) end
function Game.xp() return num(call('UnitXP', 'player')), num(call('UnitXPMax', 'player')), Game.level() end
function Game.restedXp() return num(call('GetXPExhaustion')) end
-- QUEST-12f: a spell's own description as the game shows it (a legacy perk's numbers are read from it)
function Game.spellDescription(id)
    if not id then return nil end
    return str((call('C_Spell.GetSpellDescription', id))) or str((call('GetSpellDescription', id)))
end

-- A unit he can attack, read outside a fight only: {name, level, elite}; nothing for a player or a friend.
function Game.mobUnit(unit)
    if not call('UnitExists', unit) or call('UnitIsPlayer', unit) then return nil end
    if not call('UnitCanAttack', 'player', unit) then return nil end
    local name, lvl = str((call('UnitName', unit))), num(call('UnitLevel', unit))
    if not (name and lvl) then return nil end
    local cls = str(call('UnitClassification', unit))
    return {name = name, level = lvl, elite = (cls == 'elite' or cls == 'rareelite' or cls == 'worldboss') or nil}
end

-- QUEST-04a: health, mana (a mana user) and the pet's health at `share` of full or more. True when unreadable, so
-- nothing is counted then.
function Game.ready(share)
    local hp, hpMax = num(call('UnitHealth', 'player')), num(call('UnitHealthMax', 'player'))
    if not (hp and hpMax and hpMax > 0) then return true end
    if hp / hpMax < share then return false end
    if num(call('UnitPowerType', 'player')) == 0 then
        local mp, mpMax = num(call('UnitPower', 'player', 0)), num(call('UnitPowerMax', 'player', 0))
        if mp and mpMax and mpMax > 0 and mp / mpMax < share then return false end
    end
    if call('UnitExists', 'pet') and not call('UnitIsDead', 'pet') then
        local ph, pm = num(call('UnitHealth', 'pet')), num(call('UnitHealthMax', 'pet'))
        if ph and pm and pm > 0 and ph / pm < share then return false end
    end
    return true
end
function Game.dead() return call('UnitIsDeadOrGhost', 'player') and true or false end
-- FARM-40l: released, walking back as a ghost.
function Game.ghost() return call('UnitIsGhost', 'player') and true or false end
function Game.afk() return call('UnitIsAFK', 'player') and true or false end
function Game.inGroup() return call('IsInGroup') and true or false end
function Game.onTaxi() return call('UnitOnTaxi', 'player') and true or false end
-- ROUTE-27: his height, UnitPosition's third value (Q-MAP-05: north, west, height, instance), when the game gives one.
function Game.height() local _, _, h = call('UnitPosition', 'player'); return tonumber(h) end
function Game.swimming() return call('IsSwimming') and true or false end
function Game.shiftDown() return call('IsShiftKeyDown') and true or false end

-- The middle of the game's kill line, "%s dies, you gain %d experience." (COMBATLOG_XPGAIN_FIRSTPERSON), English as the
-- fallback.
function Game.killLineMiddle()
    local fmt = str(rawget(_G, 'COMBATLOG_XPGAIN_FIRSTPERSON'))
    return fmt and fmt:match('^%%s(.-)%%d') or ' dies, you gain '
end
Game.secretValue = secret

-- QUEST-04e: the quest log's limit, as the client gives it.
function Game.questLogMax()
    return num(call('C_QuestLog.GetMaxNumQuestsCanAccept')) or num(call('C_QuestLog.GetMaxNumQuests'))
        or num(rawget(_G, 'MAX_QUESTLOG_QUESTS'))
end

-- OTHER-12 (Q-OTHER-04): the alarm clock, SOUNDKIT.ALARM_CLOCK_WARNING_3, else its id 12889, on the Master channel.
function Game.alarm()
    local sound = (type(SOUNDKIT) == 'table' and SOUNDKIT.ALARM_CLOCK_WARNING_3) or 12889
    if FS.recorder then FS.recorder.note('action', 'alarm') end
    call('PlaySound', sound, 'Master')
end

-- FIGHT-36a: the reagents a spell asks for, as its own tooltip says ("Reagents: Rune of Teleportation", "2 Soul Shard"):
-- their names; nothing when the client has not answered yet (asked again later), an empty list when it needs none.
function Game.spellReagents(id)
    local data = call('C_TooltipInfo.GetSpellByID', id)
    local lines = type(data) == 'table' and data.lines
    if type(lines) ~= 'table' then return nil end
    local pre = tostring(rawget(_G, 'SPELL_REAGENTS') or 'Reagents: %s'):gsub('%%s.*$', '')
    if pre == '' then pre = 'Reagents: ' end
    local out = {}
    for _, l in ipairs(lines) do
        local t = tostring(l.leftText or ''):gsub('|c%x%x%x%x%x%x%x%x', ''):gsub('|r', '')
        if t:sub(1, #pre) == pre then
            for part in (t:sub(#pre + 1) .. ','):gmatch('%s*([^,]+),') do
                local name = part:gsub('%s*%(%d+%)%s*$', ''):gsub('^%d+%s+', ''):gsub('%s+$', '')
                if name ~= '' then out[#out + 1] = name end
            end
        end
    end
    return out
end

-- FIELD-07: which hands carry a weapon's temporary enchant (a poison, a stone, an oil).
function Game.weaponEnchants()
    local hasMain, _, _, mainId, hasOff, _, _, offId = call('GetWeaponEnchantInfo')
    return {main = hasMain and true or false, off = hasOff and true or false, mainId = mainId, offId = offId}
end
function Game.inInstance() local inside = call('IsInInstance'); return inside and true or false end

-- Q-EVT-16: a currency's count by its name (C_CurrencyInfo's list), and a faction's standing (1 hated .. 8 exalted)
-- and its value, by name.
function Game.currency(name)
    for i = 1, (num((call('C_CurrencyInfo.GetCurrencyListSize'))) or 0) do
        local info = call('C_CurrencyInfo.GetCurrencyListInfo', i)
        if type(info) == 'table' and info.name == name then return num(info.quantity) or 0 end
    end
    return nil
end
-- QUEST-07e2: a faction's standing by its id (1 hated .. 8 exalted), as the game reads it (GetFactionInfoByID, as
-- OneForAll and the Dungeon Journal read it on Forever); nothing when the game gives none.
function Game.factionStanding(id)
    local _, _, standing = call('GetFactionInfoByID', id)
    return num(standing)
end
function Game.standing(name)
    for i = 1, (num((call('GetNumFactions'))) or 0) do
        local fname, _, standing, _, _, value = call('GetFactionInfo', i)
        if fname == name then return num(standing), num(value) end
    end
    return nil
end

-- Q-TRAIN-20 (11-29): the WhatsTraining addon's public API (WT_API, its Api.lua): every lesson of his class with its
-- status as WhatsTraining worked it out ("available", "missingReqs", "nextLevel" up to 2 levels on, "known",
-- "ignored", ...) and its price at the trainer picked in WhatsTraining (his reputation discount in it: Ashgrove's level 26
-- spells 2g 15s, 1g 93s 50c at Ironforge). Nothing while it is not loaded or not ready.
function Game.wtSpells()
    local api = rawget(_G, 'WT_API')
    if type(api) ~= 'table' or type(api.GetSpells) ~= 'function' then return nil end
    local okReady, ready = pcall(api.IsReady)
    if not okReady or ready ~= true then return nil end
    local ok, list = pcall(api.GetSpells)
    if not ok or type(list) ~= 'table' then return nil end
    local out = {}
    for _, s in ipairs(list) do
        if type(s) == 'table' then
            out[#out + 1] = {id = s.id, name = s.name, level = num(s.level), cost = num(s.cost), status = s.status}
        end
    end
    return out
end
-- WhatsTraining says when its view changed: the bus hears 'Game.wtChanged'.
local wtWatched = false
function Game.watchWt()
    if wtWatched then return true end
    local api = rawget(_G, 'WT_API')
    if type(api) ~= 'table' or type(api.RegisterCallback) ~= 'function' then return false end
    for _, e in ipairs({'Ready', 'SpellsChanged', 'LevelChanged', 'IgnoredChanged'}) do
        pcall(api.RegisterCallback, 'ForeverSquire', e, function() FS.bus.publish('Game.wtChanged') end)
    end
    wtWatched = true
    return true
end

------------------------------------------------------------------------------------------------- macros and stances
-- FIGHT-44 (12-04, "make these automatic for warriors as character specific, for all levels"): the character's macros,
-- his action bars and the stance bar, for Classes/Warrior.lua's stance macros. Nothing here runs in a fight: making,
-- changing or placing a macro is locked there.
Game.ACCOUNT_MACROS, Game.CHARACTER_MACROS = 120, 18     -- the client's own numbers when its macro window sets none yet
Game.ACTION_SLOTS = 180                                    -- every bar the client has (an empty slot answers nothing)
local function macroBase() return num(rawget(_G, 'MAX_ACCOUNT_MACROS')) or Game.ACCOUNT_MACROS end
local function macroMax() return num(rawget(_G, 'MAX_CHARACTER_MACROS')) or Game.CHARACTER_MACROS end
-- Every macro: {index, name, icon, body, char = a character macro (its own tab) or false (the General tab)}.
function Game.macros()
    local out, base = {}, macroBase()
    for i = 1, base + macroMax() do
        local name, icon, body = call('GetMacroInfo', i)
        if str(name) then
            out[#out + 1] = {index = i, name = name, icon = icon, body = type(body) == 'string' and body or '', char = i > base}
        end
    end
    return out
end
-- How many more character macros fit.
function Game.macroRoom()
    local _, n = call('GetNumMacros')
    return macroMax() - (num(n) or 0)
end
-- A new character macro (the question mark icon unless one is given: #showtooltip shows the ability's); its index, nil
-- in a fight.
function Game.makeMacro(name, body, icon)
    if Game.inCombat() then return nil end
    return num((call('CreateMacro', name, icon or 'INV_MISC_QUESTIONMARK', body, true)))
end
-- FIGHT-45b: the icon of the pet bar's Attack, as the game names it (its file's name, the way CreateMacro takes one).
function Game.petAttackIcon()
    local path = str(rawget(_G, 'PET_ATTACK_TEXTURE'))
    return (path and path:match('([^\\/]+)$')) or 'Ability_GhoulFrenzy'
end
-- A macro's text changed, its name and icon kept; its index, nil in a fight.
function Game.editMacro(index, name, icon, body)
    if Game.inCombat() then return nil end
    return num((call('EditMacro', index, name, icon, body)))
end
-- What each action slot holds: {[slot] = {kind = 'spell' | 'macro' | ..., id, text}}; text is a macro's name.
function Game.actionSlots()
    local out = {}
    for s = 1, Game.ACTION_SLOTS do
        local kind, id = call('GetActionInfo', s)
        if str(kind) then out[s] = {kind = kind, id = id, text = str((call('GetActionText', s)))} end
    end
    return out
end
-- A macro put in an action slot (what was there goes); false in a fight.
function Game.placeMacro(index, slot)
    if Game.inCombat() then return false end
    call('PickupMacro', index)
    call('PlaceAction', slot)
    call('ClearCursor')
    return true
end
-- FIGHT-45f: a spell put back in an action slot (what was there goes); false in a fight, or when the game puts nothing on
-- the cursor for it (the slot is left as it was).
function Game.placeSpell(id, slot)
    if Game.inCombat() then return false end
    call('ClearCursor')
    pcall(call, 'PickupSpell', id)
    if not call('GetCursorInfo') then return false end
    call('PlaceAction', slot)
    call('ClearCursor')
    return true
end
-- FIGHT-45f: a macro deleted (the game takes it off the bars too); false in a fight.
function Game.deleteMacro(index)
    if Game.inCombat() then return false end
    call('DeleteMacro', index)
    return true
end
-- The stance bar: {[stance name] = its number in a macro's [stance:N]}, as the game numbers it.
function Game.stances()
    local out = {}
    for i = 1, (num((call('GetNumShapeshiftForms'))) or 0) do
        local _, _, _, id = call('GetShapeshiftFormInfo', i)
        local name = id and Game.spellName and Game.spellName(id)
        if name then out[name] = i end
    end
    return out
end
-- FIGHT-44a: the stances a spell's own tooltip says it needs ("Requires Battle Stance, Defensive Stance"): the names
-- of the given stances found on its Requires line; nil when the tooltip has no such line (or has not answered).
function Game.spellStances(id, names)
    local data = call('C_TooltipInfo.GetSpellByID', id)
    local lines = type(data) == 'table' and data.lines
    if type(lines) ~= 'table' then return nil end
    local pre = tostring(rawget(_G, 'SPELL_REQUIRED_FORM') or 'Requires %s'):gsub('%%s.*$', '')
    if pre == '' then pre = 'Requires ' end
    for _, l in ipairs(lines) do
        for _, side in ipairs({l.leftText, l.rightText}) do
            local t = tostring(side or ''):gsub('|c%x%x%x%x%x%x%x%x', ''):gsub('|r', '')
            if t:sub(1, #pre) == pre then
                local found = {}
                for _, n in ipairs(names or {}) do
                    if t:find(n, #pre, true) then found[#found + 1] = n end
                end
                if #found > 0 then return found end
            end
        end
    end
    return nil
end

-- FIGHT-45: what the game says of a spell: helpful, harmful (both: either way), and its longest range (0: on himself or
-- around him; nil when not told). The newer calls first, then the older ones by name.
local function yes(v) return v == true or v == 1 end
function Game.spellAim(id)
    local help, harm = call('C_Spell.IsSpellHelpful', id), call('C_Spell.IsSpellHarmful', id)
    local name = Game.spellName(id)
    if help == nil and harm == nil and name then help, harm = call('IsHelpfulSpell', name), call('IsHarmfulSpell', name) end
    local info = call('C_Spell.GetSpellInfo', id)
    local range = type(info) == 'table' and num(info.maxRange) or nil
    if range == nil then range = num((select(6, call('GetSpellInfo', id)))) end
    if secret(help) or secret(harm) or secret(range) then return nil end
    return {help = yes(help), harm = yes(harm), range = range}
end

------------------------------------------------------------------------------------------------ the action bars' look
-- UI-68 (12-04, "can you make reactive abilities like revenge and overpower totally like light up?"): whether a spell can
-- be used right now (true, or false and whether only rage or mana is short); nil when the client will not say (a secret).
function Game.spellUsable(spell)
    local usable, short = call('C_Spell.IsSpellUsable', spell)
    if usable == nil and short == nil then usable, short = call('IsUsableSpell', spell) end
    if secret(usable) or secret(short) then return nil end
    return usable and true or false, short and true or false
end
-- The action button library Bartender4 (and others) draw with; nil without one.
local function buttonLib()
    local ls = rawget(_G, 'LibStub')
    if type(ls) ~= 'table' or type(ls.GetLibrary) ~= 'function' then return nil end
    local ok, lib = pcall(ls.GetLibrary, ls, 'LibActionButton-1.0', true)
    return ok and type(lib) == 'table' and lib or nil
end
-- A spell's buttons glow (the moving border), or stop; false when no action button library draws his bars.
function Game.glowSpell(id, on)
    local lib = buttonLib()
    local f = lib and lib[on and 'ShowSpellOverlayGlow' or 'HideSpellOverlayGlow']
    if type(f) ~= 'function' or type(id) ~= 'number' then return false end
    return (pcall(f, lib, id))
end
-- UI-68a: Bartender4's out-of-range look for his current profile: its name and the look ('button': the whole button
-- red, 'hotkey': the key's text, 'none'); with want, set to it first (never in a fight) and the bars told at once.
-- (12-04, "just ranged": ForeverSquire keeps it on the key's text and reddens the ranged buttons itself, below.)
function Game.barRange(want)
    local bt = rawget(_G, 'Bartender4')
    local db = type(bt) == 'table' and bt.db
    local p = type(db) == 'table' and db.profile
    if type(p) ~= 'table' then return nil end
    local name = type(db.GetCurrentProfile) == 'function' and db:GetCurrentProfile() or nil
    if want and p.outofrange ~= want and not Game.inCombat() then
        p.outofrange = want
        local bars = bt.Bar
        if type(bars) == 'table' and type(bars.ForAll) == 'function' then pcall(bars.ForAll, bars, 'UpdateButtonConfig') end
    end
    return name, p.outofrange
end

-- UI-68a (12-04, "just ranged"): in Bartender's key look, a button whose spell reaches past melee (the game's own range
-- for the spell, more than MELEE_YARDS) turns red while his target is out of its reach, and back when in reach; every
-- other button keeps the library's look. The library's range and usable updates are followed by hooks on each button's
-- icon and key text, so its own recolouring never wipes the red.
Game.MELEE_YARDS = 5
Game.RANGE_RED = {0.8, 0.1, 0.1}                        -- the library's own range red, when its settings have none
local weak = {__mode = 'k'}
local tint = {on = false, hooked = setmetatable({}, weak), red = setmetatable({}, weak),
              color = setmetatable({}, weak), reach = {}}
-- The game's furthest reach for a spell, in yards; nil when it will not say.
function Game.spellReach(id)
    local info = call('C_Spell.GetSpellInfo', id)
    if type(info) == 'table' then return num(info.maxRange) end
    return num((select(6, call('GetSpellInfo', id))))
end
local function ranged(button)
    local f = button.GetSpellId
    if type(f) ~= 'function' then return false end
    local ok, id = pcall(f, button)
    if not ok or secret(id) or type(id) ~= 'number' then return false end
    local r = tint.reach[id]
    if r == nil then
        r = (Game.spellReach(id) or 0) > Game.MELEE_YARDS
        tint.reach[id] = r
    end
    return r
end
local function setColor(icon, r, g, b)
    tint.painting = true
    pcall(icon.SetVertexColor, icon, r, g, b)
    tint.painting = false
end
local function paint(button)
    local icon, cfg = button.icon, button.config
    if type(icon) ~= 'table' or type(cfg) ~= 'table' or cfg.outOfRangeColoring ~= 'hotkey' then return end
    local out = button.outOfRange
    if secret(out) then return end
    if tint.on and out == true and ranged(button) then
        local c = type(cfg.colors) == 'table' and type(cfg.colors.range) == 'table' and cfg.colors.range or Game.RANGE_RED
        setColor(icon, c[1], c[2], c[3])
        tint.red[button] = true
    elseif tint.red[button] then
        tint.red[button] = nil
        local c = tint.color[button]
        if c then setColor(icon, c[1], c[2], c[3]) else setColor(icon, 1, 1, 1) end
    end
end
local function hook(button)
    if type(button) ~= 'table' or tint.hooked[button] then return end
    tint.hooked[button] = true
    local icon, key = button.icon, button.HotKey
    if type(icon) == 'table' then
        pcall(hooksecurefunc, icon, 'SetVertexColor', function(_, r, g, b)
            if tint.painting then return end
            local c = tint.color[button]                -- the library's own colour, kept for when he is in reach
            if not c then c = {}; tint.color[button] = c end
            c[1], c[2], c[3] = r, g, b
            tint.red[button] = nil
            if tint.on and button.outOfRange == true then paint(button) end
        end)
    end
    if type(key) == 'table' then pcall(hooksecurefunc, key, 'SetVertexColor', function() paint(button) end) end
end
-- Turned on (or off) for every button the library draws, and each one it makes later; false without the library.
function Game.tintRanged(on)
    tint.on = on and true or false
    local lib = buttonLib()
    if not lib or type(rawget(_G, 'hooksecurefunc')) ~= 'function' then return false end
    if not tint.listening and type(lib.RegisterCallback) == 'function' then
        tint.listening = true
        pcall(lib.RegisterCallback, tint, 'OnButtonCreated', function(_, button) hook(button); paint(button) end)
    end
    local ok, all = pcall(lib.GetAllButtons, lib)
    if ok and type(all) == 'table' then
        for button in pairs(all) do hook(button); paint(button) end
    end
    return true
end
-- For the debug: on, buttons followed, buttons red now.
function Game.rangeTint()
    local hooked, red = 0, 0
    for _ in pairs(tint.hooked) do hooked = hooked + 1 end
    for _ in pairs(tint.red) do red = red + 1 end
    return {on = tint.on, buttons = hooked, red = red}
end

------------------------------------------------------------------------------------------------ big cooldown numbers
-- UI-72 (12-16, "is there anyway to get a big number countdown for spells on cooldown in my action bars? I looked at
-- bartender but i don't see options"; "build it in the addon which option to turn off and on"): the countdown numbers
-- the game draws on a cooldown (shown by its setting countdownForCooldowns, which Bartender's buttons follow while their
-- own is unset) made big on every action button: the game's bars by name and every button the action button library
-- draws (Bartender's), each one it makes later too. Off: each number's font back as it was. Every call is guarded: a
-- client without a cooldown's countdown text changes nothing and the debug says so.
Game.COOLDOWN_BARS = {'ActionButton', 'MultiBarBottomLeftButton', 'MultiBarBottomRightButton', 'MultiBarRightButton',
                      'MultiBarLeftButton', 'MultiBar5Button', 'MultiBar6Button', 'MultiBar7Button', 'PetActionButton',
                      'StanceButton'}
Game.COOLDOWN_SHARE = 0.55            -- the numbers' height, a share of the button's width
Game.COOLDOWN_MIN = 14                -- never smaller than this
local cdText = {on = false, share = Game.COOLDOWN_SHARE, show = false, was = setmetatable({}, weak),
                seen = setmetatable({}, weak), none = 0}
local function cooldownOf(button)
    if type(button) ~= 'table' then return nil end
    local cd = button.cooldown
    if type(cd) ~= 'table' and type(button.GetName) == 'function' then
        local ok, n = pcall(button.GetName, button)
        cd = ok and type(n) == 'string' and rawget(_G, n .. 'Cooldown') or nil
    end
    return type(cd) == 'table' and cd or nil
end
local function bigText(button)
    local cd = cooldownOf(button)
    if not cd then return end
    if not cdText.seen[button] then cdText.seen[button] = true end
    -- the library's button follows the game's setting while its own is unset (as the library does on the setting's change)
    local cfg = button.config
    if type(cfg) == 'table' and cfg.cooldownCount == nil and type(cd.SetHideCountdownNumbers) == 'function' then
        pcall(cd.SetHideCountdownNumbers, cd, not cdText.show)
    end
    if type(cd.GetCountdownFontString) ~= 'function' then cdText.none = cdText.none + 1; return end
    local ok, fs = pcall(cd.GetCountdownFontString, cd)
    if not ok or type(fs) ~= 'table' or type(fs.SetFont) ~= 'function' or type(fs.GetFont) ~= 'function' then
        cdText.none = cdText.none + 1
        return
    end
    if cdText.on then
        if not cdText.was[fs] then
            local okF, path, size, flags = pcall(fs.GetFont, fs)
            if not okF or type(path) ~= 'string' then cdText.none = cdText.none + 1; return end
            cdText.was[fs] = {path, size, flags}
        end
        local okW, w = false, nil
        if type(button.GetWidth) == 'function' then okW, w = pcall(button.GetWidth, button) end
        w = okW and not secret(w) and tonumber(w) or 36
        local size = math.max(Game.COOLDOWN_MIN, math.floor(w * cdText.share + 0.5))
        pcall(fs.SetFont, fs, cdText.was[fs][1], size, 'OUTLINE')
    elseif cdText.was[fs] then
        local was = cdText.was[fs]
        pcall(fs.SetFont, fs, was[1], was[2], was[3])
        cdText.was[fs] = nil
    end
end
-- Big (on) or back (off) on every action button there is, the numbers shown or hidden as `show` (the game's setting); a
-- share of the button's width for their height. False when no button has the game's countdown text.
function Game.cooldownNumbers(on, share, show)
    cdText.on, cdText.show = on and true or false, show and true or false
    cdText.share = tonumber(share) or Game.COOLDOWN_SHARE
    cdText.none = 0
    local lib = buttonLib()
    if lib and not cdText.listening and type(lib.RegisterCallback) == 'function' then
        cdText.listening = true
        pcall(lib.RegisterCallback, cdText, 'OnButtonCreated', function(_, button) if cdText.on then bigText(button) end end)
    end
    for _, base in ipairs(Game.COOLDOWN_BARS) do
        for i = 1, 12 do
            local b = rawget(_G, base .. i)
            if type(b) == 'table' then bigText(b) end
        end
    end
    if lib and type(lib.GetAllButtons) == 'function' then
        local ok, all = pcall(lib.GetAllButtons, lib)
        if ok and type(all) == 'table' then for button in pairs(all) do bigText(button) end end
    end
    return next(cdText.was) ~= nil or not on
end
-- For the debug: on, the share, buttons seen, numbers made big now, buttons with no countdown text to change.
function Game.cooldownText()
    local seen, big = 0, 0
    for _ in pairs(cdText.seen) do seen = seen + 1 end
    for _ in pairs(cdText.was) do big = big + 1 end
    return {on = cdText.on, share = cdText.share, show = cdText.show, buttons = seen, big = big, noText = cdText.none}
end
