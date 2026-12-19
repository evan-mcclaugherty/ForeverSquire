-- ForeverSquire service: Gathering (squire/spec/farming.md).
-- Mining and Herbalism (and Skinning's skill): where herbs and ore grow (Gather data, GatherMate2's Forever spots, and
-- every spot he gathers himself, FARM-42m), which nodes give him skill (FARM-32b), what each is worth a pick (money and
-- bingo nodes, FARM-47a), the finders (FARM-44) and the tracking switcher (FARM-45: the one repeater, every 3 s, only
-- while the HUD shows and he moves), the HUD's spot layer (FARM-42, 46, 47), and gathering on the way: a 'way' need when
-- a node that gives what a plan wants, or skill he is behind on, grows near (FARM-17, FARM-21). For Farming it answers
-- the gathering spots for gold (`farmSpots`) and where a material grows (`farmWhere`). Ported from ArthasForever2's
-- Rules/Gather.lua, UI/Spots.lua and the finder parts of UI/GatherPick.lua, with their rule ids.
local _, FS = ...
local G = FS.module('Gathering', {
    job = 'Where herbs and ore grow, which give you skill, the finders, the HUD\'s spots, and gathering on the way.',
    saved = {version = 1, limit = 300000},
    settings = {
        {key = 'moneyNodes', default = false, scope = 'character', words = 'Money nodes show on the HUD and minimap (FARM-47)'},
        {key = 'skillUps', default = true, scope = 'character', words = 'Skill-up nodes show on the HUD and minimap (FARM-47)'},
        {key = 'farming', default = true, scope = 'character', words = 'What you farm shows on the HUD and minimap (FARM-46, 47)'},
        {key = 'oreHud', default = true, scope = 'character', words = 'Dark spots over ore on the HUD (FARM-42d, 59c)'},
        {key = 'herbHud', default = true, scope = 'character', words = 'Dark spots over herbs on the HUD (FARM-42d, 59c)'},
        {key = 'oreMap', default = false, scope = 'character', words = 'Ore spots on the minimap (FARM-42)'},
        {key = 'herbMap', default = false, scope = 'character', words = 'Herb spots on the minimap (FARM-42)'},
        {key = 'switcher', default = true, scope = 'character',
         words = 'Switch Find Minerals and Find Herbs every 3 s while the HUD shows and you move (FARM-45)'},
        {key = 'onTheWay', default = true, words = 'Gather on the way: what your plans need and skill you are behind on (FARM-17, 21)'},
        {key = 'nextSpot', default = true, scope = 'character', words = 'Lead me to the next spot on the HUD (FARM-42i, 49)'},
        {key = 'oreRings', default = true, scope = 'character', words = 'A blue underline on the HUD under ore that gives skill (FARM-59a, 59d)'},
        {key = 'herbRings', default = true, scope = 'character', words = 'A green underline on the HUD under herbs that give skill (FARM-59a, 59d)'},
        {key = 'treasureHud', default = true, scope = 'character',
         words = 'A pink underline on the HUD where a chest can be, while Find Treasure is on (FARM-59, 59d)'},
    },
})

