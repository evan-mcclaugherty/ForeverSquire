-- ForeverSquire foundation: the game adapter (squire/spec/foundation.md).
-- The only code that touches WoW. It turns the game's events into bus events, gives the few game facts the
-- foundation needs, and owns the secure buttons. Every Forever quirk it handles is named by its QUIRKS.md id.
local ADDON, FS = ...
local Game = {}
FS.game = Game

-- A game function by dotted path ("C_AddOns.IsAddOnLoaded"); nothing when this client lacks it.
local split = {}                -- 11-29 (the stutter): a path's parts, split once (every game call walked its string)
-- OTHER-11i (12-01: the busiest function of the field walk): a path found once is kept with the table it sits in and
-- checked by one or two lookups (a function put in its place later, as the tests do, is still found)
local found = {}
local function find(path)
    local h = found[path]
    if h then
        local p = h.k1 and _G[h.k1] or _G
        if p == h.p and type(p) == 'table' and p[h.k] == h.f then return h.f end
    end
    local parts = split[path]
    if not parts then
        parts = {}
        for part in path:gmatch('[^%.]+') do parts[#parts + 1] = part end
        split[path] = parts
    end
    local f, parent = _G, nil
    for i = 1, #parts do
        if type(f) ~= 'table' then return nil end
        parent = f
        f = f[parts[i]]
    end
    if type(f) ~= 'function' then found[path] = nil; return nil end
    if #parts <= 2 then found[path] = {f = f, p = parent, k = parts[#parts], k1 = #parts == 2 and parts[1] or nil} end
    return f
end

local function call(path, ...)
    local f = find(path)
    if not f then return nil end
    return f(...)
end
Game.call = call

----------------------------------------------------------------------------------------------------------- events
Game.FORBIDDEN_EVENTS = {COMBAT_LOG_EVENT_UNFILTERED = true}     -- Q-SEC-21: forbidden on Forever's client
Game.registered = {}
Game.fighting = false

local events = CreateFrame('Frame')

-- A unit's event (UNIT_HEALTH and the like) fires for every unit near him: the modules want his and his pet's only, so
-- only those are registered (ours: the rest would flood the bus and the session recording).
Game.UNITS = {'player', 'pet'}
function Game.want(event)
    if Game.registered[event] ~= nil or Game.FORBIDDEN_EVENTS[event] then return end
    if event:sub(1, 5) == 'UNIT_' and events.RegisterUnitEvent then
        local ok = pcall(events.RegisterUnitEvent, events, event, Game.UNITS[1], Game.UNITS[2])
        if ok then Game.registered[event] = true; return end
    end
    local ok = pcall(events.RegisterEvent, events, event)           -- Q-EVT-01: an unknown name must not stop the rest
    Game.registered[event] = ok and true or false
end

local pendingArms = {}
local applyArm

-- OTHER-14t (12-04, his debug: "why did i get kicked out of party mode?": one system message the game handed over as a
-- secret stopped Party, Travel and Buying, each reading it): a word or number an event carries as a secret (the game's
-- issecretvalue) is read as nothing before anything hears it, as Game.str reads one (OTHER-14r).
local function anySecret(isSecret, ...)
    for i = 1, select('#', ...) do
        if isSecret((select(i, ...))) == true then return true end
    end
    return false
end
local function scrubbed(isSecret, n, ...)
    local t = {...}
    for i = 1, n do
        if t[i] ~= nil and isSecret(t[i]) == true then t[i] = nil end
    end
    return unpack(t, 1, n)
end
local dispatch
events:SetScript('OnEvent', function(_, event, ...)
    local isSecret = rawget(_G, 'issecretvalue')
    if type(isSecret) == 'function' and select('#', ...) > 0 and anySecret(isSecret, ...) then
        return dispatch(event, scrubbed(isSecret, select('#', ...), ...))
    end
    return dispatch(event, ...)
end)
-- QUEST-40k: what a module puts back before a fight's lock (its bindings, its pass-through), run before Game.fighting
-- is set so its own inCombat checks still let it; module listeners on PLAYER_REGEN_DISABLED run after it is set.
Game.lockHooks = {}
function Game.beforeLock(fn) Game.lockHooks[#Game.lockHooks + 1] = fn end
dispatch = function(event, ...)
    if event == 'PLAYER_REGEN_DISABLED' then
        if Game.keyForFight then Game.keyForFight() end   -- UI-61b: the last moment the key may change: the To do's own
        if Game.giveBackHeld then Game.giveBackHeld() end -- Q-SEC-15d: a held type back before the lock
        for _, fn in ipairs(Game.lockHooks) do pcall(fn) end -- QUEST-40k: a module's own put-back before the lock
        Game.fighting = true                    -- Q-SEC-14: it fires just before the lockdown starts
    elseif event == 'PLAYER_REGEN_ENABLED' then
        Game.fighting = false
        for name, action in pairs(pendingArms) do
            pendingArms[name] = nil
            applyArm(name, action ~= false and action or nil)
        end
        if Game.bindKey then Game.bindKey() end
    elseif event == 'UPDATE_BINDINGS' and Game.bindKey then
        Game.bindKey()
    end
    if FS.recorder then FS.recorder.note('event', event, ...) end
    FS.bus.publish(event, ...)
end

FS.bus.wantGame = Game.want
for _, event in ipairs(FS.bus.gameEvents()) do Game.want(event) end
Game.want('PLAYER_REGEN_DISABLED')
Game.want('PLAYER_REGEN_ENABLED')
Game.want('UPDATE_BINDINGS')

------------------------------------------------------------------------------------------------------------ clock
function Game.now() return GetTime() end                     -- seconds, for timing within the session
function Game.ms() return debugprofilestop() end            -- milliseconds, for budgets
function Game.memKb() return collectgarbage('count') end    -- the Lua memory in use, KB (Core's frame costs)
function Game.time() return time() end                      -- the wall clock, for saved timestamps

function Game.inCombat()
    if Game.fighting then return true end
    return call('InCombatLockdown') and true or false
end

local frameTicker = CreateFrame('Frame')
function Game.onFrame(fn) frameTicker:SetScript('OnUpdate', function() fn() end) end
function Game.offFrame() frameTicker:SetScript('OnUpdate', nil) end
function Game.frameRunning() return frameTicker:GetScript('OnUpdate') ~= nil end

function Game.after(seconds, fn) C_Timer.After(seconds, fn) end
function Game.ticker(seconds, fn) return C_Timer.NewTicker(seconds, fn) end
function Game.cancel(handle) if handle and handle.Cancel then handle:Cancel() end end

---------------------------------------------------------------------------------------------------- who and what
-- Forever's UnitName gives a first and a last name; the key is "First Last-Realm", as ArthasForever2 files it.
function Game.name()
    local first, last = call('UnitName', 'player')
    first = first or 'Unknown'
    if type(last) ~= 'string' or last == '' then
        local _, l2 = call('UnitFullName', 'player')
        last = l2
    end
    if type(last) == 'string' and last ~= '' and last ~= call('GetRealmName') then return first .. ' ' .. last end
    return first
end

-- OTHER-15: an empty answer is never a realm. The last one the game gave this session stands in, else the one saved
-- for this name, else the realm his saved characters (carried ones too) file this name under, else 'Forever'.
-- 11-28, his first session: the game gave no realm, nothing was saved yet, and everything was filed under
-- "Corwin Ashgrove-Forever" beside the carried "Corwin Ashgrove-CAMWOW US2 Realm 3 PvE": To do had him mail to himself.
Game.FALLBACK_REALM = 'Forever'
-- OTHER-11am (12-14, his vendor visit: each ask of who he is took ~0.2 ms on Grimsby, ~1000 times the realm-given ask,
-- 0.2 ms on every bag count, price and claim): his client gives no realm name, and for a character filed under the
-- fallback (Grimsby, Thumpwell, Farstride, Brightwell) every ask of who he is walked every module's saved characters again
-- for a realm that was never there. The saved file's answer for a name is looked for once a session (the file is read
-- at login and its fallback records folded in then, Saved.fixRealms); none found stands as none.
local savedRealms = {}
function Game.savedRealm(name)
    local db = FS.saved and FS.saved.db and FS.saved.db()
    local m = db and savedRealms[tostring(name)]
    if m and m.db == db then return m.realm or nil end
    local found
    for _, mod in pairs(type(db) == 'table' and type(db.modules) == 'table' and db.modules or {}) do
        for key in pairs(type(mod) == 'table' and type(mod.chars) == 'table' and mod.chars or {}) do
            local n, realm = tostring(key):match('^(.-)%-([^#|]+)$')
            if n == name and realm ~= '' and realm ~= Game.FALLBACK_REALM then
                found = found or {}
                found[realm] = (found[realm] or 0) + 1
            end
        end
    end
    local best, most
    for realm, n in pairs(found or {}) do
        if not most or n > most then best, most = realm, n end
    end
    if type(db) == 'table' and FS.saved.ready then savedRealms[tostring(name)] = {db = db, realm = best or false} end
    return best
end

function Game.realm()
    local r = call('GetRealmName')
    local first = call('UnitName', 'player')
    local core = FS.core and FS.core.section and FS.core.section.account
    if type(r) == 'string' and r ~= '' then
        Game.lastRealm = r
        Game.liveRealm = r                                         -- OTHER-11i: the game's own (Game.me may keep it)
        if core and type(first) == 'string' then
            core.realms = core.realms or {}
            core.realms[first] = r
        end
        return r
    end
    if Game.lastRealm then return Game.lastRealm end
    if core and core.realms and type(first) == 'string' and core.realms[first] then return core.realms[first] end
    local saved = Game.savedRealm(Game.name())
    if saved then Game.lastRealm = saved; return saved end
    return Game.FALLBACK_REALM
end

-- OTHER-11i (12-01: "fix it at all cost": every module's saved record, every claim and every ask of who he is asked the
-- game for his name and realm again, four or five calls and a write, hundreds of times a frame; a fifth of the field
-- walk's work): once the game has given his name and its own realm, the key stands while UnitName gives the same name.
-- OTHER-11am: with no realm from the game, the key the fallback gave (OTHER-15: the session's, the saved one, else
-- 'Forever') stands too once his saved file is read, while UnitName gives the same name and the game still gives no
-- realm; a realm the game gives later is taken at once, as before.
local meFirst, meLast, meKey, meRealm
local function realmNow() local r = call('GetRealmName'); return type(r) == 'string' and r or '' end
Game.gameRealm = realmNow                                   -- OTHER-11am: the game's own, '' on his client (the debug shows it)
function Game.me()
    local first, last = call('UnitName', 'player')
    if meKey and first == meFirst and last == meLast and (meRealm == nil or realmNow() == meRealm) then return meKey end
    local key = Game.name() .. '-' .. Game.realm()
    if type(first) ~= 'string' or first == '' or first == 'Unknown' then
        meKey = nil
    elseif Game.liveRealm and key:sub(-#Game.liveRealm - 1) == '-' .. Game.liveRealm then
        meFirst, meLast, meKey, meRealm = first, last, key, nil
    elseif realmNow() == '' and FS.saved and FS.saved.ready then
        meFirst, meLast, meKey, meRealm = first, last, key, ''
    else
        meKey = nil
    end
    return key
end

-- The side a character is on, as QuestieDB and the guide mark NPCs: 'A' or 'H'.
function Game.side()
    local f = call('UnitFactionGroup', 'player')
    return f == 'Horde' and 'H' or 'A'
end

-- The auction house a character sells at, as the app's prices are keyed: "US:CAMWOW US2 Realm 3 PvE:Alliance".
-- AH-71 (12-03, "all characters i have use the same auction house"): the realm Forever (Farstride, Thumpwell) sells at the
-- CAMWOW realm's house, its prices and scans one market with theirs.
Game.HOUSE_REALM = {Forever = 'CAMWOW US2 Realm 3 PvE'}
function Game.market()
    local realm = Game.realm()
    return (call('GetCurrentRegionName') or 'US') .. ':' .. (Game.HOUSE_REALM[realm] or realm) .. ':'
        .. (call('UnitFactionGroup', 'player') or 'Neutral')
end

-- The game's own item info (Q-ITEM-01: C_Item first, the global only as a fallback). Nothing while the client has not
-- loaded the item (Q-ITEM-02): ask with requestItem and listen for GET_ITEM_INFO_RECEIVED.
-- 11-29 (Idlewood's Incendicite Ore and most of his bags "waiting for gear module"): Forever's client says
-- "INVTYPE_NON_EQUIP_IGNORE" (ArthasForever2's live item reads; its probe: Linen Cloth) for what cannot be worn, where
-- the old clients said "": counted as no slot here, so nothing it names is taken for gear.
function Game.equipSlot(loc)
    if type(loc) ~= 'string' or loc == '' or loc:find('^INVTYPE_NON_EQUIP') then return '' end
    return loc
end
function Game.itemInfo(id)
    local f = find('C_Item.GetItemInfo') or find('GetItemInfo')
    if not f or id == nil then return nil end
    local name, link, quality, ilvl, req, _, _, stack, equipLoc, _, sellPrice, classId, subclassId, bind = f(id)
    if not name then return nil end
    equipLoc = Game.equipSlot(equipLoc)
    return {name = name, link = link, quality = quality, ilvl = ilvl, reqLevel = req, stack = stack, equipLoc = equipLoc,
            sellPrice = sellPrice, classId = classId, subclassId = subclassId, bind = bind}
end
function Game.requestItem(id) call('C_Item.RequestLoadItemDataByID', id) end
-- 11-30: whether the client holds the item already (C_Item.IsItemDataCachedByID); reading one it does not hold makes the
-- client load it. A client without the call: false (nothing is read that would load it).
function Game.itemCached(id) return call('C_Item.IsItemDataCachedByID', id) == true end
-- The game's build number (GetBuildInfo's second answer), '?' when it cannot say: what kept game answers are tied to.
function Game.build()
    local _, b = call('GetBuildInfo')
    return b and tostring(b) or '?'
end

-- A map spot (percent) in world yards: continent, north, west (Q-MAP-04: a Vector2D of 0-1 in, a continent id and a
-- world vector out; Q-MAP-05: x is north, y is west). Places are cached; the character's own position is not.
local worldCache, worldCount = {}, 0
function Game.toWorld(map, x, y, fresh)
    if not (map and x and y) then return nil end
    local k = map .. ':' .. x .. ':' .. y
    local c = not fresh and worldCache[k]
    if c then return c[1], c[2], c[3] end
    local f = find('C_Map.GetWorldPosFromMapPos')
    if not f then return nil end
    local vec = CreateVector2D and CreateVector2D(x / 100, y / 100) or {x = x / 100, y = y / 100}
    local cont, w = f(map, vec)
    if not w then return nil end
    local wx, wy = w.x, w.y
    if (not wx) and w.GetXY then wx, wy = w:GetXY() end
    if not fresh then
        if worldCount > 5000 then worldCache, worldCount = {}, 0 end
        worldCache[k] = {cont, wx, wy}
        worldCount = worldCount + 1
    end
    return cont, wx, wy
end

-- DATA-21 (11-30, Corwin Farstride on Zephras Isle, Forever's own start isle: Shortest Path has no box for it, so the app
-- could not place him and planned no journey): a map's box in world yards as Shortest Path's Zones.lua keeps one,
-- {continent, minX, minY, maxX, maxY}, read from the game at the map's two corners (0,0 and 100,100).
function Game.mapBounds(map)
    local c1, x1, y1 = Game.toWorld(map, 0, 0, true)
    local c2, x2, y2 = Game.toWorld(map, 100, 100, true)
    if not (c1 and x1 and y1 and x2 and y2) or c1 ~= c2 or x1 == x2 or y1 == y2 then return nil end
    return {c1, math.min(x1, x2), math.min(y1, y2), math.max(x1, x2), math.max(y1, y2)}
end

-- Where the character stands: {map, x, y (percent, as QuestieDB and the guide keep them), continent, wx, wy (yards),
-- zone, sub}; inside a dungeon only {instance = kind} (Q-MAP-01: no map position there); nothing when the game gives
-- none. Read once a frame at most (Q-MAP-03: five map calls); `fresh` (Travel, on a zone change or a step) reads again.
local posCache, posAt = nil, nil
-- DATA-23 (11-30 later: "Not planned: ValueError: no position for this character yet": Farstride on map 1463, a map of
-- Elwynn Forest's the game gives no world place for): the zone map above such a map (its first parent of the zone type)
local function zoneAbove(map)
    local m = map
    for _ = 1, 5 do
        local info = call('C_Map.GetMapInfo', m)
        if type(info) ~= 'table' then return nil end
        if m ~= map and info.mapType == 3 then return m end
        local up = tonumber(info.parentMapID)
        if not up or up == 0 or up == m then return nil end
        m = up
    end
    return nil
end
function Game.position(fresh)
    local now = GetTime()
    if posAt == now and not fresh then return posCache or nil end
    posAt = now
    local inInst, kind = call('IsInInstance')
    if inInst and kind and kind ~= 'none' then
        posCache = {instance = kind, zone = call('GetRealZoneText')}
        return posCache
    end
    local map = call('C_Map.GetBestMapForUnit', 'player')
    if not map then posCache = false return nil end
    local p = {map = map, zone = call('GetRealZoneText') or call('GetZoneText'), sub = call('GetSubZoneText')}
    local v = call('C_Map.GetPlayerMapPosition', map, 'player')
    if v then
        local x, y = v.x, v.y
        if (not x) and v.GetXY then x, y = v:GetXY() end
        if x then
            p.x, p.y = x * 100, y * 100
            p.continent, p.wx, p.wy = Game.toWorld(map, p.x, p.y, true)
        end
    end
    if not p.continent then                                                        -- DATA-23: his place on the zone
        local z = zoneAbove(map)
        local zv = z and call('C_Map.GetPlayerMapPosition', z, 'player')
        local zx, zy = zv and zv.x, zv and zv.y
        if zv and (not zx) and zv.GetXY then zx, zy = zv:GetXY() end
        if zx then
            p.zmap, p.zx, p.zy = z, zx * 100, zy * 100
            p.continent, p.wx, p.wy = Game.toWorld(z, p.zx, p.zy, true)
        end
    end
    posCache = p
    return p
end

-- The flight map's points while it is open: {{name, type}} (Q-EVT-13a: CURRENT where he stands, REACHABLE learned;
-- DISTANT is not learned on Forever).
function Game.taxiNodes()
    local n = call('NumTaxiNodes') or 0
    local out = {}
    for i = 1, n do out[#out + 1] = {name = call('TaxiNodeName', i), type = call('TaxiNodeGetType', i)} end
    return out
end

-- Another addon's public API, when it is there at a version we know (Shortest Path's ShortestPathForever.API, 2+).
function Game.addonApi(name, minVersion)
    local t = rawget(_G, name)
    local a = type(t) == 'table' and t.API or nil
    if type(a) == 'table' and (tonumber(a.version) or 0) >= (minVersion or 1) then return a end
    return nil
end
function Game.addonDB(name) local t = rawget(_G, name); return type(t) == 'table' and t or nil end

-- The game's own map pin (Q-MAP-08): set and super-tracked, or cleared. UiMapPoint looked up by name, else the plain
-- {uiMapID, position} table.
-- ROUTE-03d (12-02, "Travel to Kharanos": Shortest Path's leg to the Deeprun Tram came as a spot on the Eastern
-- Kingdoms map, the pin went there and the game showed his quest's way instead: "where is it? how do i get there?
-- there's no directions"): a continent's (or the world's) spot goes on the zone map at that point. The spot a pin
-- there is on: map, x, y (ROUTE-03e: what the game holds, so a pin of ours is known as ours)
function Game.pinSpot(map, x, y)
    local info = call('C_Map.GetMapInfo', map)
    local kind = type(info) == 'table' and tonumber(info.mapType) or nil
    if kind and kind <= 2 and Game.zoneSpot then
        local z = Game.zoneSpot(map, x, y)
        if z and z.map and z.map ~= map then return z.map, z.x, z.y end
    end
    return map, x, y
end
function Game.setWaypoint(map, x, y)
    map, x, y = Game.pinSpot(map, x, y)
    if call('C_Map.CanSetUserWaypointOnMap', map) == false then return false end
    local point = call('UiMapPoint.CreateFromCoordinates', map, x / 100, y / 100)
    if not point then point = {uiMapID = map, position = call('CreateVector2D', x / 100, y / 100)} end
    local set = find('C_Map.SetUserWaypoint')
    if not (set and pcall(set, point)) then return false end
    call('C_SuperTrack.SetSuperTrackedUserWaypoint', true)
    return true
end
function Game.clearWaypoint() call('C_Map.ClearUserWaypoint') end

-- Shortest Path Forever (ROUTE-01a/b): its API at version 2+, with its journeys on (its setting). Every call is
-- guarded; places go as the map id and 0-1 coordinates. Its Subscribe tells the bus 'Game.spfChanged', the frame after
-- its guidance changes, so nothing of ours has to look.
function Game.spf()
    local a = Game.addonApi('ShortestPathForever', 2)
    if not a then return nil end
    local db = rawget(_G, 'ShortestPathForeverDB')
    if type(db) == 'table' and db.journey == false then return nil end
    return a
end
function Game.spfCall(fn, ...)
    local a = Game.spf()
    local f = a and a[fn]
    if type(f) ~= 'function' then return nil, 'missing' end
    local ok, r1, r2 = pcall(f, ...)
    if not ok then return nil, 'error' end
    return r1, r2
end
local spfWatched
function Game.spfWatch()
    if spfWatched then return true end
    local a = Game.spf()
    if not (a and type(a.Subscribe) == 'function') then return false end
    spfWatched = pcall(a.Subscribe, function() FS.bus.publish('Game.spfChanged') end) or nil
    return spfWatched == true
end

-- Q-MAP-06: the capitals by uiMapID, and their side.
Game.CAPITALS = {[1453] = 'A', [1455] = 'A', [1457] = 'A', [1454] = 'H', [1456] = 'H', [1458] = 'H'}

-- Which way he faces: 0 north, a quarter turn left is west (Q-MAP-05); nothing inside an instance.
function Game.facing() return call('GetPlayerFacing') end

-- Resting (an inn or a city): what stands in for "in a town" until Travel answers it (squire/spec/director.md).
function Game.resting() return call('IsResting') and true or false end

function Game.version()                                      -- Q-SV-08: from the .toc
    return call('C_AddOns.GetAddOnMetadata', ADDON, 'Version') or call('GetAddOnMetadata', ADDON, 'Version') or '?'
end

function Game.isLoaded(addon)
    return (call('C_AddOns.IsAddOnLoaded', addon) or call('IsAddOnLoaded', addon)) and true or false
end

-- Q-SEC-22: in gamepad interface style the addon opens and closes no game window.
function Game.gamepad()
    local style = call('C_InputInterfaceStyle.GetCurrentStyle')
    local kinds = Enum and Enum.InputDeviceInterfaceType
    return style ~= nil and kinds ~= nil and kinds.Gamepad ~= nil and style == kinds.Gamepad
end
function Game.mayOpenWindows() return not Game.gamepad() end

function Game.reload()
    if FS.recorder then FS.recorder.note('action', 'reload') end
    local reload = find('C_UI.Reload') or find('ReloadUI')
    if reload then reload() end
end

-- OTHER-17 (11-29: "push all to her computer"): an addon turned off in the game's own AddOns list, from the next reload.
-- No character named: every character of his is "Corwin" (the game files them Corwin-Idlewood, ...), so a first name
-- would be the wrong one; with none the game turns it off for this character or all of them, both what is wanted. True
-- when the game took it.
function Game.disableAddon(addon)
    local f = find('C_AddOns.DisableAddOn') or find('DisableAddOn')
    if not f then return false end
    return (pcall(f, addon)) == true
end
-- The one window ForeverSquire shows before it starts: its words and a Reload button (a click, so the reload is his).
function Game.reloadPrompt(text)
    local UI = Game.ui
    if Game.promptFrame then Game.promptFrame:Show(); return Game.promptFrame end
    local f = UI.frame('ForeverSquireTakeOver')
    f:SetSize(380, 92)
    f:SetPoint('TOP', UI.root(), 'TOP', 0, -140)
    if f.SetFrameStrata then f:SetFrameStrata('DIALOG') end
    local bg = UI.texture(f)
    bg:SetAllPoints()
    bg:SetColorTexture(0.05, 0.07, 0.1, 0.95)
    local t = UI.text(f, 'normal', 360, 3)
    t:SetPoint('TOP', f, 'TOP', 0, -10)
    t:SetText(text)
    local b = UI.button(f)
    b:SetSize(120, 24)
    b:SetPoint('BOTTOM', f, 'BOTTOM', 0, 10)
    local face = UI.texture(b)
    face:SetAllPoints()
    face:SetColorTexture(0.16, 0.2, 0.26, 1)
    b.text = UI.text(b, 'normal')
    b.text:SetPoint('CENTER', b, 'CENTER', 0, 0)
    b.text:SetText('Reload')
    b:SetScript('OnClick', function() Game.reload() end)
    f.button = b
    Game.promptFrame = f
    return f
end

function Game.say(text)
    local chat = DEFAULT_CHAT_FRAME
    if chat and chat.AddMessage then chat:AddMessage('|cff6fc3cdForeverSquire:|r ' .. tostring(text)) end
end

function Game.slash(word, fn)
    local key = 'FOREVERSQUIRE_' .. word:upper()
    _G['SLASH_' .. key .. '1'] = '/' .. word
    SlashCmdList[key] = function(msg) fn(msg or '') end
end

function Game.savedVariable(name) return _G[name] end
function Game.setSavedVariable(name, value) _G[name] = value end

------------------------------------------------------------------------------------------------- secure buttons
-- The game lets an addon use an item or cast only from a button the player presses (Q-SEC-11, Q-SEC-12). The adapter
-- owns those buttons and what each does; a UI only places and dresses them.
-- QUEST-40e: macrotext2 and macrotext3 are a right and a middle click's own macro (the game's button suffixes); the one
-- 'type' serves every mouse button, so the held type (Q-SEC-15b) holds them all.
local KEYS = {'type', 'item', 'spell', 'macrotext', 'macrotext2', 'macrotext3', 'unit', 'target-bag', 'target-slot'}
local buttons = {}
Game.buttons = buttons

-- Q-SEC-15b: which half of a press acts, by the game's own ActionButtonUseKeyDown.
function Game.keyDown()
    local v = call('C_CVar.GetCVarBool', 'ActionButtonUseKeyDown')
    if v == nil then v = call('GetCVarBool', 'ActionButtonUseKeyDown') end
    return v ~= false
end

-- UI-61 (11-26: "the current key binding should do the 2nd todo if there is one before the 1st todo"): his key on the
-- To do button (the mouse not over it) presses the Quick row while one waits, for that press only; a mouse click does the
-- To do's own. Never in a fight: the aim cannot change then, so the key does the To do's own.
-- UI-61a (11-30: "1st todo button is taking priority over the bottom todo when i hit the keybind. won't put on the
-- wolfhide belt"; "smae thing here with mail on the 2nd todo button"): a press is the mouse's only when its down half came
-- with a mouse button held over the button and the pointer showing; the pointer only resting over it, or hidden there
-- while he steers, is his key. The release half goes as its down half went.
local function byMouse(rec, down)
    if down == false and rec.downAt and Game.now() - rec.downAt < 2 then return rec.downMouse == true end
    local b = rec.frame
    local over = type(b.IsMouseOver) == 'function' and b:IsMouseOver() == true
    local held = call('IsMouseButtonDown', 'LeftButton') == true or call('IsMouseButtonDown', 'RightButton') == true
        or call('IsMouseButtonDown', 'MiddleButton') == true
    local mouse = over and held and call('IsMouselooking') ~= true
    if down then rec.downAt, rec.downMouse = Game.now(), mouse end
    return mouse
end
local function quickFirst(rec, mouse)
    local q = rec.name == 'To do' and buttons.Quick
    if not (q and q.action) or mouse or q.action.keyless then return end          -- JOURNEY-19a: an errand away
    if not rec.borrowed then rec.borrowed, rec.own = true, rec.action end
    if rec.action ~= q.action then applyArm(rec.name, q.action) end
end
local function giveBack(rec)
    if not rec.borrowed then return end
    rec.borrowed = nil
    applyArm(rec.name, rec.own)
    rec.own = nil
end

-- OTHER-19a (12-16, "5x bad argument #1 to '?' (Usage: local result = C_Item.IsEquippableItem(itemInfo))" from the
-- Quick button aimed at bag 0 slot 11, the slot empty by then: the game's item button reads the slot's item and asks
-- about nothing): an item press still aimed at a bag slot (only a picked lockbox, that very box) checks the slot as it
-- acts; a slot no longer holding its item uses the item by its id (where it moved; nothing when it is gone), never what
-- the slot holds now. Out of a fight only (nothing may change in one, Q-SEC-13).
local function freshSlot(rec, b)
    local a = rec.action
    local want = a and a.type == 'item' and tonumber(a.itemId)
    local bag, slot
    if want and type(a.item) == 'string' then bag, slot = a.item:match('^(%d+)%s+(%d+)$') end
    if not bag then return end
    local now = Game.slotItem and Game.slotItem(tonumber(bag), tonumber(slot))
    if now and Game.itemId(now.item) == want then return end
    local to = 'item:' .. want
    if b:GetAttribute('item') ~= to then b:SetAttribute('item', to) end
    if FS.recorder then FS.recorder.note('action', 'slot moved', rec.name, a.item, to) end
end

local function preClick(rec, down)
    if Game.inCombat() then
        rec.acting = (down and true or false) == Game.keyDown()
        return
    end
    local mouse = byMouse(rec, down)
    rec.byKey = not mouse
    quickFirst(rec, mouse)
    local b = rec.frame
    local acting = (down and true or false) == Game.keyDown()
    if not acting and not down and (not rec.lastDown or Game.now() - rec.lastDown > 2) then acting = true end
    if down then rec.lastDown = Game.now() end
    if acting then
        if rec.heldType and b:GetAttribute('type') == nil then b:SetAttribute('type', rec.heldType) end
        rec.heldType = nil
        freshSlot(rec, b)                                                        -- OTHER-19a
    else
        local t = b:GetAttribute('type')
        if t ~= nil then
            rec.heldType = t
            b:SetAttribute('type', nil)
        end
    end
    rec.acting = acting
end

local function postClick(rec, mouse)
    if not rec.acting then giveBack(rec); return end
    rec.acting = false
    local action = rec.action
    local id = action and action.id
    local name = rec.mirrorOf or rec.name                                        -- UI-61b: the key's, as the button's
    if FS.recorder then FS.recorder.note('action', 'press', name, id, (rec.byKey or rec.mirrorOf) and 'key' or 'mouse') end
    FS.bus.publish('Game.pressed', id, name, mouse)
    FS.bus.publish('Game.flash', rec.borrowed and 'Quick' or name)                   -- UI-62a: the button that acted
    giveBack(rec)
end

function Game.button(name)
    local rec = buttons[name]
    if rec then return rec.frame end
    local full = 'ForeverSquire' .. name:gsub('%W', '') .. 'Button'
    local ok, b = pcall(CreateFrame, 'Button', full, UIParent, 'SecureActionButtonTemplate')
    if not ok or not b then b = CreateFrame('Button', full, UIParent) end          -- Q-SEC-11: a plain one as fallback
    b:RegisterForClicks('AnyUp', 'AnyDown')                                       -- Q-SEC-15: both halves
    rec = {frame = b, name = name}
    buttons[name] = rec
    b:SetScript('PreClick', function(_, _, down) preClick(rec, down) end)
    b:SetScript('PostClick', function(_, mouse) postClick(rec, mouse) end)
    return b
end

local TYPES = {item = true, spell = true, macro = true}

applyArm = function(name, action)
    local rec = buttons[name]
    local b = rec.frame
    local want = {}
    if action and action.type then
        want.type = action.type
        if action.type == 'item' then
            want.item = action.item
        elseif action.type == 'spell' then
            want.spell = action.spell
            want.unit = action.unit
            want['target-bag'] = action.bag
            want['target-slot'] = action.slot
        else
            want.macrotext = action.macrotext
            want.macrotext2 = action.macrotext2
            want.macrotext3 = action.macrotext3
        end
    end
    rec.heldType = nil                                                           -- Q-SEC-15c: a held type goes too
    for _, k in ipairs(KEYS) do
        if b:GetAttribute(k) ~= want[k] then b:SetAttribute(k, want[k]) end        -- Q-SEC-11: only when it changes
    end
    rec.action = action
    if FS.recorder then FS.recorder.note('action', 'arm', name, action and action.id, action and action.type) end
    if name ~= 'Key' and Game.mirrorKey then Game.mirrorKey() end                   -- UI-61b
end

-- An action: {id = what the press is reported with, type = 'item'|'spell'|'macro' or nil for the addon's own,
-- item, spell, unit, bag, slot, macrotext, macrotext2 (a right click's), macrotext3 (a middle click's)}. In a fight nothing may change (Q-SEC-13): the arm waits for the end.
function Game.arm(name, action)
    assert(action == nil or action.type == nil or TYPES[action.type], 'no such secure action: ' .. tostring(action and action.type))
    if not buttons[name] then Game.button(name) end
    if buttons[name].borrowed then buttons[name].own = action; return true end   -- UI-61: put on after the key's press
    if Game.inCombat() then
        pendingArms[name] = action or false
        FS.bus.publish('Game.armWaiting', name)
        return false
    end
    pendingArms[name] = nil
    applyArm(name, action)
    return true
end

function Game.disarm(name) return Game.arm(name, nil) end
-- Q-SEC-15d (12-04, Lenna's Level a friend button: "left click for smite works, but only works one time, follow up smites
-- don't work"): her press just before the fight held its type back on its other half (Q-SEC-15b), and in the fight
-- nothing may give it back (Q-SEC-13), so every press in that fight did nothing. As the fight begins (the last moment an
-- attribute may change, Q-SEC-14) every held type is given back; in a fight both halves act, as on every other button.
function Game.giveBackHeld()
    for _, rec in pairs(buttons) do
        if rec.heldType then
            if rec.frame:GetAttribute('type') == nil then rec.frame:SetAttribute('type', rec.heldType) end
            rec.heldType = nil
        end
    end
end
function Game.armed(name) local rec = buttons[name]; return rec and rec.action or nil end

-- UI-61b (11-30 later: "when the small todo button the 2nd one has an item then the keybind should ONLY press that
-- button. when i press it now both buttons act like they are pressed. and i have to press it many many times"): his To do
-- key clicks a hidden key button of its own (an override of whatever key he set for To do), armed with the Quick row's
-- action while one waits, else the To do's; the press is the Quick's or the To do's, and only that button shows it. The
-- To do button itself is then clicked by the mouse alone. In a fight the key does the To do's own (UI-61), set the moment
-- the fight begins; after it, the Quick's again.
local function keyRec()
    if buttons.Key then return buttons.Key end
    local b = Game.button('Key')
    if b.SetSize then b:SetSize(1, 1) end
    if b.SetAlpha then b:SetAlpha(0) end
    if b.EnableMouse then b:EnableMouse(false) end
    if b.SetPoint then b:SetPoint('TOPLEFT', UIParent, 'BOTTOMLEFT', -10, -10) end
    return buttons.Key
end
function Game.mirrorKey(todoOnly)
    local k = buttons.Key
    if not k or (Game.inCombat() and not todoOnly) then return end
    local q = buttons.Quick and buttons.Quick.action
    local name = (not todoOnly and q and not q.keyless) and 'Quick' or 'To do'     -- JOURNEY-19a: an errand away: the To do's
    local src = buttons[name]
    local action = src and (src.borrowed and src.own or src.action) or nil
    k.mirrorOf = name
    if k.action ~= action then applyArm('Key', action) end
end
function Game.keyForFight() Game.mirrorKey(true) end
local boundKeys
function Game.bindKey()
    if Game.inCombat() then return end
    local k = keyRec()
    local keys = {call('GetBindingKey', Game.TODO_BINDING)}
    local sig = table.concat(keys, ' ')
    if sig == boundKeys then Game.mirrorKey(); return end
    boundKeys = sig
    call('ClearOverrideBindings', k.frame)
    for _, key in ipairs(keys) do
        if type(key) == 'string' then call('SetOverrideBindingClick', k.frame, true, key, k.frame:GetName(), 'LeftButton') end
    end
    Game.mirrorKey()
    if FS.recorder then FS.recorder.note('action', 'key bound', sig) end
end

-- Q-SEC-19: a key binding clicks a named secure button (Bindings.xml: CLICK ForeverSquireTodoButton:LeftButton).
_G.BINDING_HEADER_FOREVERSQUIRE = 'ForeverSquire'
_G['BINDING_NAME_CLICK ForeverSquireTodoButton:LeftButton'] = 'To do'
_G['BINDING_NAME_CLICK ForeverSquireQuickButton:LeftButton'] = 'Quick'

-- 11-28, the switch: the keys ArthasForever2's big button had move to our To do, once, while ours has none (a key holds
-- one command, so the old one lets go of it). Never in a fight. Returns the keys moved.
Game.OLD_TODO_BINDING = 'CLICK ArthasForever2Button:LeftButton'
Game.TODO_BINDING = 'CLICK ForeverSquireTodoButton:LeftButton'
function Game.takeOldKeys()
    if Game.inCombat() or call('GetBindingKey', Game.TODO_BINDING) then return {} end
    local moved = {}
    for _, key in ipairs({call('GetBindingKey', Game.OLD_TODO_BINDING)}) do
        if type(key) == 'string' and call('SetBinding', key, Game.TODO_BINDING) then moved[#moved + 1] = key end
    end
    if #moved > 0 then
        local set = call('GetCurrentBindingSet')
        if set then call('SaveBindings', set) end
    end
    return moved
end

------------------------------------------------------------------------------------------------------- the UI kit
-- What a UI may build with ("The UI only shows", the blueprint): frames, text, textures, the tooltip and the secure
-- buttons this adapter owns. A UI calls these and the methods of what they return, nothing else of the game.
local UI = {}
Game.ui = UI
local FONTS = {title = 'GameFontNormalLarge', normal = 'GameFontNormal', small = 'GameFontHighlightSmall',
               grey = 'GameFontDisableSmall'}
local calm = {}

function UI.root() return UIParent end
function UI.frame(name, parent)
    local ok, f = pcall(CreateFrame, 'Frame', name, parent or UIParent, 'BackdropTemplate')
    if not ok or not f then f = CreateFrame('Frame', name, parent or UIParent) end
    return f
end
function UI.button(parent) return CreateFrame('Button', nil, parent or UIParent) end
-- 11-28 (his first session: the title under the menu, rows and labels past their window): text stays inside its
-- width. lines 1 cuts it short with "..." (its full words belong in a tooltip); more wrap to that many lines.
function UI.fit(t, width, lines)
    if not width then return t end
    t:SetWidth(width)
    lines = lines or 1
    if t.SetWordWrap then t:SetWordWrap(lines > 1) end
    if t.SetNonSpaceWrap then t:SetNonSpaceWrap(false) end
    if t.SetMaxLines then t:SetMaxLines(lines) end
    if t.SetJustifyH then t:SetJustifyH('LEFT') end
    return t
end
function UI.text(parent, font, width, lines)
    local t = parent:CreateFontString(nil, 'OVERLAY')
    local fo = _G[FONTS[font or 'normal'] or FONTS.normal]
    if fo then t:SetFontObject(fo) end
    return UI.fit(t, width, lines)
end
-- How tall a text is drawn at its width, at least `least` (a row grows for its wrapped lines).
function UI.textHeight(t, least)
    local h = t.GetStringHeight and t:GetStringHeight() or 0
    return math.max(least or 0, math.ceil(h or 0))
end
function UI.texture(parent, layer) return parent:CreateTexture(nil, layer or 'BACKGROUND') end
-- A text box that never takes the keys by itself (UI-44e): a click into it does. It has a field of its own to see,
-- and `hint` (UI-44e: "An item, a name or a place…") greyed inside it until he clicks in or types. Escape lets go of it.
function UI.editBox(parent, hint)
    local e = CreateFrame('EditBox', nil, parent or UIParent)
    e:SetAutoFocus(false)
    local fo = _G[FONTS.normal]
    if fo and e.SetFontObject then e:SetFontObject(fo) end
    if e.SetTextColor then e:SetTextColor(1, 1, 1, 1) end
    if e.SetTextInsets then e:SetTextInsets(6, 6, 0, 0) end
    if e.EnableMouse then e:EnableMouse(true) end
    local field = e:CreateTexture(nil, 'BACKGROUND')
    field:SetAllPoints()
    field:SetColorTexture(0.16, 0.2, 0.26, 1)
    e.field = field
    local edge = e:CreateTexture(nil, 'BORDER')
    edge:SetPoint('BOTTOMLEFT', e, 'BOTTOMLEFT', 0, 0)
    edge:SetPoint('BOTTOMRIGHT', e, 'BOTTOMRIGHT', 0, 0)
    edge:SetHeight(1)
    edge:SetColorTexture(0.44, 0.76, 0.8, 0.9)
    if hint then
        local h = e:CreateFontString(nil, 'ARTWORK')
        local g = _G[FONTS.grey]
        if g then h:SetFontObject(g) end
        h:SetPoint('LEFT', e, 'LEFT', 6, 0)
        h:SetText(hint)
        e.hint = h
    end
    e:SetScript('OnEditFocusGained', function(self) if self.hint then self.hint:Hide() end end)
    e:SetScript('OnEditFocusLost', function(self) UI.hintCheck(self) end)
    e:SetScript('OnEscapePressed', function(self) self:ClearFocus() end)
    return e
end
-- The hint shows only while the box is empty and not being typed in.
function UI.hintCheck(e)
    if not e.hint then return end
    local empty = (e:GetText() or '') == ''
    if empty and not (e.HasFocus and e:HasFocus()) then e.hint:Show() else e.hint:Hide() end
end

-- A window (Find, Settings, the boards): above the world's frames and the companion, and Escape closes it.
local function escapeCloses(f)
    local name = f.GetName and f:GetName()
    if not name or type(UISpecialFrames) ~= 'table' then return end
    for _, n in ipairs(UISpecialFrames) do if n == name then return end end
    table.insert(UISpecialFrames, name)
end
function UI.window(f)
    if f.SetFrameStrata then f:SetFrameStrata('HIGH') end
    if f.SetToplevel then f:SetToplevel(true) end
    escapeCloses(f)
    return f
end
-- A menu (the mode menu, the HUD menu): over everything of ours, with a field of its own; it closes on Escape and when
-- he clicks anywhere outside it but on `opener`, the button that toggles it (UI-44d).
local menus = {}
function UI.menu(f, opener)
    if f.SetFrameStrata then f:SetFrameStrata('DIALOG') end
    if f.SetToplevel then f:SetToplevel(true) end
    escapeCloses(f)
    menus[#menus + 1] = {frame = f, opener = opener}
    return f
end
-- UI-44d: a click outside a shown menu closes it (the click on the menu itself, or on its own button, is the menu's).
function UI.clickedAt()
    for _, m in ipairs(menus) do
        local f = m.frame
        if f:IsShown() and not (f.IsMouseOver and f:IsMouseOver())
            and not (m.opener and m.opener.IsMouseOver and m.opener:IsMouseOver()) then
            f:Hide()
        end
    end
end
FS.core:listen('GLOBAL_MOUSE_DOWN', function() UI.clickedAt() end)
function UI.secure(name) return Game.button(name) end
function UI.tooltip(owner, title, lines)
    local tt = GameTooltip
    if not tt then return end
    tt:SetOwner(owner, 'ANCHOR_RIGHT')
    tt:SetText(title or '', 1, 1, 1)
    for _, l in ipairs(lines or {}) do tt:AddLine(l, 0.85, 0.85, 0.85, true) end
    tt:Show()
end
function UI.hideTooltip() if GameTooltip then GameTooltip:Hide() end end
-- SELL-09a: a bag stack's own tooltip, then lines of ours under it; the item by id when the slot cannot be shown.
-- (Its own name: GameBags.lua's itemTooltip (owner, link, lines) loads after this file. 11-29, BugSack: the sale panel's
-- hover reached that one with a bag number for its lines.)
function UI.bagItemTooltip(owner, bag, slot, item, lines)
    local tt = GameTooltip
    if not tt then return end
    tt:SetOwner(owner, 'ANCHOR_RIGHT')
    local ok = bag and slot and type(tt.SetBagItem) == 'function' and pcall(tt.SetBagItem, tt, bag, slot)
    if not ok and item and type(tt.SetItemByID) == 'function' then ok = pcall(tt.SetItemByID, tt, tonumber(item)) end
    if not ok then tt:SetText(tostring(item or ''), 1, 1, 1) end
    for _, l in ipairs(lines or {}) do tt:AddLine(l, 0.85, 0.85, 0.85, true) end
    tt:Show()
end

-- Q-SEC-13: a frame holding secure buttons cannot move, resize, show or hide in a fight. What must change one waits
-- for the fight to end (or runs now), guarded as its module's own work.
function UI.whenCalm(m, fn)
    if Game.inCombat() then calm[#calm + 1] = {m, fn} else FS.guard(m, 'whenCalm', fn) end
end
local function runCalm()
    local list = calm
    calm = {}
    for _, e in ipairs(list) do FS.guard(e[1], 'whenCalm', e[2]) end
end
FS.core:listen('PLAYER_REGEN_ENABLED', runCalm)
