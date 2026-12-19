-- Hearth: QUEST-24 (11-24: "can you figure out where the best place to set my hearthstone is to make travel faster for all
-- of our objectives?"; "3. yes"). Where his hearthstone is set (the game names it; its spot recorded when he binds), and
-- which inn saves the most on a hearth's trip between where he quests and the town of his errands, by Shortest Path's
-- times (Game/Route.lua R.between). The answer is the 'hearthBest' fact; Rules/Quest.lua makes its row.
local _, NS = ...
local G, U = NS.Game, NS.U
local H = {}
NS.Hearth = H

NS.Store.KINDS.hearthBind = 'character'   -- {name (the game's), place = {map, x, y}, at}: where he bound it
NS.Store.KINDS.hearthBest = 'character'   -- {best = {name, zone, place, saves}, bind, bindSaves, gain, fieldName, townName}

H.AGAIN = 20                -- seconds: weighed again once Shortest Path has answered the trips asked (ours)
H.TRIES = 6                 -- weighings that may wait on answers (ours)

local function store() return NS.store end
local function mapName(map)
    local info = map and G.call('C_Map.GetMapInfo', map)
    return type(info) == 'table' and info.name or nil
end

-- QUEST-24: his bind, recorded where he stands when the game says it is set (HEARTHSTONE_BOUND).
function H.recordBind()
    local s = store()
    local name = G.call('GetBindLocation')
    local p = NS.Pos and NS.Pos.read() or {}
    if not (s and type(name) == 'string' and p.map and p.x) then return false end
    return s:set('hearthBind', G.charKey(), {name = name, place = {map = p.map, x = p.x, y = p.y}, at = G.now()})
end
-- Where his hearthstone is: the spot recorded when he bound it while the game still names the same place; else only
-- the game's name (its spot unknown).
function H.bind()
    local name = G.call('GetBindLocation')
    local rec = store() and store():get('hearthBind', G.charKey())
    if type(rec) == 'table' and rec.name == name then return name, rec.place end
    return name, nil
end

-- Where he quests: the route's picks on his map (their first giver), else the next map's (QUEST-07g).
function H.field()
    local s = store()
    local me = G.charKey()
    local rt = s and s:get('questRoute', me)
    local t = type(rt) == 'table' and rt.take and rt.take[1]
    if t and t.place then return t.place, mapName(t.place.map) end
    local nx = s and s:get('questNext', me)
    local m = type(nx) == 'table' and nx.maps and nx.maps[1]
    if m and m.place then return m.place, m.name end
    return nil
end

-- The town of his errands: the bank he has used nearest the field (straight line on its continent).
function H.town(field)
    local s = store()
    local locate = NS.Arrow and NS.Arrow.locate or function(p) return p end
    local f = locate(field)
    local best, bd
    for _, p in ipairs(s and s:get('place', 'bank') or {}) do
        if p.map and p.x then
            local d = NS.Pos.distance(f, locate(p))
            if d and (not bd or d < bd) then best, bd = p, d end
        end
    end
    return best and {map = best.map, x = best.x, y = best.y} or nil, best and (best.sub or best.zone) or nil
end

-- The innkeepers of his side on these maps (QuestieDB).
function H.inns(maps)
    local D = NS.QuestieData
    local bit = D and D.flags and D.flags.INNKEEPER
    local side = NS.Find and NS.Find.side and NS.Find.side()
    local out = {}
    for npc, q in pairs(D and D.npcs or {}) do
        if type(q) == 'table' and q[4] and maps[q[4]] and bit and q[7] and math.floor(q[7] / bit) % 2 == 1
            and (not side or tostring(q[3]):find(side, 1, true)) then
            out[#out + 1] = {npc = npc, name = q[1], place = {map = q[4], x = q[5] / 100, y = q[6] / 100}}
        end
    end
    table.sort(out, function(a, b) return a.npc < b.npc end)
    return out
end

-- Shortest Path's seconds between two places (Game/Route.lua): nil until answered, false when no way was found.
local function R_between(a, b)
    local R = NS.Route
    return R and R.between and R.between(a, b)
end
H.between = function(a, b) return R_between(a, b) end

-- What a hearth to `inn` saves a trip, in minutes: field -> inn -> town against field -> town, or town -> inn ->
-- field against town -> field (one hearth a trip). nil while a time is not answered.
function H.saves(inn, field, town, legs)
    local tFT, tTF = legs.ft, legs.tf
    local tIT, tIF = R_between(inn, town), R_between(inn, field)
    if not (tFT and tTF and tIT ~= nil and tIF ~= nil) then return nil end
    local a = (tIT and (tFT - tIT)) or 0
    local b = (tIF and (tTF - tIF)) or 0
    return math.max(0, a, b) / 60
end

function H.weigh()
    local s = store()
    if not (s and NS.Route and NS.Route.on and NS.Route.on()) then return 'no route' end
    local field, fieldName = H.field()
    if not field then return 'no field' end
    local town, townName = H.town(field)
    if not town then return 'no town' end
    local legs = {ft = R_between(field, town), tf = R_between(town, field)}
    local pending = not (legs.ft and legs.tf)
    local maps = {[field.map] = true, [town.map] = true}
    local best, bestS
    for _, inn in ipairs(H.inns(maps)) do
        local sv = H.saves(inn.place, field, town, legs)
        if sv == nil then pending = true
        elseif not bestS or sv > bestS then best, bestS = inn, sv end
    end
    local bindName, bindPlace = H.bind()
    local bindSaves = 0
    if bindPlace then
        local sv = H.saves(bindPlace, field, town, legs)
        if sv == nil then pending = true else bindSaves = sv end
    end
    local out = {bind = bindName, bindSaves = math.floor(bindSaves + 0.5), fieldName = fieldName, townName = townName}
    if best then
        out.best = {npc = best.npc, name = best.name, zone = mapName(best.place.map), place = best.place,
            saves = math.floor(bestS + 0.5)}
        -- the inn he is bound to already: nothing to gain
        local same = bindPlace and NS.Pos.distance(NS.Arrow.locate(bindPlace), NS.Arrow.locate(best.place))
        out.gain = (same and same <= 60) and 0 or math.floor(bestS - bindSaves + 0.5)
    end
    s:set('hearthBest', G.charKey(), out)
    return pending and 'pending' or 'done'
end

H.state = {tries = 0}
function H.soon(delay)
    local st = H.state
    if st.pending then return end
    st.pending = true
    local function run()
        st.pending = false
        if G.call('InCombatLockdown') then return end
        local ok, res = pcall(H.weigh)
        st.last = ok and res or ('error: ' .. tostring(res))
        if ok and res == 'pending' and st.tries < H.TRIES then
            st.tries = st.tries + 1
            H.soon(H.AGAIN)
        end
    end
    if C_Timer and C_Timer.After then C_Timer.After(delay or 5, run) else run() end
end

function H.debug()
    local s = store()
    local name, place = H.bind()
    return {bind = name, bindPlace = place, best = s and s:get('hearthBest', G.charKey()), last = H.state.last}
end

-- QUEST-24a (11-24: "automatically set my inn when i speak to the innkeeper if its asking me to change it ok"): at the
-- innkeeper the row names, its binder option is picked and the game's question answered yes (RestedXP's way here).
H.BIND_WAIT = 10            -- seconds the game's question is ours to answer after our pick (ours)
function H.guards()
    if G.call('IsShiftKeyDown') or G.inCombat() then return false end
    if G.gamepadUI and G.gamepadUI() then return false end                    -- OTHER-14f
    return true
end
function H.wanted(npc)
    local hb = store() and store():get('hearthBest', G.charKey())
    return type(hb) == 'table' and hb.best and (hb.gain or 0) >= 2 and npc ~= nil and tonumber(hb.best.npc) == tonumber(npc)
end
function H.pickBinder()
    if not H.guards() then return false end
    local npc = NS.Readers and NS.Readers.npc and NS.Readers.npc()
    if not H.wanted(npc) then return false end
    local opts = G.call('C_GossipInfo.GetOptions') or {}
    local home = tostring(rawget(_G, 'HOME') or ''):upper()
    for i, o in ipairs(type(opts) == 'table' and opts or {}) do
        local text = tostring(o.name or ''):upper()
        if o.type == 'binder' or ((o.icon == 132052 or o.icon == 136458) and home ~= '' and text:find(home, 1, true)) then
            H.bindAsked = G.clock()
            if o.gossipOptionID then G.call('C_GossipInfo.SelectOption', o.gossipOptionID, '', true)
            elseif o.orderIndex then G.call('C_GossipInfo.SelectOptionByIndex', o.orderIndex, '', true) end
            return true
        end
    end
    return false
end
function H.confirmBinder()
    if not (H.bindAsked and G.clock() - H.bindAsked <= H.BIND_WAIT) or not H.guards() then return false end
    H.bindAsked = nil
    local PIM = rawget(_G, 'C_PlayerInteractionManager')
    local E = rawget(_G, 'Enum')
    local kind = type(E) == 'table' and type(E.PlayerInteractionType) == 'table' and E.PlayerInteractionType.Binder
    local function yes()
        if PIM and PIM.ConfirmationInteraction and kind then
            pcall(PIM.ConfirmationInteraction, kind)
            if PIM.ClearInteraction then pcall(PIM.ClearInteraction, kind) end
        else
            G.call('ConfirmBinder')
        end
        local pop = rawget(_G, 'StaticPopup1')
        if pop and pop.Hide then pcall(pop.Hide, pop) end
    end
    if C_Timer and C_Timer.After then C_Timer.After(0, yes) else yes() end
    return true
end
G.on('GOSSIP_SHOW', function() pcall(H.pickBinder) end)
G.on('CONFIRM_BINDER', function() pcall(H.confirmBinder) end)
G.on('HEARTHSTONE_BOUND', function() pcall(H.recordBind); H.state.tries = 0; H.soon(2) end)
G.on('PLAYER_LEVEL_UP', function() H.state.tries = 0; H.soon(10) end)
G.on('ZONE_CHANGED_NEW_AREA', function() H.state.tries = 0; H.soon(10) end)
G.on('PLAYER_LOGIN', function() H.soon(15) end)
