-- Boot: the store from the saved file, the readers, the action runner's events, and /af.
local ADDON, NS = ...
local G, U = NS.Game, NS.U

G.on('ADDON_LOADED', function(_, name)
    if name ~= ADDON then return end
    ArthasForever2DB = ArthasForever2DB or {}
    -- UI-46: what the saved file keeps of snapshots and debug reports is trimmed as it loads (each ~7 MB of tables)
    for _, k in ipairs({'snaps', 'debug'}) do
        local list, keep = ArthasForever2DB[k], k == 'snaps' and (NS.Snapshot and NS.Snapshot.KEEP or 1) or 1
        if type(list) == 'table' then while #list > keep do table.remove(list) end end
    end
    -- OTHER-11b (11-22: "why is our addon in game memory 250MB?"): a debug report's copy of the facts (about 20 MB in
    -- memory) is kept a day, the report's own lines stay; a plan snapshot older than a day goes (about 15 MB)
    local now = G.now()
    for _, r in ipairs(type(ArthasForever2DB.debug) == 'table' and ArthasForever2DB.debug or {}) do
        if type(r) == 'table' and r.snapshot and (r.at or 0) < now - 86400 then r.snapshot, r.snapshotAged = nil, true end
    end
    local snaps = ArthasForever2DB.snaps
    if type(snaps) == 'table' then
        for i = #snaps, 1, -1 do
            if type(snaps[i]) ~= 'table' or (snaps[i].now or 0) < now - 86400 then table.remove(snaps, i) end
        end
    end
    NS.store = NS.Store.new(ArthasForever2DB, G.now)
    pcall(G.dropBlankRealm, NS.store)                              -- OTHER-15: an empty realm's duplicate goes
    -- a log is no fact the plan reads (no rule reads one): its lines never rebuild the plan (11-17: every leg
    -- of the arrow, every farm entry and every chat line did)
    NS.store:onChange(function(kind)                                                      -- OTHER-14c: by kind
        if not tostring(kind):find('^log:') and not NS.Sched.QUIET_KINDS[kind] then NS.Sched.dirty(kind) end   -- QUEST-13j
    end)
    NS.Readers.register()
    for _, fn in ipairs(NS.onLoad or {}) do pcall(fn, NS.store) end
    NS.Exec.env = {
        now = G.clock,
        say = G.say,
        -- UI-46 (11-17 stutter report: 254-298 ms frames on UI_ERROR_MESSAGE, a vendor or the mail refusing with the
        -- bags full): a give-up is a log line, never a snapshot (that rebuilt the plan at once and copied every fact
        -- it read in one frame); Send debug takes the snapshot when he reports something
        onGiveUp = function(action, _, why, busy)
            pcall(function() NS.store:append('giveup', {action = action, why = tostring(why), char = G.charKey()}) end)
            -- UI-08d: a single action a press started, given up: that row greys with the game's answer
            if type(busy) == 'table' and busy.row and NS.Act and NS.Act.refuse then pcall(NS.Act.refuse, busy.row, why) end
        end,
    }
end)

