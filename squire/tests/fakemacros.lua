-- ForeverSquire test fakes for macros, the action bars and the stance bar (Classes/Warrior.lua, FIGHT-44), loaded after
-- fakegame.lua:
--   fake.macros[index] = {name, icon, body}   1..120 the General tab, 121..138 the character's own
--   fake.actions[slot] = {kind, id}           what an action slot holds: {'spell', spell id} or {'macro', macro index}
--   fake.forms = {spell id, ...}              the stance bar, in its order
fake.macros, fake.actions, fake.forms = {}, {}, {}
MAX_ACCOUNT_MACROS, MAX_CHARACTER_MACROS = 120, 18
local function locked(what) if fake.combat then error('ADDON_ACTION_BLOCKED: ' .. what .. ' in a fight') end end

function GetMacroInfo(i) local m = fake.macros[i]; if m then return m[1], m[2], m[3] end end
function GetNumMacros()
    local g, c = 0, 0
    for i in pairs(fake.macros) do if i > MAX_ACCOUNT_MACROS then c = c + 1 else g = g + 1 end end
    return g, c
end
function CreateMacro(name, icon, body, perChar)
    locked('CreateMacro')
    local from = perChar and MAX_ACCOUNT_MACROS + 1 or 1
    local to = perChar and MAX_ACCOUNT_MACROS + MAX_CHARACTER_MACROS or MAX_ACCOUNT_MACROS
    for i = from, to do
        if not fake.macros[i] then fake.macros[i] = {name, icon, body}; return i end
    end
    error('no room for another macro')
end
function EditMacro(i, name, icon, body)
    locked('EditMacro')
    local m = fake.macros[i]
    if not m then return nil end
    fake.macros[i] = {name or m[1], icon or m[2], body or m[3]}
    return i
end

function GetActionInfo(slot) local a = fake.actions[slot]; if a then return a[1], a[2] end end
function GetActionText(slot)
    local a = fake.actions[slot]
    if a and a[1] == 'macro' then local m = fake.macros[a[2]]; return m and m[1] end
end
function PickupMacro(i) locked('PickupMacro'); fake.cursor = {kind = 'macro', id = i} end
-- FIGHT-45f: a spell picked up (fake.noPickup: the game hands nothing over), a macro deleted (the later ones of its tab
-- move down one, its action slots emptied)
function PickupSpell(id) locked('PickupSpell'); if not fake.noPickup then fake.cursor = {kind = 'spell', id = id} end end
local itemCursor = GetCursorInfo
function GetCursorInfo()
    local c = fake.cursor
    if c and c.kind then return c.kind, c.id end
    return itemCursor()
end
function DeleteMacro(i)
    locked('DeleteMacro')
    local last = i > MAX_ACCOUNT_MACROS and MAX_ACCOUNT_MACROS + MAX_CHARACTER_MACROS or MAX_ACCOUNT_MACROS
    for j = i, last do fake.macros[j] = fake.macros[j + 1] end
    for slot, a in pairs(fake.actions) do
        if a[1] == 'macro' and a[2] == i then fake.actions[slot] = nil
        elseif a[1] == 'macro' and a[2] > i and a[2] <= last then fake.actions[slot] = {'macro', a[2] - 1} end
    end
end
function PlaceAction(slot)
    locked('PlaceAction')
    local c, was = fake.cursor, fake.actions[slot]
    if c and (c.kind == 'macro' or c.kind == 'spell') then fake.actions[slot] = {c.kind, c.id} end
    fake.cursor = was and {kind = was[1], id = was[2]} or nil
    fake.fire('ACTIONBAR_SLOT_CHANGED', slot)
end

function GetNumShapeshiftForms() return #fake.forms end
function GetShapeshiftFormInfo(i) local id = fake.forms[i]; if id then return 'icon', false, true, id end end
