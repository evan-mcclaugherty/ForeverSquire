-- ForeverSquire foundation: Core (squire/spec/foundation.md).
-- Declares modules, carries asks, keeps each module's state (ready, off, stopped, halted) and holds the settings.
-- Touches nothing of the game: the game adapter (Game.lua) is the only file that does.
local ADDON, FS = ...
FS.name = ADDON or 'ForeverSquire'

local registry, order = {}, {}
FS.errors = {}                      -- every error that stopped a module, newest last (Send debug)
FS.ERRORS_KEPT = 50

local Module = {}
Module.__index = Module
-- OTHER-11ad (12-06, "really bad stutter in cities still"): who answers an ask, kept per ask (FS.answering): the modules that have the
-- answer, with their states as last read, and the names of the ready ones. A new answer of any module lets that ask's
-- list go (the answers' __newindex: a stub over an answer it already had keeps the same modules); each call reads only
-- the kept modules' states, so a module stopped, switched or set ready by hand is seen at once.
local answerers = {}
local AnswersMeta = {__newindex = function(t, k, v) rawset(t, k, v); answerers[k] = nil end}

-- Every handler, answer and task runs through here: an error stops only its own module.
local function finish(m, what, ok, ...)
    if not ok then
        FS.stop(m, what, (...))
        return nil
    end
    return ...
end

-- 11-29 (his StutterAlert names ForeverSquire, never the piece): every frame, the time and Lua memory of each outermost
-- guarded call and of the calls just inside them, by module and what. A frame whose ForeverSquire time reaches
-- FS.SLOW_MS is kept with its top pieces in FS.slowFrames, the newest FS.SLOW_KEPT (Send debug carries them).
FS.SLOW_MS, FS.SLOW_KEPT, FS.SLOW_TOP = 40, 30, 8
FS.slowFrames = {}
local depth, frameAt, frameMs, frameKb, current = 0, nil, 0, 0, nil
-- cost[depth][module][what] = {ms, kb, calls, depth, gc}; touched: this frame's. OTHER-11aa (12-05, his StutterAlert:
-- Elwynn frames of 40-58 ms every few seconds as he walked, Leveling's ask 20-33 ms there and 1-2 ms on his own data in
-- the test game, with 72.7 MB a minute of garbage): gc counts the calls inside which Lua's memory fell, so a collection
-- step ran there and its time is billed to the call; a kept frame says so (gc on the frame and on each piece).
local cost, touched = {{}, {}}, {}
local frameGc = 0

local function byMs(a, b) return a.ms > b.ms end
-- The frame is kept as soon as it is slow. OTHER-11i (12-01, found profiling a vendor's counter: past 40 ms every further
-- call of the frame built and sorted the whole record again, so a slow frame grew slower and made garbage): it is
-- written when it first turns slow, then only marked, and brought up to date once: when the next frame begins or when
-- Send debug reads the record.
local pendingKeep = false
local keepNow
local function keep()
    pendingKeep = true
    if not current then keepNow() end
