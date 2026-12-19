-- A fake WoW for ForeverSquire's tests: just enough of the game for what is built, steered through the `fake` table.
-- Every file but Game.lua is loaded with no WoW in reach (fake.restricted), so a module that touches the game fails.
fake = {
    time = 1000, ms = 0, epoch = 1795900000, combat = false,
    cvars = {ActionButtonUseKeyDown = true},
    first = 'Corwin', last = 'Sparkwright', realm = 'CAMWOW US2 Realm 3 PvE',
    loaded = {}, meta = {Version = '0.0.0'}, style = 0,
    chat = {}, reloads = 0, secureRuns = {}, forbidden = {},
    frames = {}, timers = {}, knownEvents = nil,           -- knownEvents nil: every event name is known
}

---------------------------------------------------------------------------------------------------------- frames
local Frame = {}
Frame.__index = Frame

function CreateFrame(kind, name, parent, template)
    local f = setmetatable({kind = kind, name = name, events = {}, scripts = {}, attrs = {},
                            secure = template ~= nil and template:find('Secure') ~= nil, clicks = {}, children = {},
                            shown = true, alpha = 1}, Frame)
    fake.frames[#fake.frames + 1] = f
    if name then _G[name] = f end
    if parent then f:SetParent(parent) end
    return f
end

-- Q-SEC-13: a secure frame, or one holding one, is locked in a fight: it cannot move, resize, show or hide.
local function protected(f)
    if f.secure then return true end
    for _, c in ipairs(f.children or {}) do if protected(c) then return true end end
    return false
end
local function locked(f, what)
    if fake.combat and protected(f) then error('ADDON_ACTION_BLOCKED: ' .. what .. ' on a locked frame in a fight') end
end
fake.protected = protected

function Frame:SetParent(p)
    locked(self, 'SetParent')
    if self.parent then
        for i, c in ipairs(self.parent.children) do if c == self then table.remove(self.parent.children, i) break end end
    end
    self.parent = p
    if p then p.children = p.children or {}; table.insert(p.children, self) end
end
function Frame:GetParent() return self.parent end
function Frame:SetPoint(...) locked(self, 'SetPoint'); self.point = {...} end
function Frame:GetPoint()
    local p = self.point or {}
    if type(p[2]) == 'table' then return p[1], p[2], p[3], p[4], p[5] end
    return p[1], nil, p[1], p[2], p[3]
end
function Frame:ClearAllPoints() locked(self, 'ClearAllPoints'); self.point = nil end
function Frame:SetAllPoints() self.allPoints = true end
function Frame:SetSize(w, h) locked(self, 'SetSize'); self.w, self.h = w, h end
function Frame:SetWidth(w) locked(self, 'SetWidth'); self.w = w end
function Frame:SetHeight(h) locked(self, 'SetHeight'); self.h = h end
function Frame:GetWidth() return self.w or 0 end
function Frame:GetHeight() return self.h or 0 end
function Frame:IsShown() return self.shown ~= false end
function Frame:SetAlpha(a) self.alpha = a end
function Frame:GetAlpha() return self.alpha end
function Frame:SetMovable(v) self.movable = v end
function Frame:EnableMouse(v) self.mouse = v end
function Frame:SetPassThroughButtons(...) self.passThrough = {...} end
function Frame:IsMouseOver() return self.mouseOver == true end            -- set .mouseOver in a test
function Frame:EnableMouseWheel(v) self.wheel = v end
function Frame:RegisterForDrag(...) self.drag = {...} end
function Frame:SetClampedToScreen(v) self.clamped = v end
function Frame:SetFrameStrata(s) self.strata = s end
function Frame:SetFrameLevel(l) self.level = l end
function Frame:StartMoving() locked(self, 'StartMoving'); self.moving = true end
function Frame:StopMovingOrSizing() locked(self, 'StopMovingOrSizing'); self.moving = false end
function Frame:SetText(t) self.text = t end
function Frame:GetText() return self.text end
-- edit boxes
function Frame:SetAutoFocus(v) self.autoFocus = v end
function Frame:SetFocus() self.focus = true end
function Frame:ClearFocus() self.focus = false end
function Frame:HasFocus() return self.focus == true end
function Frame:SetMaxLetters(n) self.maxLetters = n end
function Frame:SetTextInsets(...) end
function Frame:SetFontObject(f) self.font = f end
-- the player typing into an edit box
function fake.type(box, text)
    box.text = text
    if box.scripts.OnTextChanged then box.scripts.OnTextChanged(box, true) end
end
function fake.enterKey(box) if box.scripts.OnEnterPressed then box.scripts.OnEnterPressed(box) end end
-- the world: fake.maps[uiMap] = {continent, minX, minY, maxX, maxY} in yards (Shortest Path's Zones.lua, 11-28)
fake.maps = {[1429] = {0, -10254, -1935, -7940, 1535}, [1436] = {0, -11733, -483, -9400, 3017},
             [1453] = {0, -9154, -15, -7996, 1723}, [1432] = {0, -6327, -4752, -4488, -1994}}
function CreateVector2D(x, y) return {x = x, y = y, GetXY = function(self) return self.x, self.y end} end
function IsInInstance() return fake.instance ~= nil, fake.instance or 'none' end
function GetPlayerFacing() if fake.instance then return nil end return fake.facing or 0 end
function GetRealZoneText() return fake.zone or '' end
function GetSubZoneText() return fake.sub or '' end
-- where the player stands: fake.pos = {map, x, y (0..1)}
C_Map = {
    GetWorldPosFromMapPos = function(map, v)
        local b = fake.maps[map]
        if not b then return nil end
        return b[1], {x = b[4] - v.y * (b[4] - b[2]), y = b[5] - v.x * (b[5] - b[3])}
    end,
    GetBestMapForUnit = function(unit) return unit == 'player' and fake.pos and fake.pos.map or nil end,
    -- the user pin (Q-MAP-08): fake.pin = {map, x, y} (0..1) while set
    CanSetUserWaypointOnMap = function(map) return fake.maps[map] ~= nil end,
    SetUserWaypoint = function(point) fake.pin = {map = point.uiMapID, x = point.position.x, y = point.position.y} end,
    ClearUserWaypoint = function() fake.pin = nil end,
    GetPlayerMapPosition = function(map, unit)
        local up = fake.pos and fake.pos.above                     -- DATA-23: his place on the zone above a sub-map
        if up and up.map == map then return {GetXY = function() return up.x, up.y end} end
        if not fake.pos or fake.pos.map ~= map then return nil end
        return {GetXY = function() return fake.pos.x, fake.pos.y end}
    end,
    -- fake.mapInfo[uiMap] = {mapType, parentMapID} (3 a zone, 6 a micro map)
    GetMapInfo = function(map) return fake.mapInfo and fake.mapInfo[map] or nil end,
}

C_SuperTrack = {SetSuperTrackedUserWaypoint = function(on) fake.superTracked = on end}
UiMapPoint = {CreateFromCoordinates = function(map, x, y) return {uiMapID = map, position = CreateVector2D(x, y)} end}
-- the flight map while open: fake.taxi = {{name, type}}
function NumTaxiNodes() return fake.taxi and #fake.taxi or 0 end
function TaxiNodeName(i) return fake.taxi[i][1] end
function TaxiNodeGetType(i) return fake.taxi[i][2] end

-- Shortest Path Forever's public API (Core/API.lua there), as far as ForeverSquire uses it: fake.spf.calls records each
-- call; fake.spf.route is the journey it runs ({owner, map, x, y, title}); fake.spf.guided its arrow on or paused.
function fake.installSpf(opts)
    opts = opts or {}
    local S = {calls = {}, subs = {}, ended = {}, guided = false}
    fake.spf = S
    local function note(name, ...) S.calls[#S.calls + 1] = {name, ...} end
    local function notify() for _, f in ipairs(S.subs) do f({}) end end
    local API = {version = opts.version or 2, minor = 13}
    function API.Navigate(owner, map, x, y, title, kind)
        note('Navigate', owner, map, x, y, title, kind)
        if fake.combat or opts.refuse then return false end
        if S.route and S.route.owner ~= owner then S.ended[S.route.owner] = 'replaced' end
        S.route = {owner = owner, map = map, x = x, y = y, title = title}
        S.ended[owner] = nil
        S.guided = true
        notify()
        return true
    end
    function API.CurrentStop(owner)
        if S.route and S.route.owner == owner then return 1 end
        return nil, 'none'
    end
    function API.Cancel(owner)
        note('Cancel', owner)
        if not (S.route and S.route.owner == owner) then return false end
        S.route, S.guided = nil, false
        S.ended[owner] = 'cancelled'
        notify()
        return true
    end
    function API.Pause(owner)
        note('Pause', owner)
        if opts.noPause or fake.combat or not (S.route and S.route.owner == owner) or not S.guided then return false end
        S.guided = false
        return true
    end
    function API.Active() return S.guided end
    function API.Ended(owner) if S.ended[owner] then return S.ended[owner], 0 end return nil, 'none' end
    function API.Subscribe(f) S.subs[#S.subs + 1] = f; return function() end end
    -- he clears it himself, or another guide takes over
    function S.clear(reason)
        if S.route then S.ended[S.route.owner] = reason or 'cleared' end
        S.route, S.guided = nil, false
        notify()
    end
    function S.resume() S.guided = true end
    ShortestPathForever = {API = API}
    return S
end

-- Font strings and textures: drawn things, never locked.
local Region = {}
Region.__index = Region
local function region(parent, kind)
    local r = setmetatable({kind = kind, parent = parent, shown = true, color = {1, 1, 1}}, Region)
    parent.regions = parent.regions or {}
    table.insert(parent.regions, r)
    return r
end
function Frame:CreateFontString() return region(self, 'FontString') end
function Frame:CreateTexture() return region(self, 'Texture') end
function Region:SetFontObject(f) self.font = f end
function Region:SetFont(...) self.font = {...} end
function Region:SetText(t) self.text = t end
function Region:GetText() return self.text end
function Region:SetTextColor(r, g, b) self.color = {r, g, b} end
function Region:SetJustifyH(j) self.justify = j end
function Region:SetJustifyV(j) end
function Region:SetWordWrap(w) end
function Region:SetPoint(...) self.point = {...} end
function Region:ClearAllPoints() self.point = nil end
function Region:SetAllPoints() self.allPoints = true end
function Region:SetSize(w, h) self.w, self.h = w, h end
function Region:SetWidth(w) self.w = w end
function Region:SetHeight(h) self.h = h end
function Region:SetAlpha(a) self.alpha = a end
function Region:Show() self.shown = true end
function Region:Hide() self.shown = false end
function Region:IsShown() return self.shown end
function Region:SetColorTexture(...) self.colorTexture = {...} end
function Region:SetTexture(t) self.texture = t end
function Region:SetVertexColor(...) self.vertex = {...} end
function Region:SetTexCoord(...) end
function Region:SetRotation(r) self.rotation = r end

GameFontNormal, GameFontNormalLarge, GameFontHighlightSmall, GameFontDisableSmall = {}, {}, {}, {}

-- the game's tooltip: what was shown on it last
GameTooltip = {lines = {}}
function GameTooltip:SetOwner(o) self.owner = o; self.lines = {} end
function GameTooltip:SetText(t) self.title = t end
function GameTooltip:AddLine(t) table.insert(self.lines, t) end
function GameTooltip:Show() self.shown = true end
function GameTooltip:Hide() self.shown = false end

-- the player's own clicks and hovers on a plain button
function fake.click(f, mouse) if f.scripts.OnClick then f.scripts.OnClick(f, mouse or 'LeftButton', false) end end
function fake.enter(f) if f.scripts.OnEnter then f.scripts.OnEnter(f) end end
function fake.leave(f) if f.scripts.OnLeave then f.scripts.OnLeave(f) end end
function fake.dragStart(f) if f.scripts.OnDragStart then f.scripts.OnDragStart(f) end end
function fake.dragStop(f) if f.scripts.OnDragStop then f.scripts.OnDragStop(f) end end

function Frame:RegisterEvent(e)
    if fake.knownEvents and not fake.knownEvents[e] then error('Attempt to register unknown event "' .. e .. '"') end
    if e == 'COMBAT_LOG_EVENT_UNFILTERED' then fake.forbidden[#fake.forbidden + 1] = e end
    self.events[e] = true
end
-- a unit's event, for the units named only (the game's own filter)
function Frame:RegisterUnitEvent(e, ...)
    self:RegisterEvent(e)
    self.unitFilter = self.unitFilter or {}
    local units = {}
    for _, u in ipairs({...}) do units[u] = true end
    self.unitFilter[e] = units
end
function Frame:UnregisterEvent(e) self.events[e] = nil end
function Frame:IsEventRegistered(e) return self.events[e] == true end
function Frame:SetScript(n, fn) self.scripts[n] = fn end
function Frame:GetScript(n) return self.scripts[n] end
function Frame:SetAttribute(k, v)
    if self.secure and fake.combat then error('ADDON_ACTION_BLOCKED: SetAttribute in combat') end
    self.attrs[k] = v
end
function Frame:GetAttribute(k) return self.attrs[k] end
function Frame:RegisterForClicks(...) self.clicks = {...} end
function Frame:Show() locked(self, 'Show'); self.shown = true end
function Frame:Hide() locked(self, 'Hide'); self.shown = false end

UIParent = CreateFrame('Frame', 'UIParent')
UIParent.children = {}

-- One press of a named button: its down and up halves, each only if the button is registered for it. Forever's
-- secure template runs the action on every half that still carries a type (Q-SEC-15b).
function fake.press(name, phases, mouse)
    local f = _G[name]
    assert(f, 'no button ' .. tostring(name))
    for _, ph in ipairs(phases or {'down', 'up'}) do
        local down = ph == 'down'
        local registered = false
        for _, c in ipairs(f.clicks) do
            if (c == 'AnyDown' and down) or (c == 'AnyUp' and not down) then registered = true end
        end
        if registered then
            if f.scripts.PreClick then f.scripts.PreClick(f, mouse or 'LeftButton', down) end
            if f.secure and f.attrs.type ~= nil then
                fake.secureRuns[#fake.secureRuns + 1] = {type = f.attrs.type, item = f.attrs.item, spell = f.attrs.spell,
                                                         macrotext = f.attrs.macrotext, down = down}
            end
            if f.scripts.PostClick then f.scripts.PostClick(f, mouse or 'LeftButton', down) end
        end
    end
end

-- key bindings (UI-61b): fake.bindings[command] = {keys}; override bindings by key; fake.key(key) presses what it clicks
fake.bindings = {}
fake.overrides = {}
function GetBindingKey(command) return unpack(fake.bindings[command] or {}) end
function SetOverrideBindingClick(owner, _, key, button, mouse)
    if fake.combat then error('SetOverrideBindingClick in combat') end
    fake.overrides[key] = {owner = owner, button = button, mouse = mouse}
end
-- QUEST-40f: a key bound to a game command (fake.overrides[key].command); the game's own name for Interact with Target
function SetOverrideBinding(owner, _, key, command)
    if fake.combat then error('SetOverrideBinding in combat') end
    fake.overrides[key] = {owner = owner, command = command}
end
BINDING_NAME_INTERACTTARGET = 'Interact With Target'
function GetBindingAction(key) local o = fake.overrides[key]; return o and (o.command or o.button) or '' end
function ClearOverrideBindings(owner)
    for key, o in pairs(fake.overrides) do if o.owner == owner then fake.overrides[key] = nil end end
end
function fake.key(key)
    local o = fake.overrides[key]
    if o then return fake.press(o.button) end
    for command, keys in pairs(fake.bindings) do
        for _, k in ipairs(keys) do
            if k == key then return fake.press(command:match('^CLICK ([^:]+)')) end
        end
    end
end

function fake.onUpdateCount()
    local n = 0
    for _, f in ipairs(fake.frames) do if f.scripts.OnUpdate then n = n + 1 end end
    return n
end

---------------------------------------------------------------------------------------------------------- events
function fake.fire(event, ...)
    for _, f in ipairs(fake.frames) do
        local units = f.unitFilter and f.unitFilter[event]
        if f.events[event] and f.scripts.OnEvent and (not units or units[(...)]) then f.scripts.OnEvent(f, event, ...) end
    end
end

function fake.enterCombat()
    fake.fire('PLAYER_REGEN_DISABLED')            -- Q-SEC-14: before the lockdown starts
    fake.combat = true
end
function fake.leaveCombat()
    fake.combat = false
    fake.fire('PLAYER_REGEN_ENABLED')
end

---------------------------------------------------------------------------------------------------------- timers
C_Timer = {}
function C_Timer.After(sec, fn) fake.timers[#fake.timers + 1] = {at = fake.time + sec, fn = fn} end
function C_Timer.NewTicker(sec, fn)
    local h = {cancelled = false}
    function h:Cancel() self.cancelled = true end
    fake.timers[#fake.timers + 1] = {at = fake.time + sec, fn = fn, every = sec, handle = h}
    return h
end

function fake.runTimers()
    while true do
        table.sort(fake.timers, function(a, b) return a.at < b.at end)
        local t = fake.timers[1]
        if not t or t.at > fake.time then return end
        table.remove(fake.timers, 1)
        if not (t.handle and t.handle.cancelled) then
            if t.every then
                t.at = t.at + t.every
                fake.timers[#fake.timers + 1] = t
            end
            t.fn(t.handle)
        end
    end
end

function fake.liveTimers()
    local n = 0
    for _, t in ipairs(fake.timers) do if not (t.handle and t.handle.cancelled) then n = n + 1 end end
    return n
end

-- One game frame: timers and events run before OnUpdate (Q-EVT-05).
function fake.frame(dt)
    dt = dt or 1 / 60
    fake.time = fake.time + dt
    fake.runTimers()
    for _, f in ipairs(fake.frames) do
        local u = f.scripts.OnUpdate
        if u then u(f, dt) end
    end
end

function fake.advance(seconds, dt)
    dt = dt or 0.1
    for _ = 1, math.floor(seconds / dt + 0.5) do fake.frame(dt) end
end

------------------------------------------------------------------------------------------------------ the game API
function GetTime() return fake.time end
function debugprofilestop() return fake.ms end
function time() return fake.epoch + math.floor(fake.time - 1000) end
function InCombatLockdown() return fake.combat end
function UnitName(unit)
    if unit == 'player' then return fake.first, fake.last end
    local u = fake.units[unit]
    return u and u.name
end
function UnitFullName(unit) if unit == 'player' then return fake.first, fake.fullLast end end
function GetRealmName() return fake.realm end
function GetCurrentRegionName() return 'US' end
function IsResting() return fake.resting and true or false end
function UnitFactionGroup(unit) if unit == 'player' then return fake.faction or 'Alliance' end end
-- items the client has loaded: fake.items[id] = {name, link, quality, ilvl, req, type, subtype, stack, equipLoc, texture,
-- sellPrice, classId, subclassId}; fake.itemAsks records what was asked for
fake.items, fake.itemAsks = {}, {}
C_Item = {
    GetItemInfo = function(id) local i = fake.items[tonumber(id)]; if i then return unpack(i, 1, 13) end end,
    RequestLoadItemDataByID = function(id) fake.itemAsks[#fake.itemAsks + 1] = id end,
    IsItemDataCachedByID = function(id) return fake.items[tonumber(id)] ~= nil end,
}
C_AddOns = {
    GetAddOnMetadata = function(_, field) return fake.meta[field] end,
    IsAddOnLoaded = function(name) return fake.loaded[name] and true or false end,
    DisableAddOn = function(name, who) fake.disabled = fake.disabled or {}; fake.disabled[#fake.disabled + 1] = {name, who} end,
}
C_CVar = {GetCVarBool = function(name) return fake.cvars[name] end}
C_InputInterfaceStyle = {GetCurrentStyle = function() return fake.style end}
Enum = {InputDeviceInterfaceType = {KeyboardAndMouse = 0, Gamepad = 1}}
C_UI = {Reload = function() fake.reloads = fake.reloads + 1 end}
-- the game's answers to a quest share (its English texts)
ERR_QUEST_PUSH_ACCEPTED_S = '%s has accepted your quest.'
ERR_QUEST_PUSH_DECLINED_S = '%s has declined your quest.'
ERR_QUEST_PUSH_BUSY_S = '%s is busy.'
ERR_QUEST_PUSH_ONQUEST_S = '%s is already on that quest.'
ERR_QUEST_PUSH_ALREADY_DONE_S = '%s has completed that quest.'
ERR_QUEST_PUSH_INVALID_S = '%s is not eligible for that quest.'
ERR_QUEST_PUSH_LOG_FULL_S = "%s's quest log is full."
ERR_QUEST_PUSH_TOO_FAR_S = '%s is too far away to receive your quest.'
-- QUEST-13z: his client's words (12-03, his chat); the sharer's own is a stand-in (ours)
ERR_QUEST_PUSH_PREREQUISITE_TO_RECIPIENT_S = [[%s's attempt to share quest "%s" failed. You must complete all of the prerequisite quests first.]]
ERR_QUEST_PUSH_PREREQUISITE_S = '%s must complete all of the prerequisite quests first.'
ERR_QUEST_PUSH_SUCCESS_S = 'Sharing quest with %s...'
SlashCmdList = {}
DEFAULT_CHAT_FRAME = {AddMessage = function(_, text) fake.chat[#fake.chat + 1] = text end}

------------------------------------------------------------------------------------- the player, units and quests
-- fake.me: his own numbers; fake.units[unit] = {name, level, classification, player, friend, guid, dead, hp, hpMax}
fake.me = {level = 23, xp = 1000, xpMax = 29400, rested = nil, money = 48916, race = {'Gnome', 'Gnome', 7},
           class = {'Mage', 'MAGE', 8}, hp = 100, hpMax = 100, mp = 100, mpMax = 100, powerType = 0}
fake.units, fake.acts, fake.sounds = {}, {}, 0
local function act(...) fake.acts[#fake.acts + 1] = {...} end
function UnitLevel(u) if u == 'player' then return fake.me.level end local x = fake.units[u]; return x and x.level end
function UnitXP() return fake.me.xp end
function UnitXPMax() return fake.me.xpMax end
function GetXPExhaustion() return fake.me.rested end
function GetMoney() return fake.me.money end
function fake.earn(c) fake.me.money = fake.me.money + c; fake.fire('PLAYER_MONEY') end
function UnitRace() return unpack(fake.me.race) end
function UnitClass() return unpack(fake.me.class) end
function UnitExists(u) return u == 'player' or fake.units[u] ~= nil end
function UnitIsPlayer(u) return u == 'player' or (fake.units[u] and fake.units[u].player) or false end
function UnitCanAttack(_, u) local x = fake.units[u]; return x ~= nil and not x.friend and not x.player end
function UnitClassification(u) local x = fake.units[u]; return x and x.classification or 'normal' end
function UnitGUID(u) local x = fake.units[u]; return x and x.guid end
function UnitHealth(u) if u == 'player' then return fake.me.hp end local x = fake.units[u]; return x and x.hp end
function UnitHealthMax(u) if u == 'player' then return fake.me.hpMax end local x = fake.units[u]; return x and x.hpMax end
function UnitPowerType() return fake.me.powerType end
function UnitPower() return fake.me.mp end
function UnitPowerMax() return fake.me.mpMax end
function UnitIsDead(u) local x = fake.units[u]; return x and x.dead or false end
function UnitIsDeadOrGhost() return fake.me.dead or false end
function UnitIsGhost() return fake.me.ghost or false end
function UnitIsAFK() return fake.me.afk or false end
function IsInGroup() return fake.me.group or false end
function UnitOnTaxi() return false end
function IsShiftKeyDown() return fake.shift or false end
function PlaySound(id, channel) fake.sounds = fake.sounds + 1; fake.lastSound = {id, channel} end
SOUNDKIT = {ALARM_CLOCK_WARNING_3 = 12889}
COMBATLOG_XPGAIN_FIRSTPERSON = '%s dies, you gain %d experience.'

-- the quest log: fake.questLog = {{header = true, title}, {id, title, level, complete, failed, objs = {{type, text,
-- numRequired, numFulfilled, finished}}}}; fake.completed = {ids}
fake.questLog, fake.completed = {}, {}
local function logEntry(id) for _, e in ipairs(fake.questLog) do if e.id == id then return e end end end
C_QuestLog = {
    GetNumQuestLogEntries = function() return #fake.questLog end,
    GetInfo = function(i)
        local e = fake.questLog[i]
        return e and {title = e.title, isHeader = e.header or false, questID = e.id, level = e.level}
    end,
    IsComplete = function(id) local e = logEntry(id); return e and e.complete or false end,
    IsFailed = function(id) local e = logEntry(id); return e and e.failed or false end,
    GetQuestObjectives = function(id) local e = logEntry(id); return e and e.objs or {} end,
    GetAllCompletedQuestIDs = function() return fake.completed end,
    GetMaxNumQuestsCanAccept = function() return 20 end,
    GetTimeAllowed = function() return nil end,
    IsQuestFlaggedCompleted = function(id) for _, c in ipairs(fake.completed) do if c == id then return true end end return false end,
    -- fake.questPins[map] = {{questID, x, y}} (0-1), the game's own quest markers
    GetQuestsOnMap = function(map) return (fake.questPins or {})[map] or {} end,
}
-- fake.mouseHeld: a mouse button held now (a mouse click); fake.mouselook: he steers with the mouse
function IsMouseButtonDown(b) return fake.mouseHeld == true end
function IsMouselooking() return fake.mouselook == true end
function IsIndoors() return fake.indoors == true end
function GetQuestLogQuestText(i) local e = fake.questLog[i]; return e and e.text, e and e.goal end
function GetQuestLogTitle(i)
    local e = fake.questLog[i]
    if not e then return nil end
    return e.title, e.level, nil, e.header or false, nil, e.failed and -1 or (e.complete and 1 or nil), nil, e.id
end
function GetQuestLogSpecialItemInfo() return nil end
-- QUEST-25: fake.questTimers = {seconds left, ...}, fake.timerIndex = {log index of each}
function GetQuestTimers() if fake.questTimers then return unpack(fake.questTimers) end return end
function GetQuestIndexForTimer(i) return fake.timerIndex and fake.timerIndex[i] or nil end

-- the quest and talk windows: fake.gossip = {active = {{questID, title, isComplete}}, available = {...}}, fake.greeting =
-- {active = {titles}, available = {titles}}, fake.offered (GetQuestID), fake.completable, fake.choices = {{link}};
-- fake.talking = {QuestGiver = true, Gossip = true}, fake.windows = {quest, gossip}; what was done goes to fake.acts
fake.gossip, fake.greeting, fake.choices, fake.talking, fake.windows = {active = {}, available = {}},
    {active = {}, available = {}}, {}, {}, {}
C_GossipInfo = {
    GetActiveQuests = function() return fake.gossip.active end,
    GetAvailableQuests = function() return fake.gossip.available end,
    SelectActiveQuest = function(id) act('selectActive', id) end,
    SelectAvailableQuest = function(id) act('selectAvailable', id) end,
    CloseGossip = function() act('closeGossip'); fake.windows.gossip = false; return true end,
}
function GetNumActiveQuests() return #fake.greeting.active end
function GetActiveTitle(i) return fake.greeting.active[i] end
function GetNumAvailableQuests() return #fake.greeting.available end
function GetAvailableTitle(i) return fake.greeting.available[i] end
function SelectActiveQuest(i) act('greetingActive', i) end
function SelectAvailableQuest(i) act('greetingAvailable', i) end
function GetQuestID() return fake.offered end
function AcceptQuest() act('accept', fake.offered) end
function IsQuestCompletable() return fake.completable or false end
function CompleteQuest() act('complete', fake.offered) end
function GetNumQuestChoices() return #fake.choices end
function GetQuestItemLink(_, i) return fake.choices[i] and fake.choices[i].link end
function GetQuestReward(i) act('reward', i) end
function CloseQuest() act('closeQuest'); fake.windows.quest = false end
Enum.PlayerInteractionType = {Gossip = 3, QuestGiver = 4}
local KINDS = {[3] = 'Gossip', [4] = 'QuestGiver'}
C_PlayerInteractionManager = {
    IsInteractingWithNpcOfType = function(k) return fake.talking[KINDS[k]] == true end,
    ClearInteraction = function(k) fake.talking[KINDS[k]] = nil end,
}
QuestFrame = {IsShown = function() return fake.windows.quest == true end}
GossipFrame = {IsShown = function() return fake.windows.gossip == true end}
-- an NPC to talk to: its id is in its GUID, as the game's
function fake.npc(id, name)
    fake.units.npc = {name = name, level = 30, friend = true, guid = 'Creature-0-1-0-1-' .. id .. '-0000ABCD'}
end

---------------------------------------------------------------------------------------------- bags, gear, spells
-- fake.bags[bag] = {size, family, items = {[slot] = {id, count, link, bound}}}; fake.bank the same, read only while
-- open; fake.equip[slot] = {id, link, count}; fake.enchant = {main, off}; fake.book = {{name, sub, id}};
-- fake.skillLines = {{name, rank, max}}; fake.tooltips[spell id] = {lines}
fake.bags, fake.bank, fake.equip, fake.enchant, fake.book, fake.skillLines, fake.tooltips = {}, {}, {}, {}, {}, {}, {}
NUM_TOTAL_EQUIPPED_BAG_SLOTS = 5
Enum.BagIndex = {ReagentBag = 5, Bank = -1}
local function bagOf(b) return fake.bags[b] or fake.bank[b] end
C_Container = {
    GetContainerNumSlots = function(b) local c = bagOf(b); return c and c.size or 0 end,
    GetContainerNumFreeSlots = function(b) local c = bagOf(b); return 0, c and c.family or 0 end,
    GetContainerItemInfo = function(b, slot)
        local c = bagOf(b)
        local e = c and c.items and c.items[slot]
        return e and {itemID = e.id, stackCount = e.count or 1, hyperlink = e.link or ('item:' .. e.id), isBound = e.bound}
    end,
    GetContainerItemDurability = function() return nil end,
    ContainerIDToInventoryID = function(b) return 30 + b end,
}
function GetInventoryItemID(_, slot) local e = fake.equip[slot]; return e and e.id end
function GetInventoryItemLink(_, slot) local e = fake.equip[slot]; return e and (e.link or ('item:' .. e.id)) end
function GetInventoryItemDurability() return nil end
function GetInventoryItemCount(_, slot) local e = fake.equip[slot]; return e and e.count or 0 end
function GetNumBankSlots() return 6, false end
function GetBankSlotCost() return 0 end
function GetWeaponEnchantInfo() return fake.enchant.main or false, 0, 0, nil, fake.enchant.off or false, 0, 0, nil end
fake.known = {}
function IsPlayerSpell(id) return fake.known[id] == true end
function GetNumSpellTabs() return 1 end
function GetSpellTabInfo() return 'General', nil, 0, #fake.book end
function GetSpellBookItemName(i) local b = fake.book[i]; if b then return b[1], b[2] end end
function GetSpellBookItemInfo(i) local b = fake.book[i]; if b then return 'SPELL', b[3] end end
function GetNumSkillLines() return #fake.skillLines end
function GetSkillLineInfo(i) local l = fake.skillLines[i]; if l then return l[1], false, nil, l[2], nil, nil, l[3], l[4] end end
function GetProfessions() return end
C_TooltipInfo = {GetSpellByID = function(id)
    local t = fake.tooltips[id]
    if not t then return {lines = {{leftText = 'A spell'}}} end
    local lines = {}
    for _, l in ipairs(t) do lines[#lines + 1] = {leftText = l} end
    return {lines = lines}
end}
SPELL_REAGENTS = 'Reagents: %s'
-- a bag slot's own tooltip: fake.slotTips[item id] = {lines} (Q-ITEM-16a)
fake.slotTips = {}
C_TooltipInfo.GetBagItem = function(b, slot)
    local c = bagOf(b)
    local e = c and c.items[slot]
    local t = e and fake.slotTips[e.id]
    if not e then return nil end
    local lines = {{leftText = 'item ' .. e.id}}
    for _, l in ipairs(t or {'A thing'}) do lines[#lines + 1] = {leftText = l} end
    return {lines = lines}
end
ITEM_OPENABLE, LOCKED = '<Right Click to Open>', 'Locked'

----------------------------------------------------------------------------------------------------- the merchant
-- fake.merchant = {{id, name, price, lot, available, maxStack, currency}}; fake.repair = {cost, can}; buys and sales go
-- to fake.acts; a sale takes the stack out of the bags
fake.merchant, fake.repair = {}, nil
MerchantFrame = {IsShown = function() return fake.windows.merchant == true end}
function GetMerchantNumItems() return #fake.merchant end
C_MerchantFrame = {
    GetItemInfo = function(i)
        local m = fake.merchant[i]
        return m and {name = m.name, price = m.price, stackCount = m.lot or 1, numAvailable = m.available or -1}
    end,
    SellAllJunkItems = function()
        act('sellAllJunk')
        for _, c in pairs(fake.bags) do
            for slot, e in pairs(c.items or {}) do if fake.items[e.id] and fake.items[e.id][3] == 0 then c.items[slot] = nil end end
        end
    end,
}
function GetMerchantItemLink(i) local m = fake.merchant[i]; return m and ('item:' .. m.id) end
function GetMerchantItemMaxStack(i) local m = fake.merchant[i]; return m and m.maxStack or 20 end
function GetMerchantItemCostInfo(i) local m = fake.merchant[i]; return m and m.currency and 1 or 0 end
function BuyMerchantItem(i, qty) act('buy', fake.merchant[i].id, qty) end
-- a use: with the bank open the stack crosses to the first free slot on the other side (Q-BANK-05); with a vendor up
-- it is sold
local function freeSlot(side)
    local ids = {}
    for b in pairs(side) do ids[#ids + 1] = b end
    table.sort(ids)
    for _, b in ipairs(ids) do
        local c = side[b]
        if (c.family or 0) == 0 then for slot = 1, c.size do if not c.items[slot] then return c, slot end end end
    end
end
C_Container.UseContainerItem = function(b, slot)
    act('use', b, slot)
    local c = bagOf(b)
    local e = c and c.items and c.items[slot]
    if not e then return end
    if fake.windows.bank then
        local other = fake.bags[b] and fake.bank or fake.bags
        local tc, ts = freeSlot(other)
        if tc then tc.items[ts] = e; c.items[slot] = nil end
    else
        c.items[slot] = nil
    end
end
-- the cursor: a split or a pick holds part or all of a stack; a pick on a slot lays it there (merging the same item)
fake.cursor = nil
function GetCursorInfo() if fake.cursor then return 'item', fake.cursor.e.id end end
function ClearCursor() fake.cursor = nil end
C_Container.SplitContainerItem = function(b, slot, n)
    local c = bagOf(b)
    local e = c and c.items[slot]
    if e and n < (e.count or 1) then fake.cursor = {b = b, slot = slot, e = e, n = n} end
end
C_Container.PickupContainerItem = function(b, slot)
    local c = bagOf(b)
    if not c then return end
    local here = c.items[slot]
    if not fake.cursor then
        if here then fake.cursor = {b = b, slot = slot, e = here, n = here.count or 1} end
        return
    end
    local cur = fake.cursor
    if here and here.id ~= cur.e.id then return end
    act('lay', cur.e.id, cur.n, b, slot)
    if here then here.count = (here.count or 1) + cur.n else c.items[slot] = {id = cur.e.id, count = cur.n} end
    local src = bagOf(cur.b)
    cur.e.count = (cur.e.count or 1) - cur.n
    if cur.e.count <= 0 then src.items[cur.slot] = nil end
    fake.cursor = nil
end
BankFrame = {IsShown = function() return fake.windows.bank == true end}
function CanMerchantRepair() return fake.repair ~= nil end
function GetRepairAllCost() if fake.repair then return fake.repair.cost, fake.repair.can end return 0, false end
function RepairAllItems(guild) act('repair', guild) end
ERR_VENDOR_DOESNT_BUY = "The merchant doesn't want that item."

------------------------------------------------------------------------------------------------------------ loot
-- fake.loot = {{id, name, count, quality, quest, kind}} while a loot window is up; a LootSlot takes it into the first
-- free bag slot (or onto a stack); a destroy empties the cursor's slot
fake.loot = {}
function GetNumLootItems() return #fake.loot end
function GetLootSlotType(i) local l = fake.loot[i]; return l and (l.kind or 1) end
function GetLootSlotInfo(i) local l = fake.loot[i]; if l then return nil, l.name, l.count or 1, nil, l.quality or 1, false, l.quest end end
function GetLootSlotLink(i) local l = fake.loot[i]; return l and ('item:' .. l.id) end
function LootSlot(i)
    act('loot', i)
    local l = fake.loot[i]
    if not l then return end
    for _, c in pairs(fake.bags) do
        if (c.family or 0) == 0 then
            for slot = 1, c.size do
                if not c.items[slot] then c.items[slot] = {id = l.id, count = l.count or 1}; table.remove(fake.loot, i); return end
            end
        end
    end
end
function CloseLoot() act('closeLoot') end
function DeleteCursorItem()
    local cur = fake.cursor
    if not cur then return end
    act('destroy', cur.e.id)
    bagOf(cur.b).items[cur.slot] = nil
    fake.cursor = nil
end
ERR_INV_FULL = 'Inventory is full.'
-- currencies and factions: fake.currencies = {{name, quantity}}, fake.factions = {{name, standing, value}}
fake.currencies, fake.factions = {}, {}
C_CurrencyInfo = {
    GetCurrencyListSize = function() return #fake.currencies end,
    GetCurrencyListInfo = function(i) local c = fake.currencies[i]; return c and {name = c[1], quantity = c[2]} end,
}
function GetNumFactions() return #fake.factions end
function GetFactionInfo(i) local f = fake.factions[i]; if f then return f[1], nil, f[2], nil, nil, f[3] end end
-- fake.factionsById = {[id] = {name, standing, value}}: a faction the game answers for by its id (none: nothing)
fake.factionsById = {}
function GetFactionInfoByID(id) local f = fake.factionsById[id]; if f then return f[1], nil, f[2], nil, nil, f[3] end end

--------------------------------------------------------------------------------------------------------- the mail
-- fake.inbox = {{sender, subject, money, cod, daysLeft, items = {{id, count}}, invoice = {kind, item, player, bid, buyout,
-- deposit, cut, count}, stuck}}; taking a mail moves its items into the bags and its money to his purse
fake.inbox = {}
MailFrame = {IsShown = function() return fake.windows.mail == true end, HookScript = function(self, what, fn) self.hooks = self.hooks or {}; self.hooks[what] = fn end}
function GetInboxNumItems() return #fake.inbox, #fake.inbox end
-- its days left run down with the clock, as the game's do (from the test's own figure, or 30, at first sight)
local function daysLeftOf(m)
    if m._seenAt == nil or m.daysLeft ~= m._setDays then m._seenAt, m._setDays = fake.time, m.daysLeft end
    return (m.daysLeft or 30) - (fake.time - m._seenAt) / 86400
end
function GetInboxHeaderInfo(i)
    local m = fake.inbox[i]
    if m then return nil, nil, m.sender, m.subject, m.money or 0, m.cod or 0, daysLeftOf(m), #(m.items or {}) end
end
function GetInboxItem(i, a) local m = fake.inbox[i]; local it = m and m.items and m.items[a]; if it then return 'n', it.id, nil, it.count or 1 end end
function GetInboxInvoiceInfo(i)
    local v = fake.inbox[i] and fake.inbox[i].invoice
    if v then return v.kind, v.item, v.player, v.bid or 0, v.buyout or 0, v.deposit or 0, v.cut or 0, nil, nil, nil, v.count end
end
function GetInboxText(i) act('read', i) end
function CheckInbox() end
fake.sendSlots = {}
function ClickSendMailItemButton(i)
    local cur = fake.cursor
    if not cur then return end
    fake.sendSlots[i] = {id = cur.e.id, count = cur.n, b = cur.b, slot = cur.slot}
    fake.cursor = nil
end
function ClearSendMail() fake.sendSlots = {} end
function SetSendMailCOD(v) fake.cod = v end
function SetSendMailMoney(v) fake.sendMoney = v end
function SendMail(to, subject)
    local items = {}
    for _, a in pairs(fake.sendSlots) do items[#items + 1] = a.id .. 'x' .. a.count; bagOf(a.b).items[a.slot] = nil end
    table.sort(items)
    if fake.sendMoney then
        act('sendMail', to, table.concat(items, ','), fake.sendMoney)
        fake.me.money = fake.me.money - fake.sendMoney
    else
        act('sendMail', to, table.concat(items, ','))
    end
    fake.sendSlots, fake.sendMoney = {}, nil
end
-- BAG-31b: a stack with no free slot in the backpack stays in the letter, and the game says "Inventory is full."
local function lay(it)
    local c = fake.bags[0]
    for slot = 1, c.size do if not c.items[slot] then c.items[slot] = {id = it.id, count = it.count}; return true end end
    return false
end
local function invFull() fake.fire('UI_ERROR_MESSAGE', 3, ERR_INV_FULL) end
function AutoLootMailItem(i)
    act('takeMail', i)
    local m = fake.inbox[i]
    if not m or m.stuck then return end
    -- `slow`: as the server gives a letter of many stacks, one stack a take (11-29: Idlewood's letters left half taken)
    if m.slow and #(m.items or {}) > 1 then
        fake.me.money = fake.me.money + (m.money or 0)
        m.money = 0
        if not lay(m.items[1]) then invFull(); return end
        table.remove(m.items, 1)
        return
    end
    fake.me.money = fake.me.money + (m.money or 0)
    m.money = 0
    while m.items and #m.items > 0 do
        if not lay(m.items[1]) then invFull(); return end
        table.remove(m.items, 1)
    end
    table.remove(fake.inbox, i)
end
function TakeInboxMoney(i)
    act('takeMoney', i)
    local m = fake.inbox[i]
    if not m then return end
    fake.me.money = fake.me.money + (m.money or 0)
    m.money = 0
    if #(m.items or {}) == 0 then table.remove(fake.inbox, i) end
end

---------------------------------------------------------------------------------------------------- loading files
local SAFE = {'assert', 'error', 'ipairs', 'next', 'pairs', 'pcall', 'select', 'tonumber', 'tostring', 'type', 'unpack',
              'xpcall', 'setmetatable', 'getmetatable', 'rawget', 'rawset', 'rawequal', 'string', 'table', 'math',
              'coroutine', 'loadstring'}

function fake.restricted(file)
    local env = {}
    for _, k in ipairs(SAFE) do env[k] = _G[k] end
    return setmetatable(env, {
        __index = function(_, k) error(file .. ' reached for the global ' .. tostring(k) .. ': only Game.lua touches the game', 2) end,
        __newindex = function(_, k) error(file .. ' set the global ' .. tostring(k), 2) end,
    })
end

local function run(f, kind, file)
    if kind == 'restricted' then setfenv(f, fake.restricted(file)) end
    f('ForeverSquire', NS)
end

function fake.load(path, kind, file) run(assert(loadfile(path)), kind, file) end
function fake.loadString(src, kind, file) run(assert(loadstring(src, file)), kind, file) end

----------------------------------------------------------------------------------------------- the saved file
-- A value as the game writes it into a saved file, so a test can "reload" into a new runtime.
function fake.serialize(v)
    local t = type(v)
    if t == 'string' then return string.format('%q', v) end
    if t == 'number' or t == 'boolean' then return tostring(v) end
    if t ~= 'table' then return 'nil' end
    local parts = {}
    for k, x in pairs(v) do
        local key = type(k) == 'string' and string.format('[%q]', k) or ('[' .. tostring(k) .. ']')
        parts[#parts + 1] = key .. '=' .. fake.serialize(x)
    end
    table.sort(parts)
    return '{' .. table.concat(parts, ',') .. '}'
end
