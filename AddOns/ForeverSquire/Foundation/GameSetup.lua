-- ForeverSquire foundation: the game adapter for the setup check (OTHER-16; ArthasForever2's UI/Settings.lua SP.SETUP).
-- Like Game.lua, this file touches WoW: the game settings the addon counts on (read, and set only on his Fix click) and
-- what other addons say of their own settings (read only: never written into their saved settings, which could
-- overwrite them and the two would fight).
local _, FS = ...
local Game = FS.game
local call = Game.call

function Game.cvarText(name)
    local v = call('C_CVar.GetCVar', name)
    if v == nil then v = call('GetCVar', name) end
    if v == nil then return nil end
    return tostring(v)
end
-- QUEST-40o (12-05, Lenna's game: her soft target went to 0 as each fight began and to 1 after it, set by none of ours):
-- who sets the game settings named, when it is addon or game code calling SetCVar (the game's own function hooked, never
-- replaced): fn(name, value, from), from = the first line of the caller's stack outside this file. A setting the engine
-- changes by itself is not heard here (the CVAR_UPDATE event still says it).
local cvarWatch, cvarHooked, cvarLast = {}, false, nil
function Game.watchCVars(names, fn)
    for _, n in ipairs(names or {}) do cvarWatch[tostring(n):lower()] = fn end
    if cvarHooked or type(rawget(_G, 'hooksecurefunc')) ~= 'function' then return cvarHooked end
    local function heard(name, value)
        local f = cvarWatch[tostring(name or ''):lower()]
        if not f then return end
        local key = tostring(name) .. '=' .. tostring(value) .. '@' .. tostring(Game.now())
        if key == cvarLast then return end                       -- SetCVar calls C_CVar.SetCVar: heard once
        cvarLast = key
        local from = '?'
        local ok, stack = pcall(debugstack, 2, 8, 0)
        if ok and type(stack) == 'string' then
            for line in stack:gmatch('[^\n]+') do
                if not line:find('GameSetup', 1, true) and not line:find('[C]', 1, true) then
                    from = line:gsub('^%s+', ''):sub(1, 160)
                    break
                end
            end
        end
        pcall(f, tostring(name), tostring(value), from)
    end
    local cv = rawget(_G, 'C_CVar')
    if type(cv) == 'table' and type(cv.SetCVar) == 'function' then pcall(hooksecurefunc, cv, 'SetCVar', heard) end
    if type(rawget(_G, 'SetCVar')) == 'function' then pcall(hooksecurefunc, 'SetCVar', heard) end
    cvarHooked = true
    return true
end
-- His Fix click: a game setting set (never in a fight: the game refuses nameplate settings then).
function Game.setCVarText(name, value)
    if Game.inCombat() then return false, 'in a fight' end
    if FS.recorder then FS.recorder.note('action', 'set cvar ' .. tostring(name)) end
    local set = rawget(_G, 'C_CVar') and C_CVar.SetCVar
    if type(set) == 'function' then return pcall(set, name, value) end
    local old = rawget(_G, 'SetCVar')
    if type(old) == 'function' then return pcall(old, name, value) end
    return false, 'no way to set it'
end

-- What the other addons say of their own settings: {gatherMinimap = true|false|nil, spf = {journey, mapPinRoutes,
-- teleports, teleportMin (seconds)} or nil}. Nothing for an addon that is not there or does not say.
function Game.otherAddonSettings()
    local out = {}
    local gm = rawget(_G, 'GatherMate2')
    local p = type(gm) == 'table' and type(gm.db) == 'table' and gm.db.profile
    if type(p) == 'table' and p.showMinimap ~= nil then out.gatherMinimap = p.showMinimap and true or false end
    local db = rawget(_G, 'ShortestPathForeverDB')
    if type(db) == 'table' then
        out.spf = {journey = db.journey, mapPinRoutes = db.mapPinRoutes, teleports = db.teleports,
                   teleportMin = tonumber(db.teleportMinimumSavings)}
    end
    return out
end

-- UI-51: a class's colour, the game's own table ({r, g, b}); nothing when it cannot say.
function Game.classColor(class)
    local t = rawget(_G, 'RAID_CLASS_COLORS')
    local c = type(t) == 'table' and class and t[tostring(class):upper()]
    if type(c) == 'table' and type(c.r) == 'number' then return {c.r, c.g, c.b} end
    return nil
end
