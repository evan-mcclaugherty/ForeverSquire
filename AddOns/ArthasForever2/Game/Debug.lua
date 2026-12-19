-- Debug: one press (Settings' "Send debug", or /af debug) gathers everything the coordinator needs to
-- see what went wrong, keeps it in the saved file, and reloads so the game writes it (an addon can
-- write only its saved file, and only at a reload or logout). Then he says "what's wrong now" and
-- `python debug_report.py` reads it, snapshot and all. (The player, 11-16: "i can just hit the debug button,
-- you get whatever you need".)
local _, NS = ...
local G, U = NS.Game, NS.U
local D = {chat = {}, errors = {}}
NS.Debug = D

D.KEEP = 1          -- reports kept in the saved file (UI-46: each carries a snapshot of several MB)
D.CHAT = 60         -- the addon's own last chat lines
D.ERRORS = 30       -- the addon's last Lua errors

local function push(list, entry, max)
    list[#list + 1] = entry
    while #list > max do table.remove(list, 1) end
end

-- Every line the addon says, kept.
-- OTHER-14a (11-17: "go through every, single, step"): kept in the saved file too, so a reload mid-visit loses none
local say = G.say
G.say = function(text)
    push(D.chat, {at = G.now(), text = tostring(text)}, D.CHAT)
    if NS.store then pcall(NS.store.append, NS.store, 'said', {at = G.now(), text = tostring(text):sub(1, 300)}) end
    return say(text)
end

-- Lua errors from the addon's own files, kept (the game's handler still shows them as before).
if geterrorhandler and seterrorhandler then
    local prev = geterrorhandler()
    seterrorhandler(function(msg, ...)
        local m = tostring(msg)
        if m:find('ArthasForever2', 1, true) then
            push(D.errors, {at = G.now(), msg = m:sub(1, 600),
                stack = debugstack and tostring(debugstack(2, 12, 0)):sub(1, 1500) or nil}, D.ERRORS)
        end
        if prev then return prev(msg, ...) end
    end)
end

-- What a /af word prints, as lines.
local function capture(fn)
    local lines = {}
    local oldPrint, oldSay = print, G.say
    print = function(...)
        local t = {}
        for i = 1, select('#', ...) do t[#t + 1] = tostring((select(i, ...))) end
        lines[#lines + 1] = table.concat(t, ' ')
    end
    G.say = function(text) lines[#lines + 1] = tostring(text) end
    local ok, err = pcall(fn)
    print, G.say = oldPrint, oldSay
    if not ok then lines[#lines + 1] = 'failed: ' .. tostring(err) end
    return lines
end

local function tail(list, n)
    local out = {}
    for i = math.max(1, #list - n + 1), #list do out[#out + 1] = U.copy(list[i]) end
    return out
end

-- OTHER-14b (11-21: her report asked "something keeps disabling the questie add-on, can you figure oout why?";
-- nothing of ours turns another addon off): the game's own addon list goes in the report as the game answers it:
-- each addon loaded or not, loadable, the reason it gives, its on/off state for this character, and what a
-- stopped one depends on.
local function addonApi(fn, ...)
    local C = rawget(_G, 'C_AddOns')
    if type(C) == 'table' and type(C[fn]) == 'function' then return G.call('C_AddOns.' .. fn, ...) end
    return G.call(fn, ...)
end
D.ADDONS = 200
function D.addons()
    local who = G.call('UnitName', 'player')
    local modern = type(rawget(_G, 'C_AddOns')) == 'table'
    local out = {}
    for i = 1, math.min(tonumber(addonApi('GetNumAddOns')) or 0, D.ADDONS) do
        local name, title, _, loadable, why = addonApi('GetAddOnInfo', i)
        if name then
            local e = {name = tostring(name), title = title and tostring(title):sub(1, 60) or nil,
                loaded = addonApi('IsAddOnLoaded', i) and true or false, loadable = loadable and true or false,
                reason = why and tostring(why) or nil}
            -- C_AddOns takes (name, character); the old global took (character, name)
            local state
            if modern then state = addonApi('GetAddOnEnableState', name, who) else state = addonApi('GetAddOnEnableState', who, name) end
            e.state = state ~= nil and tostring(state) or nil
            if not e.loaded then
                local deps = {addonApi('GetAddOnDependencies', i)}
                if #deps > 0 then
                    for k, d in ipairs(deps) do deps[k] = tostring(d) end
                    e.deps = deps
                end
            end
            out[#out + 1] = e
        end
    end
    return out
end

function D.collect(reason, answers)
    local store = NS.store
    local plan = (NS.Sched and NS.Sched.current and NS.Sched.current()) or NS.plan
    local r = {at = G.now(), reason = reason, version = NS.VERSION, char = G.charKey()}
    r.answers = answers                       -- the three questions (UI/Settings.lua SP.ask), when answered
    r.where = NS.Pos and U.copy(NS.Pos.read()) or nil
    -- OTHER-14h (11-22, his partner at Groum Stonebeard in Ironforge while the plan's 'where' fact, set 2 s before, said
    -- Stormwind's Trade District): the plan's own record of where he stands, with when and by what it was set
    do
        local k = store.db.facts and store.db.facts.where
        local rec = k and k[G.charKey()]
        if rec then r.whereFact = {v = U.copy(rec.v), at = rec.at, src = rec.src} end
    end
    r.loaded = U.copy(store.db.loaded)
    r.imported = U.copy(store.db.imported)
    r.chat = tail(store:log('said'), 300)                                  -- over reloads (D.chat is this session's)
    -- OTHER-14m (11-25: "do these go in the debug files that i send?"): debug_report.py lists every caught error in them
    r.errors = U.copy(D.errors)
    if plan then
        r.plan = {errors = U.copy(plan.errors), violations = U.copy(plan.violations), contests = U.copy(plan.contests),
            gold = U.copy(plan.gold), wants = #plan.wants, reminders = #plan.reminders}
    end
    local e = NS.errands
    if e then
        r.header = e.header
        r.rows = {}
        for i, row in ipairs(e.rows or {}) do
            r.rows[i] = {title = row.title, kind = row.kind, grey = row.grey, n = row.n, place = row.placeName,
                dist = row.dist and math.floor(row.dist) or nil, why = row.why, rule = row.rule}
        end
    end
    if NS.Companion and NS.Companion.buttonRow then
        local ok, row = pcall(NS.Companion.buttonRow)
        if ok and row then
            local okL, text, state = pcall(NS.Act.label, row)
            r.button = {row = row.title, text = okL and text or nil, state = okL and state or nil}
        end
    end
    r.exec = {busy = NS.Exec.busy and NS.Exec.busy.def and NS.Exec.busy.def.name or nil,
        giveups = tail(store:log('giveup'), 20)}
    -- UI-46b (11-20: Sparkwright's report at 08:53 showed no frame newer than 00:47): this session's long frames are put
    -- in the log first, so the report has them (they were saved only at the reload after it)
    if NS.Readouts and NS.Readouts.flush then pcall(NS.Readouts.flush) end
    r.slow = tail(store:log('slow'), 20)
    -- OTHER-14 (11-27): the rules' longest pieces of plan work this session (Core/Planner.lua P.ruleMs), the 12 longest
    do
        local list = {}
        for id, ms in pairs(NS.Planner and NS.Planner.ruleMs or {}) do list[#list + 1] = {rule = id, ms = math.floor(ms + 0.5)} end
        table.sort(list, function(a, b) return a.ms > b.ms end)
        for i = #list, 13, -1 do list[i] = nil end
        r.ruleMs = list
    end
    r.trips = tail(store:log('trips'), 60)                                 -- UI-42
    r.routeLog = tail(store:log('route'), 30)                              -- ROUTE-15 (r.route is Route.debug's, below)
    r.finds = tail(store:log('finds'), 15)                                 -- UI-14a
    if NS.Value and NS.Value.fights then r.fights = NS.Value.fights end    -- GEAR-13d: the damage meter's fights
    if NS.Hud and NS.Hud.status then                                       -- FARM-40: the ore HUD
        local ok, h = pcall(NS.Hud.status)
        r.hud = ok and h or nil
    end
    if NS.Value and NS.Value.procList then                                 -- GEAR-13e: the blasts measured
        local ok, list = pcall(NS.Value.procList)
        r.procs = ok and list or nil
    end
    r.trainerReads = U.copy(store:get('trainerReads', r.char) or {})      -- TRAIN-15a: the trainer reads
    if NS.QuestNotes and NS.QuestNotes.debug then                        -- QUEST-23: the newest quest notes
        local ok, qn = pcall(NS.QuestNotes.debug)
        r.questNotes = ok and qn or {error = tostring(qn)}
    end
    if NS.Companion and NS.Companion.leadDebug then                      -- UI-25b: what the arrow follows, and why
        local ok, ld = pcall(NS.Companion.leadDebug)
        r.lead = ok and ld or {error = tostring(ld)}
    end
    if NS.Pantry and NS.Pantry.debug then                                -- QUEST-11: the pantry
        local ok, pd = pcall(NS.Pantry.debug)
        r.pantry = ok and pd or {error = tostring(pd)}
    end
    do                                                                   -- QUEST-25: the timed quests, and the call that answered
        local log = NS.store and NS.store:get('quests', G.charKey())
        local list = {}
        for _, e in ipairs(type(log) == 'table' and log.quests or {}) do
            if type(e.timer) == 'table' or e.failed then
                list[#list + 1] = {id = e.id, title = e.title, ends = type(e.timer) == 'table' and e.timer.ends or nil,
                    via = type(e.timer) == 'table' and e.timer.via or nil, complete = e.complete, failed = e.failed}
            end
        end
        r.timed = {list = list, via = NS.Readers and NS.Readers.timerVia or nil, at = G.now()}
    end
    if NS.QuestRewards and NS.QuestRewards.debug then                    -- QUEST-08: the rewards read
        local ok, qd = pcall(NS.QuestRewards.debug)
        r.questRewards = ok and qd or {error = tostring(qd)}
    end
    do                                                                    -- CRATE-02b: the writs read and what they say
        local writs = {}
        local items = NS.store and NS.store.db and NS.store.db.facts and NS.store.db.facts.item or {}
        for id, rec in pairs(items) do
            local v = type(rec) == 'table' and rec.v or nil
            if type(v) == 'table' and type(v.writText) == 'table' then writs[#writs + 1] = {id = id, text = v.writText} end
        end
        r.writs = writs
    end
    if NS.Together and NS.Together.debug then                            -- QUEST-13l..o: together mode
        local ok, td = pcall(NS.Together.debug)
        r.together = ok and td or {error = tostring(td)}
    end
    if NS.Partner and NS.Partner.debug then                              -- QUEST-13a..e: the link and the comparison
        local ok, pd = pcall(NS.Partner.debug)
        r.partner = ok and pd or {error = tostring(pd)}
    end
    if NS.DungeonRun and NS.DungeonRun.debug then                        -- QUEST-10c..f: Go, the dungeon he is in, runs
        local ok, dd = pcall(NS.DungeonRun.debug)
        r.dungeon = ok and dd or {error = tostring(dd)}
    end
    if NS.Hearth and NS.Hearth.debug then                                -- QUEST-24: where the hearthstone is best set
        local ok, hd = pcall(NS.Hearth.debug)
        r.hearth = ok and hd or {error = tostring(hd)}
    end
    if NS.PitStop and NS.PitStop.debug then                              -- JOURNEY-05: the runways and the pit stop
        local ok, ps = pcall(NS.PitStop.debug)
        r.pitStop = ok and ps or {error = tostring(ps)}
    end
    if NS.LevelPlan and NS.LevelPlan.debug then                          -- JOURNEY-01..03: the level plan
        local ok, lp = pcall(NS.LevelPlan.debug)
        r.levelPlan = ok and lp or {error = tostring(lp)}
    end
    if NS.QuestRoute and NS.QuestRoute.debug then                        -- QUEST-07c: the route's picks and skips
        local ok, qr = pcall(NS.QuestRoute.debug)
        r.questRoute = ok and qr or {error = tostring(qr)}
    end
    if NS.QuestTalk and NS.QuestTalk.debug then                          -- QUEST-06d: what was said to quest NPCs
        local ok, qt = pcall(NS.QuestTalk.debug)
        r.questTalk = ok and qt or {error = tostring(qt)}
    end
    if NS.QuestWatch and NS.QuestWatch.debug then                        -- QUEST-18a: the game's quest list
        local ok, qw = pcall(NS.QuestWatch.debug)
        r.questWatch = ok and qw or {error = tostring(qw)}
    end
    if NS.QuestsDone and NS.QuestsDone.debug then                        -- QUEST-05: the quest data, quests done
        local ok, qd = pcall(NS.QuestsDone.debug)
        r.questData = ok and qd or {error = tostring(qd)}
    end
    if NS.Pace and NS.Pace.debug then                                     -- QUEST-04f: the pace log
        local ok, pc = pcall(NS.Pace.debug)
        r.pace = ok and pc or {error = tostring(pc)}
    end
    if NS.Craft and NS.Craft.traceDebug then                               -- PROF-35b: the craft trace
        local ok, ct = pcall(NS.Craft.traceDebug)
        if ok then r.craft = ct end
    end
    if NS.BagsFull and NS.BagsFull.debug then                              -- BAG-19: the loot events, newest last
        local ok, lt = pcall(NS.BagsFull.debug)
        if ok then r.loot = lt end
    end
    if NS.Route and NS.Route.debug then                                    -- ROUTE: what we sent, and its steps
        local ok, rt = pcall(NS.Route.debug)
        if ok then r.route = rt end
    end
    if NS.Plates and NS.Plates.debug then                                   -- ROUTE-14: the numbers overhead
        local ok, pl = pcall(NS.Plates.debug)
        if ok then r.plates = pl end
    end
    if NS.Sched and NS.Sched.stats then r.replans = U.copy(NS.Sched.stats) end      -- OTHER-14c: what started each build
    do                                                                     -- OTHER-14b: the game's addon list
        local ok, list = pcall(D.addons)
        r.addons = ok and list or {error = tostring(list)}
    end
    r.house = D.houseState and D.houseState() or nil
    r.houseLog = tail(store:log('house'), 300)
    r.blocked = U.copy(D.blocked)
    r.blockedLog = tail(store:log('blocked'), 40)                       -- OTHER-14d: every addon's, kept over reloads
    r.addonsOff = tail(store:log('addonsOff'), 40)
    r.addonsAtLogin = tail(store:log('addonsAtLogin'), 15)
    r.blockTrail = tail(store:log('blockTrail'), 10)                    -- OTHER-14l
    r.npcTalk = tail(store:log('npcTalk'), 150)                         -- QUEST-06o, QUEST-06p
    r.taintSeen = tail(store:log('taintSeen'), 60)                      -- OTHER-14o
    r.taintLooked = D.taintLooked and U.copy(D.taintLooked) or nil
    if D.inputState then                                                  -- OTHER-14e: gamepad style, taint log
        local okI, st = pcall(D.inputState)
        r.input = okI and st or {error = tostring(st)}
    end
    if NS.Scan and NS.Scan.debugState then                                -- AH-32..37: the full scan
        local ok, st = pcall(NS.Scan.debugState)
        r.scan = ok and st or {error = tostring(st)}
    end
    r.readouts = {}
    for _, word in ipairs({'plan', 'rules', 'gear', 'room', 'bank', 'import', 'scan', 'version'}) do
        local fn = NS.commands and NS.commands[word]
        if fn then r.readouts[word] = capture(function() fn('') end) end
    end
    if NS.commands and NS.commands.poisons then r.readouts.poisons = capture(function() NS.commands.poisons('why') end) end
    if plan and NS.planView then
        local ok, snap = pcall(NS.Snapshot.capture, NS.planView, plan, 'debug: ' .. tostring(reason), NS.VERSION)
        if ok then r.snapshot = snap else r.snapshotError = tostring(snap) end
    end
    store.db.debug = store.db.debug or {}
    table.insert(store.db.debug, 1, r)
    while #store.db.debug > D.KEEP do table.remove(store.db.debug) end
    return r
end

-- Gather. The Settings button gathers as it goes down and its own /reload macro writes the file (an
-- addon cannot call ReloadUI: ADDON_ACTION_BLOCKED, 11-16); typed, it asks him to /reload.
function D.save(reason, answers)
    local ok, err = pcall(D.collect, reason or 'typed', answers)
    if not ok then NS.store.db.debugError = tostring(err) end
    return ok
end
-- A click is a down and an up: one report a click.
function D.collectOnce(reason, answers)
    local t = G.clock()
    if D.lastAt and t - D.lastAt < 2 then return end
    D.lastAt = t
    D.save(reason, answers)
end

NS.commands = NS.commands or {}
NS.commands.debug = function(rest)
    if D.save(rest ~= '' and rest or 'typed') then G.say('Debug report saved: type /reload to send it.') end
end

---------------------------------------------------------------------------------------------------
-- The auction house's conversation (11-16: a buy stuck on "Waiting for the house..."): every call the
-- addon makes and every answer the game gives, and any action the game blocked, for the report.
D.house, D.blocked = {}, {}
D.HOUSE = 60
local function hlog(what, ...)
    local parts = {}
    for i = 1, select('#', ...) do
        local v = select(i, ...)
        parts[#parts + 1] = type(v) == 'table' and 'table' or tostring(v)
    end
    local e = {at = G.now(), clock = G.clock(), what = what, args = table.concat(parts, ', ')}
    push(D.house, e, D.HOUSE)
    if NS.store then pcall(NS.store.append, NS.store, 'house', U.copy(e)) end
end
for _, e in ipairs({'AUCTION_HOUSE_SHOW', 'AUCTION_HOUSE_CLOSED', 'COMMODITY_PRICE_UPDATED', 'COMMODITY_PRICE_UNAVAILABLE',
        'COMMODITY_PURCHASE_SUCCEEDED', 'COMMODITY_PURCHASE_FAILED', 'AUCTION_HOUSE_PURCHASE_COMPLETED',
        'COMMODITY_SEARCH_RESULTS_UPDATED', 'ITEM_SEARCH_RESULTS_UPDATED', 'AUCTION_HOUSE_SHOW_ERROR',
        'AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED', 'AUCTION_HOUSE_AUCTION_CREATED'}) do
    G.on(e, function(event, ...) hlog(event, ...) end)
end
G.on('UI_ERROR_MESSAGE', function(event, ...) if NS.House and NS.House.open then hlog(event, ...) end end)
G.on('CHAT_MSG_SYSTEM', function(event, msg) if NS.House and NS.House.open then hlog(event, msg) end end)
-- OTHER-14d (11-22: "in the dungeon wow disabled my partner's addon ... we need to figure this out how can we do it?"; her
-- report before it showed Questie, ForeverCore, Shortest Path, Waypoint UI and Bagnon off, "DISABLED"): every addon's
-- action the game blocks or forbids (the game's own "has been blocked ... Disable / Ignore" box follows a forbidden one),
-- and every addon switched off with what switched it off (the game's box, an addon, the addon list), kept in the saved
-- file as they happen, so a reload, a Disable press or a crash after a reload still leaves them for Send debug.
local function where()
    local inst, kind = G.call('IsInInstance')
    local zone = G.call('GetRealZoneText') or G.call('GetZoneText')
    return tostring(zone or '?') .. (inst and (' (' .. tostring(kind) .. ')') or ''), G.inCombat() and true or false
end
local function caller()
    local ds = rawget(_G, 'debugstack')
    if type(ds) ~= 'function' then return '?' end
    local ok, s = pcall(ds, 3, 8, 0)
    if not ok or type(s) ~= 'string' then return '?' end
    local out = {}
    for line in s:gmatch('[^\n]+') do
        local f = line:match('AddOns[/\\]([^:%]"]+):?(%d*)')
        if f then out[#out + 1] = f:gsub('%s+$', '') end
        if #out >= 4 then break end
    end
    return #out > 0 and table.concat(out, ' < ') or 'the game'
end
D.caller = caller
-- OTHER-14e (11-22, his partner: "keep getting popups that arthasforever2 has been blocked from an action only available to
-- the Blizzard UI, and its forcing me to disable it": SetPreferredGamepadInteractTarget, which only Forever's own gamepad
-- action bar calls (Blizzard_GamepadActionBars, UpdateInteractIcons); the game names the last addon whose touch it read on
-- the way, not a caller): the first time the game blocks an action in our name, its own taint log is switched on (the
-- taintLog setting, 1: blocked actions only), so the next one names exactly what of ours it read; the desktop app sends
-- Logs/taint.log with the debug report. A chat line asks for Ignore on the game's box: Disable switches the addon off.
function D.inputState()
    local style = G.call('C_InputInterfaceStyle.GetCurrentStyle')
    local E = rawget(_G, 'Enum')
    local names = {}
    for k, v in pairs(E and E.InputDeviceInterfaceType or {}) do names[v] = k end
    local function cvar(k) return G.call('C_CVar.GetCVar', k) or G.call('GetCVar', k) end
    return {style = style ~= nil and (names[style] or tostring(style)) or nil, gamePad = cvar('GamePadEnable'),
        taintLog = cvar('taintLog')}
end
function D.taintLogOn()
    local now = G.call('C_CVar.GetCVar', 'taintLog') or G.call('GetCVar', 'taintLog')
    if now == nil or tostring(now) ~= '0' then return now end
    if type(C_CVar) == 'table' and type(C_CVar.SetCVar) == 'function' then G.call('C_CVar.SetCVar', 'taintLog', '1')
    else G.call('SetCVar', 'taintLog', '1') end
    return G.call('C_CVar.GetCVar', 'taintLog') or G.call('GetCVar', 'taintLog')
end
-- OTHER-14j (11-24, her gamepad: "disabling everything but in a bad way like it was stuck"; her taint log: three blocks
-- in 5 s, the later two reading what the first had left, ForeverCore, Shortest Path and ours named in turn as each Disable
-- moved the blame on): in gamepad style the first box of a session, whatever addon it names, gets one line: Ignore, then
-- /reload.
D.RELOAD_LINE = " Then type /reload: until a reload the game may keep blocking your gamepad's buttons."
-- OTHER-14l: a block saved with what of ours ran in the seconds before it
function D.saveTrail(event, addon, fn)
    if not (NS.store and G.trailSince) then return end
    pcall(NS.store.append, NS.store, 'blockTrail', {at = G.now(), event = tostring(event), addon = tostring(addon),
        fn = tostring(fn), calls = G.trailSince(G.TRAIL_SECONDS)})
end
for _, e in ipairs({'ADDON_ACTION_BLOCKED', 'ADDON_ACTION_FORBIDDEN'}) do
    G.on(e, function(event, addon, fn)
        local pad = G.gamepadUI()
        if addon == 'ArthasForever2' or (pad and event == 'ADDON_ACTION_FORBIDDEN') then D.saveTrail(event, addon, fn) end
        if pad and event == 'ADDON_ACTION_FORBIDDEN' and D.taintAtBlock then D.taintAtBlock(addon, fn) end      -- OTHER-14o
        if addon == 'ArthasForever2' then
            push(D.blocked, {at = G.now(), event = event, fn = tostring(fn)}, D.ERRORS)
            hlog(event, fn)
            if not D.blockedSaid then
                D.blockedSaid = true
                D.padSaid = D.padSaid or pad
                local okT, was = pcall(D.taintLogOn)
                G.say('The game blocked ' .. tostring(fn) .. " in Arthas Forever's name. On its box press Ignore, not "
                    .. 'Disable: the addon keeps working.' .. (pad and D.RELOAD_LINE or '') .. ' '
                    .. ((okT and was ~= nil) and "The game's taint log is on now: after the next one, press Send debug."
                        or 'Press Send debug.'))
            end
        elseif pad and event == 'ADDON_ACTION_FORBIDDEN' and not D.padSaid then          -- OTHER-14j
            D.padSaid = true
            G.say('The game blocked ' .. tostring(fn) .. ' in ' .. tostring(addon) .. "'s name. On its box press Ignore, "
                .. 'not Disable: Disable switches that addon off and the next one gets the blame.' .. D.RELOAD_LINE)
        end
        local place, fight = where()
        if NS.store then
            pcall(NS.store.append, NS.store, 'blocked', {at = G.now(), event = event, addon = tostring(addon),
                fn = tostring(fn), place = place, combat = fight})
        end
    end)
end
-- OTHER-14o (11-26, his partner's quest NPC blocks again: "caught it in action, forcing us to disable the addon right now";
-- ForeverCore, Shortest Path and this addon named in turn, the first quest window after each reload fine and the second
-- blocked; the taint log names no first read and nothing of ours that changes the game ran in the 30 s before): in
-- gamepad style the game's own tables on the way from its windows to its gamepad bar are looked over with its own
-- issecurevariable, which names the addon that last wrote a value. Each value found carrying a name is kept the first
-- time this session with the game's events and our calls just before it (a read-out: nothing is changed).
D.TAINT_ROOTS = {'GamepadMode', 'GamepadSharedUtility', 'GamepadMainActionBarFrame', 'GamepadPopupHandler',
    'SmartNavigation', 'QuestFrame', 'QuestFrameGreetingPanel', 'QuestFrameDetailPanel', 'QuestFrameProgressPanel',
    'QuestFrameRewardPanel', 'GossipFrame', 'LootFrame', 'MerchantFrame', 'ContainerFrameCombinedBags',
    'FramePositionDelegate', 'UIPanelWindows', 'StaticPopup1', 'StaticPopup2', 'StaticPopup3', 'EventRegistry',
    'CVarCallbackRegistry', 'NamePlateDriverFrame', 'SuperTrackedFrame', 'ObjectiveTrackerFrame', 'GameTooltip',
    'UIParent', 'Minimap'}
D.TAINT_DEPTH = 4            -- tables looked into under each (ours)
D.TAINT_MAX = 8000           -- values looked at in one look (ours)
D.TAINT_NEW = 20             -- new ones kept from one look (ours)
D.TAINT_GAP = 2              -- seconds at least between two looks after windows (ours)
D.TAINT_GLOBALS = 30         -- game globals kept from the once-a-session look at a block (ours)
D.TAINT_EVENTS = {'QUEST_GREETING', 'QUEST_DETAIL', 'QUEST_PROGRESS', 'QUEST_COMPLETE', 'QUEST_FINISHED', 'GOSSIP_SHOW',
    'GOSSIP_CLOSED', 'MERCHANT_SHOW', 'MERCHANT_CLOSED', 'LOOT_OPENED', 'LOOT_CLOSED', 'BANKFRAME_OPENED',
    'BANKFRAME_CLOSED', 'MAIL_SHOW', 'MAIL_CLOSED', 'TRAINER_SHOW', 'TRAINER_CLOSED',
    'PLAYER_INTERACTION_MANAGER_FRAME_SHOW', 'PLAYER_INTERACTION_MANAGER_FRAME_HIDE', 'PLAYER_TARGET_CHANGED'}
D.taintKnown = {}
local function keyText(k)
    if type(k) == 'string' then return k end
    return '[' .. tostring(k):sub(1, 24) .. ']'
end
local function valueText(v)
    local t = type(v)
    if t == 'table' then
        local okN, n = pcall(function() return type(v.GetName) == 'function' and v:GetName() or nil end)
        return (okN and n) and ('table ' .. tostring(n)) or 'table'
    elseif t == 'string' or t == 'number' or t == 'boolean' then
        return t .. ' ' .. tostring(v):sub(1, 30)
    end
    return t
end
local function keepSeen(f, why)
    if D.taintKnown[f.path] then return false end
    D.taintKnown[f.path] = true
    if NS.store then
        pcall(NS.store.append, NS.store, 'taintSeen', {at = G.now(), path = f.path, by = tostring(f.by), what = f.what,
            why = tostring(why), events = G.recentSince and G.recentSince(5) or nil,
            calls = G.trailSince and G.trailSince(10) or nil})
    end
    return true
end
-- One look: {found, looked}. The game's gamepad tables first, nearest values first.
function D.taintLook(why)
    local isv = rawget(_G, 'issecurevariable')
    if type(isv) ~= 'function' then return 0, 0 end
    local found, queue, seen, looked = {}, {}, {}, 0
    for r, name in ipairs(D.TAINT_ROOTS) do
        local okG, sec, by = pcall(isv, name)
        local v = rawget(_G, name)
        if okG and sec == false then
            found[#found + 1] = {path = name, by = by, what = valueText(v), r = r, d = 0, i = #found}
        elseif type(v) == 'table' then
            queue[#queue + 1] = {v, name, 1, r}
        end
    end
    local i = 1
    while i <= #queue and looked < D.TAINT_MAX do
        local t, path, depth, r = queue[i][1], queue[i][2], queue[i][3], queue[i][4]
        i = i + 1
        if not seen[t] then
            seen[t] = true
            pcall(function()
                for k, v in pairs(t) do
                    looked = looked + 1
                    if looked > D.TAINT_MAX then break end
                    if k ~= 0 and type(k) ~= 'userdata' then
                        local okS, sec, by = pcall(isv, t, k)
                        if okS and sec == false then
                            found[#found + 1] = {path = path .. '.' .. keyText(k), by = by, what = valueText(v), r = r,
                                d = depth, i = #found}
                        elseif type(v) == 'table' and depth < D.TAINT_DEPTH and not seen[v] then
                            queue[#queue + 1] = {v, path .. '.' .. keyText(k), depth + 1, r}
                        end
                    end
                end
            end)
        end
    end
    table.sort(found, function(a, b)
        if a.r ~= b.r then return a.r < b.r end
        if a.d ~= b.d then return a.d < b.d end
        return a.i < b.i
    end)
    local new = 0
    for _, f in ipairs(found) do
        if new >= D.TAINT_NEW then break end
        if keepSeen(f, why) then new = new + 1 end
    end
    D.taintLooked = {at = G.now(), why = tostring(why), looked = looked, found = #found, new = new}
    return #found, looked
end
-- At a block, once a session: the game's globals an addon wrote (its own names and saved data left out).
function D.globalsLook(why)
    if D.globalsDone then return 0 end
    local isv = rawget(_G, 'issecurevariable')
    if type(isv) ~= 'function' then return 0 end
    D.globalsDone = true
    local kept = 0
    pcall(function()
        for k, v in pairs(_G) do
            if kept >= D.TAINT_GLOBALS then break end
            if type(k) == 'string' then
                local ok, sec, by = pcall(isv, k)
                local t = type(v)
                if ok and sec == false and by and not k:find(tostring(by), 1, true) and not k:find('^SLASH_')
                    and not k:find('^BINDING_') and (t == 'function' or (t == 'table' and (k:find('^C_')
                        or k:find('Frame$') or k:find('Mixin$') or k:find('Util$') or k:find('Manager$')
                        or k:find('Registry$') or k:find('^Gamepad'))) or k:find('^[A-Z][A-Z0-9_]+$')) then
                    if keepSeen({path = '_G.' .. k, by = by, what = valueText(v)}, why) then kept = kept + 1 end
                end
            end
        end
    end)
    return kept
end
function D.taintSoon(why)
    if not (G.gamepadUI and G.gamepadUI()) or D.taintDue or G.inCombat() then return end
    local after = rawget(_G, 'C_Timer') and C_Timer.After
    if type(after) ~= 'function' then return end
    D.taintDue = true
    local wait = math.max(0.1, (D.taintLast or -1e9) + D.TAINT_GAP - G.clock())
    after(wait, function()
        D.taintDue = nil
        D.taintLast = G.clock()
        pcall(D.taintLook, why)
    end)
end
for _, e in ipairs(D.TAINT_EVENTS) do G.on(e, function(event) D.taintSoon(event) end) end
G.on('PLAYER_ENTERING_WORLD', function()
    if rawget(_G, 'C_Timer') and C_Timer.After then C_Timer.After(3, function() D.taintSoon('login') end) end
end)
-- At a block (any addon's, gamepad style): looked over at once, out of the blocked call
function D.taintAtBlock(addon, fn)
    if not (G.gamepadUI and G.gamepadUI()) then return end
    local why = 'block: ' .. tostring(addon) .. ' ' .. tostring(fn)
    local function go() pcall(D.taintLook, why); pcall(D.globalsLook, why) end
    if rawget(_G, 'C_Timer') and C_Timer.After then C_Timer.After(0, go) else go() end
end

function D.watchDisable()
    if D.disableWatched or type(hooksecurefunc) ~= 'function' then return end
    D.disableWatched = true
    local function noteOff(what, name, char)
        local place, fight = where()
        if NS.store then
            pcall(NS.store.append, NS.store, 'addonsOff', {at = G.now(), what = what, addon = tostring(name),
                char = char ~= nil and tostring(char) or nil, by = caller(), place = place, combat = fight})
        end
    end
    local C = rawget(_G, 'C_AddOns')
    if type(C) == 'table' and type(C.DisableAddOn) == 'function' then
        pcall(hooksecurefunc, C, 'DisableAddOn', function(name, char) noteOff('DisableAddOn', name, char) end)
    end
    if type(C) == 'table' and type(C.DisableAllAddOns) == 'function' then
        pcall(hooksecurefunc, C, 'DisableAllAddOns', function(char) noteOff('DisableAllAddOns', 'every addon', char) end)
    end
    for _, g in ipairs({'DisableAddOn', 'DisableAllAddOns'}) do
        if type(rawget(_G, g)) == 'function' and not (type(C) == 'table' and C[g] == rawget(_G, g)) then
            pcall(hooksecurefunc, g, function(name, char) noteOff(g, g == 'DisableAllAddOns' and 'every addon' or name, char) end)
        end
    end
end
pcall(D.watchDisable)
-- OTHER-14d (11-22, his partner: "game automatcally disable this addon and all addons we use except one for all"): at each
-- login, which addons are off and why (the game's words), so a batch gone off between two logins with no switch-off
-- seen says the game itself did it (its addon list, or its own start after a crash), not an addon.
function D.noteLogin()
    if not NS.store then return end
    local ok, list = pcall(D.addons)
    if not ok or type(list) ~= 'table' then return end
    local off = {}
    for _, a in ipairs(list) do
        if not a.loaded and a.reason and a.reason ~= '' then off[#off + 1] = a.name .. ':' .. a.reason end
    end
    table.sort(off)
    pcall(NS.store.append, NS.store, 'addonsAtLogin', {at = G.now(), char = G.charKey(), off = table.concat(off, ', '),
        total = #list})
end
G.on('PLAYER_LOGIN', function() pcall(D.noteLogin) end)
G.on('PLAYER_LOGIN', function()
    if not (C_AuctionHouse and hooksecurefunc) then return end
    for _, name in ipairs({'StartCommoditiesPurchase', 'ConfirmCommoditiesPurchase', 'CancelCommoditiesPurchase',
            'SendSearchQuery', 'SendSellSearchQuery', 'PlaceBid', 'PostCommodity', 'PostItem', 'ReplicateItems'}) do
        if type(C_AuctionHouse[name]) == 'function' then
            pcall(hooksecurefunc, C_AuctionHouse, name, function(a, b)
                local mine = NS.House and NS.House.fromAddon and NS.House.fromAddon() or false
                hlog('call ' .. name .. (mine and '' or ' (by hand)'), type(a) == 'table' and (a.itemID or 'key') or a, b)
            end)
        end
    end
end)

-- The house's own state, for the report.
function D.houseState()
    local H = NS.House
    if not H then return nil end
    local q = H.quote
    return {open = H.open, neutral = H.neutral, market = H.market, home = H.home, checksLeft = H.checksLeft and H.checksLeft(),
        busy = H.busy and H.busy(), query = H.query and {key = H.query.key, at = H.query.at, kind = H.query.kind} or nil,
        quote = q and {key = q.key, qty = q.qty, at = q.at, how = q.how, total = q.total, unit = q.unit} or nil,
        confirming = H.confirming and true or nil, autoOff = H.autoOff, noQuote = U.copy(H.noQuote), clock = G.clock(),
        exec = NS.Exec.busy and {name = NS.Exec.busy.def.name, tries = NS.Exec.busy.tries, waitingPress = NS.Exec.busy.waitingPress} or nil}
end


---------------------------------------------------------------------------------------------------
-- FARM-39, a read-out (11-20: "is there nothing we do for mining or herbalism to like 'find it' when we are close? like
-- ping it? ... i don't want to have to stare at my mini map"): the minimap's herb and ore dots are closed to addons;
-- the newer client lists some world objects as vignettes (C_VignetteInfo) with their places. What it lists near him
-- is sampled every 3 s out of combat, one entry a new object (the last 40 kept, for Send debug), to learn whether
-- Forever's nodes are among them. Read only: nothing is shown or played.
D.VIG_EVERY, D.VIG_KEEP = 3, 40
D.vignettes, D.vigSeen, D.vigCalls = {}, {}, 0
function D.sampleVignettes()
    local V = rawget(_G, 'C_VignetteInfo')
    if type(V) ~= 'table' or type(V.GetVignettes) ~= 'function' then D.vigMissing = true; return end
    if G.call('UnitAffectingCombat', 'player') then return end
    D.vigCalls = D.vigCalls + 1
    local ok, list = pcall(V.GetVignettes)
    if not ok or type(list) ~= 'table' then return end
    local mapID = G.call('C_Map.GetBestMapForUnit', 'player')
    for _, guid in ipairs(list) do
        local ok2, info = pcall(V.GetVignetteInfo, guid)
        if ok2 and type(info) == 'table' then
            local id = tostring(info.objectGUID or guid)
            if not D.vigSeen[id] then
                D.vigSeen[id] = true
                local pos
                if mapID and type(V.GetVignettePosition) == 'function' then
                    local okp, p = pcall(V.GetVignettePosition, guid, mapID)
                    if okp and type(p) == 'table' and p.GetXY then
                        local x, y = p:GetXY()
                        pos = {x = x and math.floor(x * 1000) / 10, y = y and math.floor(y * 1000) / 10}
                    end
                end
                D.vignettes[#D.vignettes + 1] = {at = G.now(), name = info.name, atlas = info.atlasName, type = info.type or info.vignetteType,
                    minimap = info.onMinimap, worldmap = info.onWorldMap, object = info.objectGUID and tostring(info.objectGUID):match('^(%a+)') or nil,
                    map = mapID, pos = pos}
                while #D.vignettes > D.VIG_KEEP do table.remove(D.vignettes, 1) end
            end
        end
    end
end
if C_Timer and C_Timer.NewTicker then
    -- 11-28 ("drop as much as we can"): the vignette sampler (FARM-39) no longer runs
end
