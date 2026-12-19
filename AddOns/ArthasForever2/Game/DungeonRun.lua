-- DungeonRun: the dungeon module's game side (RULES.md QUEST-10b..f; 11-23: "this is a SEPARATE module just for
-- dungeons where you select the dungeon and just hit 'go'").
--   * QUEST-10c: Go on a dungeon (DR.go) keeps 'dungeonGo' for the character playing: what Go gathers now (Core/Dungeon.lua
--     DD.gather), weighed again as his log, his level or his finished quests change (with the quest router, QR.soon);
--     it ends by itself once nothing is left to gather, with Stop, or with another dungeon's Go.
--   * QUEST-10e: the dungeon he is in ('dungeonHere': the journal's names for the game's instance id, else its name);
--     each boss's kill there (the game's experience line) kept in the order met: 'dungeonWalk', the last run's order.
--   * QUEST-10f: the runs ('dungeonRuns'): counted on entering, the first entry after an hour out of it.
local _, NS = ...
local G = NS.Game
local DR = {}
NS.DungeonRun = DR

-- Its facts' kinds are the core's (Core/Dungeon.lua): the rules read them.

DR.RUN_GAP = 3600          -- QUEST-10f: an hour out of a dungeon makes the next entry a new run (ours)

local function store() return NS.store end
local function DD() return NS.DData end

-- Who he is, for the quests' rules (Find's, with his side and class tag).
function DR.who()
    local w = NS.Find and NS.Find.who and NS.Find.who() or {level = tonumber(G.call('UnitLevel', 'player')) or 1}
    w.side = NS.Find and NS.Find.side and NS.Find.side() or nil
    local _, cls = G.call('UnitClass', 'player')
    w.class = cls
    return w
end
-- His log by id: {[id] = entry}.
function DR.log()
    local s = store()
    local log = s and s:get('quests', G.charKey())
    local out = {}
    for _, e in ipairs(type(log) == 'table' and log.quests or {}) do if tonumber(e.id) then out[tonumber(e.id)] = e end end
    return out
end

