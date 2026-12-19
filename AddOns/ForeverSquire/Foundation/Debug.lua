-- ForeverSquire foundation: Debug (squire/spec/foundation.md).
-- Send debug: a report with one section per module, every version, the errors, the repeating timers, the deliveries
-- that stormed, the sections over their limit and the session recording; then a reload so the game writes the file.
-- Also the read-outs in chat (DATA-16: /fs why, gear, room, bank, poisons), so her copy can be checked from his PC, and
-- the trip log (UI-42: each new place the way leads to, with its row, its why and the stop's other rows).
local _, FS = ...
local Debug = FS.module('Debug', {
    job = 'Send debug: one section a module, every version, the errors and the session recording; read-outs in chat.',
    always = true,
    saved = {version = 1, limit = 8000000},
    logs = {trips = 60},
})
FS.debug = Debug
Debug.LED = 1.5              -- UI-42a: a leg is logged once it has led 1.5 s (ours)
Debug.HERE = 10              -- UI-42c, 42d: yards that count as standing at a row's place (ours)
Debug.SAY_MAX = 8            -- DATA-16: lines a read-out says at most (ours)
Debug.TRIPS_SHOWN = 20       -- UI-42: the last trips in the report

-- 11-29: ForeverSquire's slowest frames (Core's frame costs), this session's after the earlier sessions', the newest
-- FS.SLOW_KEPT; kept across a reload, so Send debug's own reload carries them.
local earlier
function Debug.slowFrames()
    if earlier == nil then
        local s = Debug:saved()
        earlier = s and type(s.slow) == 'table' and s.slow or {}
    end
    local out = {}
    for _, f in ipairs(earlier) do out[#out + 1] = f end
    if FS.keepSlowNow then FS.keepSlowNow() end                    -- OTHER-11i: the frame under way, written now
    for _, f in ipairs(FS.slowFrames) do out[#out + 1] = f end
    while #out > FS.SLOW_KEPT do table.remove(out, 1) end
    return out
end
Debug.def.beforeSave = function(m)
    local s = m:saved()
    if s then s.slow = Debug.slowFrames() end
end

-- OTHER-14d, 14e, 14j, 14l rebuilt (11-30: "when lenna abandons quests it causes oneforall to causes errors and force to
-- disable"; ArthasForever2 had them, ForeverSquire never did): every action the game blocks or forbids, any addon's, is
-- kept in the saved file (the last Debug.BLOCKS_KEPT) with this addon's own actions of the Debug.TRAIL seconds before
-- (the recorder's); the first one of a session in this addon's name, or in the gamepad interface style in any addon's,
-- switches the game's taint log on (taintLog 1) and says in chat: press Ignore, not Disable, then /reload.
Debug.BLOCKS_KEPT, Debug.TRAIL = 40, 30
local blockSaid = false
local function trail()
    local d = FS.recorder.dump()
    local out = {}
    for _, e in ipairs(d.entries or {}) do
        if e.k == 'action' and d.now - e.t <= Debug.TRAIL then
            local args = {}
            for i = 1, (e.a and e.a.n or 0) do args[#args + 1] = tostring(e.a[i]) end
            out[#out + 1] = string.format('%.1f s before: %s %s', d.now - e.t, e.e, table.concat(args, ' '))
        end
    end
    return out
end
-- OTHER-14s (12-03, Lenna's PC: "lennas computer keeps forcing her to disable shortest path addon ... it gets stuck in
-- this loop and starats spamming"; his "2. yes" to switching it off by itself for gamepad players): in the gamepad
-- interface style, a block in Shortest Path's name or its library's (ForeverCore: 36 of her 36 blocks, 12-02 and 12-03)
-- turns both off in the game's AddOns list from the next reload, OTHER-17's way; one chat line says so. Our arrow and
-- our own flight legs lead without them (ROUTE-01a, 01c).
Debug.SPF_ADDONS = {'ShortestPathForever', 'ForeverCore'}
local spfOff = false
function Debug.spfBlocked(addon)
    if spfOff or not FS.game.gamepad() then return false end
    local hit = false
    for _, a in ipairs(Debug.SPF_ADDONS) do if tostring(addon) == a then hit = true end end
    if not hit then return false end
    spfOff = true
    local done = {}
    for _, a in ipairs(Debug.SPF_ADDONS) do if FS.game.disableAddon(a) then done[#done + 1] = a end end
    local s = Debug:saved()
    if s then s.spfOff = {at = FS.game.time(), addon = tostring(addon), off = done} end
    if #done > 0 then
        FS.game.say('The game keeps blocking Shortest Path in gamepad play, so Shortest Path and ForeverCore are switched '
            .. 'off from your next reload. On its box press Ignore, then type /reload: our arrow and flights lead without '
            .. 'them (OTHER-14s).')
    else
        FS.game.say('The game keeps blocking Shortest Path in gamepad play. Switch Shortest Path Forever and ForeverCore '
            .. 'off in the AddOns list, then /reload (OTHER-14s).')
    end
    return true
end
for _, ev in ipairs({'ADDON_ACTION_BLOCKED', 'ADDON_ACTION_FORBIDDEN'}) do
    Debug:listen(ev, function(addon, fn)
        local s = Debug:saved()
        if not s then return end
        s.blocks = type(s.blocks) == 'table' and s.blocks or {}
        local here = FS.ask('Travel', 'here') or {}
        table.insert(s.blocks, {at = FS.game.time(), kind = ev, addon = tostring(addon), fn = tostring(fn),
                                combat = FS.game.inCombat() or nil, gamepad = FS.game.gamepad() or nil, map = here.map,
                                zone = here.zone, ours = trail()})
        while #s.blocks > Debug.BLOCKS_KEPT do table.remove(s.blocks, 1) end
        local mine = tostring(addon) == 'ForeverSquire'
        local spf = Debug.spfBlocked(addon)                                                    -- OTHER-14s
        if not blockSaid and (mine or FS.game.gamepad()) then
            blockSaid = true
            if FS.game.setCVar then FS.game.setCVar('taintLog', '1') end
            if not spf then
                FS.game.say(string.format('The game blocked %s (%s). On its box press Ignore, not Disable, then type /reload '
                    .. '(OTHER-14e, 14j).', tostring(addon), tostring(fn)))
            end
        end
    end)
end

local function lastTrips()
    local log = Debug.section and Debug.section.logs and Debug.section.logs.trips or {}
    local out = {}
    for i = math.max(1, #log - Debug.TRIPS_SHOWN + 1), #log do out[#out + 1] = log[i] end
    return out
end

function Debug.report()
    local game = FS.game
    local r = {
        at = game.time(),
        version = game.version(),
        character = game.me(),
        gameRealm = game.gameRealm and game.gameRealm(),             -- OTHER-11am: empty on his client
        gamepad = game.gamepad(),
        halted = FS.halted,
        modules = {},
        errors = {},
        repeaters = FS.sched.repeaterList(),
        storms = FS.bus.storms,
        sizes = FS.saved.sizes(),
        overLimit = FS.saved.overLimit(),
        importWaiting = FS.saved.importWaiting(),
        session = FS.recorder.dump(),
        slowFrames = Debug.slowFrames(),
        trips = lastTrips(),                                          -- UI-42
        blocks = (Debug:saved() or {}).blocks,                        -- OTHER-14d, 14l
        spfOff = (Debug:saved() or {}).spfOff,                        -- OTHER-14s
        rest = {now = FS.fieldRest and FS.fieldRest() or false, why = FS.restWhy, since = FS.restSince},   -- OTHER-11e
    }
    for i, e in ipairs(FS.errors) do r.errors[i] = e end
    for _, info in ipairs(FS.moduleList()) do
        local section = {state = info.state, job = info.job, stoppedBy = info.stoppedBy,
                         taskMs = FS.sched.used[info.name]}
        if info.name ~= 'Debug' then
            local own = FS.ask(info.name, 'debug')
            if own ~= nil then section.own = own end
        end
        r.modules[info.name] = section
    end
    return r
end

-- The app has the report: it goes from the saved file (the spec: kept only until the app has it).
-- OTHER-14q (11-30 later: Lenna pressed Send debug twice, for the leather and for the gizmos, and only the second
-- reached the app: one report was kept, the second over the first): the last Debug.KEEP reports wait until the app has
-- each one; `report` is the newest (the app before this read only that one).
Debug.KEEP = 3
Debug:listen('Desktop link.acked', function(what, at)
    local saved = Debug:saved()
    if what ~= 'debug' or not saved then return end
    if saved.report and saved.report.at == at then saved.report = nil end
    for i = #(saved.reports or {}), 1, -1 do
        if saved.reports[i].at == at then table.remove(saved.reports, i) end
    end
end)

function Debug.send()
    local saved = Debug:saved()
    if saved then
        local r = Debug.report()
        saved.reports = type(saved.reports) == 'table' and saved.reports or {}
        if saved.report and saved.report.at and saved.report.at ~= r.at then           -- one the app has not taken yet
            local known = false
            for _, x in ipairs(saved.reports) do if x.at == saved.report.at then known = true end end
            if not known then table.insert(saved.reports, saved.report) end
        end
        table.insert(saved.reports, r)
        while #saved.reports > Debug.KEEP do table.remove(saved.reports, 1) end
        saved.report = r
    end
    FS.game.say('debug report saved; reloading so the game writes it')
    FS.game.reload()
end

------------------------------------------------------------------------------------------------------ the trip log
-- UI-42 (11-17: "look at my trip history"), 42a, 42c, 42f: each new place the way leads to (the Director's `leading`),
-- once it has led 1.5 s: where, the row, its owner and why, the other rows at that stop, and the row done where he stood
-- just before. The last leg is kept over a reload, so one walk is one entry. A read-out: it changes nothing.
local lastRows = {}          -- the rows of the last list, by id
local doneHere               -- UI-42c: the row that left the list while he stood at its place
local pendingLeg

local function sigOf(p) return p and string.format('%s:%.1f:%.1f', tostring(p.map), p.x or 0, p.y or 0) or nil end
local function placeWords(p)
    if not p then return nil end
    return string.format('%s map %s (%.1f, %.1f)', tostring(p.name or ''), tostring(p.map), p.x or 0, p.y or 0)
end
local function sameStop(a, b)
    if not (a and b) then return false end
    if a.npc and b.npc then return a.npc == b.npc end
    return a.map == b.map and math.abs((a.x or 0) - (b.x or 0)) < 0.5 and math.abs((a.y or 0) - (b.y or 0)) < 0.5
end

function Debug.noteLeg(r)
    local s = Debug:saved()
    if not (s and r and r.place) then return end
    local sig = (r.id or '?') .. '@' .. sigOf(r.place)
    if s.lastLeg == sig then return end                               -- UI-42f: the same walk, a reload between
    s.lastLeg = sig
    local others = {}
    for id, row in pairs(lastRows) do
        if id ~= r.id and sameStop(row.place, r.place) then others[#others + 1] = row.words end
    end
    table.sort(others)
    Debug:log('trips', {at = FS.game.time(), id = r.id, owner = r.owner, words = r.words, why = r.why,
                        place = placeWords(r.place), others = #others > 0 and table.concat(others, '; ') or nil,
                        doneHere = doneHere, picked = r.picked or nil, asked = r.asked or nil})
    doneHere = nil
end

local function listChanged(rows)
    local now = {}
    for _, r in ipairs(rows or {}) do if r.id then now[r.id] = r end end
    for id, r in pairs(lastRows) do                                  -- UI-42c: a row done where he stands
        if not now[id] and r.place then
            local d = FS.ask('Travel', 'yards', r.place)
            if d and d <= Debug.HERE then doneHere = r.words end
        end
    end
    lastRows = now
    local lead = FS.ask('Director', 'leading')
    if not (lead and lead.place) then pendingLeg = nil; return end
    local sig = (lead.id or '?') .. '@' .. sigOf(lead.place)
    if pendingLeg and pendingLeg.sig == sig then return end
    local s = Debug:saved()
    if s and s.lastLeg == sig then pendingLeg = nil; return end
    local token = {sig = sig}
    pendingLeg = token
    Debug:after(Debug.LED, function()                                 -- UI-42a: it has led 1.5 s
        if pendingLeg ~= token then return end
        pendingLeg = nil
        local still = FS.ask('Director', 'leading')
        if still and still.place and ((still.id or '?') .. '@' .. sigOf(still.place)) == sig then Debug.noteLeg(still) end
    end, 'trip log')
end
Debug:listen('Director.list', listChanged)
Debug:answer('trips', lastTrips)

------------------------------------------------------------------------------------------------------- read-outs
-- DATA-16 (11-13, 11-15: "doesn't tell her to sell the extra gear and its still asking her to buy an arlight spanner"):
-- what the addon does and why, in chat, from the modules' own asks.
local function say(t) FS.game.say(t) end
local function nameOf(item) return FS.ask('Item data', 'name', FS.game.itemId(item)) or tostring(item) end
local function sayLines(head, lines)
    say(head)
    for i, l in ipairs(lines) do
        if i > Debug.SAY_MAX then say('  \226\128\166 and ' .. (#lines - Debug.SAY_MAX) .. ' more'); break end
        say('  ' .. l)
    end
end
local function rowWords(r)
    local t = tostring(r.words) .. ' [' .. tostring(r.owner) .. ', ' .. tostring(r.urgency or r.kind) .. ']'
    if r.why then t = t .. ': ' .. tostring(r.why) end
    if r.wait then t = t .. ' (not now: ' .. tostring(r.wait) .. ')' end
    if r.minutes then t = t .. string.format(' (%.1f min)', r.minutes) end
    return t
end
local function lower(s) return tostring(s or ''):lower() end

-- /fs why: the top row, or the row whose words hold what he typed; else an item in his bags of that name: its fate in
-- Bags' plan, who claims it and who stocks it.
function Debug.why(words)
    words = lower(words):gsub('^%s+', ''):gsub('%s+$', '')
    local rows, _, quick, top = FS.ask('Director', 'list')
    rows = rows or {}
    if words == '' then
        local r
        for _, x in ipairs(rows) do if x.id == top then r = x end end
        r = r or rows[1] or quick
        if not r then say('Why: the To do list is empty.'); return end
        say('Why: ' .. rowWords(r))
        return r
    end
    for _, r in ipairs(rows) do
        if lower(r.words):find(words, 1, true) then say('Why: ' .. rowWords(r)); return r end
    end
    if quick and lower(quick.words):find(words, 1, true) then say('Why: ' .. rowWords(quick)); return quick end
    local lines, item = {}, nil
    for _, f in ipairs(FS.ask('Bags', 'fates') or {}) do
        local n = nameOf(f.item)
        if lower(n):find(words, 1, true) then
            item = item or f.item
            lines[#lines + 1] = string.format('%s x%d (bag %s slot %s): %s%s', n, f.count or 1, tostring(f.bag), tostring(f.slot),
                tostring(f.fate), f.why and (', ' .. tostring(f.why)) or '')
        end
    end
    if item then
        for _, name in ipairs(FS.answering('claims')) do
            for _, c in ipairs(FS.ask(name, 'claims', FS.game.me()) or {}) do
                if tostring(c.item) == tostring(item) or tostring(c.item) == tostring(FS.game.itemId(item)) then
                    lines[#lines + 1] = 'kept by ' .. name .. ': ' .. tostring(c.count or 'all') .. ' ' .. tostring(c.where or '')
                        .. (c.never and (' (never ' .. table.concat(c.never, ', ') .. ')') or '') .. (c.why and (': ' .. c.why) or '')
                end
            end
        end
        sayLines('Why, ' .. nameOf(item) .. ':', lines)
        return lines
    end
    say('Why: no row and nothing in your bags matches "' .. words .. '".')
end

function Debug.gear()
    local spec = FS.ask('Gear', 'spec')
    local lines = {}
    if spec then
        lines[#lines + 1] = 'spec: ' .. tostring(spec.name or (spec.tree and ('tree ' .. spec.tree)) or 'not known yet (no talents read)')
            .. (spec.picked and ' (picked in Settings)' or ' (from talents)')
    end
    for _, x in ipairs(FS.ask('Gear', 'wear') or {}) do
        lines[#lines + 1] = string.format('put on %s (%s): %s better', nameOf(x.item), tostring(x.slot),
            x.gain and string.format('%d%%', math.floor(x.gain * 100 + 0.5)) or '?')
    end
    for _, x in ipairs(FS.ask('Gear', 'learn') or {}) do lines[#lines + 1] = 'learn first: ' .. tostring(x.words or x.skill or x.item) end
    for _, b in ipairs(FS.ask('Gear', 'houseBuys') or {}) do
        lines[#lines + 1] = 'at the house: ' .. tostring(b.words or nameOf(b.item)) .. (b.why and (': ' .. b.why) or '')
    end
    if #lines == 0 then lines[1] = 'nothing to put on, learn or buy' end
    sayLines('Gear:', lines)
    return lines
end

function Debug.room()
    local free, total = FS.ask('Characters', 'free')
    local by, lines = {}, {}
    for _, f in ipairs(FS.ask('Bags', 'fates') or {}) do
        if f.fate ~= 'keep' then
            by[f.fate] = by[f.fate] or {}
            table.insert(by[f.fate], nameOf(f.item) .. (f.count and f.count > 1 and (' x' .. f.count) or ''))
        end
    end
    local fates = {}
    for fate in pairs(by) do fates[#fates + 1] = fate end
    table.sort(fates)
    for _, fate in ipairs(fates) do lines[#lines + 1] = fate .. ': ' .. table.concat(by[fate], ', ') end
    if #lines == 0 then lines[1] = 'everything in the bags is kept' end
    sayLines('Room: ' .. tostring(free or '?') .. ' free' .. (total and (' of ' .. total) or ''), lines)
    return lines
end

function Debug.bank()
    local lines = {}
    for _, t in ipairs(FS.ask('Bank', 'takes') or {}) do
        lines[#lines + 1] = 'take ' .. nameOf(t.item) .. ' x' .. tostring(t.count or t.want or '?') .. (t.why and (': ' .. t.why) or '')
    end
    for _, p in ipairs(FS.ask('Bank', 'puts') or {}) do
        lines[#lines + 1] = 'put away ' .. nameOf(p.item) .. ' x' .. tostring(p.count or p.move or '?') .. (p.why and (': ' .. p.why) or '')
    end
    if #lines == 0 then lines[1] = 'nothing to take out or put away' end
    sayLines('Bank:', lines)
    return lines
end

-- /fs poisons (and /fs stock <module>): what a module wants held, against what is held.
function Debug.stock(owner)
    local lines = {}
    for _, s in ipairs(FS.ask(owner, 'stock', FS.game.me()) or {}) do
        local bags = FS.ask('Characters', 'count', tostring(s.item), 'bags') or 0
        local bank = FS.ask('Characters', 'count', tostring(s.item), 'bank') or 0
        lines[#lines + 1] = string.format('%s: %d in the bags (wants %s), %d in the bank (wants %s)%s', nameOf(s.item), bags,
            tostring(s.bags or 0), bank, tostring(s.bank or 0), s.why and (': ' .. s.why) or '')
    end
    if #lines == 0 then lines[1] = 'nothing wanted' end
    sayLines(owner .. ':', lines)
    return lines
end

-- OTHER-20 (12-03, "go through all my graphics settings and lower them so i can have you run non stop and play the game
-- well"): /fs graphics low sets the game's graphics menu lower, out of a fight, keeping what each was; /fs graphics undo
-- puts them back. Only his typing does it: nothing sets a graphics setting by itself (Lenna's copy never changes). The
-- values are the menu's own (StutterAlert's GraphicsInfo.lua, copied from Blizzard's settings code for Forever's
-- client); a setting this client lacks is left alone, and the raid copy of each (RAID...) is set the same.
Debug.LOW_GRAPHICS = {
    {'graphicsQuality', '3', 'base 4 of 10'},              -- first: the settings after it are set as said
    {'graphicsShadowQuality', '0', 'shadows Low'},
    {'graphicsLiquidDetail', '0', 'liquid Low'},
    {'graphicsPBRLiquidDetail', '0', 'water Low'},
    {'graphicsParticleDensity', '0', 'particles Low'},
    {'graphicsSSAO', '0', 'SSAO off'},
    {'graphicsDepthEffects', '0', 'depth effects off'},
    {'graphicsComputeEffects', '0', 'compute effects Low'},
    {'graphicsSpellDensity', '0', 'spell density Essential'},
    {'graphicsProjectedTextures', '0', 'projected textures off'},
    {'graphicsLightMode', '0', 'lighting Fair'},
    {'graphicsViewDistance', '0', 'view distance 1 of 10'},
    {'graphicsEnvironmentDetail', '2', 'environment 3 of 10'},
    {'graphicsGroundClutter', '1', 'ground clutter 2 of 10'},
    -- 12-03, "yes" to a 60 fps cap while Claude runs beside the game: the menu's Max Foreground FPS (its value, then
    -- its checkbox; StutterAlert reads the same two)
    {'maxFPS', '60', '60 fps cap'},
    {'useMaxFPS', '1'},
}
-- Kept as they were (set again after the base, which may move them): textures cost only video memory and are most of
-- the look; the target outline helps him see what he is on.
Debug.KEPT_GRAPHICS = {'graphicsTextureResolution', 'graphicsOutlineMode'}

local function graphicsNames()
    local out = {}
    for _, e in ipairs(Debug.LOW_GRAPHICS) do out[#out + 1] = {e[1], e[2]} end
    for _, name in ipairs(Debug.KEPT_GRAPHICS) do out[#out + 1] = {name} end
    return out
end
function Debug.graphics(how)
    local game = FS.game
    if game.inCombat() then say('Not in a fight: /fs graphics ' .. how .. ' again after it.') return end
    local s = Debug:saved()
    if how == 'undo' then
        local before = s and s.graphicsBefore
        if not before then say('Nothing to put back: /fs graphics low was not used.') return end
        local n = 0
        for _, e in ipairs(graphicsNames()) do
            for _, name in ipairs({e[1], 'RAID' .. e[1]}) do
                if before[name] ~= nil then game.setCVarText(name, before[name]); n = n + 1 end
            end
        end
        s.graphicsBefore = nil
        say(string.format('Graphics put back as they were (%d settings).', n))
        return
    end
    local before, kept = {}, {}
    for _, e in ipairs(graphicsNames()) do
        for _, name in ipairs({e[1], 'RAID' .. e[1]}) do
            local v = game.cvarText(name)
            if v ~= nil then before[name] = v end
        end
    end
    for _, name in ipairs(Debug.KEPT_GRAPHICS) do kept[name] = before[name] end
    local set, missed, said = 0, {}, {}
    local function put(name, value)
        if before[name] == nil then return false end             -- not a setting on this client
        game.setCVarText(name, value)
        local now = game.cvarText(name)
        if now ~= nil and tonumber(now) == tonumber(value) then return true end
        missed[#missed + 1] = string.format('%s (wants %s, reads %s)', name, value, tostring(now))
        return false
    end
    for _, e in ipairs(Debug.LOW_GRAPHICS) do
        if before[e[1]] ~= nil and e[3] then said[#said + 1] = e[3] end
        if put(e[1], e[2]) then set = set + 1 end
        if put('RAID' .. e[1], e[2]) then set = set + 1 end
    end
    for _, name in ipairs(Debug.KEPT_GRAPHICS) do
        if kept[name] ~= nil then put(name, kept[name]); put('RAID' .. name, before['RAID' .. name]) end
    end
    if s then                                     -- a second low keeps the first values, adding any setting new since
        s.graphicsBefore = s.graphicsBefore or {}
        for k, v in pairs(before) do if s.graphicsBefore[k] == nil then s.graphicsBefore[k] = v end end
    end
    say(string.format('Graphics lowered (%d settings): %s; textures and outlines kept. /fs graphics undo puts them back.',
        set, table.concat(said, ', ')))
    if #missed > 0 then say('Did not take: ' .. table.concat(missed, '; ')) end
end

Debug.HELP = '/fs debug saves a debug report and reloads;  /fs why [a row or an item], /fs gear, /fs room, /fs bank, '
    .. '/fs poisons, /fs stock <module> say what it does and why;  /fs setup  the setup check;  /fs settings;  /fs window;  '
    .. '/fs chars  your characters;  /fs graphics low (or undo)  the graphics menu lower;  '
    .. '/fs talents <class>  saves that class\'s talent text from the game and reloads'
-- OTHER-21: a class's talent text; a talent whose spell the game had not loaded yet is read again 2 s later (up to 3
-- reads), and text an earlier read found is kept; then saved and reloaded so the game writes it.
Debug.TALENT_READS, Debug.TALENT_WAIT = 3, 2
function Debug.talents(cls, read)
    local got, why = FS.game.talentTexts(cls)
    if not got then say('Talent text not read: ' .. tostring(why)); return end
    local old = Debug:saved().talentText
    if type(old) == 'table' and old.class == got.class and type(old.rows) == 'table' then
        local before = {}
        for _, r in pairs(old.rows) do if type(r) == 'table' and r.node and type(r.texts) == 'table' and r.texts[1] then before[r.node] = r.texts end end
        got.missing = 0
        for _, r in ipairs(got.rows) do
            if not r.texts[1] and before[r.node] then r.texts = before[r.node] end
            if not r.texts[1] then got.missing = got.missing + 1 end
        end
    end
    if (got.missing or 0) > 0 and read < Debug.TALENT_READS then
        say(string.format('Talent text: %d still loading in the game; reading again in %d s.', got.missing, Debug.TALENT_WAIT))
        Debug:after(Debug.TALENT_WAIT, function() Debug.talents(cls, read + 1) end, 'talents')
        return
    end
    -- OTHER-21a (12-05: "do the same talent analysis for my ret paladin"): his own class read on him also keeps the
    -- talents he has now (the build goes on from there)
    local me = FS.game.player() or {}
    if me.class == got.class then
        local now = FS.game.talentNow(me.level)
        if now then
            got.mine = {}
            for name, n in pairs(now.nodes) do if (n.rank or 0) > 0 then got.mine[name] = n.rank end end
            got.level, got.free = me.level, now.free
        end
    end
    Debug:saved().talentText = got
    -- 12-05 (his error: "tried to call the protected function 'reload()'"): the game reloads only on his own press, so
    -- a read again on the timer asks him to type /reload
    local head = string.format('Talent text for %s saved: %d talents%s', got.class, #got.rows,
        (got.missing or 0) > 0 and string.format(' (%d without text)', got.missing) or '')
    if read > 1 then say(head .. '. Type /reload so the game writes it.'); return end
    say(head .. '; reloading so the game writes it.')
    FS.game.reload()
end

Debug:slash('fs', function(msg)
    msg = tostring(msg or '')
    local word, rest = msg:lower():match('^%s*(%S*)%s*(.-)%s*$')
    if word == 'debug' then
        Debug.send()
    elseif word == 'settings' then
        Debug:announce('settings')
    elseif word == 'setup' then                       -- OTHER-16: the setup check (UI/SettingsPanel.lua)
        Debug:announce('setup')
    elseif word == 'window' then                       -- the big window (UI/BigWindow.lua), on a page when one is named
        Debug:announce('window', msg:lower():match('^%s*%S+%s+(%S+)'))
    elseif word == 'chars' then                        -- UI-53: "Your characters" (UI/Characters.lua)
        Debug:announce('chars')
    elseif word == 'why' then Debug.why(rest)
    elseif word == 'gear' then Debug.gear()
    elseif word == 'room' then Debug.room()
    elseif word == 'bank' then Debug.bank()
    elseif word == 'poisons' then Debug.stock('Rogue')
    elseif word == 'graphics' and (rest == 'low' or rest == 'undo') then Debug.graphics(rest)
    elseif word == 'talents' then                      -- OTHER-21: a class's talent text, as the game tells it
        Debug.talents(rest ~= '' and rest or ((FS.game.player() or {}).class or ''), 1)
    elseif word == 'stock' and rest ~= '' then
        local name
        for _, m in ipairs(FS.moduleList()) do if m.name:lower() == rest then name = m.name end end
        if name then Debug.stock(name) else say('No module named "' .. rest .. '".') end
    else
        say(Debug.HELP)
    end
end)