end
keepNow = function()
    if not pendingKeep then return end
    pendingKeep = false
    local top, inside = {}, {}
    for _, c in ipairs(touched) do
        local e = {what = c.name .. ' | ' .. c.what, ms = math.floor(c[1] * 10 + 0.5) / 10, kb = math.floor(c[2]),
                   calls = c[3], gc = (c[5] or 0) > 0 and c[5] or nil}
        if c[4] == 1 then top[#top + 1] = e else inside[#inside + 1] = e end
    end
    table.sort(top, byMs)
    table.sort(inside, byMs)
    for i = #top, FS.SLOW_TOP + 1, -1 do top[i] = nil end
    for i = #inside, FS.SLOW_TOP + 1, -1 do inside[i] = nil end
    if not current then
        current = {at = FS.game.time()}
        local list = FS.slowFrames
        list[#list + 1] = current
        if #list > FS.SLOW_KEPT then table.remove(list, 1) end
    end
    current.ms, current.kb, current.top, current.inside = math.floor(frameMs + 0.5), math.floor(frameKb), top, inside
    current.gc = frameGc > 0 and frameGc or nil
end
FS.keepSlowNow = function() keepNow() end
local function flush()
    keepNow()
    current = nil
    for i = #touched, 1, -1 do
        local c = touched[i]
        c[1], c[2], c[3], c[5] = 0, 0, 0, 0
        touched[i] = nil
    end
    frameMs, frameKb, frameGc = 0, 0, 0
end

local function measured(m, what, d, t0, k0, ok, ...)
    depth = d - 1
    local game = FS.game
    local ms, kb = game.ms() - t0, game.memKb() - k0
    local gc = kb < 0
    if gc then kb = 0 end                                       -- a collection ran inside: what it made is unknown
    if d == 1 then
        frameMs, frameKb = frameMs + ms, frameKb + kb
        if gc then frameGc = frameGc + 1 end                    -- OTHER-11aa
    end
    local byWhat = cost[d][m]
    if not byWhat then byWhat = {}; cost[d][m] = byWhat end
    local c = byWhat[what]
    if not c then c = {0, 0, 0, d, name = m.name, what = tostring(what)}; byWhat[what] = c end
    if c[3] == 0 then touched[#touched + 1] = c end
    c[1], c[2], c[3] = c[1] + ms, c[2] + kb, c[3] + 1
    if gc then c[5] = (c[5] or 0) + 1 end
    if d == 1 and frameMs >= FS.SLOW_MS then keep() end
    return finish(m, what, ok, ...)
end

function FS.guard(m, what, fn, ...)
    if m.state ~= 'ready' then return nil end
    local game = FS.game
    if depth >= 2 or not (game and game.memKb) then return finish(m, what, pcall(fn, ...)) end
    if depth == 0 then
        local t = game.now()
        if t ~= frameAt then flush(); frameAt = t end
    end
    depth = depth + 1
    return measured(m, what, depth, game.ms(), game.memKb(), pcall(fn, ...))
end

-- 11-29 (the stutter fix): what is shared and worked out in the background (Bags' wants) may be a moment old while it is
-- shown; what a press does is worked out on the moment's own answer. A press's work runs inside FS.act (the bus delivers
-- every 'Director.pressed' inside it, and the loot room's choice runs inside it).
FS.acting = 0
function FS.act(fn, ...)
    FS.acting = FS.acting + 1
    local ok, err = pcall(fn, ...)
    FS.acting = FS.acting - 1
    if not ok then error(err, 0) end
end

function FS.stop(m, what, message)
    if m.state ~= 'ready' then return end
    m.state = 'stopped'
    if m.def.off then pcall(m.def.off, m) end              -- what it left running in the game (a trip, a pin) ends
    local now = FS.game and FS.game.now and FS.game.now() or 0
    m.stoppedBy = {what = tostring(what), message = tostring(message), at = now}
    local errs = FS.errors
    errs[#errs + 1] = {module = m.name, what = tostring(what), message = tostring(message), at = now}
    if #errs > FS.ERRORS_KEPT then table.remove(errs, 1) end
    if FS.bus then FS.bus.publish('Core.moduleStopped', m.name, tostring(message)) end
end

-- Declaring a module. The file that declares it keeps the handle; no one else can get it.
function FS.module(name, def)
    assert(type(name) == 'string' and name:match("^%u[%w ']*$"), 'a module name starts with a capital: ' .. tostring(name))
    assert(not registry[name], 'module ' .. name .. ' is declared twice')
    def = def or {}
    local m = setmetatable({name = name, def = def, answers = setmetatable({}, AnswersMeta), state = 'ready',
                            settingsByKey = {}}, Module)
    for _, s in ipairs(def.settings or {}) do
        assert(type(s.key) == 'string' and s.default ~= nil, name .. ': a setting needs a key and a default')
        m.settingsByKey[s.key] = s
    end
    registry[name] = m
    order[#order + 1] = name
    if FS.saved and FS.saved.ready then FS.saved.prepare(m) end
    return m
end

function FS.each()
    local i = 0
    return function()
        i = i + 1
        local name = order[i]
        if name then return registry[name] end
    end
end

-- What Settings and Send debug may see of each module: copies, never the module itself.
function FS.moduleList()
    local out = {}
    for m in FS.each() do
        local settings = {}
        for _, s in ipairs(m.def.settings or {}) do
            settings[#settings + 1] = {key = s.key, default = s.default, min = s.min, max = s.max, step = s.step,
                                       words = s.words, scope = s.scope or 'account', value = FS.setting(m.name, s.key),
                                       screen = s.screen and true or nil}                   -- UI-70
        end
        local sc = type(m.def.screen) == 'table' and m.def.screen or nil                     -- UI-70: its Screen card
        out[#out + 1] = {name = m.name, job = m.def.job, state = m.state, always = m.def.always and true or false,
                         stoppedBy = m.stoppedBy, settings = settings, mode = m.def.mode,
                         screen = sc and {title = sc.title, words = sc.words, order = sc.order} or nil}
    end
    return out
end

function FS.state(name)
    local m = registry[name]
    return m and m.state or nil
end

-- The modes: modules whose def.mode says what they show (squire/spec/director.md).
function FS.modeOf(name)
    local m = registry[name]
    return m and m.def.mode or nil
end

-- The ready modules that answer an ask (Find asks every one that answers 'find').
-- 11-29 (his city stutter): whether the last bags read moved an item `test(id, kind)` cares about (kind: the game's
-- instant class/subclass/slot, nothing loaded). True when the read changed what bags he carries, or nothing was read before.
FS.BAG_CLASS = {armor = 4, weapon = 2, trade = 7, reagent = 5, quest = 12, misc = 15, container = 1, consumable = 0, recipe = 9}
function FS.bagsTouched(test)
    local ch = FS.ask('Characters', 'bagsChanged')
    if type(ch) ~= 'table' or ch.all then return true end
    for k in pairs(ch) do
        local id = tonumber(k)
        if id then
            local kind = FS.game and FS.game.itemKind and FS.game.itemKind(id) or nil
            if test(id, kind) then return true end
        end
    end
    return false
end
local function classIn(set)
    return function(_, kind) return kind == nil or set[kind.class] == true end     -- an unknown kind: assume it matters
end
-- 11-30 (his stutter on Zephras Isle: every kill's grey junk, class 15 like a profession's materials, made every craft
-- plan again): a grey item is no crafting item; Forever's recipes (data/recipes.json) use no grey reagent (520 checked)
local function grey(id)
    local it = id and FS.ask('Item data', 'item', id)
    return it ~= nil and it.quality == 0
end
local function notGrey(test) return function(id, kind) return test(id, kind) and not grey(id) end end
FS.bagsIs = {
    gear = classIn({[2] = true, [4] = true}),
    crafting = notGrey(classIn({[5] = true, [7] = true, [15] = true})),
    -- a profession's materials and what it makes (potions, bandages, food are consumables)
    crafted = notGrey(classIn({[0] = true, [5] = true, [7] = true, [15] = true})),
    notJunk = function(id) return not grey(id) end,
    disenchant = classIn({[2] = true, [4] = true, [7] = true}),
    -- BAG-06b (12-02, Ira's Dagger looted: "the todo won't pickup that it starts a quest in my bags", only a reload did):
    -- a quest's own class, or an item that starts a quest (the dagger is Miscellaneous)
    quest = function(id, kind)
        if kind == nil or kind.class == 12 then return true end
        return id ~= nil and FS.ask('Quest data', 'startsFrom', id) ~= nil
    end,
    containers = function(_, kind) return kind == nil or kind.class == 1 or kind.class == 7 end,
    -- 11-30 later (his "massive stutter unplayable" in a fight: each arrow shot is a bag change): anything but ammo
    notAmmo = function(_, kind) return kind == nil or kind.class ~= 6 end,
}
-- 11-29 (the stutter): a count that moves whenever any of these is said on the bus (an answer worked out once and kept
-- until one of what it reads is said again)
-- 11-30 (his stutter questing on Zephras Isle: each loot of cloth or meat made the craft plans again, 40-95 ms a frame):
-- out of a town a module's rebuild after a loot waits FS.FIELD_CALM seconds and the loots in between share it; in a town,
-- for his presses (FS.acting) and before the Travel module knows where he is, it runs at once.
FS.FIELD_CALM = 20
local calmWait = {}
-- In a town (or before Travel knows) everything stays as it was: only out of one do the filters and the wait apply.
function FS.inField() return FS.ask('Travel', 'inTown') == false end
-- OTHER-11e (11-30: "FIX THE STUTTER NOW": questing on Zephras Isle, the craft rows, the bag plan, the craft routes, the
-- buys and the bank's rows made again and again, 50-115 ms a frame): out of a town, leveling or farming (not crafting),
-- the town's work rests: its tasks wait (Scheduler) until he enters a town, a vendor opens, or he presses something.
-- 11-30 (after a kill by Falaath Village: a quest hub with a mailbox is a town, and walking its edge in and out let the
-- whole catch-up run each time): the rest ends only in a city (a capital, or a town with a bank, Professions' inCity),
-- worked out once a frame.
-- 11-30 later (his "massive stutter" walking into a quest hub with a bank on Zephras Isle: every town planner at once,
-- 50-300 ms each, for 10 s): the rest ends only in a capital, or while a counter is open (a bank, a mailbox, the house,
-- a trainer, a profession window, a vendor); a hub with a bank wakes nothing until he opens it.
local restAt, restWas
FS.counters = {}
function FS.inCapital()
    local here = FS.ask('Travel', 'here')
    return here ~= nil and here.map ~= nil and FS.game and FS.game.CAPITALS and FS.game.CAPITALS[here.map] ~= nil or false
end
function FS.fieldRest()
    local t = FS.game and FS.game.now and FS.game.now()
    if t and restAt == t then return restWas end
    if FS.desk then return false end                     -- OTHER-18: the app's own run (the desk game) plans everything
    local v, why = true, 'resting'
    if (FS.acting or 0) > 0 then v, why = false, 'a press'
    elseif FS.ask('Director', 'goal') == 'Crafting' then v, why = false, 'Crafting Mode'
    elseif FS.ask('Vendor', 'open') then v, why = false, 'a vendor open'
    elseif FS.ask('Director', 'activity') == 'Farming' then v, why = false, 'farming'   -- farming works from the gold plan
    elseif FS.game and FS.game.anyCounterOpen and FS.game.anyCounterOpen() and FS.nearCounter() then
        v, why = false, 'a counter window open'                                          -- the windows themselves
    elseif FS.inCapital() then v, why = false, 'in a capital' end
    restAt, restWas = t, v
    if why ~= FS.restWhy then FS.restWhy = why; FS.restSince = FS.game and FS.game.time and FS.game.time() end
    return v
end
-- 11-30 later (his town "extremely choppy": a trainer's window read open while he walked away): a counter window counts
-- only while he is within FS.COUNTER_NEAR yards of where it opened (the game closes them nearer than that)
FS.COUNTER_NEAR = 20
function FS.nearCounter()
    local at = FS.counterAt
    if not at then return true end
    local d = FS.ask('Travel', 'yards', at)
    return d == nil or d <= FS.COUNTER_NEAR
end
function FS.counterSeen(name, open)
    FS.counters[name] = open and true or nil
    restAt = nil
end
function FS.calm(m, key, fn)
    if (FS.acting or 0) > 0 or FS.ask('Travel', 'inTown') ~= false then return fn() end
    local k = m.name .. ':' .. key
    if calmWait[k] then return end
    calmWait[k] = true
    m:after(FS.FIELD_CALM, function() calmWait[k] = nil; fn() end, 'calm ' .. key)
end
-- OTHER-11p (12-02, "keep going": a sale press sells a stack every 0.25 s, and each sale's gold and bags made the gold plan,
-- and all that follows it, again: ~28 MB of throwaway for 8 stacks in the test game): work that follows a burst runs once
-- it has been quiet `secs` seconds, FS.SETTLE_MAX at most after the first; inside a press at once (OTHER-11h)
FS.SETTLE_MAX = 5
local settles = {}
function FS.settle(m, key, secs, fn)
    if (FS.acting or 0) > 0 then return fn() end
    local k = m.name .. ':' .. key
    local now = FS.game.now()
    local st = settles[k]
    if st then st.due = math.min(now + secs, st.first + FS.SETTLE_MAX); return end
    st = {first = now, due = now + secs}
    settles[k] = st
    local function check()
        local t = FS.game.now()
        if t + 1e-6 >= st.due then settles[k] = nil; fn() else m:after(st.due - t, check, 'settle ' .. key) end
    end
    m:after(secs, check, 'settle ' .. key)
end
-- OTHER-11v (12-02, his debug: every 25 yd the move's own frame ran each listener of Travel.changed in it, ~34 ms in his
-- game, the Use row, the HUD's look, the experience food, the hunter's rows): a listener's work in the frame-budgeted
-- queue instead, once however often it is asked before it runs (combat: it runs in a fight too, as it did)
local queued = {}
function FS.queue(m, key, fn, combat)
    local k = m.name .. ':' .. key
    if queued[k] then return end
    queued[k] = true
    m:task(function() queued[k] = nil; fn(); return nil end, {label = key, combat = combat == true})
end
function FS.busSig(events)
    local c, n = FS.bus and FS.bus.counts or {}, 0
    for i = 1, #events do n = n + (c[events[i]] or 0) end
    return n
end
-- OTHER-11af (12-06, his Stormwind reload: 860 items arrived from the server in 3 s, and for each one Bags, Camping and
-- Vendor asked Characters for two counts, 151 ms of a 159 ms frame): whether he holds an item in his bags (and his bank,
-- unless bagsOnly), from Characters' index of each part, asked once a frame and again after a bag or bank read
local heldAt, heldSig, heldBags, heldBank = nil, nil, {}, {}
local HELD_EVENTS = {'Characters.bags', 'Characters.bank'}
function FS.holds(id, bagsOnly)
    id = tonumber(id)
    if not id then return false end
    local t, sig = FS.game.now(), FS.busSig(HELD_EVENTS)
    if t ~= heldAt or sig ~= heldSig then
        heldAt, heldSig = t, sig
        heldBags = FS.ask('Characters', 'heldIds', 'bags') or {}
        heldBank = FS.ask('Characters', 'heldIds', 'bank') or {}
    end
    if (heldBags[id] or 0) > 0 then return true end
    return not bagsOnly and (heldBank[id] or 0) > 0
end
-- The ready modules that answer `ask`, in load order: one shared list, read-only (OTHER-11ad: every stack's fate, every
-- spend and every craft list walked all ~100 modules for it, a new list each time).
function FS.answering(ask)
    local e = answerers[ask]
    if e then
        local c, st = e.mods, e.states
        for i = 1, #c do
            if c[i].state ~= st[i] then e = nil; break end
        end
    end
    if not e then
        local mods, states, out = {}, {}, {}
        for m in FS.each() do
            if m.answers[ask] then
                mods[#mods + 1], states[#states + 1] = m, m.state
                if m.state == 'ready' then out[#out + 1] = m.name end
            end
        end
        e = {mods = mods, states = states, out = out}
        answerers[ask] = e
    end
    return e.out
end

function FS.modes()
    local out = {}
    for m in FS.each() do if m.def.mode then out[#out + 1] = m.name end end
    return out
end

-- Asking a module: an answer, read-only. Nothing when the module is missing, off, stopped or has no such answer.
function FS.ask(name, ask, ...)
    local m = registry[name]
    if not m or m.state ~= 'ready' then return nil end
    local fn = m.answers[ask]
    if not fn then return nil end
    return FS.guard(m, 'ask ' .. ask, fn, ...)
end

-- Settings: a module's own, account-wide or the character's own.
local function settingsStore(m, spec, create)
    local core = registry.Core
    local section = core and core.section
    if not section then return nil end
    local root
    if (spec.scope or 'account') == 'character' then
        local me = FS.game and FS.game.me and FS.game.me()
        if not me then return nil end
        section.chars[me] = section.chars[me] or (create and {} or nil)
        root = section.chars[me]
    else
        root = section.account
    end
    if not root then return nil end
    root.settings = root.settings or (create and {} or nil)
    if not root.settings then return nil end
    root.settings[m.name] = root.settings[m.name] or (create and {} or nil)
    return root.settings[m.name]
end

function FS.setting(name, key)
    local m = registry[name]
    local spec = m and m.settingsByKey[key]
    if not spec then return nil end
    local store = settingsStore(m, spec, false)
    local v = store and store[key]
    if v == nil then return spec.default end
    return v
end

-- A setting as another character has it (a character-scoped one, such as Resting); the account's or the default else.
function FS.settingOf(name, key, charKey)
    local m = registry[name]
    local spec = m and m.settingsByKey[key]
    if not spec then return nil end
    if not charKey or (spec.scope or 'account') ~= 'character' then return FS.setting(name, key) end
    local core = registry.Core
    local c = core and core.section and core.section.chars[charKey]
    local v = c and c.settings and c.settings[name] and c.settings[name][key]
    if v == nil then return spec.default end
    return v
end

-- A value outside its setting's range, or of another type, is never stored.
function FS.setSetting(name, key, value)
    local m = registry[name]
    local spec = m and m.settingsByKey[key]
    if not spec then return false, 'no such setting' end
    if type(value) ~= type(spec.default) then return false, 'wrong kind of value' end
    if type(value) == 'number' then
        if (spec.min and value < spec.min) or (spec.max and value > spec.max) then return false, 'out of range' end
    end
    if spec.choices then
        local found = false
        for _, c in ipairs(spec.choices) do if c == value then found = true end end
        if not found then return false, 'not one of the choices' end
    end
    local store = settingsStore(m, spec, true)
    if not store then return false, 'saved data not ready' end
    store[key] = value
    if FS.bus then FS.bus.publish('Core.settingChanged', name, key, value) end
    return true
end

-- UI-51 (Settings' Characters panel: Resting and the spec of every character): a character-scoped setting written for
-- another character, checked as setSetting checks; announced as Core.settingOfChanged (name, key, value, character), so
-- a listener of Core.settingChanged never takes it for the character playing. The one playing goes through setSetting.
function FS.setSettingOf(name, key, value, charKey)
    local m = registry[name]
    local spec = m and m.settingsByKey[key]
    if not spec then return false, 'no such setting' end
    if not charKey or charKey == (FS.game and FS.game.me and FS.game.me()) then return FS.setSetting(name, key, value) end
    if (spec.scope or 'account') ~= 'character' then return false, 'not a character setting' end
    if type(value) ~= type(spec.default) then return false, 'wrong kind of value' end
    if type(value) == 'number' and ((spec.min and value < spec.min) or (spec.max and value > spec.max)) then
        return false, 'out of range'
    end
    if spec.choices then
        local found = false
        for _, ch in ipairs(spec.choices) do if ch == value then found = true end end
        if not found then return false, 'not one of the choices' end
    end
    local core = registry.Core
    local section = core and core.section
    if not section then return false, 'saved data not ready' end
    section.chars[charKey] = section.chars[charKey] or {}
    local c = section.chars[charKey]
    c.settings = c.settings or {}
    c.settings[name] = c.settings[name] or {}
    c.settings[name][key] = value
    if FS.bus then FS.bus.publish('Core.settingOfChanged', name, key, value, charKey) end
    return true
end

-- Switching a module off or on. A module marked `always` (the foundation's own) cannot be switched off.
function FS.setEnabled(name, on)
    local m = registry[name]
    if not m then return false end
    if m.def.always then return false end
    local core = registry.Core
    local section = core and core.section
    if section then
        section.account.off = section.account.off or {}
        section.account.off[name] = (not on) and true or nil
    end
    if m.state == 'halted' then return true end
    if not on and m.state == 'ready' and m.def.off then FS.guard(m, 'off', m.def.off, m) end
    m.state = on and 'ready' or 'off'
    if on then m.stoppedBy = nil end
    if FS.bus then FS.bus.publish('Core.moduleSwitched', name, on and true or false) end
    return true
end

-- Boot runs this once the saved data is ready: switched-off modules stay off, then each init in load order.
function FS.startModules()
    local core = registry.Core
    local off = core and core.section and core.section.account.off or {}
    for m in FS.each() do
        if off[m.name] and not m.def.always and m.state == 'ready' then m.state = 'off' end
    end
    for m in FS.each() do
        if m.def.init and m.state == 'ready' then FS.guard(m, 'init', m.def.init, m) end
    end
    FS.ready = true
    if FS.bus then FS.bus.publish('Core.ready') end
end

-- The two addons never run together: with ArthasForever2 on, nothing of ForeverSquire runs.
function FS.haltAll(reason)
    FS.halted = reason or 'halted'
    for m in FS.each() do m.state = 'halted' end
end

function FS.beforeSave()
    for m in FS.each() do
        if m.def.beforeSave and m.state == 'ready' then FS.guard(m, 'beforeSave', m.def.beforeSave, m) end
    end
end

-- A module's own tools; each goes through the foundation, so a stopped or switched-off module's work stops with it.
function Module:answer(ask, fn) self.answers[ask] = fn end
function Module:listen(event, fn) FS.bus.listen(self, event, fn) end
function Module:announce(event, ...) FS.bus.publish(self.name .. '.' .. event, ...) end
function Module:setting(key) return FS.setting(self.name, key) end
function Module:saved() return FS.saved.account(self) end
function Module:charSaved() return FS.saved.char(self) end
-- Every character's part of its saved section, by "First Last-Realm" (for what one character keeps of the others).
function Module:charsSaved() return self.section and self.section.chars or nil end
function Module:log(name, entry) return FS.saved.log(self, name, entry) end
function Module:imported() return FS.saved.takeImported(self) end
function Module:need(key, need) return FS.needs.raise(self.name, key, need) end
function Module:drop(key) return FS.needs.drop(self.name, key) end
function Module:task(fn, opts) return FS.sched.task(self, fn, opts) end
function Module:after(seconds, fn, label) return FS.sched.after(self, seconds, fn, label) end
function Module:every(seconds, fn, label) return FS.sched.every(self, seconds, fn, label) end
function Module:slash(word, fn)
    local m = self
    FS.game.slash(word, function(msg) FS.guard(m, 'slash /' .. word, fn, msg) end)
end

-- The foundation's own module: its saved section holds the settings and which modules are off.
FS.core = FS.module('Core', {
    job = 'Declares modules, carries asks, keeps each module\'s state and holds the settings.',
    always = true,
    saved = {version = 1, limit = 200000},
    settings = {
        {key = 'frameBudget', default = 4, min = 1, max = 20, step = 1,
         words = 'Milliseconds of work a frame, at most, for all modules together'},
        {key = 'recordMinutes', default = 15, min = 0, max = 30, step = 5,
         words = 'Minutes of play kept for session replay in Send debug'},
    },
})
