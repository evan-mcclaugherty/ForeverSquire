-- Farm (game): the game side of Make Money.
--   * The farm log (FARM-02, FARM-03): every loot window from a place he can go back to is recorded with
--     where it came from (the mob, the node, the skin, the water), the zone and spot, the coin, the items
--     and the seconds since the last loot (Q-LOOT-05..08, Q-LOOT-10). Loot from no place (a disenchant,
--     a clam, a bag) is never recorded (FARM-15).
--   * The farm session (FARM-04, FARM-05): a start/stop button times it; it stops by itself at a hearth,
--     in a town or at a logout; at stop it says the time, the loot's worth, the coin and what was gathered
--     for the plans.
--   * The pickup chat (FARM-25): how many the plans still need, once per change; the login line lists them.
--   * The pick (FARM-13): a spot or a need picked is the big button, with the companion's arrow; "Go farm"
--     is always one button (MONEY-16).
--   * Flip stock (AH-62): what a flip bought is recorded, so the rules keep it for sale only; and a craft
--     to sell's made count (PROF-41).
-- The rules are Rules/Farm.lua's and Rules/Money.lua's; this file only reads the game and writes facts.
local ADDON, NS = ...
local G, U = NS.Game, NS.U
local F = NS.Farm
local FG = {}
NS.Farming = FG