G.SKILL_OF = {herb = 'Herbalism', mine = 'Mining', skin = 'Skinning'}
G.VERB = {herb = 'Pick', mine = 'Mine', skin = 'Skin'}
G.GREY_AFTER = 100           -- a node gives no skill from its skill + 100 (FARM-32b)
G.CAP = 300
G.TRACK_YARDS = 185          -- FARM-42h: the finders' range, measured ("Bruiseweed straight ahead at max distance", 187 yd)
G.CHECKED_MIN = 10           -- FARM-42h: a checked spot is skipped 10 minutes
G.CHECKED_KEEP = 3600        -- CITY-08g: checked spots kept over a reload, an hour at most
G.MERGE_YARDS = 10           -- FARM-33, FARM-42: close spots are one
G.FIND_NEW = 0.5             -- FARM-42m: a spot of his own more than half a percent of the map from those known
-- FARM-53 (11-29: "where you have me farming is a mine and its unaware some nodes are in and out of the mine making a
-- terrible route"): where he walked indoors is kept (cells of G.CAVE_CELL yd, per map); a spot within G.CAVE_NEAR of one
-- is in a cave. The next spot stays on his side (in the cave, or out of it) while that side has one within G.SIDE_REACH.
G.CAVE_CELL = 15
G.CAVE_NEAR = 2              -- cells round a spot looked at (about 30 yd)
G.SIDE_REACH = 300
-- FARM-52a (11-29: "the route should include the nodes + monsters"): the camps of the mobs the farming pick counts on
-- (QuestieDB's spawn points) are next spots with the nodes; one is visited within G.CAMP_YARDS and skipped G.CAMP_SKIP
G.CAMP_YARDS = 40
G.CAMP_SKIP = 300            -- seconds: its mobs are back (the run planner's respawn when the data does not say)
G.CAMP_AREA = 60             -- yards past a run's area its camps still count (the run planner's R.NEAR)
G.CAMP_TEX = 'Interface\\GossipFrame\\VendorGossipIcon'
G.TARGET_EVERY = 2           -- FARM-42i: seconds between two picks of the next spot (at once when it is checked)
G.TARGET_NEAREST = 60        -- FARM-42i: unchecked spots weighed, the nearest
G.TARGET_KEEP = 0.75         -- FARM-42i: another wins only at under three quarters of the walk a spot
G.SWITCH_HOLD = 30           -- FARM-42g: a kind whose finder was on within 30 s still counts while the other's is
G.SWITCH_EVERY = 3           -- FARM-45 (ours; his old switcher did 2)
G.NONE_ON_WAIT = 2           -- FARM-44b: "none on" counts once it still reads so 2 s later
G.MONEY_X, G.MIN_PICKS, G.RARE, G.BINGO_HOURS = 2, 10, 0.10, 1   -- FARM-47a
G.VALUES_KEEP = 30           -- seconds a zone's node values stand (ours)
G.TARGET_CHANCE = 25         -- FARM-46: a node gives what he farms at 25% of its picks or more (ours)
G.NODES_AN_HOUR = 20         -- herb or ore nodes an hour (ours)
G.YIELD = {herb = 2, mine = 1.5, skin = 1}   -- FARM-32a: units a node gives when it gives the item
G.ZONE_ABOVE = 2             -- a node's zone in reach while its mobs top out by his level + 2 (ours)
G.BUILD_STEP, G.BUILD_MS = 100, 3   -- a map's spots made over frames, 3 ms a frame (OTHER-14, 11-27)
G.MAX_MARKS = 80
G.SIZE_MAP, G.SIZE_COVER, G.SIZE_TARGET, G.SIZE_BINGO = 12, 10, 22, 20
G.BINGO_COLOR = {1, 0.82, 0, 1}
-- FARM-59 (12-06: "because i'm a dwarf and can see treasure... can we add that feature to our hud? maybe give "treasure"
-- nodes a hollow circle"), FARM-59a ("can we do the same for skill up nodes? for ore one circle color, herbs, another
-- circle color? just for the skill ups because sometimes i can't see the gold dots on the hud"), FARM-59b ("with options
-- to turn those off/on"): hollow rings on the HUD only, the nearest G.RINGS_MAX of each colour: blue round the ore spots
-- that give him skill, green round the herb spots that do, pink where a chest can be while Find Treasure is on. A
-- switch each. A skill ring holds the spot's points (G.RING_GROW yd at most past its size).
-- FARM-59d (12-06, a ring on every spot was too much: "any idea for making this just visible but less? how about an
-- underline instead?"): each is a short underline in its colour, just under where the game's gold dot sits (G.SIZE_UNDER
-- px wide); the bingo ring (FARM-47a) stays a ring.
G.RING_COLOR = {mine = {0.30, 0.75, 1, 1}, herb = {0.30, 1, 0.40, 1}, treasure = {1, 0.40, 0.90, 1}}
G.SIZE_UNDER, G.RINGS_MAX = 12, 10
G.COVER_COLOR = {0.20, 0.16, 0.11, 1}                      -- FARM-42d: a dark earth colour, fully opaque
G.NEAR_SHOWN = 10            -- FARM-42o: no dark dot within 10 yd of a spot that shows (ours)
G.COVER_TEX = 'Interface\\CHARACTERFRAME\\TempPortraitAlphaMask'
G.TEX = {mine = 'Interface\\Icons\\INV_Ore_Copper_01', herb = 'Interface\\Icons\\INV_Misc_Flower_02'}
G.FINDERS = {{kind = 'mine', skill = 'Mining', spell = 'Find Minerals', what = 'ore'},
             {kind = 'herb', skill = 'Herbalism', spell = 'Find Herbs', what = 'herbs'}}

local function me() return FS.game.me() end
local function clock() return FS.game.time() end
local function now() return FS.game.now() end
local function on(key) return G:setting(key) == true end

function G.colourBase(skill)
    skill = tonumber(skill) or 1
    return skill <= 1 and 0 or skill
end

-- The kinds a character gathers, by its rank: {mine = rank, herb = rank, skin = rank}.
function G.kinds(key)
    local out = {}
    for kind, prof in pairs(G.SKILL_OF) do
        local rank = FS.ask('Characters', 'skill', prof, key)
        if rank and rank > 0 then out[kind] = rank end
    end
    return out
end

-- FARM-21, PROF-04: where a gathering skill should be: on PROF-04's line and ahead of the zones, 5 x (level + 2),
-- whichever is higher; never past 300.
function G.line(level)
    -- 11-29, his crafting design: the legacy pace's own line (Craft routes: 150 during level 24, 225 during 44, 300
    -- during 59), at the middle of the level (added by the crafting worker)
    local v = FS.ask('Craft routes', 'paceLine', (tonumber(level) or 1) + 0.5)
    if v then return v end
    level = math.max(1, math.min(60, tonumber(level) or 1))
    if level <= 25 then return 6 * level end
    if level <= 45 then return math.floor(150 + (level - 25) * 75 / 20 + 0.5) end
    return math.floor(225 + (level - 45) * 5 + 0.5)
end
function G.pace(level) return math.min(G.CAP, math.max(G.line(level), 5 * ((tonumber(level) or 1) + 2))) end

------------------------------------------------------------------------------------------------- the node data
-- The nodes by the items they give: {[item] = {{name, kind, skill, chance}}}, from the Drops plug's node data.
local byItem
local function itemIndex()
    if byItem then return byItem end
    byItem = {}
    for _, n in ipairs(FS.ask('Drops', 'nodes') or {}) do
        local d = n.drops or {}
        for i = 1, #d - 1, 2 do
            local k = tostring(d[i])
            byItem[k] = byItem[k] or {}
            table.insert(byItem[k], {name = n.name, kind = n.kind, skill = n.skill, chance = d[i + 1] or 0})
        end
    end
    return byItem
end
local function node(name) return FS.ask('Drops', 'node', name) end

-- The kind of the nodes that give an item ('mine' or 'herb'), the one giving it most; with `least` a share in percent.
function G.gives(item, least)
    local best
    for _, e in ipairs(itemIndex()[tostring(item)] or {}) do
        if (e.kind == 'mine' or e.kind == 'herb') and e.chance >= (least or 0) and (not best or e.chance > best.chance) then
            best = e
        end
    end
    return best and best.kind or nil, best
end

-- FARM-32b: whether a node gives a rank no skill (grey at its skill + 100, a skill-1 node at 100), or is above it.
function G.noSkill(rank, skill)
    skill = tonumber(skill) or 0
    return rank < skill or rank >= G.colourBase(skill) + G.GREY_AFTER
end

------------------------------------------------------------------------------------------- his own gathering
-- FARM-42m: every herb or ore he gathers, its spot kept for good: found[kind][map][node] = {x, y, ...} (percent).
-- FARM-47a: what each node gave him a pick, the account's own (his scarce finds at his own rate).
G:listen('Farming.looted', function(rec)
    if not (rec and (rec.kind == 'herb' or rec.kind == 'mine') and rec.name) then return end
    local a = G:saved()
    a.picks = a.picks or {}
    local m = a.picks[rec.name] or {n = 0, items = {}}
    m.n = m.n + 1
    for _, it in ipairs(rec.items or {}) do
        local id = tostring(FS.game.itemId(it.item) or it.item)
        m.items[id] = (m.items[id] or 0) + (it.count or 1)
    end
    a.picks[rec.name] = m
    G.valuesAt = {}
    local p = rec.place
    if not (p and p.map and p.x and p.y) then return end
    local function near(list)
        for i = 1, #(list or {}) - 1, 2 do
            if math.abs(list[i] - p.x) < G.FIND_NEW and math.abs(list[i + 1] - p.y) < G.FIND_NEW then return true end
        end
        return false
    end
    a.found = a.found or {}
    a.found[rec.kind] = a.found[rec.kind] or {}
    a.found[rec.kind][p.map] = a.found[rec.kind][p.map] or {}
    local mineList = a.found[rec.kind][p.map][rec.name] or {}
    local known = FS.ask('Gather data', 'spots', rec.kind, p.map)
    if near(mineList) or near(known and known[rec.name]) then return end
    mineList[#mineList + 1] = p.x
    mineList[#mineList + 1] = p.y
    a.found[rec.kind][p.map][rec.name] = mineList
    G.spotsOf[p.map] = nil                                    -- made again with it at the next look
end)

------------------------------------------------------------------------------------------------ a map's spots
-- Every spot of a map, close ones one (FARM-42j: at the middle of its points, its spread in yards): {id, node, kind,
-- wx, wy, continent, cwx, cwy, spread, x, y}. Made over frames (a map can hold 1,500 spots), kept for the session.
G.spotsOf, G.building = {}, {}
local function buildSpots(map)
    local out = {}
    local a = G:saved()
    for _, kind in ipairs({'mine', 'herb'}) do
        local names = {}
        for name, pts in pairs(FS.ask('Gather data', 'spots', kind, map) or {}) do names[name] = {pts} end
        for name, pts in pairs(a.found and a.found[kind] and a.found[kind][map] or {}) do
            names[name] = names[name] or {}
            table.insert(names[name], pts)
        end
        local order = {}
        for name in pairs(names) do order[#order + 1] = name end
        table.sort(order)
        local n = 0
        for _, name in ipairs(order) do
            local groups = {}
            for _, pts in ipairs(names[name]) do
                for i = 1, #pts - 1, 2 do
                    local cont, wx, wy = FS.game.toWorld(map, pts[i], pts[i + 1])
                    if wx then
                        local g
                        for _, c in ipairs(groups) do
                            local dx, dy = c.wx - wx, c.wy - wy
                            if dx * dx + dy * dy <= G.MERGE_YARDS * G.MERGE_YARDS then g = c; break end
                        end
                        if g then
                            g.pts[#g.pts + 1] = {wx, wy}
                        else
                            groups[#groups + 1] = {wx = wx, wy = wy, continent = cont, x = pts[i], y = pts[i + 1], pts = {{wx, wy}}}
                        end
                    end
                    n = n + 1
                    if n % G.BUILD_STEP == 0 then coroutine.yield() end
                end
            end
            for _, g in ipairs(groups) do
                local sx, sy = 0, 0
                for _, q in ipairs(g.pts) do sx, sy = sx + q[1], sy + q[2] end
                local cx, cy = sx / #g.pts, sy / #g.pts
                local spread = 0
                for _, q in ipairs(g.pts) do
                    local dx, dy = q[1] - cx, q[2] - cy
                    spread = math.max(spread, math.sqrt(dx * dx + dy * dy))
                end
                out[#out + 1] = {id = string.format('%s|%d|%d', name, math.floor(g.wx), math.floor(g.wy)), node = name,
                                 kind = kind, wx = g.wx, wy = g.wy, continent = g.continent, cwx = cx, cwy = cy,
                                 spread = spread, x = g.x, y = g.y}
            end
            coroutine.yield()
        end
    end
    return out
end
-- The map's spots once made; nothing while they are being made (a task makes them, then the layer is told).
function G.spotsOn(map)
    if not map then return nil end
    if G.spotsOf[map] then return G.spotsOf[map] end
    if G.building[map] then return nil end
    for m in pairs(G.spotsOf) do if m ~= G.lastMap then G.spotsOf[m] = nil end end   -- the map before stays, no more
    G.lastMap = map
    local co = coroutine.create(function() return buildSpots(map) end)
    G.building[map] = true
    G:task(function()
        local t0 = FS.game.ms()
        repeat
            local ok, res = coroutine.resume(co)
            if not ok then G.building[map] = nil; error(res) end
            if coroutine.status(co) == 'dead' then
                G.spotsOf[map], G.building[map] = res, nil
                G.flagsKey, G.valuesAt[map] = nil, nil
                G:announce('hudMarks')
                G.way()
                return nil
            end
        until FS.game.ms() - t0 >= G.BUILD_MS
        return true
    end, {label = 'spots'})
    return nil
end

---------------------------------------------------------------------------------------------- what a node is worth
local function worth(item)
    local v = FS.ask('Farming', 'worth', tostring(item))
    if v == nil then v = FS.ask('House prices', 'worth', tostring(item)) end
    return tonumber(v) or 0
end
-- FARM-47a: a node's worth a pick: what he got from it himself (10 picks or more), else the node data's chances; a money
-- node is worth twice the zone's usual pick or more; a bingo node has a rarer drop (under 10% a pick) that alone nets an
-- hour of his farming. {[node] = {value, money, bingo}} for the nodes of a map.
G.valuesAt = {}
function G.values(map)
    local c = G.valuesAt[map]
    if c and now() - c.at < G.VALUES_KEEP then return c.out end
    if not G.spotsOf[map] then return {} end                    -- still building: nothing kept until it is there
    local names = {}
    for _, s in ipairs(G.spotsOf[map] or {}) do names[s.node] = true end
    local picks = G:saved().picks or {}
    local hour = FS.ask('Farming', 'rate') or FS.ask('Gold', 'rate')
    local out, list = {}, {}
    for name in pairs(names) do
        local per = {}
        local m = picks[name]
        if m and m.n >= G.MIN_PICKS then
            for id, n in pairs(m.items) do per[id] = n / m.n end
        else
            local d = (node(name) or {}).drops or {}
            for i = 1, #d - 1, 2 do per[tostring(d[i])] = (d[i + 1] or 0) / 100 end
        end
        local value, bingo = 0, false
        for id, rate in pairs(per) do
            local w = worth(id)
            value = value + rate * w
            if rate > 0 and rate < G.RARE and hour and hour > 0 and w >= hour * G.BINGO_HOURS then bingo = true end
        end
        out[name] = {value = math.floor(value + 0.5), bingo = bingo or nil}
        list[#list + 1] = value
    end
    table.sort(list)
    local usual = #list > 0 and list[math.floor((#list + 1) / 2)] or 0
    for _, v in pairs(out) do v.money = usual > 0 and v.value >= usual * G.MONEY_X or nil end
    G.valuesAt[map] = {at = now(), out = out}
    return out
end

-- FARM-46: what he farms now, when herb or ore nodes give it (25% of their picks or more).
function G.farmTarget()
    local t = FS.ask('Farming', 'target')
    if t and t.nodes then                                       -- FARM-47d: a run's node kinds (one finder only if one kind)
        local kind
        for name in pairs(t.nodes) do
            local n = node(name)
            local k = n and n.kind
            if kind == nil then kind = k elseif k ~= kind then kind = false end
        end
        return {nodes = t.nodes, name = t.name, key = t.key, kind = kind or nil, center = t.center, radius = t.radius}
    end
    if not (t and t.item) then return nil end
    local kind = G.gives(t.item, G.TARGET_CHANCE)
    if not kind then return nil end
    return {item = tostring(t.item), name = t.name, kind = kind}
end

-- FARM-47 (with FARM-42c, 42e, 46): how each node of a map shows: any button switched on that wants it (a money node, a
-- skill-up, what he farms) shows it, else it is a dark dot; none on, all show; a bingo node always shows. A node above
-- his rank is only ever a dark dot. {[node] = {kind, show, cover, bingo, money, noSkill, icon item}}.
function G.flags(map)
    local kinds = G.kinds()
    local tg = G.farmTarget()
    local moneyOn, skillOn, farmOn = on('moneyNodes'), on('skillUps'), on('farming')
    local key = table.concat({tostring(map), tostring(kinds.mine), tostring(kinds.herb), tostring(moneyOn), tostring(skillOn),
                              tostring(farmOn), tostring(tg and (tg.item or tg.key))}, '|')
    if G.flagsKey == key and G.flagsMemo and now() - (G.flagsAt or 0) < G.VALUES_KEEP then return G.flagsMemo end
    local values = G.values(map)
    local farm = farmOn and tg or nil
    local anyOn = moneyOn or skillOn or (farm ~= nil)
    local out, seen = {}, {}
    for _, s in ipairs(G.spotsOf[map] or {}) do
        if not seen[s.node] then
            seen[s.node] = true
            local rank = kinds[s.kind]
            local n = node(s.node)
            local need = n and tonumber(n.skill) or 0
            local noSkill = rank and G.noSkill(rank, need) or false
            local val = values[s.node] or {}
            local isFarm = false
            if farm and farm.nodes then isFarm = farm.nodes[s.node] == true
            elseif farm and s.kind == farm.kind and n then
                local d = n.drops or {}
                for i = 1, #d - 1, 2 do
                    if tostring(d[i]) == farm.item and (d[i + 1] or 0) >= G.TARGET_CHANCE then isFarm = true end
                end
            end
            local show = (not anyOn) or (moneyOn and val.money) or (skillOn and not noSkill) or isFarm or false
            if val.bingo then show = true end
            if rank and (rank >= need or not show) then
                local item = n and n.drops and n.drops[1]
                out[s.node] = {kind = s.kind, show = show, cover = not show or nil, bingo = val.bingo, money = val.money,
                               noSkill = noSkill, item = item, farm = isFarm or nil}
            end
        end
    end
    -- OTHER-11aj (12-08, Loch Modan: every 30 s a new table here made the dark dots' neighbours (G.nearShown, all the
    -- zone's spots) worked out again, ~70 ms in his game): the same flags keep the table they had
    if G.flagsMemo and G.sameFlags(G.flagsMemo, out) then out = G.flagsMemo end
    G.flagsKey, G.flagsMemo, G.flagsAt = key, out, now()
    return out
end
local FLAG_FIELDS = {'kind', 'show', 'cover', 'bingo', 'money', 'noSkill', 'item', 'farm'}
function G.sameFlags(a, b)
    for name, f in pairs(a) do
        local g = b[name]
        if not g then return false end
        for _, k in ipairs(FLAG_FIELDS) do if f[k] ~= g[k] then return false end end
    end
    for name in pairs(b) do if not a[name] then return false end end
    return true
end

--------------------------------------------------------------------------------------------------- the finders
-- Which finders the game tracks now; FARM-42g: with a switcher flipping them, a kind whose finder was on within 30 s
-- still counts as on while the other finder is.
local lastOn = {}
function G.tracked()
    local out, has = {}, {}
    for _, t in ipairs(FS.game.trackList()) do
        local k = FS.game.finderKind(t)
        if k then
            has[k] = t.name
            if t.active then out[k] = true end
        end
    end
    return out, has
end
function G.trackedHeld()
    local t = now()
    local live = G.tracked()
    for k in pairs(live) do lastOn[k] = t end
    if next(live) ~= nil then
        for k, at in pairs(lastOn) do if not live[k] and t - at <= G.SWITCH_HOLD then live[k] = true end end
    end
    return live
end

-- FARM-44c (12-04, "Dwarves have Find Treasure, which can be on at the same time as ore or herbs, so 2nd todo should
-- remind to put on find treasure"): a character with Find Treasure, out in the world with it off, gets "Turn on Find
-- Treasure" on the Quick button beside the ore or herb finder's; "off" counts once it still reads so 2 s later. FARM-44d:
-- every "Turn on Find ..." row pulses the Quick button's edge.
local treasureWait = false
function G.treasureCheck(again)
    local found, active
    for _, t in ipairs(FS.game.trackList()) do
        if FS.game.keptTracking(t) then found = found or t.name; active = active or t.active end
    end
    local h = FS.game.position()
    local field = h and h.map and not h.instance and FS.ask('Travel', 'inTown') == false and not FS.game.dead()
    if not (found and field) or active then G:drop('treasure'); return end
    if not again then
        if not treasureWait then
            treasureWait = true
            G:after(G.NONE_ON_WAIT, function() treasureWait = false; G.treasureCheck(true) end, 'treasure')
        end
        return
    end
    G.treasureName = found
    G:need('treasure', {words = 'Turn on ' .. found, urgency = 'now', quick = true, alert = 'pulse',
        why = found .. ' is off: chests show on the minimap and the HUD beside ore and herbs (FARM-44c)'})
end

-- FARM-44, 44a, 44b: a character that mines (or picks herbs) and has the finder, out in the world with none on, gets one
-- row, Find Minerals first; one press turns it on. "None on" counts once it still reads so 2 s later.
local finderWait = false
function G.finderCheck(again)
    G.treasureCheck()
    local live, has = G.tracked()
    local kinds = G.kinds()
    local first, also
    for _, f in ipairs(G.FINDERS) do
        if has[f.kind] and kinds[f.kind] then if first then also = f else first = f end end
    end
    local h = FS.game.position()
    local field = h and h.map and not h.instance and FS.ask('Travel', 'inTown') == false and not FS.game.dead()
    if not (first and field) or next(live) ~= nil then G:drop('finder'); return end
    if not again then
        if not finderWait then
            finderWait = true
            G:after(G.NONE_ON_WAIT, function() finderWait = false; G.finderCheck(true) end, 'finder')
        end
        return
    end
    G.finderWanted = first.spell
    G:need('finder', {words = 'Turn on ' .. first.spell, urgency = 'now', quick = true, alert = 'pulse',   -- FARM-44d
        why = string.format('No finder is on: no %s on the minimap or the HUD%s (FARM-44)', first.what,
            also and string.format(' (%s does as well: either one stops this)', also.spell) or '')})
end

------------------------------------------------------------------------------------------- the tracking switcher
-- FARM-45: with Mining and Herbalism both, Find Minerals and Find Herbs take turns every 3 s while he moves and the HUD
-- shows, never in a fight, a cast or a flight, never while TrackingSwitch_X is loaded; farming one item, its finder is
-- held (FARM-46). FARM-45a: without a sound. The one repeating timer of the module (11-28: "2. keep it").
local ticker, moving, hudShown = nil, false, false
function G.switchWanted()
    if not (on('switcher') and hudShown and moving) then return false end
    if FS.game.isLoaded('TrackingSwitch_X') then return false end
    local kinds = G.kinds()
    if not (kinds.mine and kinds.herb) then return false end
    local _, has = G.tracked()
    return has.mine ~= nil and has.herb ~= nil
end
function G.switchTick()
    if FS.game.inCombat() or FS.game.casting() or FS.game.onTaxi() or FS.game.dead() then return false end
    if FS.inCapital() then return false end                                  -- FARM-49i: a capital, nothing switched
    local live, has = G.tracked()
    local onKind = live.mine and 'mine' or (live.herb and 'herb') or nil
    local kind = onKind == 'mine' and 'herb' or 'mine'
    local tg = G.farmTarget()
    if tg and tg.kind then                       -- 11-29: a run of both kinds keeps switching (its target names no kind)
        if onKind == tg.kind then return false end
        kind = tg.kind
    end
    local name = has[kind]
    if not name then return false end
    return FS.game.silently(function() return FS.game.setTracking(name, true) end, G:saved())
end
function G.switcher()
    local want = G.switchWanted()
    if want and not ticker then
        ticker = G:every(G.SWITCH_EVERY, G.switchTick, 'tracking')
    elseif not want and ticker then
        ticker.stop()
        ticker = nil
    end
end
G:listen('PLAYER_STARTED_MOVING', function() moving = true; G.switcher() end)
G:listen('PLAYER_STOPPED_MOVING', function() moving = false; G.switcher() end)
G:listen('HUD.shown', function(shown) hudShown = shown and true or false; G.switcher() end)
G.def.off = function() if ticker then ticker.stop(); ticker = nil end end

-------------------------------------------------------------------------------------------------- the HUD's layer
-- Checked spots (FARM-42b): within the finders' range while that kind's finder is on, he has seen whether the node is
-- up; skipped 10 minutes, kept over a reload (CITY-08g).
local function checked() local s = G:charSaved(); s.checked = s.checked or {}; return s.checked end
local function checkedNow(id, t) local at = checked()[id]; return at ~= nil and t - at < G.CHECKED_MIN * 60 end

-- FARM-42i: the next spot to walk to: of the spots he tracks (the ones that show), not checked and beyond the range, the
-- one whose walk checks the most spots a yard; it stays unless another is clearly better; at once when it is checked.
local caveMemo = {}
local function caveCells(map)
    local a = G:saved()
    a.caves = a.caves or {}
    a.caves[map] = a.caves[map] or {}
    return a.caves[map]
end
function G.inCave(map, wx, wy)
    if not (map and wx and wy) then return false end
    local cells = (G:saved().caves or {})[map]
    if not cells or next(cells) == nil then return false end
    local gx, gy = math.floor(wx / G.CAVE_CELL), math.floor(wy / G.CAVE_CELL)
    for ix = gx - G.CAVE_NEAR, gx + G.CAVE_NEAR do
        for iy = gy - G.CAVE_NEAR, gy + G.CAVE_NEAR do
            if cells[ix .. ':' .. iy] then return true end
        end
    end
    return false
end
G:listen('Travel.moved', function()
    if not FS.game.indoors() then return end
    local h = FS.game.position()
    if not (h and h.map and h.wx) or h.instance then return end
    local cells = caveCells(h.map)
    local k = math.floor(h.wx / G.CAVE_CELL) .. ':' .. math.floor(h.wy / G.CAVE_CELL)
    if not cells[k] then cells[k] = true; caveMemo = {} end
end)

-- FARM-52a: the camps of the pick's mobs on a map: {{id, wx, wy, continent, x, y, npc, name, camp = true}}
local campsMemo, campSeen = {}, {}
function G.camps(map)
    if not map then return {} end
    local kill = FS.ask('Farming', 'killNpcs') or {}
    local ids = {}
    for npc in pairs(kill) do ids[#ids + 1] = tonumber(npc) end
    if #ids == 0 then return {} end
    table.sort(ids)
    local area = G.farmTarget()                                -- a run's camps: in its area (the run planner's reach)
    local c0 = area and area.center
    local reach = c0 and ((area.radius or 0) + G.CAMP_AREA) or nil
    local key = map .. '|' .. table.concat(ids, ',') .. '|' .. tostring(c0 and c0.wx) .. tostring(c0 and c0.wy)
    if campsMemo.key == key then return campsMemo.out end
    local out = {}
    for _, npc in ipairs(ids) do
        local k = kill[npc] or {}
        for i, sp in ipairs(FS.ask('Quest data', 'spots', 'mob', npc) or {}) do
            if sp.map == map and sp.x then
                local cont, wx, wy = FS.game.toWorld(map, sp.x, sp.y)
                local inArea = true
                if wx and reach then
                    local dn, de = wx - c0.wx, wy - c0.wy
                    inArea = dn * dn + de * de <= reach * reach
                end
                if wx and inArea then
                    out[#out + 1] = {id = 'm:' .. npc .. ':' .. i, wx = wx, wy = wy, continent = cont, x = sp.x, y = sp.y,
                                     npc = npc, name = k.name or 'Mobs worth killing', camp = true}
                end
            end
        end
    end
    campsMemo = {key = key, out = out}
    return out
end
local function campDone(id, wall) local at = campSeen[id]; return at ~= nil and wall - at < G.CAMP_SKIP end
local function spotDone(s, wall) if s.camp then return campDone(s.id, wall) end return checkedNow(s.id, wall) end

local target, targetAt = nil, 0
function G.pickTarget(h, list, t)
    local cur = target
    if cur and spotDone(cur, clock()) then cur = nil end
    if cur and t - targetAt < G.TARGET_EVERY then return cur end
    local cand = {}
    for _, s in ipairs(list) do
        local dn, de = s.wx - h.wx, s.wy - h.wy
        local d = math.sqrt(dn * dn + de * de)
        if d > (s.camp and G.CAMP_YARDS or G.TRACK_YARDS) then cand[#cand + 1] = {s = s, d = d} end
    end
    -- FARM-53: on his own side of a cave's mouth while that side has a spot within reach
    if h.map then
        local inside = FS.game.indoors()
        local same = {}
        for _, a in ipairs(cand) do
            local k = a.s.id
            local c = caveMemo[k]
            if c == nil then c = G.inCave(h.map, a.s.wx, a.s.wy); caveMemo[k] = c end
            if c == inside and a.d <= G.SIDE_REACH then same[#same + 1] = a end
        end
        if #same > 0 then cand = same end
    end
    table.sort(cand, function(a, b) if a.d ~= b.d then return a.d < b.d end return a.s.id < b.s.id end)
    for i = #cand, G.TARGET_NEAREST + 1, -1 do cand[i] = nil end
    local r2 = G.TRACK_YARDS * G.TRACK_YARDS
    local best, curScore
    for _, a in ipairs(cand) do
        local n = 0
        for _, b in ipairs(cand) do
            local dn, de = a.s.wx - b.s.wx, a.s.wy - b.s.wy
            if dn * dn + de * de <= r2 then n = n + 1 end
        end
        a.score = a.d / n
        if not best or a.score < best.score then best = a end
        if cur and a.s.id == cur.id then curScore = a.score end
    end
    targetAt = t
    if cur and curScore and best and best.s.id ~= cur.id and best.score >= curScore * G.TARGET_KEEP then return cur end
    target = best and best.s or nil
    return target
end

-- FARM-42o (12-04, Thumpwell at Westfall's Gold Coast Quarry, Mining 47: Tin and Silver spots a few yards from Copper ones
-- hid the game's dot of a copper vein he could mine): no dark dot where a spot of a node that shows (one he can gather)
-- lies within 10 yd, their spreads added: the game's dot there may be that node. {[spot id] = true}, worked out again
-- when the spots or the flags change.
local nearMemo = {}
function G.nearShown(spots, flags)
    if nearMemo.spots == spots and nearMemo.flags == flags then return nearMemo.set end
    local cell, grid, set, wide = G.NEAR_SHOWN, {}, {}, 0
    local function at(cx, cy) return cx * 100003 + cy end                    -- a number: cheap to look up
    for _, s in ipairs(spots) do
        local f = flags[s.node]
        if f and not f.cover then
            local cg = grid[s.continent or 0] or {}
            grid[s.continent or 0] = cg
            local k = at(math.floor(s.cwx / cell), math.floor(s.cwy / cell))
            cg[k] = cg[k] or {}
            table.insert(cg[k], s)
            wide = math.max(wide, s.spread or 0)
        end
    end
    if next(grid) then
        for _, s in ipairs(spots) do
            local f = flags[s.node]
            local cg = grid[s.continent or 0]
            if f and f.cover and cg then
                local reach = G.NEAR_SHOWN + (s.spread or 0)
                local r = math.ceil((reach + wide) / cell)
                local cx, cy = math.floor(s.cwx / cell), math.floor(s.cwy / cell)
                for i = cx - r, cx + r do
                    for j = cy - r, cy + r do
                        for _, o in ipairs(cg[at(i, j)] or {}) do
                            local dx, dy = o.cwx - s.cwx, o.cwy - s.cwy
                            local lim = reach + (o.spread or 0)
                            if dx * dx + dy * dy <= lim * lim then set[s.id] = true end
                        end
                    end
                end
            end
        end
    end
    nearMemo = {spots = spots, flags = flags, set = set}
    return set
end

local function icon(item, kind) return (item and FS.game.itemIcon(item)) or G.TEX[kind] end

-- `hudMarks (view)`: what the HUD (view.hud) or the corner minimap draws of the spots, as marks in world yards:
-- {id, wx, wy, shape 'icon'|'dot'|'ring'|'marker', texture, color, size, grow (yards it reaches over), alpha, rim,
-- yards (shows its distance)}. On the HUD (FARM-42i, 42l): the dark dots within the range, the bingo rings and the
-- next-spot marker; on the minimap (FARM-42, 42h): every spot faint beyond the range, gone within it while its finder
-- is on, the dark dots and the rings.
-- FARM-49i (12-04: "the only time you have to KEEP the HUD on but turn OFF the blots and the tracker switching is in
-- major cities. i like the HUD ON but i don't want to track anything and i don't want to see dark spots"): in a capital
-- the HUD draws none of the spots (dark dots, rings, the next spot) and the switcher rests; the rest of the HUD stays.
local ringD = setmetatable({}, {__mode = 'k'})
local function gatherMarks(hud, h)
    local kinds = G.kinds()
    local want, dots, coversOnly
    if hud then
        -- FARM-59c (12-06, "the hud is getting confusing, make a separate section in the hud settings for
        -- ore/herb/treasure where i can turn on/off the dark spots and the circles"): on the HUD a kind he gathers is
        -- always looked at (its checked spots, the next spot, the bingo rings); its dark spots and its rings are
        -- switches of their own
        want = {mine = kinds.mine ~= nil, herb = kinds.herb ~= nil}
        dots = {mine = on('oreHud'), herb = on('herbHud')}
        coversOnly = false
    else
        want = {mine = kinds.mine ~= nil and on('oreMap'), herb = kinds.herb ~= nil and on('herbMap')}
        dots = {mine = true, herb = true}
        coversOnly = false
        local tg = G.farmTarget()
        if tg and kinds[tg.kind] and not want[tg.kind] then want[tg.kind], coversOnly = true, true end   -- FARM-46a
    end
    local ringOn = {mine = hud and kinds.mine and on('oreRings') or false,                                -- FARM-59a, 59b
                    herb = hud and kinds.herb and on('herbRings') or false}
    if not (want.mine or want.herb or ringOn.mine or ringOn.herb) then return {} end
    local spots = G.spotsOn(h.map)
    if not spots then return {} end
    local flags = G.flags(h.map)
    local near = G.nearShown(spots, flags)                                                                -- FARM-42o
    local tracked = G.trackedHeld()
    local finderOn = (want.mine and tracked.mine) or (want.herb and tracked.herb)
    local reach = FS.game.minimapYards() * 0.75 + 40
    local t, wall = now(), clock()
    local out, icons, shown, rings, skill = {}, {}, {}, 0, {}
    for _, s in ipairs(spots) do
        local f = flags[s.node]
        if f and (want[s.kind] or ringOn[s.kind]) and (not s.continent or not h.continent or s.continent == h.continent) then
            local dn, de = s.wx - h.wx, s.wy - h.wy
            local d = math.sqrt(dn * dn + de * de)
            if d <= reach then
                if want[s.kind] then
                    if not f.cover and tracked[s.kind] and d <= G.TRACK_YARDS then                              -- FARM-42b
                        if not checkedNow(s.id, wall) then G:announce('checked', s) end                           -- FARM-36's laps
                        checked()[s.id] = wall
                    end
                    if f.cover then
                        if dots[s.kind] and (not hud or d <= G.TRACK_YARDS) and not near[s.id] then                 -- FARM-42l, 42o, 59c
                            out[#out + 1] = {id = 'c:' .. s.id, wx = s.cwx, wy = s.cwy, shape = 'dot', texture = G.COVER_TEX,
                                             color = G.COVER_COLOR, size = G.SIZE_COVER, grow = s.spread, alpha = 1}
                        end
                    else
                        shown[#shown + 1] = s
                        if not hud and not coversOnly and not (checkedNow(s.id, wall) and d > G.TRACK_YARDS)
                                and not (d <= G.TRACK_YARDS and tracked[s.kind]) then
                            icons[#icons + 1] = {id = 'i:' .. s.id, wx = s.wx, wy = s.wy, shape = 'icon', d = d,
                                                 texture = icon(f.item, s.kind), size = G.SIZE_MAP,
                                                 alpha = d > G.TRACK_YARDS and 0.5 or 1}
                        end
                    end
                    if f.bingo and rings < 6 then                                                               -- FARM-47a
                        rings = rings + 1
                        out[#out + 1] = {id = 'b:' .. s.id, wx = s.wx, wy = s.wy, shape = 'ring', color = G.BINGO_COLOR,
                                         size = G.SIZE_BINGO}
                    end
                end
                -- FARM-59a: a spot that gives skill; one he looked at and walked on from waits (as the minimap's icons)
                if ringOn[s.kind] and not f.cover and not f.noSkill and not (checkedNow(s.id, wall) and d > G.TRACK_YARDS) then
                    ringD[s] = d
                    skill[#skill + 1] = s
                end
            end
        end
    end
    table.sort(icons, function(a, b) return a.d < b.d end)
    for i = 1, math.min(#icons, G.MAX_MARKS) do out[#out + 1] = icons[i] end
    if #skill > 0 then
        table.sort(skill, function(a, b) return ringD[a] < ringD[b] end)
        local per = {}
        for _, s in ipairs(skill) do
            local n = (per[s.kind] or 0) + 1
            if n <= G.RINGS_MAX then
                per[s.kind] = n
                out[#out + 1] = {id = 'r:' .. s.id, wx = s.cwx or s.wx, wy = s.cwy or s.wy, shape = 'underline',
                                 color = G.RING_COLOR[s.kind], size = G.SIZE_UNDER}
            end
        end
    end
    if hud and finderOn and not coversOnly and on('nextSpot') then                                       -- FARM-42i, 49
        local list = {}
        for _, s in ipairs(shown) do if tracked[s.kind] and not checkedNow(s.id, wall) then list[#list + 1] = s end end
        for _, c in ipairs(G.camps(h.map)) do                                                            -- FARM-52a
            if not c.continent or not h.continent or c.continent == h.continent then
                local dn, de = c.wx - h.wx, c.wy - h.wy
                local d = math.sqrt(dn * dn + de * de)
                if d <= G.CAMP_YARDS then campSeen[c.id] = wall end
                if d <= reach and not campDone(c.id, wall) then list[#list + 1] = c end
            end
        end
        local tgt = G.pickTarget(h, list, t)
        if tgt and tgt.camp then
            out[#out + 1] = {id = 'target', wx = tgt.wx, wy = tgt.wy, shape = 'marker', texture = G.CAMP_TEX,
                             color = {1, 0.82, 0, 0.95}, size = G.SIZE_TARGET, rim = true, yards = true, name = tgt.name}
        elseif tgt then
            local f = flags[tgt.node] or {}
            out[#out + 1] = {id = 'target', wx = tgt.wx, wy = tgt.wy, shape = 'marker', texture = icon(f.item, tgt.kind),
                             color = {1, 0.82, 0, 0.95}, size = G.SIZE_TARGET, rim = true, yards = true, name = tgt.node}
        end
    else
        target = nil
    end
    return out
end

-- FARM-59: where a chest can be on a map (Gather data's treasure, every kind of chest one: spots within G.MERGE_YARDS
-- are one), {id, node, wx, wy, continent}; made at the first look on the map, the map before kept.
G.treasureOf = {}
function G.treasureSpots(map)
    if not map then return nil end
    if G.treasureOf[map] then return G.treasureOf[map] end
    for m in pairs(G.treasureOf) do if m ~= G.treasureLast then G.treasureOf[m] = nil end end
    G.treasureLast = map
    local names = FS.ask('Gather data', 'spots', 'treasure', map) or {}
    local order = {}
    for name in pairs(names) do order[#order + 1] = name end
    table.sort(order)
    local out = {}
    local merge = G.MERGE_YARDS * G.MERGE_YARDS
    for _, name in ipairs(order) do
        local pts = names[name]
        for i = 1, #pts - 1, 2 do
            local cont, wx, wy = FS.game.toWorld(map, pts[i], pts[i + 1])
            if wx then
                local near = false
                for _, c in ipairs(out) do
                    local dx, dy = c.wx - wx, c.wy - wy
                    if dx * dx + dy * dy <= merge then near = true; break end
                end
                if not near then
                    out[#out + 1] = {id = string.format('%s|%d|%d', name, math.floor(wx), math.floor(wy)), node = name,
                                     wx = wx, wy = wy, continent = cont}
                end
            end
        end
    end
    G.treasureOf[map] = out
    return out
end
-- Whether Find Treasure is on now: read again when the game's tracking changes.
function G.treasureLit()
    if G.treasureOnNow == nil then
        G.treasureOnNow = false
        for _, t in ipairs(FS.game.trackList()) do
            if FS.game.keptTracking(t) and t.active then G.treasureOnNow = true end
        end
    end
    return G.treasureOnNow
end
local function treasureMarks(h, out)
    if not (on('treasureHud') and G.treasureLit()) then return end
    local spots = G.treasureSpots(h.map)
    if not spots or #spots == 0 then return end
    local reach = FS.game.minimapYards() * 0.75 + 40
    reach = reach * reach
    local near = {}
    for _, s in ipairs(spots) do
        if not s.continent or not h.continent or s.continent == h.continent then
            local dn, de = s.wx - h.wx, s.wy - h.wy
            local d = dn * dn + de * de
            if d <= reach then ringD[s] = d; near[#near + 1] = s end
        end
    end
    table.sort(near, function(a, b) return ringD[a] < ringD[b] end)
    for i = 1, math.min(#near, G.RINGS_MAX) do
        local s = near[i]
        out[#out + 1] = {id = 't:' .. s.id, wx = s.wx, wy = s.wy, shape = 'underline', color = G.RING_COLOR.treasure,
                         size = G.SIZE_UNDER}
    end
end

function G.marks(view)
    local hud = view and view.hud
    local h = FS.game.position()
    if not (h and h.wx and h.map) or h.instance or FS.game.dead() or FS.game.onTaxi() then return {} end
    if hud and FS.inCapital() then target = nil; return {} end                                      -- FARM-49i
    local out = gatherMarks(hud, h)
    if hud then treasureMarks(h, out) end                                                           -- FARM-59
    return out
end
G:answer('hudMarks', G.marks)
-- The layer's switches changing, or what he farms: the HUD asks again.
G:listen('Core.settingChanged', function(name) if name == 'Gathering' then G.flagsKey = nil; G:announce('hudMarks'); G.switcher(); G.way() end end)
G:listen('Farming.target', function() G.flagsKey = nil; G:announce('hudMarks'); G.way() end)
G:listen('MINIMAP_UPDATE_TRACKING', function()
    G.treasureOnNow = nil                                                                            -- FARM-59
    G.trackedHeld(); G:announce('hudMarks'); G.finderCheck(); G.switcher()
end)
G:listen('Characters.profSkills', function() G.flagsKey = nil; G:announce('hudMarks'); G.finderCheck(); G.way(); G.switcher() end)

--------------------------------------------------------------------------------------------- gathering on the way
-- FARM-17, FARM-21 (PROF-04b): out in the world, a 'way' need when a node grows near that gives what a plan wants (an
-- hour of it at most, Farming's wants) or the skill he is behind the pace on; its place is the nearest such spot on his
-- map, so it shows only near (Travel near) and never sends him on a trip. FARM-32c: never a node grey for him.
local wayKeys = {}
-- OTHER-11ah (12-08, the Barrens, "MAJOR STutter issues man i thought we fixed these": G.way took ~105 ms in his game on
-- every 25 yd step, and again on Farming's board: each want and each kind's pace walked all 1,283 spots of the map, and
-- his wants can name an item more than once): one walk of the spots finds, for each node, its nearest unchecked
-- spot on his continent (the first of equals, as the walk per want did); the wants and the pace pick from those.
local function nearestByNode(h, spots)
    local byKind = {}
    local wall, chk, keepFor = clock(), checked(), G.CHECKED_MIN * 60
    for i, s in ipairs(spots) do
        local at = chk[s.id]
        if not (at ~= nil and wall - at < keepFor) and (not s.continent or s.continent == h.continent) then
            local dn, de = s.wx - h.wx, s.wy - h.wy
            local d = dn * dn + de * de
            local k = byKind[s.kind]
            if not k then k = {}; byKind[s.kind] = k end
            local b = k[s.node]
            if not b then k[s.node] = {s = s, d = d, i = i}
            elseif d < b.d then b.s, b.d, b.i = s, d, i end
        end
    end
    return byKind
end
-- The nearest of the nodes `test(kind, name)` takes: the spot and its yards.
local function nearestOf(byKind, test)
    local best
    for kind, k in pairs(byKind) do
        for name, b in pairs(k) do
            if (not best or b.d < best.d or (b.d == best.d and b.i < best.i)) and test(kind, name) then best = b end
        end
    end
    return best and best.s, best and math.sqrt(best.d)
end
function G.way()
    local keep = {}
    local h = FS.game.position()
    local gathers = G.kinds()
    local field = on('onTheWay') and (gathers.mine or gathers.herb) and h and h.map and h.wx and not h.instance
        and FS.ask('Travel', 'inTown') == false
    local spots = field and G.spotsOn(h.map)
    local byKind = spots and nearestByNode(h, spots)
    if spots then
        local kinds = G.kinds()
        local who = FS.ask('Characters', 'me') or {}
        -- what a plan wants (OTHER-11ah: an item wanted by several characters is one need, its last want's words, as
        -- raising it for each did; its nearest spot is worked out once)
        local last, order, found = {}, {}, {}
        for _, w in ipairs(FS.ask('Farming', 'wants') or {}) do
            local f = found[w.item]
            if f == nil then
                local nodes = {}
                for _, e in ipairs(itemIndex()[w.item] or {}) do
                    local rank = kinds[e.kind]
                    if rank and rank >= (tonumber(e.skill) or 0) and not G.noSkill(rank, e.skill) then nodes[e.name] = e end
                end
                local s, d
                if next(nodes) then s, d = nearestOf(byKind, function(_, name) return nodes[name] ~= nil end) end
                f = s and {s = s, d = d, e = nodes[s.node]} or false
                found[w.item] = f
            end
            if f then
                local key = 'want:' .. w.item
                if not last[key] then order[#order + 1] = key end
                last[key] = {w = w, f = f}
            end
        end
        for _, key in ipairs(order) do
            local w, s, d, e = last[key].w, last[key].f.s, last[key].f.d, last[key].f.e
            keep[key] = true
            -- FARM-21b (12-11, Lenna at 34: "both todos are busy with mining.... herb/mining shouldn't ever take up a todo
            -- thats more of an errend on the way kind of thing"): quiet, never a button of itself, his click leads there
            G:need(key, {words = string.format('Gather %d %s', w.count, tostring(w.name)), urgency = 'way', quiet = true,
                place = {map = h.map, x = s.x, y = s.y, name = s.node},
                why = string.format('%s%s: %s %d yd away gives it (%s %d); an hour of it at most (FARM-17)',
                    w.forChar and ('For ' .. tostring(w.forChar) .. ', ') or 'For your plans',
                    w.why and (' (' .. tostring(w.why) .. ')') or '', s.node, math.floor(d + 0.5),
                    G.SKILL_OF[e.kind], tonumber(e.skill) or 1)})
        end
        -- the pace: skill behind his level
        for _, kind in ipairs({'mine', 'herb'}) do
            local prof = G.SKILL_OF[kind]
            local rank, max = FS.ask('Characters', 'skill', prof)
            local level = who.level or FS.game.level() or 1
            local paceAt = G.pace(level)
            -- PROF-03: a profession switched on for another character is that one's to level; Craft routes has no
            -- switch for the gathering ones today, so every character with the skill keeps up (FARM-21)
            -- 11-29: every character levels every gathering profession it has unless switched off (PROF-02 retired); in
            -- Crafting Mode all leveling waits, so no pace gathering then (added by the crafting worker)
            local leveled = FS.ask('Craft routes', 'levels', me(), prof) ~= false and FS.ask('Crafting', 'on') ~= true
            if rank and leveled and rank < paceAt and rank < (max or 0) then
                local s, d = nearestOf(byKind, function(k, name)
                    if k ~= kind then return false end
                    local n = node(name)
                    local need = n and tonumber(n.skill) or nil
                    return need ~= nil and not G.noSkill(rank, need)
                end)
                if s then
                    local key = 'pace:' .. kind
                    keep[key] = true
                    G:need(key, {words = string.format('%s %s: %d behind', G.VERB[kind], s.node, paceAt - rank), urgency = 'way',
                        quiet = true,                                                                   -- FARM-21b
                        place = {map = h.map, x = s.x, y = s.y, name = s.node},
                        why = string.format('%s %d; the pace at level %d is %d. %s, %d yd away, still gives skill (FARM-21)',
                            prof, rank, level, paceAt, s.node, math.floor(d + 0.5))})
                end
            end
        end
    end
    if field and not spots then return end                       -- the map's spots are being made: the rows stand
    for key in pairs(wayKeys) do if not keep[key] then G:drop(key) end end
    wayKeys = keep
end

------------------------------------------------------------------------------------------------- for Farming
-- `farmSpots (key, who)`: the gathering spots for gold, from the node data (FARM-02): every node his skill gathers, in
-- the first zone of its spots his level reaches (FARM-09: never the other side's), its gold an hour at G.NODES_AN_HOUR
-- nodes an hour, each giving its items at their chances (FARM-07's worth, through Farming).
local function zoneOf(area) return FS.ask('Drops', 'zone', area) end
local function inReach(z, area, who)
    return z ~= nil and not (who.keepOut and who.keepOut[area]) and (z.l2 or 0) <= (who.level or 1) + G.ZONE_ABOVE
end
G:answer('farmSpots', function(key, who)
    who = who or {level = FS.game.level(), kinds = G.kinds(key), keepOut = {}}
    local out = {}
    for _, n in ipairs(FS.ask('Drops', 'nodes') or {}) do
        local rank = who.kinds and who.kinds[n.kind]
        if rank and rank >= (tonumber(n.skill) or 0) then
            for _, sp in ipairs(n.spots or {}) do
                local z = zoneOf(sp.area)
                if inReach(z, sp.area, who) and z.map then
                    local total, best, bestV = 0, nil, 0
                    local d = n.drops or {}
                    for i = 1, #d - 1, 2 do
                        local units = G.NODES_AN_HOUR * (d[i + 1] or 0) / 100 * (G.YIELD[n.kind] or 1)
                        local v = FS.ask('Farming', 'perHour', tostring(d[i]), units) or units * worth(d[i])
                        total = total + v
                        if v > bestV then best, bestV = tostring(d[i]), v end
                    end
                    if total > 0 then
                        out[#out + 1] = {key = n.kind .. ':' .. n.name .. ':' .. z.name, kind = n.kind, name = n.name,
                                         zone = z.name, place = {map = z.map, x = sp.x, y = sp.y}, perHour = total, best = best,
                                         skill = n.skill}
                    end
                    break
                end
            end
        end
    end
    return out
end)

-- `farmWhere (item, count, key, who)`: FARM-27a: where his own herbs and ore give an item: one row a zone in reach, its
-- biggest patch, never a node grey for him (FARM-32c). perHour is units an hour.
G:answer('farmWhere', function(item, count, key, who)
    who = who or {level = FS.game.level(), kinds = G.kinds(key), keepOut = {}}
    local out, best = {}, {}
    for _, e in ipairs(itemIndex()[tostring(item)] or {}) do
        local rank = who.kinds and who.kinds[e.kind]
        if rank and rank >= (tonumber(e.skill) or 0) and not G.noSkill(rank, e.skill) then
            for _, sp in ipairs((node(e.name) or {}).spots or {}) do
                local z = zoneOf(sp.area)
                if inReach(z, sp.area, who) and z.map then
                    local b = best[z.name]
                    if not b or (sp.count or 0) > (b.sp.count or 0) then best[z.name] = {e = e, sp = sp, z = z} end
                end
            end
        end
    end
    for zname, b in pairs(best) do
        out[#out + 1] = {text = (b.e.kind == 'herb' and 'Pick ' or 'Mine ') .. b.e.name .. ' in ' .. zname, kind = b.e.kind,
                         name = b.e.name, zone = zname, place = {map = b.z.map, x = b.sp.x, y = b.sp.y}, gather = true,
                         perHour = G.NODES_AN_HOUR * (b.e.chance or 0) / 100 * (G.YIELD[b.e.kind] or 1), spawns = b.sp.count}
    end
    table.sort(out, function(a, b) return a.text < b.text end)
    return out
end)

------------------------------------------------------------------------------------------------- the press, events
G:listen('Director.pressed', function(owner, key)
    if owner ~= 'Gathering' then return end
    local want = type(key) == 'string' and key:match('^want:(.+)$')
    if want then G:announce('planRun', want); return end           -- FARM-31: a "Gather N X" row opens the run planner
    if key == 'finder' and G.finderWanted then
        if FS.game.setTracking(G.finderWanted, true) then FS.game.say(G.finderWanted .. ' is on.')
        else FS.game.say('The game did not turn on ' .. G.finderWanted .. '.') end
        G.finderCheck()
    end
    if key == 'treasure' and G.treasureName then                        -- FARM-44c
        if FS.game.setTracking(G.treasureName, true) then FS.game.say(G.treasureName .. ' is on.')
        else FS.game.say('The game did not turn on ' .. G.treasureName .. '.') end
        G.treasureCheck()
    end
end)
G:listen('Travel.changed', function() FS.queue(G, 'way', function() G.finderCheck(); G.way() end, true) end)   -- OTHER-11v
G:listen('Farming.board', function() G.way() end)
for _, e in ipairs({'PLAYER_ALIVE', 'PLAYER_UNGHOST'}) do G:listen(e, function() G.finderCheck() end) end
G:listen('PLAYER_ENTERING_WORLD', function() G:after(2, function() G.finderCheck() end, 'finder') end)

G.def.init = function(m)
    -- ArthasForever2's own finds (its gatherSpots fact, FARM-42m), should the app carry them (squire_convert FACTS
    -- 'gatherSpots' -> 'Gathering'; not carried today): the same shape as ours, {mine/herb = {[map] = {[node] = {x, y}}}}.
    local b = m:imported()
    local gs = b and b.gatherSpots
    gs = type(gs) == 'table' and (gs.account and (gs.account.v or gs.account) or gs) or nil
    if type(gs) == 'table' then
        local a = m:saved()
        a.found = a.found or {}
        for kind, maps in pairs(gs) do
            if (kind == 'mine' or kind == 'herb') and type(maps) == 'table' then
                a.found[kind] = a.found[kind] or {}
                for map, nodes in pairs(maps) do
                    a.found[kind][map] = a.found[kind][map] or {}
                    for name, pts in pairs(type(nodes) == 'table' and nodes or {}) do
                        if not a.found[kind][map][name] and type(pts) == 'table' then a.found[kind][map][name] = pts end
                    end
                end
            end
        end
    end
    local s = m:charSaved()
    local t = clock()
    for id, at in pairs(s.checked or {}) do
        if type(at) ~= 'number' or at > t or t - at > G.CHECKED_KEEP then s.checked[id] = nil end
    end
    FS.game.soundBack(m:saved())                                     -- FARM-45a: a crash in the half second
end

G:answer('kinds', function(key) return G.kinds(key) end)
-- His own finds of a map (FARM-42m): {[node] = {x, y, ...}} (percent), for the run planner.
G:answer('found', function(kind, map) local a = G:saved().found; return a and a[kind] and a[kind][map] or nil end)
G:answer('noSkill', function(rank, skill) return G.noSkill(rank, skill) end)
G:answer('gives', function(item, least) return (G.gives(item, least)) end)
G:answer('node', function(name) return node(name) end)
-- FARM-51: what a node gave the account a pick, once picked G.MIN_PICKS times (his Scarce finds at his own rate:
-- Bountiful Harvest's doubled chance is in it): {[item] = units a pick}, picks; nothing before.
G:answer('picked', function(name)
    local m = (G:saved().picks or {})[name]
    if not (m and m.n >= G.MIN_PICKS) then return nil end
    local per = {}
    for id, n in pairs(m.items) do per[id] = n / m.n end
    return per, m.n
end)
G:answer('pace', function(level) return G.pace(level) end)
G:answer('values', function(map) G.spotsOn(map); return G.values(map) end)
G:answer('debug', function()
    local h = FS.game.position()
    local n = 0
    for _ in pairs(checked()) do n = n + 1 end
    local live = G.tracked()
    return {kinds = G.kinds(), map = h and h.map, spots = h and h.map and G.spotsOf[h.map] and #G.spotsOf[h.map] or nil,
            building = h and h.map and G.building[h.map] or nil, checked = n, target = target and target.id,
            tracked = live, switcher = ticker ~= nil, hud = hudShown, moving = moving, finder = G.finderWanted, treasure = G.treasureName}
end)
