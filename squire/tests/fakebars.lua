-- ForeverSquire test fakes for the action bars' look (Classes/Reactive.lua, UI-68), loaded after fakegame.lua:
--   fake.usable[spell id or name] = {usable, short}   what C_Spell.IsSpellUsable answers (else false, false)
--   fake.barsOn(profile, look)   Bartender4 and its LibActionButton loaded: profile's out-of-range look ('hotkey', ...)
--   fake.glows[spell id] = true  a spell whose buttons glow (LibActionButton's custom glow)
--   fake.btUpdates, fake.btLast  how often Bartender's bars were told their settings changed, and what last
--   fake.reach[spell id] = yards the game's furthest reach for a spell (C_Spell.GetSpellInfo's maxRange)
--   fake.button(spell id, later)  a button the library draws holding the spell (later: made after login)
--   fake.inRange(button, v)      the library's range check (true, false, nil = no range), as it recolours
--   fake.usableLook(button, u)   the library's usable recolouring (true white, false grey)
--   fake.color(button)           the button's icon colour, 'r,g,b'
fake.usable, fake.glows, fake.btUpdates, fake.reach = {}, {}, 0, {}
C_Spell = C_Spell or {}
C_Spell.IsSpellUsable = function(spell)
    local u = fake.usable[spell]
    if u then return u[1], u[2] end
    return false, false
end

local RED = {0.8, 0.1, 0.1}
function fake.usableLook(b, usable)
    b.usable = usable
    if b.config.outOfRangeColoring == 'button' and b.outOfRange then b.icon:SetVertexColor(unpack(RED))
    elseif usable ~= false then b.icon:SetVertexColor(1, 1, 1)
    else b.icon:SetVertexColor(0.4, 0.4, 0.4) end
end
function fake.inRange(b, v)
    local old = b.outOfRange
    b.outOfRange = (v == false)
    if old == b.outOfRange then return end
    local look = b.config.outOfRangeColoring
    if look == 'button' then fake.usableLook(b, b.usable)
    elseif look == 'hotkey' then
        if v == false then b.HotKey:SetVertexColor(unpack(RED)) else b.HotKey:SetVertexColor(0.75, 0.75, 0.75) end
    end
end
function fake.color(b)
    local v = b.icon.vertex or {}
    return string.format('%.1f,%.1f,%.1f', v[1] or -1, v[2] or -1, v[3] or -1)
end

function fake.barsOn(profile, look)
    local lab = {buttons = {}, callbacks = {}}
    function lab:ShowSpellOverlayGlow(id) fake.glows[id] = true end
    function lab:HideSpellOverlayGlow(id) fake.glows[id] = nil end
    function lab:GetAllButtons()
        local t = {}
        for b in pairs(self.buttons) do t[b] = true end
        return t
    end
    function lab.RegisterCallback(owner, event, fn)
        lab.callbacks[event] = lab.callbacks[event] or {}
        table.insert(lab.callbacks[event], fn)
    end
    fake.lab = lab
    LibStub = {libs = {['LibActionButton-1.0'] = lab}}
    function LibStub:GetLibrary(name) return self.libs[name] end
    Bartender4 = {db = {profile = {outofrange = look}, GetCurrentProfile = function() return profile end},
                  Bar = {ForAll = function(_, what)
                      fake.btUpdates = fake.btUpdates + 1; fake.btLast = what
                      for b in pairs(lab.buttons) do                    -- the library's UpdateConfig
                          b.config.outOfRangeColoring = Bartender4.db.profile.outofrange
                          fake.usableLook(b, b.usable)
                      end
                  end}}
    -- the game's post-hook on an object's method (or a global function by name)
    hooksecurefunc = function(obj, name, fn)
        if type(obj) == 'string' then obj, name, fn = _G, obj, name end
        local orig = obj[name]
        obj[name] = function(...)
            orig(...)
            fn(...)
        end
    end
    local info = C_Spell.GetSpellInfo
    C_Spell.GetSpellInfo = function(id)
        local t = info and info(id)
        if fake.reach[id] then
            t = t or {spellID = id}
            t.maxRange = fake.reach[id]
        end
        return t
    end
end

function fake.button(spell, later)
    local function tex() return {SetVertexColor = function(self, ...) self.vertex = {...} end} end
    local b = {icon = tex(), HotKey = tex(), outOfRange = false,
               config = {outOfRangeColoring = Bartender4.db.profile.outofrange, colors = {range = RED}},
               GetSpellId = function() return spell end}
    fake.lab.buttons[b] = true
    if later then
        for _, fn in ipairs(fake.lab.callbacks.OnButtonCreated or {}) do fn('OnButtonCreated', b) end
    end
    fake.usableLook(b, true)
    return b
end
