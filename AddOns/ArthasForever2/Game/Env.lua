-- Env: the game side. Only Game/ files call the client; a missing function returns nil and never
-- raises out of an event handler.
local ADDON, NS = ...
local G = {}
NS.Game = G

NS.VERSION = '2.0.0'
do
    local get = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
    if get then
        local ok, v = pcall(get, ADDON, 'Version')
        if ok and type(v) == 'string' and v ~= '' then NS.VERSION = v end
    end
end

-- OTHER-14l (11-24: "disabled shortest path and it still forced me to disable arthasforever addon"; her taint log named
-- no call of ours): the addon's own calls that change the game (not its reads), the newest kept with when, so a block can
-- say what of ours ran in the seconds before it (Game/Debug.lua).
G.TRAIL_KEEP = 60           -- calls kept (ours)
G.TRAIL_SECONDS = 30        -- those this many seconds before a block are saved with it (ours)
G.ACT_WORDS = {Set = true, Clear = true, Remove = true, Add = true, Select = true, Push = true, Close = true, Open = true,
    Show = true, Hide = true, Toggle = true, Take = true, Use = true, Pickup = true, Delete = true, Sort = true,
    Accept = true, Complete = true, Confirm = true, Interact = true, Cast = true, Equip = true, Buy = true, Sell = true,
    Repair = true, Send = true, Place = true, Split = true, Decline = true, Abandon = true, Expand = true, Collapse = true,
    Loot = true, Roll = true, Start = true, Stop = true, Cancel = true, Reset = true, Enable = true,
    Disable = true, Post = true, Learn = true, Train = true, Replicate = true, Route = true}
G.ACT_NAMES = {QuestLogPushQuest = true, GetQuestReward = true, CheckInbox = true, DoTradeSkill = true,
    BuyTrainerService = true, AutoLootMailItem = true}
G.trail = {n = 0}
local acts = {}
function G.acts(path)
    local a = acts[path]
    if a == nil then
        local last = path:match('([^%.]+)$') or path
        local word = last:match('^%u%l*')
        a = G.ACT_NAMES[last] == true or (word ~= nil and G.ACT_WORDS[word] == true)
        acts[path] = a
    end
    return a
end
function G.trace(what, d)
    local t = G.trail
    t.n = t.n % G.TRAIL_KEEP + 1
    t[t.n] = {at = G.clock(), what = tostring(what), d = d ~= nil and tostring(d):sub(1, 60) or nil}
