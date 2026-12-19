-- CraftMode: the side vein for crafting (RULES.md JOURNEY-06, JOURNEY-07; 11-27: "we can activate like \"Crafting Mode\" on
-- the companion that just stays in crafting mode all its designed to do, tis sole job is making todos, running errands,
-- auction, banking, vendoring, anything that deals with JSUT leveling its craft. that involves sending messages that persist
-- through needing to log into other characters ... and when you log into that other character that companion says nothing
-- for itsself its just helping"; "i really only thing one character is able to enter Craft Mode at a time"; "2. should say
-- done log into to another character").
--   * One character at a time: the account's settings `craftMode` = {char, at}. The 150 push runs for it (Rules/Push.lua).
--   * Its companion lists only what levels its craft (Core/Errands.lua E.craftFilter): no quests, gear or fight supplies.
--   * Every other character is a helper while it stands: its companion lists only its jobs for the crafter (mail to it,
--     what goes in that mail, crafts made for it), the job board being the plan itself (kept in the saved file, so it
--     holds across logins). With none left: "Done: log into another character", naming who has jobs next.
local _, NS = ...
local G, U = NS.Game, NS.U
local CM = {}
NS.CraftMode = CM

local function store() return NS.store end

function CM.get()
    local s = store() and store():get('settings', 'account')
    local cm = type(s) == 'table' and type(s.craftMode) == 'table' and s.craftMode or nil
    return cm and cm.char and cm or nil
end
function CM.crafter() local cm = CM.get(); return cm and cm.char or nil end
function CM.active() return CM.get() ~= nil end

local function setAccount(field, value)
    local UI = NS.UI
    if UI and UI.setSetting then return UI.setSetting('account', field, value) end
    local s = U.copy(store():get('settings', 'account') or {})
    s[field] = value
    store():set('settings', 'account', s)
end

-- JOURNEY-06: on for this character (any other's ends: one at a time); off.
function CM.start(char)
    char = char or G.charKey()
    local was = CM.crafter()
    setAccount('craftMode', {char = char, at = G.now()})
    G.say('Crafting Mode: ' .. tostring(NS.Planner and NS.Planner.short and NS.Planner.short(char) or char)
        .. ' levels its crafts now; every other character helps it' .. (was and was ~= char and (' (it was '
        .. tostring(NS.Planner.short(was)) .. ')') or '') .. '.')
    if NS.Sched and NS.Sched.errands then pcall(NS.Sched.errands) end
end
function CM.stop(said)
    if not CM.active() then return end
    setAccount('craftMode', nil)
    G.say(said or 'Crafting Mode off: every character is back on its own journey.')
    if NS.Sched and NS.Sched.errands then pcall(NS.Sched.errands) end
end

-- JOURNEY-06a (11-27): once the crafter's crafts are all at 150 (the push's goal), Crafting Mode ends by itself. Only on
-- a skill read: a craft of its at 150 or more, none under it.
CM.CHECK = 30               -- seconds between looks (ours)
function CM.doneCheck()
    local crafter = CM.crafter()
    local Push, P = NS.Push, NS.Prof
    if not (crafter and Push and Push.crafts and P and P.CRAFTS and store()) then return false end
    local view = store():view(G.now())
    local ctx = NS.Rules.context(view, crafter, nil, {id = 'JOURNEY-06a'}, {holdingsOf = function(c)
        return NS.Planner.holdings(view, c) end})
    if #Push.crafts(ctx, crafter) > 0 then return false end
    local rec = view:get('recipes', crafter) or {}
    local done = {}
    for _, prof in ipairs(U.keys(P.CRAFTS)) do
        if P.levels(view, crafter, prof) then
            local s = P.skill(P.ctxFor(ctx, crafter), prof, type(rec[prof]) == 'table' and rec[prof] or nil)
            if s and s >= (Push.TO or 150) then done[#done + 1] = prof end
        end
    end
    if #done == 0 then return false end
    local short = NS.Planner and NS.Planner.short or tostring
    CM.stop(string.format('Crafting Mode done: %s reached %d in %s. Every character is back on its own journey.',
        tostring(short(crafter)), Push.TO or 150, table.concat(done, ' and ')))
    return true
end
if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(CM.CHECK, function() pcall(CM.doneCheck) end) end

-- JOURNEY-07: who has jobs for the crafter in the plan: {[char] = n} (a mail of gold or things to it, from that character).
function CM.jobs(plan)
    local crafter = CM.crafter()
    local out = {}
    if not (crafter and type(plan) == 'table') then return out end
    for _, w in ipairs(plan.wants or {}) do
        if w.char == crafter then
            for _, src in ipairs(w.sources or {}) do
                if src.kind == 'mail' and src.from and src.from ~= crafter and not src.waiting then
                    out[src.from] = (out[src.from] or 0) + 1
                end
            end
        end
    end
    for _, g in ipairs(plan.gold or {}) do                                      -- MONEY-13, MONEY-02d: gold mailed to it
        if g.to == crafter and g.from and g.from ~= crafter then out[g.from] = (out[g.from] or 0) + 1 end
    end
    return out
end

-- For the errands (Game/Sched.lua): {crafter, me, helper = true|nil, next = name or nil}, nil when it is off.
function CM.opts(plan)
    local crafter = CM.crafter()
    if not crafter then return nil end
    local me = G.charKey()
    local out = {crafter = crafter, me = me, helper = (me ~= crafter) or nil}
    local short = NS.Planner and NS.Planner.short or tostring
    if out.helper then
        local jobs = CM.jobs(plan)
        local best, bn
        for c, n in pairs(jobs) do
            if c ~= me and (not bn or n > bn or (n == bn and c < best)) then best, bn = c, n end
        end
        out.next = best and (short(best) .. ' (' .. bn .. ' job' .. (bn == 1 and '' or 's') .. ')') or short(crafter)
        out.crafterName = short(crafter)
    end
    return out
end

-- The suggestion's press (JOURNEY-06: "suggested ... started with one press").
if NS.Act and NS.Act.kind then
    NS.Act.kind('craft-mode', {
        label = function(row) return row.title or '', 'ready' end,
        press = function(row)
            local s = row.steps and row.steps[1]
            CM.start(s and s.char or G.charKey())
            return 'skip', 'Crafting Mode on'
        end})
end

function CM.debug()
    local cm = CM.get()
    return {crafter = cm and cm.char, at = cm and cm.at, jobs = CM.jobs(NS.plan)}
end
