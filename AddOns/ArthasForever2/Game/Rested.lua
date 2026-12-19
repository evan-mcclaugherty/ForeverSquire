-- Rested: QUEST-12 (sessions), QUEST-12b (11-24, "add them all": "a hint names who to play next by rested experience (read at logout)").
-- Each character's rested pool is kept when it leaves the world (its bar, its level, whether it was resting); at its next
-- login the growth since is measured (a share of its bar an hour, resting and not), never assumed. Who to play next is
-- his characters by rested pool now: as kept, plus the measured growth since, never past the largest share of a bar
-- ever seen. Account-wide: ArthasForever2DB.rested / restedRates / restedMax.
local _, NS = ...
local G = NS.Game
local RS = {}
NS.Rested = RS

RS.MIN_GAP = 600            -- seconds away before the growth since is measured (ours)
-- QUEST-12d (11-25): rested experience stops at 1.5 bars (Classic's cap; his inn growth measured 0.62% of a bar an hour,
-- Classic's 5% per 8 hours) (was: the largest share ever seen, 0.37)
RS.CAP = 1.5
RS.RATES_KEEP = 20          -- measured growths kept, resting and not (ours)

local function db()
    if type(ArthasForever2DB) ~= 'table' then return nil end
    ArthasForever2DB.rested = type(ArthasForever2DB.rested) == 'table' and ArthasForever2DB.rested or {}
    ArthasForever2DB.restedRates = type(ArthasForever2DB.restedRates) == 'table' and ArthasForever2DB.restedRates or {}
    return ArthasForever2DB
end

function RS.read()
    local pool = tonumber(G.call('GetXPExhaustion')) or 0
    local bar = tonumber(G.call('UnitXPMax', 'player')) or 0
    local level = tonumber(G.call('UnitLevel', 'player'))
    if bar <= 0 or not level then return nil end
    return {pool = pool, bar = bar, level = level, resting = G.call('IsResting') and true or false, at = G.now()}
end

-- Kept when he leaves the world (a logout or a reload).
function RS.keep()
    local d = db()
    local r = RS.read()
    if not (d and r) then return false end
    d.rested[G.charKey()] = r
    local share = r.pool / r.bar
    if share > (tonumber(d.restedMax) or 0) then d.restedMax = share end
    return true
end

-- At login: the growth since it was kept, a share of its bar an hour (resting and not).
function RS.measure()
    local d = db()
    local now = RS.read()
    if not (d and now) then return nil end
    local was = d.rested[G.charKey()]
    if type(was) ~= 'table' or not was.at or now.at - was.at < RS.MIN_GAP or was.level ~= now.level or now.pool < was.pool then
        return nil
    end
    local hours = (now.at - was.at) / 3600
    local rate = ((now.pool - was.pool) / now.bar) / hours
    local key = was.resting and 'inn' or 'out'
    local list = type(d.restedRates[key]) == 'table' and d.restedRates[key] or {}
    list[#list + 1] = rate
    while #list > RS.RATES_KEEP do table.remove(list, 1) end
    d.restedRates[key] = list
    local share = now.pool / now.bar
    if share > (tonumber(d.restedMax) or 0) then d.restedMax = share end
    return rate
end

function RS.rate(resting)
    local d = db()
    local list = d and d.restedRates[resting and 'inn' or 'out']
    if type(list) ~= 'table' or #list == 0 then return nil end
    local sum = 0
    for _, v in ipairs(list) do sum = sum + v end
    return sum / #list
end

-- His characters by rested pool now (shares of their bar), the most rested first: {char, share, level, measured}.
function RS.list()
    local d = db()
    if not d then return {} end
    local out = {}
    local cap = math.max(RS.CAP, tonumber(d.restedMax) or 0)                         -- QUEST-12d
    local now = G.now()
    for char, r in pairs(d.rested) do
        if type(r) == 'table' and (r.bar or 0) > 0 then
            local share = r.pool / r.bar
            local rate = RS.rate(r.resting)
            local measured = false
            if char ~= G.charKey() and rate and r.at then
                share = share + rate * math.max(0, now - r.at) / 3600
                measured = true
                if cap then share = math.min(share, cap) end
            end
            out[#out + 1] = {char = char, share = share, level = r.level, measured = measured}
        end
    end
    table.sort(out, function(a, b) return a.share > b.share end)
    return out
end

function RS.short(char) return NS.Planner and NS.Planner.short and NS.Planner.short(char) or tostring(char) end

G.on('PLAYER_LOGOUT', function() pcall(RS.keep) end)
G.on('PLAYER_LEAVING_WORLD', function() pcall(RS.keep) end)
-- QUEST-12e (11-25: "i've logged into Bumblewit multiple times and i still don't have a rested experience number for him"):
-- at logout the game reads a bar of 0, so the pool is kept while he plays, once the login's growth is measured (RS.keep
-- keeps the last when a read does not answer).
RS.KEEP_EVERY = 60
RS.live = false
local function keepLive() if RS.live then pcall(RS.keep) end end
for _, e in ipairs({'UPDATE_EXHAUSTION', 'PLAYER_UPDATE_RESTING', 'PLAYER_XP_UPDATE', 'PLAYER_LEVEL_UP', 'PLAYER_CAMPING'}) do
    G.on(e, keepLive)
end
G.on('PLAYER_LOGIN', function()
    local function go()
        pcall(RS.measure)
        RS.live = true                                                          -- QUEST-12e
        pcall(RS.keep)
        if C_Timer and C_Timer.NewTicker and not RS.ticker then RS.ticker = C_Timer.NewTicker(RS.KEEP_EVERY, keepLive) end
        local list = RS.list()
        local best
        for _, e in ipairs(list) do if e.char ~= G.charKey() then best = e; break end end
        if best and best.share > 0 then
            G.say(string.format('Most rested of your other characters: %s (about %.1f of a bar%s).', RS.short(best.char),
                best.share, best.measured and ', with the growth measured since' or ', as at logout'))
        end
    end
    if C_Timer and C_Timer.After then C_Timer.After(8, go) else go() end
end)