-- Reference data: the guide (pfQuest and VMaNGOS, this faction's NPCs only, DATA-09) and the
-- desktop's price feed for this market. Each table is its own reference, so a snapshot keeps only
-- the rows its plan read.
-- DATA-19 (11-23: QuestieDB's Forever build: "if what we are using is old or questionable replace it with Queste"):
-- an NPC the classic guide and QuestieDB both know stands where QuestieDB says, of the side it says, everywhere the
-- guide is read (the trips, the trainers, the vendors, Find); the guide's zones gain the maps QuestieDB names.
function NS.mergeQuestie(g)
    local q = NS.QuestieData
    if not (type(g) == 'table' and type(q) == 'table' and type(q.npcs) == 'table') or g.questieMerged then return 0 end
    g.questieMerged = true
    g.zones, g.npcs = g.zones or {}, g.npcs or {}
    local zi = {}
    for i, z in ipairs(g.zones) do zi[z[2]] = i end
    local function zoneIndex(map)
        if not zi[map] then
            local info = G.call('C_Map.GetMapInfo', map)
            g.zones[#g.zones + 1] = {type(info) == 'table' and info.name or ('Map ' .. tostring(map)), map}
            zi[map] = #g.zones
        end
        return zi[map]
    end
    local n = 0
    for npc, row in pairs(q.npcs) do
        local e = g.npcs[npc]
        if e and row[4] and row[5] and row[6] then
            e[2], e[3], e[4], e[5] = row[3], zoneIndex(row[4]), row[5], row[6]
            n = n + 1
        end
    end
    return n
end

function NS.loadRefs(store)
    local g = NS.GuideData
    pcall(NS.mergeQuestie, g)                                                  -- DATA-19
    -- QUEST-06a: the NPCs he has talked to (Find's sightings, UI-44b), so a quest's turn-in is where he saw it first
    if NS.Find and NS.Find.seenNpcs then store:addRef('seen.npcs', NS.Find.seenNpcs(), 'live') end
    if g then
        for _, name in ipairs({'npcs', 'prices', 'trainers', 'lessons', 'bags', 'petfood', 'zones', 'places'}) do
            store:addRef('guide.' .. name, g[name] or {}, 'guide')
        end
        -- this faction's NPCs, and the neutral towns' (side "AH": Booty Bay, Gadgetzan; DATA-10)
        local side = G.call('UnitFactionGroup', 'player') == 'Horde' and 'H' or 'A'
        local sells = {}
        for npc, list in pairs(g.vendors or {}) do
            local n = g.npcs and g.npcs[npc]
            if n and tostring(n[2]):find(side, 1, true) then
                local z = g.zones and g.zones[n[3]]
                local place = z and {map = z[2], x = n[4] / 100, y = n[5] / 100, zone = z[1]} or nil
                for _, it in ipairs(list) do
                    local id = math.abs(it)
                    sells[id] = sells[id] or {}
                    table.insert(sells[id], {npc = npc, name = n[1], limited = it < 0 or nil, place = place})
                end
            end
        end
        for _, list in pairs(sells) do table.sort(list, function(a, b) return a.npc < b.npc end) end
        store:addRef('guide.sells', sells, 'guide')
    end
    if NS.NodeData then store:addRef('guide.nodes', NS.NodeData, 'nodes') end      -- gathering nodes by zone (step D)
    -- OTHER-02, OTHER-02c (11-20): one addon; the old one and its Data.lua are deleted (install_addon.purge_old)
    local feed = ArthasForever2Data
    local prices = feed and feed.prices and feed.prices[G.market()]
    store:addRef('prices', prices or {}, feed and feed.generated)
end

-- The action runner hears its confirming events, and a ticker turns silence into a retry.
-- UI-47 (11-23, the whole-process review: "seems like you are patchin instead of looking at the whole process"): what
-- the arrow, the companion and the trips of ours hold for the moment (NS.keepers) is written at each /reload or logout
-- and taken back at the next login of that character within NS.KEEP_FOR seconds.
NS.KEEP_FOR = 1800
G.on('PLAYER_LOGOUT', function()
    if type(ArthasForever2DB) ~= 'table' then return end
    if type(ArthasForever2DB.keep) ~= 'table' then ArthasForever2DB.keep = {} end
    local mine = {at = G.now()}
    for _, k in ipairs(NS.keepers or {}) do
        local ok, t = pcall(k.save)
        if ok and type(t) == 'table' then mine[k.key] = t end
    end
    ArthasForever2DB.keep[G.charKey()] = mine
end)
G.on('PLAYER_LOGIN', function()
    local all = type(ArthasForever2DB) == 'table' and ArthasForever2DB.keep
    local mine = type(all) == 'table' and all[G.charKey()] or nil
    if type(mine) ~= 'table' or G.now() - (mine.at or 0) > NS.KEEP_FOR then return end
    for _, k in ipairs(NS.keepers or {}) do
        if type(mine[k.key]) == 'table' then pcall(k.load, mine[k.key]) end
    end
end)
G.on('PLAYER_LOGIN', function()
    NS.loadRefs(NS.store)
    for event in pairs(NS.Exec.events) do G.on(event, function(e, ...) NS.Exec.event(e, ...) end) end
    if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(0.25, NS.Exec.update) end
    -- The first plan of a session is built whatever the readers find: a fact read again unchanged marks
    -- nothing, so after a reload the companion sat on "Getting your list ready" until some fact moved
    -- (11-16: "it stays like that until i get close enough to something to trigger it").
    NS.Sched.dirty()
end)

-- A snapshot of the plan in use (or a fresh one), kept in the saved file for the replay tests.
function NS.snap(reason)
    local plan = NS.Sched.current()
    local snap = NS.Snapshot.capture(NS.planView, plan, reason or 'asked', NS.VERSION)
    NS.Snapshot.save(NS.store, snap)
    return snap
end

-- An item from what was typed: a link, an id, or a name held somewhere in the plan.
local function findItem(text, plan)
    local key = U.itemKey(text)
    if key then return key end
    text = text:lower()
    for _, list in pairs(plan.holdings or {}) do
        for _, h in ipairs(list) do
            local name = h.link and h.link:match('%[(.-)%]')
            if name and name:lower() == text then return h.item end
        end
    end
end

-- /af words: other files add theirs to NS.commands (word -> function(rest)).
NS.commands = NS.commands or {}
local COMMANDS = NS.commands
COMMANDS.why = function(rest)
    -- OTHER-11a: the background builds write no "why" lines: this one does
    NS.Planner.TRACE = true
    local okB, plan = pcall(NS.Sched.buildNow)
    NS.Planner.TRACE = false
    if not okB then plan = NS.plan end
    local item = rest ~= '' and findItem(rest, plan)
    if not item then G.say('/af why <item link, id or name>'); return end
    G.say('why ' .. item .. ':')
    for _, line in ipairs(NS.Why.item(plan, item)) do print('  ' .. line) end
end
COMMANDS.snap = function(rest)
    local snap = NS.snap(rest ~= '' and rest or 'asked')
    G.say('snapshot saved (' .. snap.digest .. '); /reload writes it to the saved file')
end
-- BAG-28: destroy the cheapest stack nothing keeps, one a press (the game asks for his own click).
COMMANDS.destroy = function()
    if NS.ExecItems and NS.ExecItems.destroyForRoom then NS.ExecItems.destroyForRoom()
    else G.say('/af destroy is not ready') end
end
-- OTHER-14: what the rule checker sees in this plan: guarantees a rule tried to break (held), and
-- two rules pulling one stack different ways.
COMMANDS.rules = function()
    local plan = NS.Sched.current()
    G.say(string.format('%d rules, %d held by the never-lists, %d disagreements', #NS.Rules.list,
        #(plan.violations or {}), #(plan.contests or {})))
    for _, v in ipairs(plan.violations or {}) do
        print(string.format('  held %s: %s wanted to %s it (%s)', tostring(v.item), tostring(v.rule), v.fate, v.guard))
    end
    for _, c in ipairs(plan.contests or {}) do
        print(string.format('  %s: %s (%s, %s) left %s (%s, %s) short', tostring(c.item), c.took.rule, c.took.tier,
            c.took.where, c.short.rule, c.short.tier, c.short.where))
    end
end
COMMANDS.plan = function()
    local plan = NS.Sched.buildNow()
    local status = {}
    for _, w in ipairs(plan.wants) do status[w.status] = (status[w.status] or 0) + 1 end
    local parts = {}
    for _, k in ipairs(U.keys(status)) do parts[#parts + 1] = k .. ' ' .. status[k] end
    G.say(string.format('%d wants (%s), %d reminders, %d rule errors', #plan.wants,
        table.concat(parts, ', '), #plan.reminders, #plan.errors))
    for _, e in ipairs(plan.errors) do print('  ' .. e.rule .. ' (' .. e.phase .. '): ' .. e.err) end
end

SLASH_ARTHASFOREVERTWO1 = '/af'
SLASH_ARTHASFOREVERTWO2 = '/af2'
SlashCmdList.ARTHASFOREVERTWO = function(msg)
    local cmd, rest = tostring(msg or ''):match('^%s*(%S*)%s*(.-)%s*$')
    local fn = COMMANDS[(cmd or ''):lower()]
    if fn then fn(rest or '') else G.say('/af why <item>, /af plan, /af rules, /af snap, /af destroy, /af poisons [why], /af gear, /af room, '
        .. '/af bank, /af slow, /af recipes, /af import, /af version, /af settings, /af debug, /af afk, /af find name <who>') end
end