---------------------------------------------------------------------------------------------------
-- QUEST-10g (11-24: "the dungeon GO NOW worked for like a second but then once we got close to the dungeon it wanted me
-- to go quest and pointed to my duskwood quests"): the dungeon he is on his way to, kept until he is inside it, he stops
-- it, or DR.TRIP_KEEP passes (Rules/Quest.lua leads him to its entrance).
DR.TRIP_KEEP = 3 * 3600     -- seconds (ours)
function DR.trip()
    local s = store()
    local t = s and s:get('dungeonTrip', G.charKey())
    if type(t) == 'table' and t.name and G.now() - (tonumber(t.at) or 0) <= DR.TRIP_KEEP then return t end
    return nil
end
function DR.startTrip(name)
    local s = store()
    if s and name then s:set('dungeonTrip', G.charKey(), {name = tostring(name), at = G.now()}) end
end
function DR.endTrip(say)
    local s = store()
    if not (s and s:get('dungeonTrip', G.charKey())) then return false end
    s:forget('dungeonTrip', G.charKey())
    if say then G.say(say) end
    return true
end

---------------------------------------------------------------------------------------------------
-- QUEST-10c: Go.
function DR.current()
    local s = store()
    local g = s and s:get('dungeonGo', G.charKey())
    return type(g) == 'table' and g.name and g or nil
end
-- Go on a dungeon (nil: Stop). Says what it does.
function DR.go(name)
    local s = store()
    if not s then return nil end
    if not name then
        local g = DR.current()
        s:forget('dungeonGo', G.charKey())
        DR.endTrip()                                                                     -- QUEST-10g
        if g then G.say('Go stopped: ' .. tostring(g.name) .. '.') end
        return nil
    end
    s:set('dungeonGo', G.charKey(), {name = name, at = G.now(), picks = {}, waits = {}, chain = {}})
    DR.startTrip(name)                                                                   -- QUEST-10g
    local g = DR.refresh(true)
    if g then
        G.say(string.format('Go: %s. %d to pick up%s; the To do leads.', name, #g.picks,
            #g.waits > 0 and (', ' .. #g.waits .. ' waiting for a level') or ''))
    end
    return g
end
-- Go weighed again (after the quest router, on his log, level and finished quests); it ends when nothing is left.
function DR.refresh(fresh)
    local g = DR.current()
    local D = DD()
    if not (g and D and D.loaded() and NS.QData and NS.QData.loaded()) then return nil end
    local log = DR.log()
    local out = D.gather(g.name, DR.who(), log)
    local working = false
    for id in pairs(out.chain) do
        local jq = D.journalQuest(g.name, id)
        if not jq and not D.ofQuest(id) then working = true end                -- a step in his log, not the dungeon's own
    end
    if #out.picks == 0 and not working then
        store():forget('dungeonGo', G.charKey())
        if not fresh then G.say(tostring(g.name) .. ': everything you can gather for it is in your log.') end
        if fresh then G.say(tostring(g.name) .. ': nothing to gather now.') end
        return nil
    end
    local rec = {name = g.name, at = g.at, picks = out.picks, waits = out.waits, chain = out.chain, weighed = G.now()}
    store():set('dungeonGo', G.charKey(), rec)
    return rec
end
-- The quests Go takes (QuestTalk accepts them, QUEST-07a).
function DR.takes(qid)
    local g = DR.current()
    for _, p in ipairs(g and g.picks or {}) do if p.id == tonumber(qid) then return true end end
    return false
end
function DR.takesTitle(title)
    local g = DR.current()
    local key = NS.U.titleKey(title)                                                   -- QUEST-21a
    for _, p in ipairs(g and g.picks or {}) do if key and NS.U.titleKey(p.title) == key then return true end end
    return false
end

---------------------------------------------------------------------------------------------------
-- QUEST-10e/f: the dungeon he is in, its runs and its bosses' order.
function DR.namesFor(id, zone)
    local D = DD()
    local data = NS.DungeonData
    local out = {}
    local byId = id and data and data.ids and data.ids[id]
    for _, d in ipairs(D and D.list() or {}) do
        local n = d.name
        if byId and (n == byId or n:find('^' .. byId:gsub('%p', '%%%0') .. ':')) then out[#out + 1] = n end
    end
    if #out == 0 and zone and zone ~= '' then
        for _, d in ipairs(D and D.list() or {}) do
            local n = d.name
            local plain = n:gsub('^Lower ', ''):gsub('^Upper ', ''):gsub(':.*$', '')
            if n == zone or plain == zone then out[#out + 1] = n end
        end
    end
    return out
end
function DR.where()
    local s = store()
    if not s then return end
    local me = G.charKey()
    local inside, kind = G.call('IsInInstance')
    local here = s:get('dungeonHere', me)
    if inside and (kind == 'party' or kind == 'raid') then
        local name, _, _, _, _, _, _, id = G.call('GetInstanceInfo')
        local names = DR.namesFor(tonumber(id), name)
        if #names == 0 then
            if here then s:forget('dungeonHere', me) end
            return
        end
        s:set('dungeonHere', me, {names = names, id = tonumber(id), zone = name, at = (type(here) == 'table' and here.at) or G.now()})
        -- QUEST-10g: inside the dungeon he was on his way to: the trip is done
        local trip = DR.trip()
        local J = trip and DD() and DD().entrance(trip.name)
        for _, n in ipairs(trip and names or {}) do
            if n == trip.name or (J and n == J.name) then DR.endTrip(); break end
        end
        local runs = s:get('dungeonRuns', me)
        runs = type(runs) == 'table' and NS.U.copy(runs) or {}
        for _, n in ipairs(names) do
            local r = type(runs[n]) == 'table' and runs[n] or {n = 0}
            if not r.inside and (not r.leftAt or G.now() - r.leftAt > DR.RUN_GAP or (r.n or 0) == 0) then
                r.n, r.start, r.walk = (r.n or 0) + 1, G.now(), {}
            end
            r.inside = true
            runs[n] = r
        end
        s:set('dungeonRuns', me, runs)
    elseif here then
        s:forget('dungeonHere', me)
        local runs = s:get('dungeonRuns', me)
        runs = type(runs) == 'table' and NS.U.copy(runs) or {}
        for n, r in pairs(runs) do
            if type(r) == 'table' and r.inside then r.inside, r.leftAt = nil, G.now() end
        end
        s:set('dungeonRuns', me, runs)
    end
end
-- A kill line inside: a boss of the dungeon he is in, kept in the order met (the run's, and the account's last order).
function DR.kill(text)
    local s = store()
    local here = s and s:get('dungeonHere', G.charKey())
    if not (type(here) == 'table' and NS.Pace and NS.Pace.parseKill) then return end
    local killed = NS.Pace.parseKill(text)
    if not killed then return end
    local name, boss = DD().bossNamed(here.names, killed)
    if not name then return end
    local me = G.charKey()
    local runs = NS.U.copy(s:get('dungeonRuns', me) or {})
    local r = type(runs[name]) == 'table' and runs[name] or {n = 1}
    r.walk = type(r.walk) == 'table' and r.walk or {}
    for _, b in ipairs(r.walk) do if b == boss then return end end
    r.walk[#r.walk + 1] = boss
    runs[name] = r
    s:set('dungeonRuns', me, runs)
    if #r.walk >= 2 then
        local all = NS.U.copy(s:get('dungeonWalk', 'account') or {})
        all[name] = {order = NS.U.copy(r.walk), at = G.now()}
        s:set('dungeonWalk', 'account', all)
    end
end
function DR.walked(name)
    local s = store()
    local all = s and s:get('dungeonWalk', 'account')
    return type(all) == 'table' and type(all[name]) == 'table' and all[name].order or nil
end
function DR.runs()
    local s = store()
    local r = s and s:get('dungeonRuns', G.charKey())
    return type(r) == 'table' and r or {}
end

-- The board for the character playing (UI/DungeonsTab.lua, /af dungeons).
function DR.board()
    local D = DD()
    if not (D and D.loaded() and NS.QData and NS.QData.loaded()) then return {} end
    return D.board(DR.who(), DR.log(), DR.runs())
end

function DR.debug()
    local s = store()
    local me = G.charKey()
    return {go = s and s:get('dungeonGo', me), here = s and s:get('dungeonHere', me), runs = s and s:get('dungeonRuns', me),
        walk = s and s:get('dungeonWalk', 'account'), source = NS.DungeonData and NS.DungeonData.source}
end

G.on('PLAYER_ENTERING_WORLD', function() pcall(DR.where) end)                 -- Q-MAP-02
G.on('ZONE_CHANGED_NEW_AREA', function() pcall(DR.where) end)
G.on('CHAT_MSG_COMBAT_XP_GAIN', function(_, text) pcall(DR.kill, text) end)