FG.CAST_AGE = 10           -- Q-LOOT-06: the last cast is matched to a loot window within 10 s
FG.SEEN_AGE = 600          -- names of units seen are kept 10 minutes (the old addon's)
FG.HEARTBEAT = 30          -- seconds between two notes that a session still runs
FG.LOGOUT_GAP = 300        -- FARM-05: a session last noted longer ago than this at login ended at a logout (ours)
FG.HEARTH = {[8690] = true}   -- Hearthstone's spell (Q-SPELL-14: casts are known by spell id)
FG.PICK_REFRESH = 600      -- a loot in the picked zone keeps the pick (FARM-06), once in 10 minutes at most
FG.CHAT_WAIT = 10          -- FARM-25: a pickup waits this long for the plan that counts it
FG.TRIM_DELAY = 2          -- flip stock is set against what is held this long after a change
-- Q-LOOT-06: the gathering a cast is, by the spell's name.
FG.GATHER = {['Herb Gathering'] = 'herb', ['Mining'] = 'mine', ['Skinning'] = 'skin', ['Fishing'] = 'fish',
    ['Pick Pocket'] = 'pickpocket'}

local function store() return NS.store end
local function now() return G.now() end
local function clock() return G.clock() end
local function me() return G.charKey() end
local function money(c) return U.money(c) end
local function db() return store().db end

-- A rule context for this character on the plan in use, so the tab, the chat and the rules agree.
function FG.ctx(char)
    char = char or me()
    local plan = NS.plan
    local view = NS.planView or store():view()
    local out = {holdingsOf = function(c)
            if plan and plan.holdings and plan.holdings[c] then return plan.holdings[c] end
            return NS.Planner.holdings(view, c)
        end,
        want = function() end, remind = function() end, offer = function() end}
    return NS.Rules.context(view, char, me(), {id = 'FARM-07', title = 'Farming'}, out)
end

function FG.records() return store() and store():log('farm') or {} end

---------------------------------------------------------------------------------------------------
-- Who is being looted (Q-LOOT-06, Q-LOOT-07).

FG.seen, FG.looted, FG.cast, FG.lastAt = {}, {}, nil, {}

local function guidInfo(g)
    if type(g) ~= 'string' then return nil end
    local kind, id = g:match('^(%a+)%-%d+%-%d+%-%d+%-%d+%-(%d+)%-')
    return kind, tonumber(id)
end
FG.guidInfo = guidInfo

function FG.noteUnit(unit)
    local g = G.call('UnitGUID', unit)
    if type(g) == 'string' and g:match('^Creature') then
        FG.seen[g] = {name = G.call('UnitName', unit), level = G.call('UnitLevel', unit), at = clock()}
    end
end

local function spellName(id)
    local n = G.call('GetSpellInfo', id)
    if type(n) == 'string' then return n end
    local info = G.call('C_Spell.GetSpellInfo', id)
    return type(info) == 'table' and info.name or nil
end

-- Where a loot window's loot comes from: {kind, id, name, level}.
function FG.source(guid)
    local cast = FG.cast
    local recent = cast and clock() - (cast.at or 0) <= FG.CAST_AGE and cast or nil
    if G.call('IsFishingLoot') == true or (recent and recent.kind == 'fish') then
        return {kind = 'fish', id = 0, name = 'Fishing'}
    end
    local gk, id = guidInfo(guid)
    if gk == 'Creature' or gk == 'Vehicle' then
        local seen = FG.seen[guid]
        -- FARM-15a (11-17, Bumblewit's farm log): a pocket picked is neither the mob's drop nor its skin: before,
        -- the pocket counted as the loot and the corpse after it as a skin. Counted in the session, no spot.
        if recent and recent.kind == 'pickpocket' then
            FG.cast = nil                                    -- used: the corpse looted next is the mob's own
            return {kind = 'pickpocket', id = id, name = (seen and seen.name) or recent.target, level = seen and seen.level or nil}
        end
        local skin = (recent and recent.kind == 'skin') or FG.looted[guid] ~= nil     -- Q-LOOT-07
        if not skin then FG.looted[guid] = clock() end
        return {kind = skin and 'skin' or 'mob', id = id, name = (seen and seen.name) or (recent and recent.target),
            level = seen and seen.level or nil}
    end
    if gk == 'GameObject' then
        local kind = recent and (recent.kind == 'herb' or recent.kind == 'mine') and recent.kind or 'other'
        return {kind = kind, id = id, name = recent and recent.target or nil}
    end
    return {kind = 'item', id = 0}                                                     -- Q-LOOT-07: no place
end

---------------------------------------------------------------------------------------------------
-- The farm log (FARM-02, FARM-03, FARM-15).

FG.open = nil
function FG.onOpen()
    if not store() then return end
    FG.noteUnit('target')
    local n = G.call('GetNumLootItems') or 0
    local items, guid = {}, nil
    for slot = 1, n do
        local kind = G.call('GetLootSlotType', slot)
        local link = G.call('GetLootSlotLink', slot)
        local _, _, qty = G.call('GetLootSlotInfo', slot)
        local k = link and U.itemKey(link)
        if k and (kind == nil or kind == 1) then                                       -- Q-LOOT-05: items only
            items[#items + 1] = {item = k, count = (type(qty) == 'number' and qty > 0) and qty or 1}
        end
        if not guid then
            local g = G.call('GetLootSourceInfo', slot)
            if type(g) == 'string' then guid = g end
        end
    end
    local pos = NS.Pos and NS.Pos.read() or {}
    FG.open = {at = now(), money = G.call('GetMoney') or 0, items = items, src = FG.source(guid), pos = pos}
end

-- FARM-15: loot from no place (a disenchant, a clam, a bag, a chest with no name) is never recorded.
function FG.noPlace(src) return not F.PLACE_KIND[src.kind or ''] end

function FG.onClose()
    local o = FG.open
    FG.open = nil
    if not (o and store()) then return end
    local coin = math.max(0, (G.call('GetMoney') or 0) - (o.money or 0))               -- Q-LOOT-08
    if #o.items == 0 and coin == 0 then return end
    local s, p = o.src or {kind = 'item'}, o.pos or {}
    if s.kind == 'pickpocket' then                                                   -- FARM-15a: the session only
        FG.toSession({money = coin > 0 and coin or nil, items = o.items})
        for _, it in ipairs(o.items) do FG.pending[it.item] = clock() end
        return
    end
    if FG.noPlace(s) then return end
    local char = me()
    local dt
    if s.kind ~= 'skin' then                                                          -- a skin is the mob's own time
        local last = FG.lastAt[char]
        dt = last and math.floor(o.at - last + 0.5) or nil
        if dt and (dt <= 0 or dt > F.GAP) then dt = nil end
        FG.lastAt[char] = o.at
    end
    local rec = {at = o.at, char = char, kind = s.kind, npc = s.id, name = s.name, level = s.level,
        money = coin > 0 and coin or nil, secs = dt, items = #o.items > 0 and o.items or nil,
        place = p.map and {map = p.map, x = p.x and math.floor(p.x * 1000 + 0.5) / 1000, y = p.y and math.floor(p.y * 1000 + 0.5) / 1000} or nil,
        zone = p.zone, sub = p.sub ~= '' and p.sub or nil}
    store():append('farm', rec)
    if (s.kind == 'herb' or s.kind == 'mine') and FG.noteGather then pcall(FG.noteGather, rec) end   -- FARM-32
    if s.kind == 'herb' or s.kind == 'mine' then pcall(FG.keepSpot, rec) end                       -- FARM-42m
    if not FG.session() then pcall(FG.autoStart, rec) end                            -- FARM-29
    FG.toSession(rec)
    FG.keepPick(rec)
    for _, it in ipairs(o.items) do FG.pending[it.item] = clock() end                -- FARM-25
    if NS.Readers and NS.Readers.ensureInfo then
        local ids = {}
        for _, it in ipairs(o.items) do local id = U.itemId(it.item); if id then ids[id] = true end end
        pcall(NS.Readers.ensureInfo, ids)
    end
    if NS.MakeMoney and NS.MakeMoney.refresh then pcall(NS.MakeMoney.refresh) end
end

---------------------------------------------------------------------------------------------------
-- The farm session (FARM-04, FARM-05). Its tallies live in the saved file (db.farmSession, bookkeeping
-- that never moves the plan); only its start is a fact, so the companion shows it out in the world.

function FG.session()
    local s = store() and db().farmSession
    if type(s) == 'table' and s.char == me() then return s end
    return nil
end

local function inTown()
    local w = store() and store():get('where', me())
    return w ~= nil and w.town ~= nil and not w.instance
end
-- FARM-05: a city (a capital, or a town with a bank: PROF-01a's), where a farming run ends.
local function inCity()
    local w = store() and store():get('where', me())
    return w ~= nil and w.town ~= nil and not w.instance and (w.capital or w.bank) and true or false
end

-- FARM-28 (11-17: "it didn't tell me how many i had to go left to farm, once i hit the start farming timer my gold
-- i was making stopped showing ... it kind of fargot i was farming except for the timer"; his "1 through 6"): a
-- session farming a picked need has a goal, the need's gather ask when it starts (else the pick's count), counted
-- down from what the session loots of it; the companion's farm panel shows it with the money, the pace and the
-- last pickup. At the goal: a chat line (no sound: OTHER-12); the farm button then sets the next batch.
FG.RATE_MINUTES = 3        -- minutes of farming before an hourly rate and a pace are shown (ours)
function FG.goalFor(pick, base)
    if not (pick and (pick.kind == 'item' or pick.kind == 'run') and pick.item) then return nil end
    local n = pick.count
    local ok, needs = pcall(function() return NS.plan and F.needs(NS.plan, me(), FG.ctx(), FG.records()) end)
    if ok and type(needs) == 'table' then
        n = nil
        for _, e in ipairs(needs) do if e.item == pick.item then n = e.count; break end end
    end
    if not n or n <= 0 then return nil end
    return {item = pick.item, name = pick.name, count = n, base = base or 0}
end
-- A name for the panel: the item facts', else the client's answer now (a fresh loot may not be read yet).
function FG.itemName(item)
    local n = FG.ctx():name(item)
    if n and not tostring(n):find('^item ') then return n end
    local id = U.itemId(item)
    return (id and (G.call('C_Item.GetItemNameByID', id) or G.call('GetItemInfo', id))) or tostring(n)
end
function FG.got(s)
    local g = s and s.goal
    if not g then return nil end
    return math.max(0, ((s.loot or {})[g.item] or 0) - (g.base or 0))
end

function FG.start(how)
    if not store() then return false end
    if FG.session() then G.say('Your farm session is already running.'); return false end
    local t = now()
    local pos = NS.Pos and NS.Pos.read() or {}
    local pick = FG.picked()
    local goal = FG.goalFor(pick)
    db().farmSession = {char = me(), start = t, last = t, coin = 0, loot = {}, loots = 0, wasOut = not inTown(),
        zone = pos.zone, goal = goal, label = pick and pick.label or nil}
    db().farmNoAuto = nil
    store():set('farmSession', me(), {start = t, zone = pos.zone})
    local what = goal and string.format(' Counting %s: 0 of %d.', tostring(goal.name or FG.ctx():name(goal.item)), goal.count) or ''
    G.say((how == 'auto' and ('Farm session started with your first kill here.' .. what)
        or ('Farm session started.' .. what)) .. ' It stops at a hearth, in a city or at logout; the Make Money tab stops it too.')
    if NS.MakeMoney and NS.MakeMoney.refresh then pcall(NS.MakeMoney.refresh) end
    if NS.Companion and NS.Companion.refresh then pcall(NS.Companion.refresh) end
    return true
end

-- FARM-29 (11-17: "auto start when i'm at the area and make my first kill"): with a farm pick followed, the first
-- kill (or skin, herb, ore, catch) in its zone, out of a town, starts the session and counts in it. A session he
-- stopped himself does not start again by itself until he picks again.
FG.AUTO_KINDS = {mob = true, skin = true, herb = true, mine = true, fish = true}
function FG.autoStart(rec)
    local p = FG.picked()
    if not (p and p.zone and rec and rec.zone == p.zone and FG.AUTO_KINDS[rec.kind or '']) or inTown() then return false end
    local no = db().farmNoAuto
    if no and no == (tostring(p.key) .. '|' .. tostring(p.at)) then return false end
    return FG.start('auto')
end

function FG.toSession(rec)
    local s = FG.session()
    if not s then return end
    s.loots = s.loots + 1
    s.coin = s.coin + (rec.money or 0)
    local parts = {}
    for _, it in ipairs(rec.items or {}) do
        s.loot[it.item] = (s.loot[it.item] or 0) + (it.count or 1)
        if #parts < 3 then parts[#parts + 1] = '+' .. (it.count or 1) .. ' ' .. FG.itemName(it.item) end
    end
    if (rec.money or 0) > 0 then parts[#parts + 1] = money(rec.money) end
    if #parts > 0 then s.lastText = table.concat(parts, ', ') end
    s.last = now()
    if rec.kind == 'herb' or rec.kind == 'mine' then s.gathers = (s.gathers or 0) + 1 end     -- FARM-36: a lap's take
    -- FARM-28: the goal's count, said at each pickup of it; once at the goal, a chat line
    local g = s.goal
    if g then
        local hit = false
        for _, it in ipairs(rec.items or {}) do if it.item == g.item then hit = true end end
        if hit then
            local got, name = FG.got(s), tostring(g.name or FG.ctx():name(g.item))
            if got >= g.count and not g.done then
                g.done = true
                G.say(string.format('Done: %d %s for your plans (%d min). Press the farm button for the next batch, or hearth home.',
                    g.count, name, math.max(0, math.floor((now() - (s.start or now())) / 60 + 0.5))))
            elseif not g.done then
                G.say(string.format('%s: %d of %d (%d to go).', name, got, g.count, g.count - got))
            end
        end
    end
    if NS.Companion and NS.Companion.farmDirty then NS.Companion.farmDirty() end
    pcall(FG.runCheck)                                                                   -- FARM-35
end

-- The companion's farm panel (FARM-28): three lines, or nil with no session.
function FG.panel()
    local s = FG.session()
    if not s then return nil end
    local sum = FG.summary(s, now(), nil, true)
    local mins = math.max(0, (now() - (s.start or now())) / 60)
    local g, got = s.goal, FG.got(s)
    local lines = {}
    if g then
        local name = tostring(g.name or FG.ctx():name(g.item))
        if got >= g.count then lines[1] = string.format('%s: %d of %d, done', name, got, g.count)
        else lines[1] = string.format('%s: %d of %d, %d to go', name, got, g.count, g.count - got) end
        -- FARM-46: whether the other nodes are dark (a click on the panel switches it)
        local tg = FG.target()
        if got < g.count and FG.nodeKind(g.item) then
            lines[1] = lines[1] .. ((tg and tg.item == tostring(g.item)) and ' · only it on the map' or ' · every node shows')
        end
    else
        lines[1] = 'Farming: ' .. tostring(s.label or 'for gold')
    end
    local l2 = string.format('%d min · %s loot + %s coin', sum.minutes, money(sum.worth), money(sum.coin))
    if mins >= FG.RATE_MINUTES then
        local perHour = (sum.worth + sum.coin) * 60 / mins
        l2 = l2 .. ' · ~' .. money(perHour >= 100 and math.floor(perHour / 100) * 100 or math.floor(perHour)) .. ' an hour'
    end
    lines[2] = l2
    local l3 = 'Last: ' .. (s.lastText or 'nothing looted yet')
    if g and got < g.count and got >= 2 and mins >= FG.RATE_MINUTES then
        l3 = l3 .. ' · ~' .. math.max(1, math.ceil((g.count - got) / (got / mins))) .. ' min to go'
    end
    lines[3] = l3
    return lines, (g and got >= g.count) or false
end

-- What a session made: minutes, the loot's worth (FARM-07: the house's net as far as it takes it, else
-- the vendor's), the coin, and what of it the plans need. light: the running count only (the big button
-- draws it often: no walk over the plan, OTHER-11).
function FG.summary(s, ending, reason, light)
    local ctx = FG.ctx(s.char)
    local minutes = math.max(0, math.floor(((ending or now()) - (s.start or 0)) / 60 + 0.5))
    local worth = 0
    for _, item in ipairs(U.keys(s.loot or {})) do
        local v = F.worth(ctx, item)
        worth = worth + (v or 0) * s.loot[item]
    end
    local forPlans = {}
    if NS.plan and not light then
        local needs = F.needs(NS.plan, s.char, ctx, FG.records())
        local left = {}
        for _, e in ipairs(needs) do left[e.item] = e.count end
        for _, item in ipairs(U.keys(s.loot or {})) do
            local used = false
            for _, w in ipairs(NS.plan.wants or {}) do
                if w.char == s.char and w.acquire then
                    for _, i in ipairs(w.items) do if i == item then used = true end end
                end
            end
            if used or left[item] then
                forPlans[#forPlans + 1] = {item = item, count = s.loot[item], left = left[item] or 0, name = ctx:name(item)}
            end
        end
    end
    local parts = {string.format('Farm session ended%s: %d min.', reason and (' (' .. reason .. ')') or '', minutes)}
    parts[#parts + 1] = string.format('Loot worth about %s, %s in coin.', money(worth), money(s.coin or 0))
    if #forPlans > 0 then
        local t = {}
        for _, e in ipairs(forPlans) do
            t[#t + 1] = e.count .. ' ' .. tostring(e.name) .. (e.left > 0 and (' (' .. e.left .. ' more to go)') or '')
        end
        parts[#parts + 1] = 'For your plans: ' .. table.concat(t, ', ') .. '.'
    end
    return {char = s.char, minutes = minutes, worth = worth, coin = s.coin or 0, loots = s.loots or 0, forPlans = forPlans,
        reason = reason, at = ending or now(), text = table.concat(parts, ' ')}
end

function FG.stop(reason, at)
    local s = store() and db().farmSession
    if type(s) ~= 'table' then return nil end
    local sum = FG.summary(s, at or now(), reason)
    db().farmSession = nil
    db().farmLast = sum
    store():forget('runNotice', s.char)                                               -- FARM-35: said for that run only
    -- FARM-29: stopped by his own hand, the pick does not start a session again by itself
    local p = reason == 'stopped' and FG.picked()
    db().farmNoAuto = p and (tostring(p.key) .. '|' .. tostring(p.at)) or nil
    store():forget('farmSession', s.char)
    G.say(sum.text)
    if NS.MakeMoney and NS.MakeMoney.refresh then pcall(NS.MakeMoney.refresh) end
    if NS.Companion and NS.Companion.refresh then pcall(NS.Companion.refresh) end
    return sum
end

-- So far: minutes, coin, the loot's worth.
function FG.sofar()
    local s = FG.session()
    if not s then return nil end
    return FG.summary(s, now(), nil, true)
end

-- FARM-05: a hearth, a city (once the session has been out of one) and a logout stop it; a questing town on the way
-- never does (11-18, Sentinel Hill on his copper circuit: "when i'm farming i don't think towns should end the farm").
function FG.onSpell(unit, spellId)
    if unit ~= 'player' or not FG.HEARTH[tonumber(spellId) or -1] then return end
    if FG.session() then FG.stop('hearth') end
end
function FG.onWhere()
    local s = FG.session()
    if not s then return end
    if inCity() then
        if s.wasOut then FG.stop('in a city') end
    elseif not inTown() then
        s.wasOut = true
    end
end
-- At login: a session last noted long ago ended at the logout, at that note (a /reload keeps it, Q-SV-02).
function FG.atLogin()
    local s = store() and db().farmSession
    if type(s) ~= 'table' then return end
    if now() - (s.last or 0) > FG.LOGOUT_GAP then FG.stop('logout', s.last) end
end
function FG.beat()
    local s = FG.session()
    if s then s.last = now(); pcall(FG.runCheck) end
end

---------------------------------------------------------------------------------------------------
-- The pickup chat (FARM-25): how many the plans still need, said once per change; the login line lists
-- them all.

FG.pending, FG.said = {}, {}

function FG.afterPlan(plan)
    if not plan then return end
    local char = me()
    if FG.loginLine then
        FG.loginLine = nil
        local needs = F.needs(plan, char, FG.ctx(char), FG.records())
        local ctx = FG.ctx(char)
        local t = {}
        for _, e in ipairs(needs) do
            t[#t + 1] = e.count .. ' ' .. tostring(ctx:name(e.item))
            FG.said[e.item] = e.count
        end
        if #t > 0 then G.say('To gather or farm for your plans: ' .. table.concat(t, ', ') .. '.') end
    end
    if not next(FG.pending) then return end
    local ctx = FG.ctx(char)
    local needs = F.needs(plan, char, ctx, FG.records())
    local left = {}
    for _, e in ipairs(needs) do left[e.item] = e.count end
    local s = FG.session()
    local goalItem = s and s.goal and s.goal.item
    for _, item in ipairs(U.keys(FG.pending)) do
        local n = left[item] or 0
        local was = FG.said[item]
        if item == goalItem then
            FG.pending[item] = nil                     -- FARM-28: the session's goal says its own count
        elseif was ~= nil and n ~= was then
            if n > 0 then G.say(string.format('%s: %d more for your plans.', tostring(ctx:name(item)), n))
            else G.say(string.format('%s: enough for your plans.', tostring(ctx:name(item)))) end
            FG.said[item] = n
            FG.pending[item] = nil
        elseif was == nil and n > 0 then
            -- first seen in the needs with this pickup: say it once
            G.say(string.format('%s: %d more for your plans.', tostring(ctx:name(item)), n))
            FG.said[item] = n
            FG.pending[item] = nil
        elseif clock() - (FG.pending[item] or 0) > FG.CHAT_WAIT then
            FG.pending[item] = nil
        end
    end
end

---------------------------------------------------------------------------------------------------
-- The pick (FARM-06, FARM-13) and "Go farm" (MONEY-16).

-- Pick a spot (from F.spots) or a need ({item, count, where = F.where row}).
function FG.pickSpot(spot, send)
    if not (store() and spot) then return false end
    local p = spot.place
    store():set('farmPick', me(), {kind = 'spot', key = spot.key, label = spot.label or F.label(spot), zone = spot.zone,
        place = p and p.map and p.x and {map = p.map, x = p.x, y = p.y} or nil, tier = 'money', perHour = spot.perHour,
        item = spot.best, target = spot.name, at = now()})                        -- ROUTE-09: target names its loop
    FG.aim(p, spot.label, send)
    return true
end

function FG.pickNeed(need, src)
    if not (store() and need and src) then return false end
    local ctx = FG.ctx()
    local p = src.place
    store():set('farmPick', me(), {kind = 'item', key = 'item:' .. tostring(need.item), item = need.item, count = need.count,
        name = ctx:name(need.item), label = src.text, zone = src.zone, place = p and p.map and p.x and {map = p.map, x = p.x, y = p.y} or nil,
        tier = need.tier or 'money', target = src.target, at = now()})            -- ROUTE-09: target names its loop
    FG.aim(p, src.text)
    return true
end

-- FARM-32: a run of the planner (Rules/RunPlan.lua) as the farm pick: its zone and area, its nodes (the first names
-- its circuit, Game/Route.lua), its first plan item counted down by the farm panel (FARM-28).
function FG.pickRun(run)
    if not (store() and run and run.place) then return false end
    local first = run.plan and run.plan[1]
    local ctx = FG.ctx()
    local kinds = ({both = 'herbs and ore', herb = 'herbs', mine = 'ore'})[run.kinds or 'both'] or 'nodes'
    local keep = {}
    for k, v in pairs(run) do if type(v) ~= 'function' then keep[k] = v end end
    store():set('farmPick', me(), {kind = 'run', key = run.key, label = string.format('Gather %s in %s', kinds, run.zone),
        zone = run.zone, place = {map = run.place.map, x = run.place.x, y = run.place.y},
        item = first and first.item or nil, count = first and first.need or nil, name = first and ctx:name(first.item) or nil,
        tier = first and 'prof' or 'money', target = run.nodes and run.nodes[1] or nil, run = keep, at = now()})
    store():forget('runNotice', me())
    db().farmNoAuto = nil
    FG.aim(run.place, run.zone)
    return true
end

-- FARM-35 (11-18: "yes"): on a run under way, when its goal is met, a skill turns grey for all its nodes, its minutes
-- are up, the bags are full, or a lap brought under half what was expected (others got there first): the next goal or
-- area is suggested, a row and a chat line, once each; it never switches by itself.
FG.THIN = 0.5
function FG.runCheck(why)
    local p = FG.picked()
    local s = FG.session()
    if not (p and p.kind == 'run' and type(p.run) == 'table' and s) then return nil end
    local run = p.run
    local reason, text
    if why == 'thin' then
        reason, text = 'thin', 'this lap brought under half what it should (others may be gathering here)'
    elseif s.goal and (FG.got(s) or 0) >= s.goal.count then
        reason, text = 'goal', string.format('%s done', tostring(s.goal.name or FG.ctx():name(s.goal.item)))
    else
        local RP = NS.RunPlan
        local sk = store():get('skills', me()) or {}
        local rows = NS.NodeData and NS.NodeData.nodes and NS.NodeData.nodes[run.zone] or {}
        local grey, any = true, false
        for _, name in ipairs(run.nodes or {}) do
            for _, r in ipairs(rows) do
                if r[2] == name and RP and RP.KIND_SKILL[r[1]] then
                    any = true
                    local rank = sk[RP.KIND_SKILL[r[1]]] and sk[RP.KIND_SKILL[r[1]]].rank
                    if RP.colour(rank, r[3]) ~= 'grey' then grey = false end
                end
            end
        end
        local mins = (now() - (s.start or now())) / 60
        local bags = store():get('bags', me())
        local full = bags and NS.Bag and NS.Bag.freeSlots and NS.Bag.freeSlots(bags) <= 0
        if any and grey then reason, text = 'grey', 'your skill has outgrown these nodes'
        elseif run.minutes and mins >= run.minutes then reason, text = 'time', string.format('your %d minutes are up', run.minutes)
        elseif full then reason, text = 'bags', 'your bags are full' end
    end
    if not reason then return nil end
    s.runSaid = s.runSaid or {}
    if s.runSaid[reason] then return nil end
    s.runSaid[reason] = true
    store():set('runNotice', me(), {reason = reason, text = text, at = now(),
        why = string.format('On your run in %s: %s. Press for the next goal or area; nothing changes by itself.', tostring(run.zone), text)})
    G.say('Run: ' .. text .. '. "Plan the next run" is on your list.')
    return reason
end

-- FARM-36: a lap of a circuit done (Game/Route.lua): what it brought (the session's herb and ore loots since the last
-- lap), kept with the circuit (the last 20); a lap under half what was expected says so (FARM-35).
FG.LAPS_KEPT = 20
function FG.lapDone(key, spots, minutes)
    local s = FG.session()
    if not (s and key and store()) then return nil end
    local n = (s.gathers or 0) - (s.lapBase or 0)
    s.lapBase = s.gathers or 0
    local d = db()
    d.circuits = type(d.circuits) == 'table' and d.circuits or {}
    local c = type(d.circuits[key]) == 'table' and d.circuits[key] or {missed = {}, bends = {}}
    d.circuits[key] = c
    c.laps = type(c.laps) == 'table' and c.laps or {}
    c.laps[#c.laps + 1] = {at = now(), nodes = n, spots = spots or 0, minutes = minutes}
    while #c.laps > FG.LAPS_KEPT do table.remove(c.laps, 1) end
    local p = FG.picked()
    local RP = NS.RunPlan
    if p and p.kind == 'run' and p.key == key and RP and (spots or 0) > 0 then
        local yield = RP.measuredYield(d.circuits, key) or RP.SPOT_YIELD
        if n < FG.THIN * spots * yield then FG.runCheck('thin') end
    end
    return n
end

function FG.unpick()
    if store() then store():forget('farmPick', me()) end
end

-- FARM-46 (11-22: "when specificaly farming lets say tin, all other nodes get gray dots"; "4. one"; "5. visible while
-- farming, anything farming is visible no matter what"): the one item he farms now, when herb or ore nodes give it: the
-- farm session's goal while it is short, else the farm pick's item while the plans still ask for it. Nil once that is met,
-- switched off for this pick (a click on the farm panel) or with the Map panel's "Dark dot: all but what I'm farming" off. Looked at every
-- 2 s at most (the spots look four times a second).
FG.TARGET_CHANCE = 25          -- a node gives an item it drops this often or more (ours: a Tin Vein's Coarse Stone, 41%)
FG.TARGET_EVERY = 2
function FG.nodeGives(r, item)
    local list = type(r) == 'table' and type(r[8]) == 'table' and r[8] or {}
    item = tostring(item)
    for i = 1, #list - 1, 2 do
        if tostring(list[i]) == item and (tonumber(list[i + 1]) or 0) >= FG.TARGET_CHANCE then return true end
    end
    return false
end
local nodeKinds = {}
-- 'mine' or 'herb' when a node of that kind gives the item (Data/NodeData.lua), else nil.
function FG.nodeKind(item)
    item = tostring(item)
    if nodeKinds[item] ~= nil then return nodeKinds[item] or nil end
    local found = false
    for _, rows in pairs(NS.NodeData and NS.NodeData.nodes or {}) do
        for _, r in ipairs(rows) do
            if (r[1] == 'mine' or r[1] == 'herb') and FG.nodeGives(r, item) then found = r[1]; break end
        end
        if found then break end
    end
    nodeKinds[item] = found
    return found or nil
end
local targetMemo, targetAt, goalRev, goalKey, goalOk
function FG.target(fresh)
    local t = G.clock()
    if not fresh and targetAt and t - targetAt < FG.TARGET_EVERY then return targetMemo end
    targetAt, targetMemo = t, nil
    local Hd = NS.Hud
    if Hd and Hd.spotOpt and not Hd.spotOpt('farmOnly') then return nil end
    local pick, s = FG.picked(), FG.session()
    local item, name
    if s and s.goal then
        if (FG.got(s) or 0) >= (s.goal.count or 0) then return nil end
        item, name = s.goal.item, s.goal.name
    elseif pick and pick.item and (pick.kind == 'item' or pick.kind == 'run') then
        -- the plans still ask for it (worked out again only with a new plan)
        local key = tostring(pick.key) .. '|' .. tostring(pick.item)
        if goalRev ~= NS.planRev or goalKey ~= key then
            goalRev, goalKey = NS.planRev, key
            local ok, g = pcall(FG.goalFor, pick)
            goalOk = ok and g ~= nil
        end
        if not goalOk then return nil end
        item, name = pick.item, pick.name
    end
    if not item then return nil end
    if pick and pick.targetOff and tostring(pick.item) == tostring(item) then return nil end
    local kind = FG.nodeKind(item)
    if not kind then return nil end
    targetMemo = {item = tostring(item), name = name or FG.itemName(item), kind = kind}
    if FG.targetSaid ~= targetMemo.item then
        FG.targetSaid = targetMemo.item
        G.say(string.format('Farming %s: every other node is a dark dot on the map and the HUD. A click on the farm panel '
            .. '(or "Dark dot: all but what I am farming" in the HUD Map panel) shows them all.', tostring(targetMemo.name)))
    end
    return targetMemo
end
-- The farm panel's click: what he farms now shows alone, or with every node (this pick only).
function FG.toggleTarget()
    local p = store() and store():get('farmPick', me())
    if type(p) ~= 'table' then return false end
    local q = U.copy(p)
    q.targetOff = not p.targetOff or nil
    store():set('farmPick', me(), q)
    FG.target(true)
    if NS.Spots and NS.Spots.refresh then pcall(NS.Spots.refresh) end
    G.say(q.targetOff and 'Every node shows on the map again.' or 'Only what you farm shows on the map.')
    return true
end

function FG.picked()
    local p = store() and store():get('farmPick', me())
    if type(p) ~= 'table' or now() - (p.at or 0) > F.PICK_HOURS * 3600 then return nil end
    return p
end

-- The arrow at it now (UI-23), and the companion's button on its row once the errands carry it.
function FG.aim(place, label, send)
    FG.pickPending = true
    -- ROUTE-12c (11-23, his partner on Make Money: "Killing the skeletal horrors", then "Go Farm": no Shortest Path trip):
    -- his press on Make Money (a spot, "Go farm") sends its trip at once, as the gather picker's press does (ROUTE-12,
    -- UI/GatherPick.lua GP.go): a far one Shortest Path Forever's, a near one our arrow's. The automatic send
    -- (Game/Route.lua R.auto) only stood in for it, waited for the farm row to lead the arrow, and never sends a trip it
    -- sent before.
    if send and place and place.map and NS.Route and NS.Route.goPlace and NS.Route.goPlace(place, label) then return end
    if NS.Route and NS.Route.far and NS.Route.far(place) then return end      -- Shortest Path would not take it: R.auto
    if place and place.map and NS.Arrow and NS.Arrow.pin then pcall(NS.Arrow.pin, place, label) end
end
function FG.afterErrands(e)
    if not FG.pickPending or not e then return end
    for _, r in ipairs(e.rows or {}) do
        if r.kind == 'farm-spot' and not r.grey then
            FG.pickPending = nil
            local C = NS.Companion
            if C and C.state then C.state.pick = r.id; if C.refresh then pcall(C.refresh) end end
            return
        end
    end
end

-- FARM-06: a loot in the picked zone keeps the pick (it lasts while he farms there).
function FG.keepPick(rec)
    local p = FG.picked()
    if not p or not rec.zone or rec.zone ~= p.zone or now() - (p.at or 0) < FG.PICK_REFRESH then return end
    local q = U.copy(p)
    q.at = now()
    store():set('farmPick', me(), q)
end

-- The spots for the character being played, from where he stands.
function FG.spots()
    local ctx = FG.ctx()
    local opts = {records = FG.records(), here = NS.Pos and NS.Pos.read() or nil, faction = ctx:me().faction,
        locate = NS.Arrow and NS.Arrow.locate or nil, travel = NS.Route and NS.Route.minutes or nil, split = FG.split()}
    return F.spots(ctx, opts), ctx
end

-- FARM-16: the house's sales of an item are split between the characters holding it to sell.
function FG.split()
    local plan = NS.plan
    return function(item)
        local n = 0
        for _, list in pairs(plan and plan.holdings or {}) do
            for _, h in ipairs(list) do
                if h.item == item and (h.place == 'bags' or h.place == 'bank') then n = n + 1; break end
            end
        end
        return math.max(1, n)
    end
end

-- Where a need comes from, for the character being played (FARM-14).
function FG.where(item, count)
    local ctx = FG.ctx()
    return F.where(ctx, item, count, {records = FG.records(), here = NS.Pos and NS.Pos.read() or nil,
        faction = ctx:me().faction, locate = NS.Arrow and NS.Arrow.locate or nil, travel = NS.Route and NS.Route.minutes or nil, now = now()})
end

-- MONEY-16: "Go farm" is always one button: the pick, else the best spot for this character.
function FG.goFarm()
    local p = FG.picked()
    if p then
        FG.aim(p.place, p.label, true)                                             -- ROUTE-12c
        G.say('Farm: ' .. tostring(p.label) .. '.')
        return p
    end
    local list = FG.spots()
    local best = list[1]
    if not best then G.say('Nothing in your range sells well enough to farm yet.'); return nil end
    FG.pickSpot(best, true)                                                        -- ROUTE-12c
    G.say('Farm: ' .. tostring(best.label) .. ' (about ' .. money(best.perHour) .. ' an hour).')
    return best
end

---------------------------------------------------------------------------------------------------
-- The picked row's big button (FARM-13): the session's timer and loot so far; a press starts the session.

local function farmLabel(row)
    local s = FG.session()
    if s then
        local g = s.goal
        if g and (FG.got(s) or 0) >= g.count then                                  -- FARM-28: the goal reached
            return 'Done: ' .. g.count .. ' ' .. tostring(g.name or FG.ctx():name(g.item)) .. ' · press for more', 'ready'
        end
        local sum = FG.summary(s, now(), nil, true)
        return string.format('Farming %d min: %s', sum.minutes, money(sum.worth + sum.coin)), 'ready'
    end
    return 'Start farming: ' .. tostring(row.title or ''), 'ready'
end
-- FARM-28: at the goal, a press sets the next batch (what the plans still ask), or ends the session when they
-- ask no more.
function FG.nextBatch()
    local s = FG.session()
    if not s or not s.goal then return nil end
    local g = s.goal
    local nextGoal = FG.goalFor(FG.picked() or {kind = 'item', item = g.item, name = g.name, count = g.count},
        (s.loot or {})[g.item] or 0)
    if not nextGoal then
        G.say(tostring(g.name or FG.ctx():name(g.item)) .. ': enough for your plans.')
        FG.stop('done')
        return nil
    end
    s.goal = nextGoal
    G.say(string.format('Next batch: %d %s.', nextGoal.count, tostring(nextGoal.name or FG.ctx():name(nextGoal.item))))
    if NS.Companion and NS.Companion.refresh then pcall(NS.Companion.refresh) end
    return nextGoal
end
local function farmPress(row)
    local s = FG.session()
    if s then
        if s.goal and (FG.got(s) or 0) >= s.goal.count then FG.nextBatch(); return 'shown' end
        local sum = FG.summary(s, now(), nil, true)
        return 'shown', string.format('Farming %d min: loot worth about %s, %s in coin.', sum.minutes, money(sum.worth), money(sum.coin))
    end
    FG.start()
    return 'acting'
end

---------------------------------------------------------------------------------------------------
-- Flip stock (AH-62) and a craft to sell's made count (PROF-41).

function FG.stock(char)
    local s = store() and store():get('flipStock', char or me())
    return type(s) == 'table' and s or {}
end

function FG.addStock(item, n, unit)
    if not (item and n and n > 0) then return end
    local s = U.copy(FG.stock())
    local r = s[item] or {count = 0}
    local total = (r.count or 0) + n
    r.unit = math.floor(((r.unit or unit or 0) * (r.count or 0) + (unit or r.unit or 0) * n) / total + 0.5)
    r.count, r.at = total, now()
    s[item] = r
    store():set('flipStock', me(), s)
end

-- The plan's flip want for an item and kind ('house' or 'vendor'), and its unit cost.
function FG.flipWant(item, kind)
    for _, w in ipairs(NS.plan and NS.plan.wants or {}) do
        if w.char == me() and w.flip == item and w.flipKind == kind then
            local src = w.sources and w.sources[1]
            local unit = src and src.count and src.count > 0 and math.floor(src.cost / src.count + 0.5)
                or (w.units and w.units[1] and w.units[1].price)
            return w, unit
        end
    end
end

-- A house buy reaching the transit list (Game/House.lua puts it there, AH-48): a flip's is flip stock.
function FG.onTransit()
    local list = store():get('transit', me()) or {}
    local seen = db().flipSeen or {}
    db().flipSeen = seen
    local keep = {}
    for _, t in ipairs(list) do
        local id = t.id or (tostring(t.item) .. ':' .. tostring(t.at))
        keep[id] = true
        if not seen[id] and t.from == 'house' and t.how == 'bought' then
            seen[id] = true
            local w, unit = FG.flipWant(tostring(t.item), 'house')
            if w then FG.addStock(tostring(t.item), math.min(t.count or 0, w.count or 0), unit) end
        end
    end
    for id in pairs(seen) do if not keep[id] then seen[id] = nil end end
end

-- A vendor flip bought at an open vendor: the bags' count of its item rises (AH-61).
FG.vendorBase = nil
function FG.countBags(item)
    local n = 0
    for _, c in pairs(store():get('bags', me()) or {}) do
        for _, it in pairs(type(c) == 'table' and c.items or {}) do if it.item == item then n = n + (it.count or 1) end end
    end
    return n
end
function FG.onMerchantShow()
    FG.vendorBase = {}
    for _, w in ipairs(NS.plan and NS.plan.wants or {}) do
        if w.char == me() and w.flipKind == 'vendor' then FG.vendorBase[w.flip] = FG.countBags(w.flip) end
    end
end
function FG.onBagsAtVendor()
    if not FG.vendorBase then return end
    for item, base in pairs(FG.vendorBase) do
        local n = FG.countBags(item)
        if n > base then
            local w, unit = FG.flipWant(item, 'vendor')
            if w then FG.addStock(item, math.min(n - base, w.count or 0), unit) end
            FG.vendorBase[item] = n
        end
    end
end

-- Flip stock is set against what is held: sold or used, it comes off; none left, the record goes. A
-- shortfall counts only when two looks a few seconds apart both see it: collecting the mail takes the
-- transit entry a moment before the bags are read again, and the stock must not vanish in between.
FG.short = {}
function FG.trimStock()
    local s = FG.stock()
    if not next(s) then FG.short = {}; return end
    local held = {}
    for _, h in ipairs(NS.Planner.holdings(store():view(), me())) do held[h.item] = (held[h.item] or 0) + (h.count or 1) end
    local out, changed, again = {}, false, false
    local seen = {}
    for item, r in pairs(s) do
        local n = math.min(r.count or 0, held[item] or 0)
        if n < (r.count or 0) and FG.short[item] ~= n then
            FG.short[item] = n                                   -- the first look: wait for a second
            seen[item], again = true, true
            out[item] = r
        elseif n < (r.count or 0) then
            changed = true
            if n > 0 then
                local c = U.copy(r)
                c.count = n
                out[item] = c
            end
        else
            out[item] = r
        end
    end
    for item in pairs(FG.short) do if not seen[item] then FG.short[item] = nil end end
    if changed then store():set('flipStock', me(), out) end
    if again and C_Timer and C_Timer.After then C_Timer.After(FG.TRIM_DELAY * 2, function() pcall(FG.trimStock) end) end
end

-- PROF-41: a craft to sell's products counted as they are made; the pick ends once its count is made.
function FG.countMade()
    local p = store():get('moneyPick', me())
    if type(p) ~= 'table' or not p.item then return end
    local held = 0
    for _, h in ipairs(NS.Planner.holdings(store():view(), me())) do
        if h.item == tostring(p.item) and h.place ~= 'worn' then held = held + (h.count or 1) end
    end
    local per = math.max(1, p.qty or 1)
    local made = math.floor(math.max(0, held - (p.base or 0)) / per)
    if made > (p.made or 0) then
        local q = U.copy(p)
        q.made = math.min(made, q.count or made)
        if q.made >= (q.count or 0) then
            store():forget('moneyPick', me())
            G.say(string.format('Made %d %s to sell.', q.count or q.made, tostring(FG.ctx():name(p.item))))
        else
            store():set('moneyPick', me(), q)
        end
    end
end

-- Pick a craft to sell from the board (PROF-41): its maker's wants and craft row follow.
function FG.pickCraft(row, level)
    if not (store() and row and row.char) then return false end
    local held = 0
    for _, h in ipairs(NS.Planner.holdings(store():view(), row.char)) do
        if h.item == row.item and h.place ~= 'worn' then held = held + (h.count or 1) end
    end
    local lv = row.levels and row.levels[level or row.best or 1]
    store():set('moneyPick', row.char, {item = row.item, spell = row.spell, prof = row.prof, level = level or row.best or 1,
        count = math.max(1, lv and lv.n or row.batch or 1), qty = row.qty, base = held, made = 0, at = now()})
    return true
end
function FG.unpickCraft(char) if store() then store():forget('moneyPick', char or me()) end end

---------------------------------------------------------------------------------------------------
-- /af farm and /af money.

NS.commands = NS.commands or {}
NS.commands.farm = function(rest)
    rest = tostring(rest or ''):lower()
    if rest == 'start' then FG.start()
    elseif rest == 'stop' then if not FG.stop('stopped') then G.say('No farm session is running.') end
    elseif rest == 'go' then FG.goFarm()
    else
        local s = FG.sofar()
        if s then G.say(string.format('Farming %d min: loot worth about %s, %s in coin.', s.minutes, money(s.worth), money(s.coin)))
        else G.say('/af farm start | stop | go') end
    end
end
NS.commands.money = function()
    if NS.MakeMoney and NS.MakeMoney.text then
        for line in NS.MakeMoney.text():gmatch('[^\n]+') do print('  ' .. line) end
    end
end

---------------------------------------------------------------------------------------------------
-- Events.

local function on(event, fn) pcall(G.on, event, fn) end                                -- Q-EVT-01

on('LOOT_OPENED', function() pcall(FG.onOpen) end)
on('LOOT_CLOSED', function() pcall(FG.onClose) end)
on('PLAYER_TARGET_CHANGED', function() pcall(FG.noteUnit, 'target') end)
on('UPDATE_MOUSEOVER_UNIT', function() pcall(FG.noteUnit, 'mouseover') end)
on('UNIT_SPELLCAST_SENT', function(_, unit, target, _, spellId)
    if unit ~= 'player' then return end
    local name = spellName(spellId)
    FG.cast = {kind = name and FG.GATHER[name] or nil, target = target, at = clock()}
end)
on('UNIT_SPELLCAST_SUCCEEDED', function(_, unit, _, spellId) pcall(FG.onSpell, unit, spellId) end)
on('PLAYER_ENTERING_WORLD', function()
    local t = clock()
    for g, s in pairs(FG.seen) do if t - (s.at or 0) > FG.SEEN_AGE then FG.seen[g] = nil end end
    FG.looted = {}                                                                    -- Q-LOOT-07: per session
end)
on('PLAYER_LOGOUT', function() pcall(FG.beat) end)                                    -- Q-SV-02
on('MERCHANT_SHOW', function() pcall(FG.onMerchantShow) end)
on('MERCHANT_CLOSED', function() FG.vendorBase = nil end)

-- The picked farming's row (FARM-13): its own kind, so the big button times the session and starts it.
if NS.Act and NS.Act.kind then NS.Act.kind('farm-spot', {label = farmLabel, press = farmPress}) end

local trimAt
local function soonTrim()
    if trimAt then return end
    trimAt = true
    local function go()
        trimAt = nil
        pcall(FG.trimStock)
        pcall(FG.countMade)
    end
    if C_Timer and C_Timer.After then C_Timer.After(FG.TRIM_DELAY, go) else go() end
end

NS.onLoad = NS.onLoad or {}
table.insert(NS.onLoad, function(s)
    s:onChange(function(kind)
        if kind == 'transit' then pcall(FG.onTransit) end
        if kind == 'bags' then pcall(FG.onBagsAtVendor) end
        if kind == 'bags' or kind == 'bank' or kind == 'transit' or kind == 'mailbox' then soonTrim() end
        if kind == 'where' then pcall(FG.onWhere) end
    end)
end)
on('PLAYER_LOGIN', function()
    FG.loginLine = true
    -- a few seconds on: the prices (Boot.lua, at this same event) are loaded, so the summary prices the loot
    if C_Timer and C_Timer.After then C_Timer.After(3, function() pcall(FG.atLogin) end) else pcall(FG.atLogin) end
    if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(FG.HEARTBEAT, function() pcall(FG.beat) end) end
end)
if NS.Sched and NS.Sched.onPlan then NS.Sched.onPlan(function(plan) pcall(FG.afterPlan, plan) end) end
if NS.Sched and NS.Sched.onErrands then NS.Sched.onErrands(function(e) pcall(FG.afterErrands, e) end) end

-- FARM-47a (11-24: "i don't think anything is sitting at 1g a pick right now ... something that differentiates 'farming
-- node' from 'BINGO', like 'CANT PASS THIS'"): what a node is worth a pick to him, from his own picks (his scarce finds
-- at his own rate), else the node data's chances; money = twice his usual pick in the zone; bingo = a rarer drop
-- (under FG.RARE a pick) that alone nets FG.BINGO_HOURS of his farming. {[node name] = {value, money, bingo}}.
FG.MONEY_X, FG.MIN_PICKS, FG.RARE, FG.BINGO_HOURS = 2, 10, 0.10, 1
function FG.nodeValues(zone, kinds)
    local now = G.clock()
    local c = FG._nv
    if c and c.zone == zone and c.rev == NS.planRev and now - c.at < 30 then return c.out end
    local out = {}
    local view, F = NS.planView, NS.Farm
    local rows = zone and NS.NodeData and NS.NodeData.nodes and NS.NodeData.nodes[zone] or {}
    if not (view and F and F.worth and NS.Rules and NS.Rules.context) then return out end
    local ctx = NS.Rules.context(view, me(), me(), {id = 'FARM-47a'}, {})
    local memo = {}
    local function worth(item)
        if memo[item] == nil then
            local ok, v = pcall(F.worth, ctx, tostring(item))
            memo[item] = ok and tonumber(v) or 0
        end
        return memo[item]
    end
    -- his picks by node: {n, items = {[item] = count}}
    local mine = {}
    for _, rec in ipairs(FG.records()) do
        if (rec.kind == 'herb' or rec.kind == 'mine') and rec.name and rec.char == me() then
            local m = mine[rec.name] or {n = 0, items = {}}
            m.n = m.n + 1
            for _, it in ipairs(rec.items or {}) do
                local id = U.itemId(it.item)
                if id then m.items[id] = (m.items[id] or 0) + (it.count or 1) end
            end
            mine[rec.name] = m
        end
    end
    local hour = NS.Pantry and NS.Pantry.goldMinute and NS.Pantry.goldMinute()
    hour = hour and hour * 60 or nil
    local values = {}
    for _, r in ipairs(rows) do
        local kind, name = r[1], r[2]
        if (kind == 'herb' or kind == 'mine') and (not kinds or kinds[kind]) and not out[name] then
            local value, bingo = 0, false
            local m = mine[name]
            local per = {}
            if m and m.n >= FG.MIN_PICKS then
                for id, cnt in pairs(m.items) do per[id] = cnt / m.n end
            else
                local drops = type(r[8]) == 'table' and r[8] or {}
                for i = 1, #drops - 1, 2 do per[tonumber(drops[i])] = (tonumber(drops[i + 1]) or 0) / 100 end
            end
            for id, rate in pairs(per) do
                local w = worth(id)
                value = value + rate * w
                if rate > 0 and rate < FG.RARE and hour and hour > 0 and w >= hour * FG.BINGO_HOURS then bingo = true end
            end
            out[name] = {value = math.floor(value + 0.5), bingo = bingo or nil}
            values[#values + 1] = value
        end
    end
    table.sort(values)
    local usual = #values > 0 and values[math.floor((#values + 1) / 2)] or 0
    for _, v in pairs(out) do v.money = usual > 0 and v.value >= usual * FG.MONEY_X or nil end
    FG._nv = {zone = zone, rev = NS.planRev, at = now, out = out, usual = usual}
    return out
end

-- FARM-42m: every herb or ore he gathers, its spot kept for good (GatherMate2 no longer needed): {mine/herb = {[map] =
-- {[node name] = {x, y, ...} percent}}}, a spot more than FG.SPOT_NEW percent from those kept.
NS.Store.KINDS.gatherSpots = '"account"'
FG.SPOT_NEW = 0.5
function FG.keepSpot(rec)
    local p = rec and rec.place
    if not (p and p.map and p.x and p.y and rec.name and (rec.kind == 'herb' or rec.kind == 'mine')) then return false end
    local x, y = math.floor(p.x * 10000 + 0.5) / 100, math.floor(p.y * 10000 + 0.5) / 100
    local have = store():get('gatherSpots', 'account')
    local list = type(have) == 'table' and have[rec.kind] and have[rec.kind][p.map] and have[rec.kind][p.map][rec.name] or {}
    for i = 1, #list - 1, 2 do
        if math.abs(list[i] - x) < FG.SPOT_NEW and math.abs(list[i + 1] - y) < FG.SPOT_NEW then return false end
    end
    local gd = NS.GatherData
    local known = gd and gd[rec.kind] and gd[rec.kind][p.map] and gd[rec.kind][p.map][rec.name] or {}
    for i = 1, #known - 1, 2 do
        if math.abs(known[i] - x) < FG.SPOT_NEW and math.abs(known[i + 1] - y) < FG.SPOT_NEW then return false end
    end
    local all = U.copy(type(have) == 'table' and have or {})
    all[rec.kind] = all[rec.kind] or {}
    all[rec.kind][p.map] = all[rec.kind][p.map] or {}
    local l = all[rec.kind][p.map][rec.name] or {}
    l[#l + 1] = x
    l[#l + 1] = y
    all[rec.kind][p.map][rec.name] = l
    store():set('gatherSpots', 'account', all)
    return true
end

-- FARM-32 ("checked against what Forever gives"): a herb or ore gathered counts for its colour (the node's skill, the
-- rank now), and a point that comes with it is counted (Game/Professions.lua P.noteGather): the run planner's chances
-- follow his own once enough are counted (PROF-61's measure).
function FG.noteGather(rec)
    local RP, P = NS.RunPlan, NS.Professions
    if not (RP and P and P.noteGather and rec and rec.name and rec.zone) then return end
    local prof = RP.KIND_SKILL[rec.kind]
    local sk = store():get('skills', me()) or {}
    local rank = prof and sk[prof] and sk[prof].rank
    for _, r in ipairs(NS.NodeData and NS.NodeData.nodes and NS.NodeData.nodes[rec.zone] or {}) do
        if r[2] == rec.name and r[1] == rec.kind then
            local colour = RP.colour(rank, r[3])
            if colour then
                local exp = colour == 'orange' and 1 or 0
                if colour == 'yellow' or colour == 'green' then
                    local base = NS.Gather and NS.Gather.colourBase and NS.Gather.colourBase(r[3] or 1) or (r[3] or 1)
                    local grey, yellow = base + RP.GREY, base + RP.YELLOW                           -- FARM-32b
                    exp = math.max(0, math.min(1, (grey - rank) / (grey - yellow)))
                end
                P.noteGather(prof, colour, exp)
            end
            return
        end
    end
end