end
-- The calls of the last `seconds`, oldest first: {{ago, what, d}, ...}.
function G.trailSince(seconds)
    local t, now, out = G.trail, G.clock(), {}
    for i = 1, G.TRAIL_KEEP do
        local e = t[(t.n + i - 1) % G.TRAIL_KEEP + 1]
        if e and now - e.at <= seconds then
            out[#out + 1] = {ago = math.floor((now - e.at) * 10 + 0.5) / 10, what = e.what, d = e.d}
        end
    end
    return out
end

-- Call a client function by name ("C_Container.GetContainerNumSlots"), nil when it is missing or fails.
-- OTHER-14 (11-27, his stutter reports: 650 MB of Lua data a minute, the collector's pauses the stutters): no garbage a
-- call: a path's parts are split once, and the answers pass straight through (no table).
local parts = {}
local function partsOf(path)
    local p = parts[path]
    if p == nil then
        p = {}
        for part in path:gmatch('[^%.]+') do p[#p + 1] = part end
        if #p == 1 then p = false end                                   -- a plain global
        parts[path] = p
    end
    return p
end
-- Q-OTHER-24 (11-24: GetXPExhaustion's nil, when not rested, came back as no value at all and tonumber() raised: the
-- quest route stopped weighing): a nil answer is one nil value
local function answer(ok, ...)
    if not ok then return nil end
    if select('#', ...) == 0 then return nil end
    return ...
end
function G.call(path, ...)
    local f
    local p = partsOf(path)
    if p then
        f = _G
        for i = 1, #p do
            if type(f) ~= 'table' then return nil end
            f = f[p[i]]
        end
    else
        f = _G[path]
    end
    if type(f) ~= 'function' then return nil end
    if acts[path] ~= false and G.acts(path) then G.trace(path, (...)) end              -- OTHER-14l
    return answer(pcall(f, ...))
end

function G.now() return G.call('GetServerTime') or time() end

-- OTHER-14f (11-22, his partner's addon switched off by the game's "blocked from an action" box, her interface in gamepad
-- style): in gamepad style, a game window opened or closed by the addon's own code (the bags, the loot window, a game
-- box) has Forever's gamepad bar swap its bindings in the addon's name, and the game blocks the interact-target call
-- that follows (SetPreferredGamepadInteractTarget, Blizzard_GamepadActionBars) and offers to switch the addon off. In
-- gamepad style the addon opens and closes no game window: he does.
function G.gamepadUI()
    local style = G.call('C_InputInterfaceStyle.GetCurrentStyle')
    local E = rawget(_G, 'Enum')
    local pad = type(E) == 'table' and type(E.InputDeviceInterfaceType) == 'table' and E.InputDeviceInterfaceType.Gamepad
    return style ~= nil and pad ~= nil and style == pad
end
function G.clock() return G.call('GetTime') or 0 end

-- UI-45 (11-17: "when i am flying from flight path to flight path can you turn it like 'off' or on a standby ... i pass
-- too many towns and its constantly sending messages and recalculating"): on a flight path the addon waits.
function G.flying() return G.call('UnitOnTaxi', 'player') and true or false end

-- DATA-08b: his clock's offset from UTC (summer time included), so "the day" a camp's bank or mailbox was
-- seen is his day (Core/Know.lua).
function G.dayOffset(t)
    local ok, off = pcall(function()
        t = t or time()
        local u = date('!*t', t)
        u.isdst = date('*t', t).isdst
        return t - time(u)
    end)
    return ok and type(off) == 'number' and off or 0
end
if NS.Know then NS.Know.dayOffset = G.dayOffset() end

-- Events: one frame, many handlers; a handler's error is reported once, never raised.
G.frame = CreateFrame('Frame')
G.handlers = {}
local reported = {}
-- An event this client does not know raises in RegisterEvent (Q-EVT-01): it is left out alone, and
-- everything after it is still wired (LEARNED_SPELL_IN_TAB is missing on Forever, Q-UNSURE-04).
G.unknownEvents = {}
function G.on(event, fn)
    local list = G.handlers[event]
    if not list then
        local ok = pcall(G.frame.RegisterEvent, G.frame, event)
        if not ok then G.unknownEvents[event] = true; return false end
        list = {}
        G.handlers[event] = list
    end
    list[#list + 1] = fn
    return true
end
-- OTHER-14o: the game's last events (those the addon hears), with when: a ring of names and times, no table an event
G.RECENT_KEEP = 24
G.recent = {n = 0, what = {}, at = {}}
local getTime = rawget(_G, 'GetTime')
function G.recentSince(seconds)
    local rc, now, out = G.recent, (getTime and getTime()) or 0, {}
    for i = 1, G.RECENT_KEEP do
        local j = (rc.n + i - 1) % G.RECENT_KEEP + 1
        local at, what = rc.at[j], rc.what[j]
        if at and now - at <= seconds then
            local last = out[#out]
            if last and last.what == what then last.n = last.n + 1
            else out[#out + 1] = {what = what, ago = math.floor((now - at) * 10 + 0.5) / 10, n = 1} end
        end
    end
    return out
end
G.frame:SetScript('OnEvent', function(_, event, ...)
    local rc = G.recent
    rc.n = rc.n % G.RECENT_KEEP + 1
    rc.what[rc.n], rc.at[rc.n] = event, (getTime and getTime()) or 0
    for _, fn in ipairs(G.handlers[event] or {}) do
        local ok, err = pcall(fn, event, ...)
        if not ok and not reported[tostring(err)] then
            reported[tostring(err)] = true
            G.say('error in ' .. event .. ': ' .. tostring(err))
        end
    end
end)

-- OTHER-14n (11-25: "attempt to compare local 'start' (a secret number value ...)"): whether the game keeps a value secret.
function G.secret(...)
    for i = 1, select('#', ...) do if G.call('issecretvalue', (select(i, ...))) == true then return true end end
    return false
end
function G.say(text) print('|cff33ff99Arthas Forever|r ' .. tostring(text)) end

-- Forever names are first plus last: UnitName's second answer is the last name (Q-UNSURE-15).
function G.name()
    local first, last = G.call('UnitName', 'player')
    first = first or 'Unknown'
    if type(last) ~= 'string' or last == '' then
        local _, l2 = G.call('UnitFullName', 'player')
        last = l2
    end
    if type(last) == 'string' and last ~= '' and last ~= G.call('GetRealmName') then return first .. ' ' .. last end
    return first
end
-- OTHER-15 (11-20: Sparkwright was on the Settings page twice and asked to "Pick your spec" though Frost was picked: after
-- a /reload the game gave an empty realm name for the whole session, and everything was filed under "Corwin
-- Sparkwright-"): an empty answer is never a realm. The last one the game gave this session stands in, else the realm
-- his own saved facts give this name, else 'Forever'.
function G.realm()
    local r = G.call('GetRealmName')
    if type(r) == 'string' and r ~= '' then
        G.lastRealm = r
        return r
    end
    if G.lastRealm then return G.lastRealm end
    local first = G.call('UnitName', 'player')
    local ids = NS.store and NS.store.db and NS.store.db.facts and NS.store.db.facts.identity
    if type(ids) == 'table' and type(first) == 'string' then
        for key in pairs(ids) do
            local name, realm = tostring(key):match('^(.-)%-(.+)$')
            if name and realm and (name == first or name:find('^' .. first .. ' ')) then
                G.lastRealm = realm
                return realm
            end
        end
    end
    return 'Forever'
end

-- OTHER-15: facts filed under an empty realm ("Corwin Sparkwright-") are forgotten when the same name has a realm.
function G.dropBlankRealm(store)
    local facts = store and store.db and store.db.facts
    if type(facts) ~= 'table' then return 0 end
    local named = {}
    for key in pairs(facts.identity or {}) do
        local name, realm = tostring(key):match('^(.-)%-(.*)$')
        if name and realm ~= '' then named[name] = true end
    end
    local drop = {}
    for kind, list in pairs(facts) do
        if type(list) == 'table' then
            for key in pairs(list) do
                local name = type(key) == 'string' and key:match('^(.+)%-$')
                if name and named[name] then drop[#drop + 1] = {kind, key} end
            end
        end
    end
    for _, d in ipairs(drop) do store:forget(d[1], d[2]) end
    -- OTHER-15a (11-20: "still not auto leveling engineering": the popup's Yes was kept as "Corwin Sparkwright-"): the
    -- account's switches naming a blank-realm character name the real one again (one realm for that name only).
    local real = {}
    for key in pairs(facts.identity or {}) do
        local name, realm = tostring(key):match('^(.-)%-(.*)$')
        if name and realm ~= '' then real[name] = real[name] == nil and key or false end
    end
    local function fix(v)
        local name = type(v) == 'string' and v:match('^(.+)%-$')
        return name and real[name] or nil
    end
    local acct = facts.settings and facts.settings.account and facts.settings.account.v
    if type(acct) == 'table' then
        local copy, changed = {}, false
        for k, v in pairs(acct) do copy[k] = v end
        for _, field in ipairs({'cook', 'fisherman'}) do
            local to = fix(copy[field])
            if to then copy[field] = to; changed = true end
        end
        if type(copy.levelers) == 'table' then
            local lev = {}
            for prof, who in pairs(copy.levelers) do
                local to = fix(who)
                lev[prof] = to or who
                if to then changed = true end
            end
            copy.levelers = lev
        end
        if changed then store:set('settings', 'account', copy) end
    end
    local hud = store.db.hud
    if type(hud) == 'table' and type(hud.char) == 'table' then
        local blank = {}
        for key in pairs(hud.char) do
            local name = type(key) == 'string' and key:match('^(.+)%-$')
            if name and named[name] then blank[#blank + 1] = key end
        end
        for _, key in ipairs(blank) do hud.char[key] = nil end
    end
    return #drop
end
function G.charKey() return G.name() .. '-' .. G.realm() end
function G.market()
    local region = G.call('GetCurrentRegionName') or 'US'
    return region .. ':' .. G.realm() .. ':' .. (G.call('UnitFactionGroup', 'player') or 'Neutral')
end

function G.inCombat() return G.call('InCombatLockdown') and true or false end

-- Q-SEC-15b (11-18: "after i click one and it installs it asks me if i want to replace the one i just put on"): one
-- press sends a down and an up click to a secure button registered for both (Q-SEC-15), and Forever's template ran
-- its macro on both: the armor kit went on at the down, and the up used the next kit on the same chest. Only the click
-- ActionButtonUseKeyDown names acts (on: the down; read, else on); on the other the button's type is held back.
function G.keyDown()
    local v = G.call('C_CVar.GetCVarBool', 'ActionButtonUseKeyDown')
    if v == nil then v = G.call('GetCVarBool', 'ActionButtonUseKeyDown') end
    return v ~= false
end
-- In a secure button's PreClick: true when this click acts (its type given back if it was held), false when it does
-- not (its type held back); nil in combat (nothing may change then).
function G.secureGate(b, down)
    if G.inCombat() or not (b and b.GetAttribute and b.SetAttribute) then return nil end
    if (down and true or false) == G.keyDown() then
        local held = rawget(b, 'afHeldType')
        if held and b:GetAttribute('type') == nil then b:SetAttribute('type', held) end
        rawset(b, 'afHeldType', nil)
        return true
    end
    local t = b:GetAttribute('type')
    if t ~= nil then rawset(b, 'afHeldType', t); b:SetAttribute('type', nil) end
    return false
end
