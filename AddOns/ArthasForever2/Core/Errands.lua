-- Errands: the plan as steps at places, for the character being played (UI-02), every visit planned
-- so he leaves up to date (CITY-01, CITY-04). One meaning of "in town" for everything (CITY-06); every
-- row with a place carries it (CITY-13); in a town nothing waits for a next visit, out of town it
-- does (CITY-14, CITY-15); the town's work comes before the field (CITY-16); "Log into X" only for what
-- this character needs (UI-02a); no red lines out in the world but the ammo (FIELD-02).
--   * every decision of the plan becomes a step (sell junk, take from the bank, mail X, buy Y, ...);
--   * steps group into one stop per place (CITY-12): the bank, the mailbox, the house, each vendor,
--     each trainer, and "here" for what is done where he stands;
--   * in a town the stops are numbered on the shortest walk, nearest first, with the order of
--     operations (CITY-08..11); what this town cannot do is one "Next city" line (CITY-17);
--   * out of town only what can be done here shows, plus one line for the next city (FIELD-01);
--   * "Caught up" when no catch-up row is left (CITY-02, CITY-03).
-- Pure: the game gives only where he stands and how far apart two places are (opts.here, opts.dist,
-- opts.locate), so the same plan and position always give the same list.
local _, NS = ...
local U = NS.U
local E = {}
NS.Errands = E

E.REACH = 300          -- yards: a town's stops (CITY-07, the capital's map counts too)
E.NEAR_STEP = 150      -- yards: JOURNEY-02b, a turn-in or pickup this close goes first (ours)
E.AT_FEET = 40         -- yards: a stop at his feet skips the soft waits (CITY-10)
E.HOUSE_NEAR = 150     -- yards: a buy on a guessed price is a trip only this near the house (CITY-21)
E.REPAIR_NEAR = 150    -- yards: a repairer this near him, or one of his stops, is close (FIGHT-37)
E.REPAIR_DETOUR = 60   -- yards: passing a repairer on the way adds at most this to a leg (FIGHT-37, ours)
E.GUESS_GREY = "Checked when you're next at the house"
E.FIRST_STICKY = 40     -- yards: the stop the arrow leads to stays first unless another is this much nearer (UI-42b)
E.QUEST_HOLD = 300      -- yards: a quest objective he works on keeps the lead while he is this near it (QUEST-06i, ours)
E.ROOM_GREY = 'Waits for bag room: bank or sell first'       -- BAG-31a: a house buy its bags cannot take yet
E.NEXT_VISIT = 'Next visit: you were already there'
-- ROUTE-04a: a step's identity across plans (its kind, item and rule), for a trip he clicked (opts.keep)
function E.stepId(s) return table.concat({tostring(s.kind), tostring(s.item), tostring(s.rule)}, '|') end
E.HOUSE_FIRST = 'Waits for the house: banked after it'   -- BANK-07b
E.BANKED_HERE = 'Next visit: it went in the bank this visit'   -- BANK-12a
E.FOR_HOUSE = {['BANK-07'] = true}   -- BANK-07a: put-aways that wait for the house's check            -- CITY-08c: new work at a place done this visit
E.FULL_GREY = 'Bags full: make room first'                   -- BAG-31a: the mail's things, the bags full
-- AH-70 (11-22, Tidwell sent bank > house > bank > house for 2 Light Leather at 32c: "3. your call"): a bank stop made only
-- to take things out for the house waits for a visit that goes there anyway when what it posts is worth under 10s (ours).
E.HOUSE_TRIP_MIN = 1000
E.TRIP_GREY = 'Waits: under 10s, not worth a trip to the bank'
E.LEVEL_GREY = 'Leveling: gather on the way'                  -- PROF-72: a gather ask never takes the button
E.JUNK_STICKY = 40     -- yards: the vendor picked for junk stays unless another is this much nearer
E.JUNK_MIN = 5         -- SELL-17c: stacks of junk before it is a stop of its own (ours, adjustable)

-- What each fate or move becomes.
local FROM_PART = {vendor = 'vendor-sell', sell = 'house-sell', mail = 'mail-send', disenchant = 'disenchant',
    open = 'open', destroy = 'destroy', bank = 'bank-put'}
local FROM_MOVE = {take = 'bank-take', bank = 'bank-put', collect = 'mail-collect', equip = 'equip'}
-- Steps that need the stack in the bags first: a stack in the bank gets a take as well (SELL-18).
local NEEDS_BAGS = {['vendor-sell'] = true, ['house-sell'] = true, ['mail-send'] = true, disenchant = true,
    open = true, equip = true, destroy = true}
-- Where each kind of step is done.
local STOP_OF = {['vendor-sell'] = 'vendor', ['vendor-buy'] = 'vendor', ['house-sell'] = 'house',
    ['house-buy'] = 'house', ['bank-take'] = 'bank', ['bank-put'] = 'bank#put', ['mail-send'] = 'mailbox',
    ['mail-collect'] = 'mailbox'}

local ROW_ORDER = {spec = 0, learn = 0, ['vendor-sell'] = 1, ['house-sell'] = 2, ['mail-collect'] = 3, ['bank-take'] = 4, ['mail-send'] = 5,
    ['vendor-buy'] = 6, ['house-buy'] = 7, ['bank-put'] = 8, equip = 9, open = 10, comprehend = 10, disenchant = 11,
    destroy = 12,                                    -- BAG-09 (11-26): a scroll's read frees its slot before a destroy
    login = 13, remind = 14, ['goto'] = 14}

local function name(view, item)
    local id = U.itemId(item)
    local info = id and view:get('iteminfo', tostring(id))
    return info and info.name or U.itemName(item)
end

-- QUEST-06k: a stop of quest work (pickups, objectives, turn-ins, a map to quest in) only; and such a stop marked to come
-- after the town's own errands.
E.QUEST_FIELD = {['quest-pickup'] = true, ['quest-obj'] = true, ['quest-turnin'] = true, ['quest-go'] = true}
function E.questField(st)
    if #st.steps == 0 then return false end
    for _, s in ipairs(st.steps) do if not E.QUEST_FIELD[s.kind] then return false end end
    return true
end
function E.fieldAhead(st)
    for _, s in ipairs(st.steps) do if not s.timerEnds then s.ahead = true end end    -- QUEST-25: a timed quest's never
end

-- QUEST-07k (11-25: "1. yes. 2. ends at turn ins."): quest work keeps the router's loop order, in the places the walk
-- gave quest work among his other errands; the objective he works on (QUEST-06i) and the arrow's stop (UI-42b) keep theirs.
E.LOOP_KIND = {['quest-pickup'] = 'pick', ['quest-obj'] = 'obj', ['quest-turnin'] = 'turn', flight = 'learn'}   -- JOURNEY-16
function E.loopRank(st, order)
    local best
    for _, s in ipairs(st.steps or {}) do
        local k = E.LOOP_KIND[s.kind]
        local key = k and ((k == 'learn' and s.node) or s.quest)
        local r = key and order[k .. ':' .. tostring(key)]
        if r and (not best or r < best) then best = r end
    end
    return best
end
function E.loopOrder(out, opts)
    local slots, list = {}, {}
    for i, st in ipairs(out.stops) do
        -- QUEST-07m: the arrow's own stop follows the loop too; only the objective he works on near it keeps the lead
        if not st.grey and st.n and E.questField(st) and not E.held(st, opts) then
            local r = E.loopRank(st, opts.questOrder)
            if r then slots[#slots + 1] = i; list[#list + 1] = {st = st, r = r} end
        end
    end
    if #list < 2 then return end
    local routes, ns = {}, {}
    for k, i in ipairs(slots) do routes[k], ns[k] = out.stops[i].route, out.stops[i].n end
    table.sort(list, function(a, b) if a.r ~= b.r then return a.r < b.r end return a.st.key < b.st.key end)
    for k, i in ipairs(slots) do
        local st = list[k].st
        out.stops[i] = st
        st.route, st.n = routes[k], ns[k]
    end
    local first
    for _, st in ipairs(out.stops) do
        if st.kind ~= 'here' and not st.grey and st.route and (not first or st.route < first.route) then first = st end
    end
    if first then out.firstKey = first.key end
end

-- JOURNEY-01..03 (11-27: "this should be the main vein of what we are doing ... THAT is first"; "i want to consider
-- everything as rows that are optional with buttons of their own so that when pressed they create mini side veins once
-- completed return to the main vein"): with a level plan, its quest stops lead in its order (the main vein), numbered
-- first; an urgent stop stays on top; everything else follows as side veins, never leading by itself (a click on one
-- starts it: ROUTE-22's pick, and once it is done the main vein leads again).
-- JOURNEY-05: a pit stop due leads ahead of the plan: its row until he is there, then the errands at that place (within a
-- town's reach of it), training and crafting apart (optional side veins, JOURNEY-04).
E.PIT_SIDE = {train = true, craft = true, save = true}
function E.pitStop(st, pit, opts, here)
    if not pit then return false end
    for _, s in ipairs(st.steps or {}) do if s.kind == 'pit-stop' then return true end end
    if not (pit.arrived and st.place and pit.place) then return false end
    for _, s in ipairs(st.steps or {}) do if E.PIT_SIDE[s.kind] then return false end end
    if E.questField(st) then return false end
    local pp = opts.locate and opts.locate(pit.place) or pit.place
    local d = opts.dist(st.place, pp)
    return d ~= nil and d <= E.REACH
end
-- JOURNEY-16: a stop that is only the plan's flight path to learn (its rows of kind 'flight' with a node).
function E.planFlight(st)
    if #(st.steps or {}) == 0 then return false end
    for _, s in ipairs(st.steps) do if not (s.kind == 'flight' and s.node) then return false end end
    return true
end
function E.veins(out, opts)
    local order = opts.questOrder or {}
    local urgent, pits, main, side, greyed = {}, {}, {}, {}, {}
    for _, st in ipairs(out.stops) do
        local isUrgent = false
        for _, s in ipairs(st.steps or {}) do if s.urgent then isUrgent = true end end
        local r = (not st.grey) and (E.questField(st) or E.planFlight(st)) and E.loopRank(st, order) or nil
        if st.grey then greyed[#greyed + 1] = st
        elseif isUrgent then urgent[#urgent + 1] = st
        elseif E.pitStop(st, opts.pit, opts) then pits[#pits + 1] = st
        elseif r then st.planRank = r; main[#main + 1] = st
        else side[#side + 1] = st end
    end
    table.sort(main, function(a, b)
        if a.planRank ~= b.planRank then return a.planRank < b.planRank end
        return a.key < b.key
    end)
    -- JOURNEY-02b (11-27: "the quest was done and the turn in was about 50 steps behind me. yet its telling me to walk 1.6k
    -- yards back to duskwood"): a turn-in or pickup within E.NEAR_STEP of him leads the main vein, a plan step further on
    -- or any quest's turn-in alike
    local near = {}
    local function nearStep(st)
        if st.grey or not (st.dist and st.dist <= E.NEAR_STEP) then return false end
        for _, s in ipairs(st.steps or {}) do
            if s.kind == 'quest-turnin' or s.kind == 'quest-pickup' then return true end
        end
        return false
    end
    for _, pool in ipairs({main, side}) do
        local keep = {}
        for _, st in ipairs(pool) do
            if nearStep(st) then near[#near + 1] = st else keep[#keep + 1] = st end
        end
        for i = #pool, 1, -1 do pool[i] = nil end
        for i, st in ipairs(keep) do pool[i] = st end
    end
    table.sort(near, function(a, b) return (a.dist or 0) < (b.dist or 0) end)
    for i = #near, 1, -1 do table.insert(main, 1, near[i]) end
    local list, n, route = {}, 0, 0
    local function put(st, vein)
        st.vein = vein
        route = route + 1
        st.route = route
        if st.n then n = n + 1; st.n = n end
        list[#list + 1] = st
    end
    for _, st in ipairs(urgent) do put(st, 'urgent') end
    for _, st in ipairs(pits) do put(st, 'pit') end                                     -- JOURNEY-05
    for _, st in ipairs(main) do
        for _, s in ipairs(st.steps) do if not s.timerEnds then s.ahead = nil end end     -- QUEST-06k: not behind the town
        put(st, 'main')
    end
    for _, st in ipairs(side) do put(st, 'side') end
    for _, st in ipairs(greyed) do st.vein = 'side'; list[#list + 1] = st end
    out.stops = list
    out.firstKey = (pits[1] and pits[1].key) or (main[1] and main[1].key) or (urgent[1] and urgent[1].key) or out.firstKey
    out.planHeader = opts.levelPlan and opts.levelPlan.header or nil
    if opts.pit and out.planHeader then                                                 -- JOURNEY-05
        out.planHeader = 'Pit stop: ' .. tostring(opts.pit.name or 'nearby') .. ' · then ' .. out.planHeader
    end
    out.pitCount = #pits
    out.mainCount = #main
end


-- JOURNEY-06, JOURNEY-07 (11-27: "its sole job is making todos, running errands, auction, banking, vendoring, anything that
-- deals with JSUT leveling its craft"; "when you log into that other character that companion says nothing for itsself
-- its just helping"; "2. should say done log into to another character"): with Crafting Mode on, the crafter's list is
-- what levels its craft (no quests, gear, fight supplies or class training), and a helper's only its jobs for the crafter
-- (mail to it, what goes in that mail, crafts made for it); with none left, "Done: log into another character".
E.CRAFTER_HIDE = {['quest-pickup'] = true, ['quest-obj'] = true, ['quest-turnin'] = true, ['quest-go'] = true,
    ['quest-abandon'] = true, ['quest-share'] = true, ['quest-giveup'] = true, partner = true, ['dungeon-ready'] = true,
    ['pit-stop'] = true, save = true}
E.CRAFTER_HIDE_RULES = {'^GEAR%-', '^FIGHT%-', '^CAMP%-', '^QUEST%-', '^TRAIN%-0', '^MONEY%-09'}
local function hiddenForCrafter(s)
    if E.CRAFTER_HIDE[s.kind] then return true end
    if s.kind == 'train' and s.book then return true end                       -- his class's spells
    local rule = tostring(s.rule or '')
    for _, pat in ipairs(E.CRAFTER_HIDE_RULES) do if rule:find(pat) then return true end end
    return false
end
-- A helper's job for the crafter (JOURNEY-07): a letter to it, a craft made for it, and what fetches for them (the
-- letter's stack out of the bank or the mailbox, the craft's parts and tools). `marks` from E.jobMarks.
function E.jobMarks(steps, cm)
    local stacks, crafts = {}, {}
    for _, s in ipairs(steps) do
        if s.kind == 'mail-send' and s.to == cm.crafter and s.stack then stacks[s.stack] = true end
        if s.kind == 'craft' and s.forChar == cm.crafter and type(s.id) == 'string' then
            local key = s.id:match('^craft:(.+)$')
            if key then crafts[key] = true end
        end
    end
    return {stacks = stacks, crafts = crafts}
end
function E.isJob(s, cm, marks)
    if s.kind == 'mail-send' and s.to == cm.crafter then return true end
    if s.forChar == cm.crafter then return true end
    if s.stack and marks.stacks[s.stack] and (s.kind == 'bank-take' or s.kind == 'mail-collect') then return true end
    if s.craft and marks.crafts[s.craft] and (s.kind == 'bank-take' or s.kind == 'mail-collect' or s.kind == 'vendor-buy'
            or s.kind == 'house-buy') then return true end
    return false
end
-- JOURNEY-07a (11-28, Ashgrove in Crafting Mode: "Log into Corwin Idlewood" for the Swiftthistle and Briarthorn in
-- Idlewood's bank, and Idlewood in Auberdine, no bank in town, said "Done: log into another character (Corwin Ashgrove)":
-- "when i log into idlewood he has nothing in his todos. we are stuck"): a helper's list is its jobs and nothing else, so
-- a job is never left to the next city (CITY-17, FIELD-01): each is a journey of its own (PROF-09a), however far its bank
-- or mailbox is.
function E.helperSteps(steps, cm)
    local marks = E.jobMarks(steps, cm)
    local out = {}
    for _, s in ipairs(steps) do
        if E.isJob(s, cm, marks) then
            s.anywhere = true
            out[#out + 1] = s
        end
    end
    return out
end
function E.craftFilter(out, opts)
    local cm = opts.craftMode
    local keepSteps
    if not cm.helper then
        keepSteps = function(s) return not hiddenForCrafter(s) end
    else
        local all = {}
        for _, st in ipairs(out.stops) do
            for _, s in ipairs(st.steps) do all[#all + 1] = s end
        end
        local marks = E.jobMarks(all, cm)
        keepSteps = function(s) return E.isJob(s, cm, marks) end
    end
    local list = {}
    for _, st in ipairs(out.stops) do
        local now = {}
        for _, s in ipairs(st.steps) do if keepSteps(s) then now[#now + 1] = s end end
        if #now > 0 then st.steps = now; list[#list + 1] = st end
    end
    out.stops = list
    out.nextCity = 0
    if cm.helper then
        local n = 0
        for _, st in ipairs(list) do if not st.grey then n = n + 1 end end
        out.planHeader = 'Helping ' .. tostring(cm.crafterName or cm.crafter) .. ' · ' .. n .. ' job' .. (n == 1 and '' or 's')
        if n == 0 then
            out.stops[#out.stops + 1] = {key = 'here:done', kind = 'here', steps = {{kind = 'remind', rule = 'JOURNEY-07',
                text = 'Done: log into another character' .. (cm.next and (' (' .. tostring(cm.next) .. ')') or ''),
                why = 'Nothing left here for ' .. tostring(cm.crafterName or cm.crafter) .. "'s Crafting Mode"}}}
        end
    else
        out.planHeader = 'Crafting Mode'
    end
end

-- QUEST-29: a stop with a class quest's step.
function E.classStop(st)
    for _, s in ipairs(st and st.steps or {}) do if s.classQuest then return true end end
    return false
end

-- QUEST-20b: a spawn spot's key.
function E.spotKey(a) return string.format('%d:%.3f:%.3f', tonumber(a.map) or 0, tonumber(a.x) or 0, tonumber(a.y) or 0) end

-- QUEST-06i: a stop of quest objectives that wait in a town; the arrow's own objective stop while he is near it.
function E.townWaits(st)
    if #st.steps == 0 then return false end
    for _, s in ipairs(st.steps) do if not s.townWait then return false end end
    return true
end
-- a stop's place apart from how it is kept: out of a town "place:Fishing Trap#now", in one "place:Fishing Trap"
function E.baseKey(k) return (tostring(k or ''):gsub('#now$', '')) end
function E.held(st, opts)
    if not (opts.firstKeep and E.baseKey(st.key) == E.baseKey(opts.firstKeep) and st.dist and st.dist <= E.QUEST_HOLD) then
        return false
    end
    for _, s in ipairs(st.steps) do if s.kind == 'quest-obj' and not s.grey then return true end end
    return false
end

-- 1. The steps.
function E.steps(plan, view, char)
    local steps = {}
    local function add(s) s.seq = #steps + 1; steps[#steps + 1] = s end
    for id, s in U.spairs(plan.stacks) do
        local h = s.stack
        if h.char == char then
            for _, p in ipairs(s.parts) do
                local kind = p.fate == 'keep' and FROM_MOVE[p.move or ''] or FROM_PART[p.fate]
                if kind == 'bank-put' and h.place == 'bank' then kind = nil end     -- already there
                if kind then
                    local w = p.want and plan.wants[p.want]
                    add({kind = kind, stack = id, item = h.item, count = p.count, to = p.to, from = h.place,
                        why = (w and w.why) or p.why, rule = p.rule, value = p.value, tier = w and w.tier or 'must',
                        bag = h.bag, slot = h.slot, equipSlot = w and w.equipSlot, wantN = w and w.n, ahead = w and w.ahead,
                        waiting = p.waiting, craft = w and w.craft,                             -- CITY-08e: a craft's part or tool
                        deposit = p.deposit})                                                   -- MONEY-20c
                    -- what is in the bank comes out first (SELL-18); what is in the mail is collected first;
                    -- a letter waiting for its stamps (MAIL-04a) fetches nothing yet
                    if p.waiting then
                    elseif h.place == 'bank' and NEEDS_BAGS[kind] then
                        add({kind = 'bank-take', stack = id, item = h.item, count = p.count, why = 'for: ' .. kind,
                            rule = p.rule, tier = w and w.tier or 'must', bag = h.bag, slot = h.slot, craft = w and w.craft})
                    elseif h.place == 'mail' and (NEEDS_BAGS[kind] or kind == 'bank-put') then
                        add({kind = 'mail-collect', stack = id, item = h.item, count = p.count, why = 'for: ' .. kind,
                            rule = p.rule, tier = w and w.tier or 'must', bag = h.bag, slot = h.slot, craft = w and w.craft})
                    end
                end
            end
        end
    end
    for _, w in ipairs(plan.wants) do
        if w.char == char then
            for _, src in ipairs(w.sources or {}) do
                local item = src.item or w.items[1]
                local kind = ({vendor = 'vendor-buy', house = 'house-buy', mail = 'login'})[src.kind] or src.kind
                local levelGrey = kind == 'gather' and NS.Push and NS.Push.levelingOf and NS.Push.levelingOf(view, char)
                    and E.LEVEL_GREY or nil                                                           -- PROF-72a
                add({kind = kind, item = item, count = src.count, cost = src.cost, npc = src.npc, from = src.from,
                    want = w.n, why = w.why, rule = w.rule, tier = w.tier, waiting = src.waiting, guess = src.guess,
                    waitText = src.waitText or (src.room and E.ROOM_GREY) or nil,       -- BAG-31a, GEAR-22a
                    grey = levelGrey,                                                   -- PROF-72
                    rowTitle = w.rowTitle,                                              -- GEAR-33
                    topOff = w.topOff,                                                  -- FIGHT-12b
                    place = src.place, ahead = w.ahead, part = w.craft ~= nil or nil,    -- PROF-31a
                    anywhere = src.anywhere,                                            -- PROF-27: a far recipe's vendor
                    limit = src.limit,                                                  -- CRATE-04d: its own price cap
                    craft = w.craft})                                                 -- PROF-31b: the craft it is for
            end
        end
    end
    -- Gold between characters (MONEY-13, MAIL-24..28): the giver mails it (riding on any letter to the
    -- same character, MAIL-25); the receiver is told whom to log into (UI-02a). A character sees gold
    -- only as a mail to send, never balances (MAIL-28).
    for _, g in ipairs(plan.gold or {}) do
        if g.from == char then
            add({kind = 'mail-send', to = g.to, money = g.amount, why = 'Gold for ' .. NS.Planner.short(g.to)
                .. ': ' .. tostring(g.why), tier = 'training', rule = 'MONEY-13'})
        elseif g.to == char then
            add({kind = 'login', from = g.from, money = g.amount, why = NS.Planner.short(g.from) .. ' has '
                .. U.money(g.amount) .. ' for you: ' .. tostring(g.why), tier = 'training', rule = 'MONEY-13'})
        end
    end
    for _, r in ipairs(plan.reminders) do
        if r.char == char and not r.buff then                -- UI-43: a missing buff is the bar's, never a row
            local s = {}
            for k, v in pairs(r) do s[k] = v end
            s.kind = r.kind or 'remind'
            s.reminder = true
            add(s)
        end
    end
    for _, s in ipairs(steps) do s.name = s.item and name(view, s.item) or s.craftName or nil end   -- PROF-01i: an enchant's
    return steps
end

-- ROUTE-07 (11-18, asked: "Picking the nearest place", "City stop order"): choosing between places and ordering a
-- town's stops go by opts.cost (Shortest Path Forever's real walking yards, Game/Route.lua), else the straight line;
-- the yard limits (at his feet, a town's reach, near the house) stay opts.dist, straight.
local function costOf(opts, a, b)
    if opts.cost then return opts.cost(a, b) end
    return opts.dist(a, b)
end

-- Where a place kind is: the nearest recorded one (facts 'place'), else the guide's.
local function nearestPlace(view, kind, here, opts)
    local best, bestD
    for _, p in ipairs(view:get('place', kind) or {}) do
        if NS.Know.placeToday(p, view.now) then          -- DATA-08b: a camp's bank or mailbox only on its day
            local loc = opts.locate and opts.locate(p) or p
            local d = costOf(opts, here, loc)
            if d and (not bestD or d < bestD) then best, bestD = loc, d end
        end
    end
    return best, bestD
end

local function npcPlace(view, kind, npc, opts)
    local f = view:get(kind == 'trainer' and 'trainer' or 'vendor', npc)
    local p = f and f.place
    if not p then
        local g = view:ref('guide.npcs', npc)
        local z = g and view:ref('guide.zones', g[3])
        if z then p = {map = z[2], x = g[4] / 100, y = g[5] / 100, zone = z[1]} end
    end
    local D = NS.QuestieData                                          -- QUEST-19a: a trainer only QuestieDB knows
    local q = D and D.npcs and D.npcs[npc]
    if not p and q and q[4] and q[5] and q[6] then p = {map = q[4], x = q[5] / 100, y = q[6] / 100} end
    if p and opts.locate then p = opts.locate(p) end
    return p, f and f.name or (view:ref('guide.npcs', npc) or {})[1] or (q and q[1])
end

-- FIGHT-37 (11-27, Stormwind: walks of 485, 445 and 218 yd to spend 9c at 95%; "Only near or on the way"): the repair
-- (its reminder names every repairer of the zone) goes to one repairer: one his journey stops at anyway, else the nearest
-- within E.REPAIR_NEAR of him, else in a town the one closest to his way: within E.REPAIR_NEAR of one of his stops, or one
-- that passing makes a leg (from him to a stop, or between two stops) at most E.REPAIR_DETOUR longer. Else no row, no count.
local function placeRepair(repairs, live, out, view, here, opts)
    for _, s in ipairs(repairs) do
        local npcs = s.place.npcs or {s.place.npc}
        local set = {}
        for _, n in ipairs(npcs) do set[tostring(n)] = true end
        local ride, rideD
        for _, st in ipairs(live) do                                          -- 1. a stop made anyway
            if st.npc ~= nil and st.kind ~= 'here' and set[tostring(st.npc)] then
                local d = st.dist or math.huge
                if not ride or d < rideD then ride, rideD = st, d end
            end
        end
        if ride then
            ride.steps[#ride.steps + 1] = s
        else
            local near = tonumber(s.near) or E.REPAIR_NEAR
            local done = opts.visitDone or {}
            local cands = {}
            for _, n in ipairs(npcs) do
                if not done['vendor:' .. tostring(n)] then                       -- CITY-08c: his window closed there
                    local p, nm = npcPlace(view, 'vendor', n, opts)
                    if p then cands[#cands + 1] = {npc = n, place = p, name = nm, d = opts.dist(here, p)} end
                end
            end
            local pick, score
            for _, c in ipairs(cands) do                                         -- 2. near him
                if c.d and c.d <= near and (not pick or c.d < score) then pick, score = c, c.d end
            end
            if not pick and out.inTown then                                      -- 3. on his way
                local spots = {}
                for _, st in ipairs(live) do if st.place and st.kind ~= 'here' then spots[#spots + 1] = st.place end end
                local from = {here}
                for _, p in ipairs(spots) do from[#from + 1] = p end
                for _, c in ipairs(cands) do
                    local best
                    for _, b in ipairs(spots) do
                        local rb = opts.dist(c.place, b)
                        if rb and rb <= near and (not best or 2 * rb < best) then best = 2 * rb end
                        for _, a in ipairs(from) do
                            if a ~= b and rb then
                                local ar, ab = opts.dist(a, c.place), opts.dist(a, b)
                                local extra = ar and ab and (ar + rb - ab) or nil
                                if extra and extra <= E.REPAIR_DETOUR and (not best or extra < best) then best = extra end
                            end
                        end
                    end
                    if best and (not pick or best < score) then pick, score = c, best end
                end
            end
            if pick then
                local key = 'vendor:' .. tostring(pick.npc)
                local st
                for i, g in ipairs(out.stops) do                                 -- a greyed stop there takes it, live again
                    if g.key == key then st = table.remove(out.stops, i); st.grey = nil; break end
                end
                st = st or {key = key, kind = 'vendor', npc = pick.npc, steps = {}, place = pick.place, name = pick.name,
                    dist = pick.d}
                st.steps[#st.steps + 1] = s
                live[#live + 1] = st
            end
        end
    end
end

-- The nearest vendor in reach for junk (SELL-17): out of town one he stands at first (the route's
-- vendors may be a town away); then a vendor already on the route, else any known here.
local function junkVendor(view, here, opts, stops)
    -- CITY-08a (11-18: "it would be nice in cities if i just had the whole journey planned and it didn't change"): the
    -- vendor picked for junk when the visit's journey was set stays for the visit while it is in reach
    -- SELL-17b (11-20, Stormwind: "it was telling me to go sell vendor like 500 yards away"): anywhere in the capital only
    -- while that vendor has other work on the journey; with junk alone there, only within a town's reach (E.REACH):
    -- farther, junk is never a trip of its own (SELL-17) and goes to the nearest vendor
    local keep = opts.junkKeep
    if opts.town and opts.visitJunk then
        local k = opts.visitJunk
        local npc = tonumber(tostring(k):match(':(%d+)$'))
        local p = stops[k] and stops[k].place or (npc and npcPlace(view, 'vendor', npc, opts))
        local straight = p and opts.dist(here, p)
        local work = stops[k] and #stops[k].steps > 0
        if p and ((straight and straight <= E.REACH) or (work and opts.capitalMap and p.map == opts.capitalMap)) then return k end
        if keep == k then keep = nil end
    end
    local zone0 = opts.zone or (here and here.zone)
    if not opts.town then
        for _, npc in ipairs(zone0 and view:get('vendorsIn', zone0) or {}) do
            local p = npcPlace(view, 'vendor', npc, opts)
            local d = p and opts.dist(here, p)
            if d and d <= E.AT_FEET then return 'vendor:' .. npc end
        end
        -- BAG-28c (11-24: "bags were full and i didn't know i just happen to be near a vendor"): bags full, the nearest
        -- vendor within a town's reach, met or known from data (his side)
        if opts.roomShort then
            local best, bestD = E.roomVendor(view, here, opts, zone0)
            if best then return best end
        end
    end
    -- SELL-17a: the vendor picked last stays while it is no more than E.JUNK_STICKY farther than the nearest (11-17:
    -- the arrow went Rebecca Laughlin, Keldric Boucher, Innkeeper Allison in 11 seconds as he walked)
    local keepD, keepStraight
    if keep then
        local npc = tonumber(tostring(keep):match(':(%d+)$'))
        local p = stops[keep] and stops[keep].place or (npc and npcPlace(view, 'vendor', npc, opts))
        keepD, keepStraight = p and costOf(opts, here, p), p and opts.dist(here, p)
    end
    local function sticky(best, bestD)
        if keep and keepD and bestD and keepD <= bestD + E.JUNK_STICKY and keepStraight and keepStraight <= E.REACH then
            return keep
        end
        return best
    end
    -- SELL-17: a vendor already on the route, but only one in reach (11-17: the junk joined Xizk Goodstitch in
    -- Booty Bay, on the route for a pattern, and left Kimberly Hiett at his feet in Lakeshire: "the sell junk
    -- button dissappeared")
    local best, bestD
    for _, st in pairs(stops) do
        if st.kind == 'vendor' and st.place then
            local straight = opts.dist(here, st.place)
            local d = straight and straight <= E.REACH and costOf(opts, here, st.place) or nil
            if d and (not bestD or d < bestD or (d == bestD and st.key < best)) then best, bestD = st.key, d end
        end
    end
    if best then return stops[keep] and sticky(best, bestD) or best end
    local zone = opts.zone or (here and here.zone)
    for _, npc in ipairs(zone and view:get('vendorsIn', zone) or {}) do
        local p = npcPlace(view, 'vendor', npc, opts)
        local d = p and costOf(opts, here, p)
        if d and (not bestD or d < bestD) then best, bestD = 'vendor:' .. npc, d end
    end
    return sticky(best, bestD)
end

-- BAG-28c: the nearest vendor within E.REACH of where he stands, met in this zone or QuestieDB's on this map (his side):
-- its stop key and straight yards, or nil.
function E.roomVendor(view, here, opts, zone)
    local best, bestD
    local function try(npc)
        local p = npcPlace(view, 'vendor', npc, opts)
        local d = p and opts.dist(here, p)
        if d and d <= E.REACH and (not bestD or d < bestD) then best, bestD = 'vendor:' .. npc, d end
    end
    for _, npc in ipairs(zone and view:get('vendorsIn', zone) or {}) do try(npc) end
    local D = NS.QuestieData
    local bit = D and D.flags and D.flags.VENDOR
    local side = opts.side
    if bit and here and here.map then
        for npc, q in pairs(D.npcs or {}) do
            if type(q) == 'table' and q[4] == here.map and q[7] and math.floor(q[7] / bit) % 2 == 1
                and (not side or tostring(q[3]):find(side, 1, true)) then
                try(npc)
            end
        end
    end
    return best, bestD
end

E.DEPOSIT_MIN = 100         -- copper: Forever's smallest listing deposit (AH-13's 1s)

-- 2. Stops: steps grouped by place, located, scoped to the town.
-- BANK-14, BANK-14a (11-21, his partner in Stormwind with 3 of 44 bag slots free: "Take 14 from the bank" came first and stopped at
-- "Bags full: 6 things left in the bank", the put-aways only after it): the bank stop counts what the bags take. When the
-- takes need more slots than are free, the put-aways from the bags go first; a take past the room after them waits for
-- bag room (greyed), the plan's own takes in tier order before what comes out only to be sold. A take that tops up a
-- stack the bags already hold needs no slot.
local SALE_TAKE = {['for: house-sell'] = true, ['for: vendor-sell'] = true}
-- BANK-17b (11-27: "when bank is full it keeps tellng me to go to bank and put stuff in ... it should already know whats in
-- my bank and the available slots"): the put-aways against the bank as last read: its free slots, the room on its
-- stacks of the same thing, the slots this visit's whole-stack takes free; a put past it waits in the bags.
E.BANK_FULL = 'The bank is full: it stays in your bags'
function E.bankPutRoom(sts, plan, view, char)
    local bank = view:get('bank', char)
    if type(bank) ~= 'table' then return 0 end                              -- never read: nothing is guessed
    local B = NS.Bag
    local free, partial, any = 0, {}, false
    for b, c in pairs(bank) do
        if type(b) == 'number' and type(c) == 'table' and (not (B and B.general) or B.general(c)) then
            any = true
            local used = 0
            for _, it in pairs(c.items or {}) do
                used = used + 1
                local id = it.item and U.itemId(it.item)
                local info = id and view:get('iteminfo', tostring(id))
                local stack = info and tonumber(info.stack)
                if stack and stack > 1 and (it.count or 1) < stack then
                    partial[it.item] = (partial[it.item] or 0) + stack - (it.count or 1)
                end
            end
            free = free + (c.size or 0) - used
        end
    end
    if not any then return 0 end
    local puts = {}
    for _, st in ipairs(sts) do
        for _, s in ipairs(st.steps or {}) do
            if s.kind == 'bank-take' and not s.waiting and s.stack then
                local h = plan.stacks[s.stack] and plan.stacks[s.stack].stack
                if h and h.place == 'bank' and (s.count or 0) >= (h.count or 1) then free = free + 1 end
            elseif s.kind == 'bank-put' and not s.waiting then
                puts[#puts + 1] = s
            end
        end
    end
    local TR = NS.Planner.TIER_RANK
    table.sort(puts, function(a, b)
        local ta, tb = TR[a.tier] or 99, TR[b.tier] or 99
        if ta ~= tb then return ta < tb end
        return (a.seq or 0) < (b.seq or 0)
    end)
    local full = 0
    for _, s in ipairs(puts) do
        local n = s.count or 1
        local top = math.min(n, partial[s.item] or 0)
        if top > 0 then partial[s.item] = partial[s.item] - top; n = n - top end
        local need = n > 0 and NS.Planner.slotsFor(view, s.item, n) or 0
        if need <= free then free = free - need
        else s.waiting, s.waitText = true, E.BANK_FULL; full = full + 1 end
    end
    return full
end
function E.bankRoom(st, plan, view, char)
    local bags = view:get('bags', char)
    local free = E.freeSlots(view, char)
    if not bags or free == math.huge then return end                      -- never read: nothing waits for room
    local TR = NS.Planner.TIER_RANK
    local function general(bag)
        local c = bags[bag]
        return type(c) == 'table' and (c.family or 0) == 0 and not c.reagent
    end
    -- the slots the put-aways free: whole stacks leaving the general bags
    local putN, freed = {}, 0
    for _, s in ipairs(st.steps) do
        if s.kind == 'bank-put' and s.stack and s.from == 'bags' and not s.waiting then putN[s.stack] = (putN[s.stack] or 0) + (s.count or 0) end
    end
    for id, n in pairs(putN) do
        local h = plan.stacks[id] and plan.stacks[id].stack
        if h and general(h.bag) and n >= (h.count or 1) then freed = freed + 1 end
    end
    -- the takes, one slot a bank stack, less a top-up of a stack in the bags
    local takes, seen = {}, {}
    for _, s in ipairs(st.steps) do
        if s.kind == 'bank-take' and not s.waiting and s.stack and not seen[s.stack] then
            seen[s.stack] = true
            takes[#takes + 1] = s
        end
    end
    if #takes == 0 then return end
    table.sort(takes, function(a, b)
        local sa, sb = SALE_TAKE[tostring(a.why)] and 1 or 0, SALE_TAKE[tostring(b.why)] and 1 or 0
        if sa ~= sb then return sa < sb end
        local ta, tb = TR[a.tier] or 99, TR[b.tier] or 99
        if ta ~= tb then return ta < tb end
        return (a.seq or 0) < (b.seq or 0)
    end)
    local partRoom = {}
    for bag, c in pairs(bags) do
        if general(bag) then
            for _, it in pairs(c.items or {}) do
                local info = it.item and view:get('iteminfo', tostring(U.itemId(it.item) or it.item))
                local size = info and info.stack or 1
                if size > (it.count or 1) then partRoom[it.item] = (partRoom[it.item] or 0) + size - (it.count or 1) end
            end
        end
    end
    local need = 0
    for _, s in ipairs(takes) do
        local n = 0
        for _, x in ipairs(st.steps) do if x.kind == 'bank-take' and x.stack == s.stack then n = n + (x.count or 0) end end
        if (partRoom[s.item] or 0) >= n and n > 0 then
            partRoom[s.item] = partRoom[s.item] - n
            s.slots = 0
        else
            s.slots = 1
        end
        need = need + s.slots
    end
    if need <= free then return end
    st.putFirst = freed > 0                                            -- what frees room leads
    local room = free + freed
    for _, s in ipairs(takes) do
        if s.slots > room then
            for _, x in ipairs(st.steps) do
                if x.kind == 'bank-take' and x.stack == s.stack then x.waiting, x.waitText = true, E.ROOM_GREY end
            end
        else
            room = room - s.slots
        end
    end
end

function E.build(plan, view, opts)
    -- BAG-28c: the bags full (a vendor makes the room), and his side for the vendors known from data
    local who = opts.char or plan.char
    if opts.roomShort == nil and who then opts.roomShort = E.bagsFull(view, who) end
    if opts.side == nil and who then
        local id = view:get('identity', who)
        local f = type(id) == 'table' and id.faction or nil
        opts.side = (f == 'Alliance' and 'A') or (f == 'Horde' and 'H') or false
    end
    if opts.side == false then opts.side = nil end
    local char = opts.char or plan.char
    local here = opts.here or {}
    local steps = E.steps(plan, view, char)
    if opts.craftMode and opts.craftMode.helper then steps = E.helperSteps(steps, opts.craftMode) end   -- JOURNEY-07a
    -- CRATE-13a: while a crate waits to be filled, what its other bundles hold is not taken out of the bank (the crate
    -- would take the dearer bundle, and the put that made room for the cheaper one comes round again)
    local holdOut = {}
    for _, s in ipairs(steps) do
        if s.kind == 'fill' and type(s.holdOut) == 'table' and not s.waiting then
            for item in pairs(s.holdOut) do holdOut[tostring(item)] = s end
        end
    end
    if next(holdOut) then
        for _, s in ipairs(steps) do
            local f = s.kind == 'bank-take' and s.item and holdOut[tostring(s.item)]
            if f and not s.waiting then
                s.waiting, s.waitText = true, 'Waits until you ' .. tostring(f.text or 'fill the crate'):gsub('^Fill', 'fill')
            end
        end
    end
    local stops, order = {}, {}
    local function stop(key, kind)
        local st = stops[key]
        if not st then
            st = {key = key, kind = kind, steps = {}}
            stops[key] = st
            order[#order + 1] = key
        end
        return st
    end
    local junk = {}
    local repairs = {}                                                       -- FIGHT-37: placed after the visit's stops
    for _, s in ipairs(steps) do
        local kind = STOP_OF[s.kind]
        if s.kind == 'repair' and s.place and (s.place.npc or s.place.npcs) then
            repairs[#repairs + 1] = s
        elseif s.kind == 'vendor-buy' and s.npc then
            local st = stop('vendor:' .. s.npc, 'vendor')
            st.npc = s.npc
            st.steps[#st.steps + 1] = s
        elseif s.kind == 'vendor-sell' then
            junk[#junk + 1] = s
        elseif s.place and (s.place.npc or s.place.npcs) then
            local npc = s.place.npc
            -- TRAIN-03 (11-26: "2. anywhere with a class trainer"): training: a trainer in the town he is in first
            if not npc and s.kind == 'train' and opts.town and s.place.npcs then
                local bestD
                for _, n in ipairs(s.place.npcs) do
                    local p = npcPlace(view, s.place.kind, n, opts)
                    local d = p and opts.dist(here, p)
                    local inTown = (d ~= nil and d <= E.REACH) or (opts.capitalMap ~= nil and p ~= nil and p.map == opts.capitalMap)
                    if inTown and (not bestD or (d or 1e9) < bestD) then npc, bestD = n, d or 1e9 end
                end
            end
            -- QUEST-19b (11-25, Astranaar: "go train my level 24 spells very very far away"): the quickest real trip
            -- there (Shortest Path's, flights and boats too) where it has answered, in a town too
            if not npc and opts.trip then
                local bestS
                for _, n in ipairs(s.place.npcs) do
                    local p = npcPlace(view, s.place.kind, n, opts)
                    local sec = p and opts.trip(p)
                    if type(sec) == 'number' and (not bestS or sec < bestS) then npc, bestS = n, sec end
                end
            end
            if not npc then                                   -- the nearest of several (a reminder's list)
                local bestD
                for _, n in ipairs(s.place.npcs) do
                    local p = npcPlace(view, s.place.kind, n, opts)
                    local d = p and costOf(opts, here, p)
                    if not npc or (d and (not bestD or d < bestD)) then npc, bestD = n, d end
                end
            end
            local k = (s.place.kind or 'npc') .. ':' .. tostring(npc)
            local st = stop(k, s.place.kind or 'npc')
            st.npc = npc
            st.steps[#st.steps + 1] = s
        elseif s.place and s.place.map and s.place.x then  -- a named place with no npc (Three Corners)
            local k = 'place:' .. tostring(s.place.name or s.place.kind)
            local st = stop(k, 'place')
            local spot = s.place
            if type(s.place.alts) == 'table' and #s.place.alts > 1 and opts.locate then   -- QUEST-06b: the nearest spot
                -- QUEST-20b: the nearest he has not reached yet; all reached, all count again
                local seen = s.quest and opts.visited and opts.visited[tonumber(s.quest)] or nil
                local open = 0
                for _, a in ipairs(s.place.alts) do if not (seen and seen[E.spotKey(a)]) then open = open + 1 end end
                if open == 0 then seen = nil end
                local bestD
                for _, a in ipairs(s.place.alts) do
                    if not (seen and seen[E.spotKey(a)]) then
                        local p = opts.locate({map = a.map, x = a.x, y = a.y})
                        local d = p and here and costOf(opts, here, p)
                        if d and (not bestD or d < bestD) then spot, bestD = {map = a.map, x = a.x, y = a.y, name = a.name or s.place.name}, d end
                    end
                end
            end
            st.spotKey = s.quest and E.spotKey(spot) or nil
            st.place = opts.locate and opts.locate(spot) or spot
            st.name = spot.name or s.place.name or s.place.kind   -- an item's dropper at the nearest spot (QUEST-06b)
            st.steps[#st.steps + 1] = s
        elseif s.place and s.place.kind then
            local st = stop(s.place.kind, s.place.kind)
            st.steps[#st.steps + 1] = s
        elseif kind then
            local st = stop(kind, kind == 'bank#put' and 'bank' or kind)
            st.steps[#st.steps + 1] = s
        else
            local st = stop('here', 'here')
            st.steps[#st.steps + 1] = s
        end
    end
    -- BAG-31a (11-17: "addon was unaware of number of open bag slots after buying in the auction and collecting at
    -- the mail"): with the bags full, the mail's things wait (greyed) and the bank's put-aways lead; gold alone is
    -- still collected
    if E.bagsFull(view, char) then
        local mb = view:get('mailbox', char)
        local things = mb == nil
        for _, m in ipairs(mb and mb.mails or {}) do
            if (m.cod or 0) <= 0 and #(m.items or {}) > 0 then things = true end
        end
        if things then
            for _, key in ipairs(order) do
                for _, s in ipairs(stops[key].steps) do
                    if s.kind == 'mail-collect' then s.waiting, s.waitText = true, E.FULL_GREY end
                end
            end
        end
    end
    -- CITY-12, CITY-12a: the bank once: put-aways already in the bags go with the takes; only a put that waits for
    -- the mail keeps a put-only stop after it (CITY-09). 11-17: "its like bank > ah > bank > vendor > bank"
    local take, put = stops['bank'], stops['bank#put']
    -- BANK-07a (11-19, Ashgrove banked five stacks "for the house", then was sent back to the bank to take them out to sell
    -- and post once the house had looked: "2. whatever you recommend"): while this visit's journey still has the house
    -- ahead, what waits for the house's check goes in the bank only after the house (a put-only stop that waits for it)
    local houseAhead = stops['house'] ~= nil and not (opts.visitDone and opts.visitDone.house)
    if put and houseAhead then
        for _, s in ipairs(put.steps) do if E.FOR_HOUSE[s.rule or ''] then put.forHouse = true end end
    end
    if take and put then
        local rest = {}
        for _, s in ipairs(put.steps) do
            if s.from == 'mail' or (houseAhead and E.FOR_HOUSE[s.rule or '']) then rest[#rest + 1] = s
            else take.steps[#take.steps + 1] = s end
        end
        put.steps = rest
        if #rest == 0 then
            stops['bank#put'] = nil
            for i, k in ipairs(order) do if k == 'bank#put' then table.remove(order, i); break end end
        end
    end
    -- AH-70: a bank stop of nothing but takes for the house, posting under 10s, waits for a visit that goes there anyway
    local atBank = false
    do
        local bp = take and nearestPlace(view, 'bank', here, opts)
        local d = bp and opts.dist(here, bp)
        atBank = d ~= nil and d <= E.AT_FEET                                -- standing there, a take is no trip
    end
    if take and not atBank then
        local only, worth = true, 0
        for _, s in ipairs(take.steps) do
            if s.kind ~= 'bank-take' or s.why ~= 'for: house-sell' then only = false end
        end
        if put then for _, s in ipairs(put.steps) do if not s.waiting then only = false end end end
        if only then
            for _, s in ipairs(steps) do
                if s.kind == 'house-sell' and s.from == 'bank' then worth = worth + (tonumber(s.value) or 0) end
            end
            if worth < E.HOUSE_TRIP_MIN then
                for _, s in ipairs(take.steps) do s.waiting, s.waitText = true, E.TRIP_GREY end
            end
        end
    end
    do                                                                                   -- BANK-17b: both bank stops
        local sts = {}
        if take then sts[#sts + 1] = take end
        if stops['bank#put'] then sts[#sts + 1] = stops['bank#put'] end
        if #sts > 0 then E.bankPutRoom(sts, plan, view, char) end
    end
    if take then E.bankRoom(take, plan, view, char) end                                 -- BANK-14a
    -- Locate every stop.
    for _, key in ipairs(order) do
        local st = stops[key]
        if st.npc then
            st.place, st.name = npcPlace(view, st.kind, st.npc, opts)
        elseif st.kind ~= 'here' and st.kind ~= 'place' then
            st.place = nearestPlace(view, st.kind, here, opts)
            st.name = ({bank = 'the bank', mailbox = 'the mailbox', house = 'the auction house', fire = 'a cooking fire'})[st.kind] or st.kind
        end
    end
    -- PROF-31b (11-17, "Make 14 Dark Leather Cloak" white with its Medium Leather to gather and its dye waiting for
    -- gold: "we obviously don't have what we need so why isn't the addon moving on from it?"): a craft none of which
    -- the bags and this visit's fetches (a take, a buy, a collect that is not waiting) can make is greyed, saying
    -- which parts it waits for, and the big button moves on. PROF-52a (11-18, Auberdine: "Make 14 Lesser Magic Wand"
    -- with its Runed Copper Rod in the bank and no bank in town, and its Simple Wood bought for it: "i'm in a town not a
    -- city and its asking me to craft"): its tools count as its parts do, a fetch counts only at a stop in this town's
    -- reach, and the buys only a greyed craft would use wait with it
    local function partsCheck()
        local inTown = opts.town and not opts.instance
        local function reachable(st)
            if st.kind == 'here' then return true end
            local d = st.place and opts.dist(here, st.place)
            if not d then return false end
            if inTown then return d <= E.REACH or (opts.capitalMap ~= nil and st.place.map == opts.capitalMap) end
            return d <= E.AT_FEET
        end
        local have = {}
        local bags = view:get('bags', char)
        for _, c in pairs(bags or {}) do
            for _, it in pairs(type(c) == 'table' and c.items or {}) do
                if it.item then have[tostring(it.item)] = (have[tostring(it.item)] or 0) + (it.count or 1) end
            end
        end
        local FETCH = {['bank-take'] = true, ['vendor-buy'] = true, ['house-buy'] = true, ['mail-collect'] = true}
        -- CITY-21a (11-22, his partner sent to Groum Stonebeard to "Make 14 Copper Bar", its Copper Ore a buy on the house's
        -- usual price 281 yd away: "there was nothing in her bag to make them"): a buy on a guessed price is no trip past
        -- 150 yd of the house (CITY-21), so it brings nothing for a craft until the house stop is made anyway
        local function guessOnly(st)
            if st.kind ~= 'house' then return false end
            for _, x in ipairs(st.steps) do
                if not x.waiting and not (x.kind == 'house-buy' and x.guess) then return false end
            end
            local d = st.place and opts.dist(here, st.place)
            return not (d and d <= E.HOUSE_NEAR)
        end
        for _, key in ipairs(order) do
            if reachable(stops[key]) and not guessOnly(stops[key]) then
                for _, s in ipairs(stops[key].steps) do
                    if FETCH[s.kind] and s.item and not s.waiting then
                        local k = tostring(s.item)
                        have[k] = (have[k] or 0) + (s.count or (s.kind == 'mail-collect' and math.huge) or 0)
                    end
                end
            end
        end
        local greyed = {}
        for _, key in ipairs(order) do
            for _, s in ipairs(stops[key].steps) do
                if s.kind == 'craft' and not s.grey and bags then
                    local tools = {}
                    for _, tool in ipairs(s.tools or {}) do
                        if (have[tostring(tool)] or 0) <= 0 then tools[#tools + 1] = name(view, tool) end
                    end
                    local makes, short = math.huge, {}
                    for _, p in ipairs(s.parts or {}) do
                        local item = tostring(p.item or p[1])
                        local per = (p.count or p[2] or 0) / math.max(1, s.count or 1)
                        if per > 0 then
                            local n = math.floor((have[item] or 0) / per)
                            if n < makes then makes = n end
                            if n <= 0 then short[#short + 1] = name(view, item) end
                        end
                    end
                    if #tools > 0 then
                        s.grey = 'Waits for ' .. table.concat(tools, ', ') .. ': in your bank, out at the next bank'
                    elseif makes <= 0 and #short > 0 then
                        s.grey = 'Waits for its parts: ' .. table.concat(short, ', ')
                    end
                    local key2 = s.grey and type(s.id) == 'string' and s.id:match('^craft:(.+)$')
                    if key2 then greyed[key2] = s.grey end
                end
            end
        end
        if next(greyed) then
            for _, key in ipairs(order) do
                for _, s in ipairs(stops[key].steps) do
                    if (s.kind == 'vendor-buy' or s.kind == 'house-buy') and s.craft and greyed[s.craft] and not s.waiting then
                        s.waiting, s.waitText = true, 'Waits with its craft: ' .. greyed[s.craft]
                    end
                end
            end
        end
    end
    partsCheck()
    -- Junk joins the nearest vendor (never a trip on its own).
    -- SELL-17c (11-24: "whenever i had just 1 item to sell it put a todo to immediately sell that item which created a lot
    -- of back and forth ... lets say at least 5 items?"): under E.JUNK_MIN stacks only a vendor stop made anyway, the
    -- vendor at his feet or the one whose window is open takes it; with the bags full it makes the room whatever its count
    local junkKey
    if #junk > 0 and #junk < E.JUNK_MIN and not (opts.roomShort or E.bagsFull(view, char)) then
        local open = opts.openWindow
        local key = junkVendor(view, here, opts, stops)
        local npc = key and tonumber(tostring(key):match(':(%d+)$'))
        local p = key and not stops[key] and npc and npcPlace(view, 'vendor', npc, opts)
        local d = p and opts.dist(here, p)
        local takes = (open and open.kind == 'vendor') or (key and (stops[key] ~= nil or (d and d <= E.AT_FEET)))
        if not takes then junk = {} end
    end
    if #junk > 0 then
        local key = junkVendor(view, here, opts, stops)
        if opts.openWindow and opts.openWindow.kind == 'vendor' and opts.openWindow.npc and #junk < E.JUNK_MIN then
            key = 'vendor:' .. opts.openWindow.npc                                                   -- SELL-17c
        end
        junkKey = key
        local st
        if key and stops[key] then st = stops[key]
        elseif key then
            st = stop(key, 'vendor')
            st.npc = tonumber(key:match(':(%d+)$')) or key:match(':(.+)$')
            st.place, st.name = npcPlace(view, 'vendor', st.npc, opts)
        else
            st = stop('vendor', 'vendor')
            st.name = 'a vendor'
        end
        st.junk = true
        for _, s in ipairs(junk) do st.steps[#st.steps + 1] = s end
    end

    -- MONEY-20 (11-19, Bumblewit with 98c sent to Edna Mullby for 1 Fine Thread at 1s, and to the house for gloves and
    -- leather listings: "you got me buying stuff with no money"): a buy is a trip only once its gold is in hand: what
    -- he holds now, and at a vendor what he sells it first (each buy there in turn); what other stops sell brings it
    -- back once sold (MONEY-24a's gold counts in the plan, never as a trip before the sale). A house listing waits while
    -- he cannot pay its deposit (Forever's minimum, E.DEPOSIT_MIN), and nothing comes out of the bank for it.
    do
        local id = view:get('identity', char)
        local money = id and tonumber(id.money) or nil
        -- MONEY-20a (11-20: "the auction house is no longer 1 silver its only 1 copper now"): the deposit minimum the house
        -- itself quoted (Game/House.lua learns it: 1c since 11-17), else Forever's old 1s
        local house = id and id.market and view:get('house', id.market)
        local depositMin = (type(house) == 'table' and house.floor and tonumber(house.floor.value)) or E.DEPOSIT_MIN
        if money then
            -- MONEY-20b (11-23, the whole-process review: the trainer trip counted gold still in the mailbox and junk not
            -- sold yet; the weapon master had no gold check; a gold letter was sized on unsold junk): a lesson, a weapon
            -- skill and a letter of gold wait for gold in hand as buys do; gold in the mailbox says to collect it first
            -- (MONEY-21)
            local mailGold = NS.Money and NS.Money.mailGold and NS.Money.mailGold(view, char) or 0
            local function inHandCost(s)
                if s.kind == 'vendor-buy' or s.kind == 'house-buy' or s.kind == 'train' or s.kind == 'weapon-skill' then
                    return s.cost or 0
                end
                if s.kind == 'mail-send' and not s.stack and (s.money or 0) > 0 then return s.money + (NS.Planner.STAMP or 30) end
                return 0
            end
            for _, key in ipairs(order) do
                local st = stops[key]
                local spend = money
                if st.kind == 'vendor' then
                    for _, s in ipairs(st.steps) do if s.kind == 'vendor-sell' then spend = spend + (s.value or 0) end end
                end
                for _, s in ipairs(st.steps) do
                    local cost = not s.waiting and inHandCost(s) or 0
                    if cost > 0 then
                        if cost > spend then
                            s.waiting = true
                            if money + mailGold >= cost and mailGold > 0 then
                                s.waitText = 'Waits for the gold in your mailbox: collect it first'
                            else
                                s.waitText = 'Waits for gold: ' .. U.money(cost) .. ', you have ' .. U.money(money)
                            end
                        else
                            spend = spend - cost
                        end
                    end
                end
            end
            -- MONEY-20b, CITY-09b: a craft whose part's buy now waits for gold brings nothing to the station: the parts are
            -- weighed again on what is still coming (a station is no trip without its parts)
            partsCheck()
            -- MONEY-20c (11-23, the whole-process review: a post led to the house, the bank's stack taken out for it, with a
            -- listing deposit over the purse: "the deposit is X and you have Y"): each listing's own deposit, as the house
            -- quoted or reckons it, is paid out of what he holds, the posts in stop order; what the purse cannot pay waits
            do
                local purse = money
                for _, key in ipairs(order) do
                    for _, s in ipairs(stops[key].steps) do
                        if s.kind == 'house-sell' and not s.waiting and (s.deposit or 0) > 0 then
                            if s.deposit > purse then
                                s.waiting = true
                                s.waitText = 'Waits for the ' .. U.money(s.deposit) .. ' listing deposit: you have ' .. U.money(money)
                            else
                                purse = purse - s.deposit
                            end
                        end
                    end
                end
            end
            local depositHeld = {}
            for _, key in ipairs(order) do
                for _, s in ipairs(stops[key].steps) do
                    if s.kind == 'house-sell' and s.waiting and s.stack and s.waitText then depositHeld[s.stack] = s.waitText end
                end
            end
            for _, key in ipairs(order) do
                for _, s in ipairs(stops[key].steps) do
                    if s.kind == 'bank-take' and s.why == 'for: house-sell' and s.stack and depositHeld[s.stack] and not s.waiting then
                        s.waiting, s.waitText = true, depositHeld[s.stack]
                    end
                end
            end
            if money < depositMin then
                local held = {}
                for _, key in ipairs(order) do
                    for _, s in ipairs(stops[key].steps) do
                        if s.kind == 'house-sell' and not s.waiting then
                            s.waiting = true
                            s.waitText = 'Waits for the ' .. U.money(depositMin) .. ' listing deposit: you have ' .. U.money(money)
                            if s.stack then held[s.stack] = s.waitText end
                        end
                    end
                end
                for _, key in ipairs(order) do
                    for _, s in ipairs(stops[key].steps) do
                        if s.kind == 'bank-take' and s.why == 'for: house-sell' and s.stack and held[s.stack] and not s.waiting then
                            s.waiting, s.waitText = true, held[s.stack]
                        end
                    end
                end
            end
        end
    end

    -- Scope: in town, a stop in reach is numbered; one out of reach joins the "Next city" count (CITY-17). Out of town,
    -- only "here" and field reminders stay; the rest is one line for the next city (FIELD-01).
    local out = {town = opts.town or nil, inTown = (opts.town and not opts.instance) and true or false,
        stops = {}, rows = {}, nextCity = 0, junkKey = junkKey}
    local live = {}
    local function allWaiting(st)
        for _, s in ipairs(st.steps) do if not s.waiting then return false end end
        return #st.steps > 0
    end
    local function allGreyCrafts(st)
        if st.kind == 'here' then return false end
        for _, s in ipairs(st.steps) do if not (s.kind == 'craft' and s.grey) then return false end end
        return #st.steps > 0
    end
    -- a house stop of nothing but buys on a guessed price (no check of the house's own within the hour)
    -- CITY-21b (11-23, the whole-process review): judged on the work still to do there: a step waiting (for gold, for room,
    -- for the next visit) is no reason to walk to the house
    local function allGuessed(st)
        if st.kind ~= 'house' then return false end
        local any = false
        for _, s in ipairs(st.steps) do
            if not s.waiting then
                if not (s.kind == 'house-buy' and s.guess) then return false end
                any = true
            end
        end
        return any
    end
    -- How near a step must be to count out of town: a reminder's own `near` (a repairer within 150 yd),
    -- a house buy within 150 yd of a house (CITY-21), an urgent or field reminder anywhere.
    local function nearEnough(s, dist)
        if s.urgent or s.where == 'field' or s.anywhere then return true end
        local near = s.near or (s.kind == 'house-buy' and E.HOUSE_NEAR) or nil
        return near ~= nil and dist ~= nil and dist <= near
    end
    -- BAG-28b/c (11-24, Wetlands: "Destroying items when right near a vendor"): bags full out of town, the junk's vendor in a
    -- town's reach makes the room: the destroy waits for the sale
    if opts.roomShort and not out.inTown and junkKey and stops[junkKey] and stops[junkKey].place then
        local js = stops[junkKey]
        local d = opts.dist(here, js.place)
        local sells = false
        for _, s in ipairs(js.steps) do if s.kind == 'vendor-sell' and not s.waiting then sells = true end end
        if sells and d and d <= E.REACH then
            for _, st in pairs(stops) do
                for _, s in ipairs(st.steps) do
                    if s.kind == 'destroy' and s.rule == 'BAG-28' then
                        s.waiting, s.waitText = true, 'Sell junk at ' .. tostring(js.name or 'the vendor') .. ' first: it makes the room'
                    end
                end
            end
        end
    end
    -- TRAIN-03 (11-26: "if i'm out questing i don't wanna see something go train for spells"): a stop of training only
    -- is one where he stands at the trainer, or in a town that has it (the town's reach, the capital's map), with the gold
    local function trainOnly(st)
        if #st.steps == 0 then return false end
        for _, s in ipairs(st.steps) do if not (s.kind == 'train' and s.book) then return false end end   -- not a recipe's
        return true
    end
    local function trainHere(st)
        for _, s in ipairs(st.steps) do if s.waiting then return false end end
        if st.dist and st.dist <= E.AT_FEET then return true end
        if not out.inTown then return false end
        if st.dist and st.dist <= E.REACH then return true end
        return opts.capitalMap ~= nil and st.place ~= nil and st.place.map == opts.capitalMap
    end
    local keys = {}
    for i, k in ipairs(order) do keys[i] = k end
    for _, key in ipairs(keys) do
        local st = stops[key]
        st.dist = st.place and opts.dist(here, st.place) or (st.kind == 'here' and 0 or nil)
        -- FIGHT-12b (11-18: "Trip at half, top off free"): a top-off is never a trip: a stop of nothing else shows
        -- only at his feet, and is no "Next city" errand either; with other work there it rides along
        local onlyTop = #st.steps > 0
        for _, s in ipairs(st.steps) do if not s.topOff then onlyTop = false end end
        if onlyTop and not (st.dist and st.dist <= E.AT_FEET) then
            -- left out
        elseif trainOnly(st) and not trainHere(st) then
            -- TRAIN-03, UI-60: no row, no count: the companion's spell book says it
        elseif st.kind == 'here' then
            live[#live + 1] = st
        elseif allWaiting(st) then
            -- no trip without the gold (TRAIN-02, MONEY-20) or the bag room (BAG-31a): greyed, never numbered
            st.grey = st.steps[1].waitText or 'Waits for gold'
            out.stops[#out.stops + 1] = st
        elseif allGreyCrafts(st) then
            -- CITY-09b (11-22, his partner at Groum Stonebeard, "1. Make 1 Tin Bar [Waits for its parts: Tin Ore]" the only
            -- work there): a station whose every craft waits (its parts, a tool, the room) is no trip: greyed, never
            -- numbered, until something brings what it waits for
            st.grey = st.steps[1].grey
            out.stops[#out.stops + 1] = st
        elseif out.inTown and allGuessed(st) and not (st.dist and st.dist <= E.HOUSE_NEAR) then
            -- CITY-21 (11-17: 60 Bronze Bars on their usual price, 391 yd across Stormwind, 3x that at the
            -- house: "yes no guessing please. and 150 sounds good"): a buy on a guessed price is no trip; it
            -- rides along with a house stop made anyway, or is done once he is within 150 yd
            st.grey = E.GUESS_GREY
            out.stops[#out.stops + 1] = st
        elseif out.inTown and E.townWaits(st) then
            -- QUEST-06i (11-24, the fishing traps: "mid way through the quest because i swan close to town it had me go turn
            -- in Camping 101"): in a town an objective waits for the field, but the one he is working on (the arrow's stop)
            -- stays while he is within E.QUEST_HOLD of it
            if E.held(st, opts) then live[#live + 1] = st
            else E.fieldAhead(st); live[#live + 1] = st end                 -- QUEST-06k: after the town's errands
        elseif out.inTown then
            local inReach = st.dist and st.dist <= E.REACH
            if not inReach and opts.capitalMap and st.place and st.place.map == opts.capitalMap then inReach = true end
            -- ROUTE-04a: a step he clicked a trip for stays on the list, however far
            if not inReach and opts.keep then
                for _, s in ipairs(st.steps) do if opts.keep[E.stepId(s)] then inReach = true end end
            end
            -- PROF-09a: a step that is a journey of its own (a rank's book or quest) stays, however far
            if not inReach then
                local any = #st.steps > 0
                for _, s in ipairs(st.steps) do if not s.anywhere then any = false end end
                if any then inReach = true end
            end
            if inReach then live[#live + 1] = st
            -- QUEST-06k (11-24, Thelsamar: "reloaded and there is nothing todo"): quest work out of the town is listed after
            -- its errands, never only counted
            elseif E.questField(st) then E.fieldAhead(st); live[#live + 1] = st
            -- CITY-17 (11-16): what this town cannot do is no row, only the count on the "Next city" line
            -- ("if its not in the area... then maybe we just don't display it? instead of grayed out")
            else out.nextCity = out.nextCity + #st.steps end
        else
            -- a stop he is standing at does its work out here too (FIELD-04a, SELL-17: junk sells at any
            -- vendor; 11-16 at Algaz Station's armorer: "why didn't it offer to sell junk here?")
            local atFeet = st.dist ~= nil and st.dist <= E.AT_FEET
            -- BAG-28c: bags full, the junk's vendor within a town's reach is a stop of its own (the room)
            local roomTrip = opts.roomShort and st.junk and st.dist ~= nil and st.dist <= E.REACH
            local now = {}
            for _, s in ipairs(st.steps) do
                if atFeet or nearEnough(s, st.dist) or (opts.keep and opts.keep[E.stepId(s)])                 -- ROUTE-04a
                    or (roomTrip and s.kind == 'vendor-sell') then now[#now + 1] = s
                elseif not s.topOff then out.nextCity = out.nextCity + 1 end                -- FIGHT-12b
            end
            if #now > 0 then
                local ns = stop(key .. '#now', st.kind)
                ns.place, ns.name, ns.npc, ns.dist, ns.steps, ns.spotKey = st.place, st.name, st.npc, st.dist, now, st.spotKey   -- QUEST-20b
                live[#live + 1] = ns
            end
        end
    end

    -- SELL-18a (11-22, Idlewood at Naram Longclaw in Auberdine: "Sell Crawler Claw" with the claws in his bank and no bank
    -- in town: "wants me to sell a crawler claw which i don't have in my bags"): what must be in the bags first (a sale,
    -- a letter, a disenchant) of a stack in the bank or the mailbox is on the list only where its take or collect is too;
    -- else it is done at the next town with a bank (SELL-18), one more on the "Next city" line. While its take waits
    -- here (bag room), it waits with it.
    do
        local fetch = {}
        for _, list in ipairs({live, out.stops}) do
            for _, st in ipairs(list) do
                for _, s in ipairs(st.steps) do
                    if (s.kind == 'bank-take' or s.kind == 'mail-collect') and s.stack then fetch[s.stack] = s end
                end
            end
        end
        local kept = {}
        for _, st in ipairs(live) do
            local now = {}
            for _, s in ipairs(st.steps) do
                local f = s.stack and fetch[s.stack]
                if NEEDS_BAGS[s.kind] and (s.from == 'bank' or s.from == 'mail') and s.stack and not f then
                    out.nextCity = out.nextCity + 1
                else
                    if f and f.waiting and NEEDS_BAGS[s.kind] and not s.waiting then
                        s.waiting, s.waitText = true, f.waitText or E.NEXT_VISIT
                    end
                    now[#now + 1] = s
                end
            end
            st.steps = now
            if #now > 0 and allWaiting(st) and st.kind ~= 'here' then
                st.grey = now[1].waitText or E.NEXT_VISIT
                out.stops[#out.stops + 1] = st
            elseif #now > 0 then
                kept[#kept + 1] = st
            end
        end
        live = kept
    end

    -- CITY-08c (11-19, Ashgrove in Ironforge: the house, the mailbox, the bank, the house, the mailbox, a vendor, the bank,
    -- the vendor, the bank: "had me running multiple trips to the same places again back and forth ... please make this
    -- journey perfect"): a place whose window he closed this visit (opts.visitDone[key] = {had = the step ids it still
    -- had then}) takes no new work until the next visit; what it had left at the close stays. Only putting things in
    -- the bank before he leaves and collecting mail a plan needs now (a buy's goods) still go back. New junk waits too
    -- once junk was sold this visit (opts.visitDone.junk). A take or collect that fetched for deferred work waits with it.
    if out.inTown and (opts.visitDone or opts.bankMoves) then                -- BANK-12a: bank moves with nothing done yet
        local function stepId(s) return table.concat({tostring(s.kind), tostring(s.item), tostring(s.rule)}, '|') end
        -- BAG-28a (11-21, his partner fishing in Booty Bay with 1 bag slot free: "bags are full, told to collect mail, went to
        -- vendor to sell and todo button was stuck on going to collect mail"; the junk at Old Man Heming waited, "Next visit:
        -- you were already there"): while the bags are full or the mail holds more than they take, the junk's sale makes the
        -- room (BAG-28: in a town the vendor makes room) and never waits for the next visit
        local roomShort = E.bagsFull(view, char) or E.freeSlots(view, char) < E.mailSlots(view, char)
        -- CITY-08e (11-22, his partner at Therum Deepforge: "Make 2 Target Dummy" greyed "Its reagents are not in your bags",
        -- its Wool Cloth's take and its Weak Flux's buy both "Next visit: you were already there": "GET ME CRAFTING please
        -- for the love of god"): what a craft of this visit needs (a part or a tool, taken, bought or collected) goes back
        -- to its place: a craft is never left waiting on a fetch put off to the next visit
        local function exempt(s)
            if s.kind == 'bank-put' or s.kind == 'login' or s.kind == 'train' then return true end
            if s.craft and (s.kind == 'bank-take' or s.kind == 'vendor-buy' or s.kind == 'house-buy' or s.kind == 'mail-collect') then
                return true
            end
            if s.kind == 'vendor-sell' and roomShort then return true end
            if s.kind == 'mail-collect' and s.rule ~= 'MAIL-23' and not s.reminder then return true end
            -- MONEY-21: the gold waiting in the mailbox is collected first, so the visit's lessons and buys can be paid
            if s.kind == 'mail-collect' and s.rule == 'MONEY-21' then return true end
            return false
        end
        -- CITY-08i (11-24: "3. Done right there"): new work at the window he has open now is done there, never put off:
        -- the vendor he stands at (and junk, which any vendor takes), the bank, the mailbox, the house
        local open = opts.openWindow
        local function atOpen(st, s)
            if not open then return false end
            if open.kind == 'vendor' then return s.kind == 'vendor-sell' or (st.kind == 'vendor' and st.npc ~= nil and st.npc == open.npc) end
            return st.kind == open.kind
        end
        local deferredStacks = {}
        local function defer(s)
            s.waiting, s.waitText, s.nextVisit = true, E.NEXT_VISIT, true
            if s.stack then deferredStacks[s.stack] = true end
        end
        for _, st in ipairs(live) do
            local done = (opts.visitDone or {})[st.key]
            local junk = (opts.visitDone or {}).junk
            for _, s in ipairs(st.steps) do
                if not s.waiting and not exempt(s) and not atOpen(st, s) then
                    local new = done and not (done.had or {})[stepId(s)]
                    if s.kind == 'vendor-sell' and junk and not (junk.had or {})[stepId(s)] then new = true end
                    if new then defer(s) end
                end
            end
        end
        for _, st in ipairs(live) do
            for _, s in ipairs(st.steps) do
                local w = tostring(s.why or '')
                if not s.waiting and s.stack and deferredStacks[s.stack] and (s.kind == 'bank-take' or s.kind == 'mail-collect')
                        and w:find('^for: ') then
                    s.waiting, s.waitText, s.nextVisit = true, E.NEXT_VISIT, true
                end
            end
        end
        -- BANK-12a (11-24: "2. No" to the bank's one turn back covering what comes out only to be sold): a thing that went in
        -- the bank this visit is not taken out to sell this visit; the take waits for the next (and its sale with it)
        local moves = opts.bankMoves or {}
        for _, st in ipairs(live) do
            for _, s in ipairs(st.steps) do
                local m = s.kind == 'bank-take' and s.item and moves[s.item]
                if not s.waiting and m and m.last == 'put' and tostring(s.why or ''):find('^for: ') then
                    s.waiting, s.waitText, s.nextVisit = true, E.BANKED_HERE, true
                end
            end
        end
        -- BANK-12b (11-24: "it sounds like a bandaid for a deeper problem"; "2. yes"): a put of a thing that came out of the
        -- bank this visit is never planned (the press's refusal was the band-aid): it waits for the next visit, its row
        -- naming the two rules that disagree, so the deeper cause is seen. CAMP-10's camp items keep their one turn back.
        for _, st in ipairs(live) do
            for _, s in ipairs(st.steps) do
                local m = s.kind == 'bank-put' and s.item and moves[s.item]
                if not s.waiting and m and m.last == 'take' and not (m.rules and m.rules.take == 'CAMP-10') then
                    s.waiting, s.nextVisit = true, true
                    s.waitText = 'Next visit: it came out of the bank this visit (out for ' .. tostring(m.rules and m.rules.take or '?')
                        .. ', in for ' .. tostring(s.rule or '?') .. ')'
                end
            end
        end
        -- SELL-18b: SELL-18a with CITY-08c (11-23, Idlewood in Darnassus: "said to post 14 items, which the auction appropriately said
        -- were in the bank, todo never updated to go to the bank or just move on for next visit. visited bank and its stuck
        -- on Post"): a sale, post or letter of a stack in the bank or the mailbox waits with its take or collect
        local fetchWaits = {}
        for _, st in ipairs(live) do
            for _, s in ipairs(st.steps) do
                if s.nextVisit and s.stack and (s.kind == 'bank-take' or s.kind == 'mail-collect') then fetchWaits[s.stack] = true end
            end
        end
        for _, st in ipairs(live) do
            for _, s in ipairs(st.steps) do
                if not s.waiting and NEEDS_BAGS[s.kind] and s.stack and fetchWaits[s.stack] and (s.from == 'bank' or s.from == 'mail') then
                    s.waiting, s.waitText, s.nextVisit = true, E.NEXT_VISIT, true
                end
            end
        end
        local still = {}
        for _, st in ipairs(live) do
            if allWaiting(st) and st.kind ~= 'here' then
                st.grey = st.steps[1].waitText or E.NEXT_VISIT
                out.stops[#out.stops + 1] = st
            else
                still[#still + 1] = st
            end
        end
        live = still
    end

    -- CITY-21b: what the late passes greyed (SELL-18a/b, CITY-08c) may leave a house stop with nothing but buys on a
    -- guessed price: no trip either, unless he is within 150 yd of the house
    if out.inTown then
        local still = {}
        for _, st in ipairs(live) do
            if allGuessed(st) and not (st.dist and st.dist <= E.HOUSE_NEAR) then
                st.grey = E.GUESS_GREY
                out.stops[#out.stops + 1] = st
            else
                still[#still + 1] = st
            end
        end
        live = still
    end

    -- BANK-07b (11-24, his Stormwind visit: ten things banked "for the house" at 02:04, the house said yes to them and
    -- they were taken out again to post, five, two, two and three, "bank turnarounds back to bank"): BANK-07a only
    -- ordered the route, and at the open bank the button took the put-aways anyway. While the house is still a stop of
    -- this visit, what waits for its check is greyed in place; once the house is done it goes in with the rest.
    do
        local houseLive = false
        for _, st in ipairs(live) do if st.kind == 'house' then houseLive = true end end
        -- BANK-07c (11-24: "1. yes"): a house greyed only for its guessed buys (CITY-21b) is still ahead
        for _, st in ipairs(out.stops) do if st.kind == 'house' and st.grey == E.GUESS_GREY then houseLive = true end end
        if houseLive then
            local still = {}
            for _, st in ipairs(live) do
                if st.key == 'bank#put' and st.forHouse then
                    for _, s in ipairs(st.steps) do
                        if E.FOR_HOUSE[s.rule or ''] and not s.waiting then s.waiting, s.waitText = true, E.HOUSE_FIRST end
                    end
                end
                if allWaiting(st) then
                    st.grey = st.steps[1].waitText
                    out.stops[#out.stops + 1] = st
                else
                    still[#still + 1] = st
                end
            end
            live = still
        end
    end

    -- FIGHT-37 (11-27: "Only near or on the way"): the repair is placed once the visit's other stops are known
    if #repairs > 0 then placeRepair(repairs, live, out, view, here, opts) end

    -- 3. The route: nearest first, a stop waiting for another until that one is routed.
    local tight = false                                                -- BAG-31a: a house buy waits for room
    for _, key in ipairs(order) do
        for _, s in ipairs(stops[key] and stops[key].steps or {}) do if s.waitText == E.ROOM_GREY then tight = true end end
    end
    -- BAG-31a (11-17, Bumblewit at 1 free slot with 8 stacks in the mail: "then had me go collect my mail AFTER i got an
    -- error message tyring to buy vendor stuff that my inverntory was full"): the mail holds more than the bags
    -- take, so the bank's put-aways come first, even with the mailbox at his feet
    local mailOver = E.freeSlots(view, char) < E.mailSlots(view, char)
    E.waits(live, view, char, tight or mailOver, mailOver)
    local routed, n, route = {}, 0, 0
    local pos = here
    local function waitsMet(st, soft)
        for _, d in ipairs(st.waits or {}) do
            if d.hard or soft then
                for _, other in ipairs(live) do
                    if other ~= st and not routed[other.key] and d.match(other) then return false end
                end
            end
        end
        return true
    end
    local firstDone = false
    -- CITY-08a: in a town the visit's journey, set once when he arrived (opts.visitOrder: its stop keys in order), keeps
    -- its order: what is done where he stands first, then the visit's stops still to do, in that order; a stop leaves
    -- only once its work is done, and what is new is routed after them (the loop below)
    if opts.visitOrder and out.inTown then
        for _, st in ipairs(live) do
            if st.kind == 'here' and waitsMet(st, false) then
                routed[st.key] = true
                route = route + 1
                st.route = route
                out.stops[#out.stops + 1] = st
            end
        end
        for _, st in ipairs(live) do                                        -- QUEST-06i: the objective he works on
            if not routed[st.key] and E.held(st, opts) then
                routed[st.key] = true
                route = route + 1
                st.route = route
                n = n + 1
                st.n = n
                out.stops[#out.stops + 1] = st
                if st.place then pos = st.place end
                if not firstDone then firstDone = true; out.firstKey = st.key end
            end
        end
        local liveBy = {}
        for _, st in ipairs(live) do liveBy[st.key] = st end
        local seq, inSeq = {}, {}
        for _, k in ipairs(opts.visitOrder) do
            local st = liveBy[k]
            if st and not routed[k] and not inSeq[k] and st.kind ~= 'here' then seq[#seq + 1] = st; inSeq[k] = true end
        end
        -- 11-18 ("do your recommendation": the journey changes only when he finishes a stop): at a checkpoint (a counter
        -- window just closed, opts.visitInsert) what is new joins the journey at the shortest detour, after anything it
        -- waits for; the stops already on it keep their order
        if opts.visitInsert then
            local function c(a, b) return (a and b and costOf(opts, a, b)) or 0 end
            for _, st in ipairs(live) do
                if not inSeq[st.key] and not routed[st.key] and st.kind ~= 'here' and st.place then
                    local from = 1
                    for i, o in ipairs(seq) do
                        for _, w in ipairs(st.waits or {}) do
                            if w.hard and w.match(o) then from = i + 1 end
                        end
                    end
                    local bestI, bestD
                    for i = from, #seq + 1 do
                        local prev = i == 1 and here or seq[i - 1].place
                        local nxt = seq[i] and seq[i].place
                        local d = c(prev, st.place) + (nxt and (c(st.place, nxt) - c(prev, nxt)) or 0)
                        if not bestD or d < bestD then bestI, bestD = i, d end
                    end
                    table.insert(seq, bestI or (#seq + 1), st)
                    inSeq[st.key] = true
                end
            end
        end
        -- CITY-08b (11-19, Bumblewit at the house after posting Fine Thread: the house's check then chose to post the
        -- Soldier's Armor waiting in the bank, and "Post Soldier's Armor" led at the house it could not be done at: "after
        -- finishing at the auction house its stuck for a while telling me to post something"): the journey keeps its
        -- order, but a stop never goes ahead of a stop it must wait for (a hard wait: the bank's take before the post);
        -- that stop moves just ahead of it, joining the journey if it was not on it
        local guard = 0
        local i = 1
        while i <= #seq and guard < 200 do
            guard = guard + 1
            local st, moved = seq[i], false
            for _, w in ipairs(st.waits or {}) do
                if w.hard and not moved then
                    for _, o in ipairs(live) do
                        if o ~= st and not routed[o.key] and o.kind ~= 'here' and w.match(o) then
                            local at
                            for j, x in ipairs(seq) do if x == o then at = j end end
                            if not at or at > i then
                                if at then table.remove(seq, at) end
                                table.insert(seq, i, o)
                                inSeq[o.key] = true
                                moved = true
                                break
                            end
                        end
                    end
                end
            end
            if not moved then i = i + 1 end
        end
        for _, st in ipairs(seq) do
            routed[st.key] = true
            route = route + 1
            st.route = route
            n = n + 1
            st.n = n
            out.stops[#out.stops + 1] = st
            if st.place then pos = st.place end
            if not firstDone then firstDone = true; out.firstKey = st.key end
        end
        out.frozen = true
    end
    -- CITY-02 (11-24, QUEST-07g's "Quest in Redridge" chained sixth in Elwynn, every stop after it measured from Redridge):
    -- the walk takes what catches him up before what gets ahead, as the rows show them
    local function allAhead(st)
        if #st.steps == 0 then return false end
        for _, s in ipairs(st.steps) do if s.tier ~= 'ahead' and not s.ahead then return false end end
        return true
    end
    local anyCatchUp
    -- QUEST-29 (11-27: "they need to be picked up as soon as the class can get them"; "1. yes"): out of a town a class
    -- quest's stops come before every other stop
    local function classFirst(st) return not opts.levelPlan and not out.inTown and E.classStop(st) end   -- JOURNEY-01
    while true do
        local best, bestD
        anyCatchUp = false
        local anyClass = false
        for _, st in ipairs(live) do
            if not routed[st.key] and not allAhead(st) then anyCatchUp = true end
            if not routed[st.key] and classFirst(st) then anyClass = true end
        end
        for _, pass in ipairs({'all', 'hard', 'none'}) do
            for _, st in ipairs(live) do
                if not routed[st.key] and not (anyCatchUp and allAhead(st)) and not (anyClass and not classFirst(st)) then
                    local d = st.kind == 'here' and 0 or (st.place and costOf(opts, pos, st.place)) or 1e9
                    local straight = st.kind == 'here' and 0 or (st.place and opts.dist(pos, st.place)) or 1e9
                    local atFeet = straight <= E.AT_FEET
                    local ok = pass == 'none' or (pass == 'hard' and waitsMet(st, false))
                        or (pass == 'all' and waitsMet(st, not atFeet))
                    if ok and (not bestD or d < bestD or (d == bestD and st.key < best.key)) then best, bestD = st, d end
                end
            end
            if best then break end
        end
        if not best then break end
        -- UI-42b (11-17, Bumblewit between Edna Mullby and Thurman Mullby, 5 yd apart: "it told me to buy course thread
        -- and it just went off on its own again"): the stop the arrow leads to stays first while it is on the route,
        -- unless another is more than E.FIRST_STICKY nearer; walking past one on the way never takes it over
        if not firstDone and best.kind ~= 'here' and opts.firstKeep and best.key ~= opts.firstKeep and not anyClass then
            for _, st in ipairs(live) do
                local held = E.held(st, opts)                                                    -- QUEST-06i
                if (st.key == opts.firstKeep or held) and not routed[st.key] and st.kind ~= 'here' then
                    local d = (st.place and costOf(opts, pos, st.place)) or 1e9
                    local straight = (st.place and opts.dist(pos, st.place)) or 1e9
                    if (d <= (bestD or 0) + E.FIRST_STICKY or held)
                        and waitsMet(st, straight > E.AT_FEET) then best, bestD = st, d end
                end
            end
        end
        if best.kind ~= 'here' and not firstDone then firstDone = true; out.firstKey = best.key end
        routed[best.key] = true
        route = route + 1
        best.route = route
        n = n + 1
        best.n = best.kind ~= 'here' and n or nil
        if best.kind == 'here' then n = n - 1 end
        out.stops[#out.stops + 1] = best
        if best.place then pos = best.place end
    end
    if opts.questOrder then E.loopOrder(out, opts) end                                     -- QUEST-07k
    table.sort(out.stops, function(a, b)
        if (a.grey ~= nil) ~= (b.grey ~= nil) then return a.grey == nil end
        if (a.route or 1e9) ~= (b.route or 1e9) then return (a.route or 1e9) < (b.route or 1e9) end   -- the walk's order
        return a.key < b.key
    end)
    if opts.levelPlan then E.veins(out, opts) end                                         -- JOURNEY-01..03
    if opts.craftMode then E.craftFilter(out, opts) end                                   -- JOURNEY-06, JOURNEY-07
    -- CITY-08a: the numbered stops in the walk's order, for the visit's journey (Game/Sched.lua keeps it)
    out.routeOrder = {}
    for _, st in ipairs(out.stops) do
        if st.n and not st.grey then out.routeOrder[#out.routeOrder + 1] = st.key end
    end
    if NS.Gather and NS.Gather.errands then NS.Gather.errands(out, plan, view, char) end
    E.rows(out, view)
    return out
end

local function has(st, kind, test)
    for _, s in ipairs(st.steps) do if (kind == nil or s.kind == kind) and (not test or test(s)) then return true end end
    return false
end

-- The order of operations (CITY-09, CITY-11), from what each stop holds. A hard wait is never
-- skipped; a soft one is skipped by a stop at his feet (CITY-10).
function E.waits(live, view, char, tightIn, mailOver)
    local id = view:get('identity', char)
    local money = id and id.money or 0
    local cost = 0
    for _, st in ipairs(live) do
        for _, s in ipairs(st.steps) do
            if (s.kind == 'vendor-buy' or s.kind == 'house-buy') and not s.waiting then cost = cost + (s.cost or 0) end
        end
    end
    local short = cost > money
    local full = E.bagsFull(view, char)
    -- BAG-31a: room is short when the bags are full or a house buy waits for room (E.build says)
    local tight = full or tightIn
    for _, st in ipairs(live) do
        local w = {}
        -- what is in the bank waits for its take (SELL-18); what is in the mail, for the collect
        if st.kind ~= 'bank' and has(st, nil, function(s) return s.from == 'bank' and NEEDS_BAGS[s.kind] end) then
            w[#w + 1] = {hard = true, match = function(o) return o.key == 'bank' end}
        end
        if st.kind ~= 'mailbox' and has(st, nil, function(s) return s.from == 'mail' and s.kind ~= 'mail-collect' end) then
            w[#w + 1] = {hard = true, match = function(o) return o.kind == 'mailbox' and has(o, 'mail-collect') end}
        end
        -- a craft waits for its parts' fetches: a take, a buy, a collect (CITY-09). A craft step lists
        -- its parts as `parts = {{item, count}}`, and its tools as `tools = {item, ...}` (PROF-52a: 11-16,
        -- the Runed Copper Rod was still in the bank when "Make 3 Lesser Magic Wand" came up first).
        -- CITY-09a (11-22, his partner at Therum Deepforge with the bars for 5 Bronze Bars in her bags, the forge put after
        -- the house for one Whirring Bronze Gizmo's Wool Cloth: "when she gets to craft at the anvil you don't have her
        -- craft everything she can possibly craft while she's there"): a station where some craft is ready now (nothing of
        -- it fetched anywhere) waits for the others' fetches only while he is away from it; standing there, its ready
        -- crafts are made first
        local FETCH = {['bank-take'] = true, ['vendor-buy'] = true, ['house-buy'] = true, ['mail-collect'] = true}
        local function fetched(item)
            for _, o in ipairs(live) do
                if o ~= st and has(o, nil, function(s) return FETCH[s.kind] and tostring(s.item) == item end) then return true end
            end
            return false
        end
        local parts, anyReady = {}, false
        for _, s in ipairs(st.steps) do
            if s.kind == 'craft' then
                local mine = {}
                for _, p in ipairs(s.parts or {}) do
                    local k = tostring(p.item or p[1]); parts[k] = true; mine[#mine + 1] = k
                end
                for _, t in ipairs(s.tools or {}) do parts[tostring(t)] = true; mine[#mine + 1] = tostring(t) end
                if not s.grey and not s.waiting and not anyReady then
                    local ready = true
                    for _, k in ipairs(mine) do if fetched(k) then ready = false; break end end
                    anyReady = ready
                end
            end
        end
        if next(parts) then
            w[#w + 1] = {hard = not anyReady, match = function(o)
                return o ~= st and has(o, nil, function(s) return FETCH[s.kind] and parts[tostring(s.item)] end)
            end}
        end
        -- BAG-31a: the mail's things do not fit: the bank's put-aways first (a hard wait: never the mail at his feet
        -- into bags that cannot take it)
        -- BAG-28a: and the mail waits for the junk's sale too, where no bank is near
        if has(st, 'mail-collect') and mailOver then
            w[#w + 1] = {hard = false, match = function(o) return o.junk or has(o, 'vendor-sell') end}
        end
        if has(st, 'mail-collect') and mailOver then
            w[#w + 1] = {hard = true, match = function(o) return o.kind == 'bank' and has(o, 'bank-put') end}
        end
        -- house buys come before collecting the mail, unless the purse needs the mail's gold
        if has(st, 'mail-collect') and not short then
            w[#w + 1] = {hard = false, match = function(o) return has(o, 'house-buy') end}
        end
        -- BANK-07a: what waits for the house's check goes in after the house
        if st.key == 'bank#put' and st.forHouse then
            w[#w + 1] = {hard = true, match = function(o) return o.kind == 'house' end}
        end
        -- a put-only bank waits for the house and the mail in, unless they wait for its room (BAG-31a)
        if st.key == 'bank#put' and not tight then
            w[#w + 1] = {hard = false, match = function(o) return o.kind == 'house' or has(o, 'mail-collect') end}
        end
        -- takes wait for room when the bags are full
        if st.key == 'bank' and full then
            w[#w + 1] = {hard = false, match = function(o) return o.junk or has(o, 'house-sell') end}
        end
        -- buys wait for sales when the purse is short
        if short and (has(st, 'vendor-buy') or has(st, 'house-buy')) then
            w[#w + 1] = {hard = false, match = function(o) return o.junk or has(o, 'house-sell') end}
        end
        st.waits = w
    end
end

-- Free ordinary bag slots (BAG-25: not the reagent bag or special bags); no limit when the bags were never read.
function E.freeSlots(view, char)
    local bags = view:get('bags', char)
    if not bags then return math.huge end
    local free = 0
    for _, c in pairs(bags) do
        if type(c) == 'table' and (c.family or 0) == 0 and not c.reagent then
            local used = 0
            for _ in pairs(c.items or {}) do used = used + 1 end
            free = free + (c.size or 0) - used
        end
    end
    return free
end

-- BAG-31a: the bag slots what waits in the mail and on its way takes when collected.
function E.mailSlots(view, char)
    local n = 0
    local mb = view:get('mailbox', char)
    for _, m in ipairs(mb and mb.mails or {}) do
        if (m.cod or 0) <= 0 then
            for _, it in ipairs(m.items or {}) do n = n + NS.Planner.slotsFor(view, it.item, it.count) end
        end
    end
    for _, t in ipairs(view:get('transit', char) or {}) do
        if t.item then n = n + NS.Planner.slotsFor(view, t.item, t.count) end
    end
    return n
end

function E.bagsFull(view, char)
    local bags = view:get('bags', char)
    if not bags then return false end
    local free = 0
    for _, c in pairs(bags) do
        if type(c) == 'table' and (c.family or 0) == 0 and not c.reagent then
            local used = 0
            for _ in pairs(c.items or {}) do used = used + 1 end
            free = free + (c.size or 0) - used
        end
    end
    return free == 0
end

-- 4. Rows: one per kind of work at a stop (one per item for buys and put-ons, one per recipient for mail).
local TITLES = {
    ['vendor-sell'] = function(g) return #g == 1 and ('Sell ' .. g[1].name) or ('Sell junk (' .. #g .. ')') end,
    ['house-sell'] = function(g) return #g == 1 and ('Post ' .. g[1].name) or ('Post ' .. #g .. ' at the house') end,
    ['bank-take'] = function(g) return #g == 1 and ('Take ' .. g[1].name) or ('Take ' .. #g .. ' from the bank') end,
    ['bank-put'] = function(g) return 'Bank ' .. #g .. (#g == 1 and ' stack' or ' stacks') end,
    -- MAIL-24: a gold mail says how much gold goes (the stamp is on the tooltip's line under it)
    ['mail-send'] = function(g)
        local n, gold = 0, 0
        for _, s in ipairs(g) do if (s.money or 0) > 0 and not s.stack then gold = gold + s.money else n = n + 1 end end
        local who = NS.Planner.short(g[1].to)
        if n == 0 then return 'Send ' .. U.money(gold) .. ' to ' .. who end
        return 'Mail ' .. who .. ' (' .. n .. ')' .. (gold > 0 and (' + ' .. U.money(gold)) or '')
    end,
    ['mail-collect'] = function() return 'Collect your mail' end,
    ['vendor-buy'] = function(g) return 'Buy ' .. g[1].count .. ' ' .. g[1].name end,
    ['house-buy'] = function(g) return g[1].rowTitle or ('Buy ' .. g[1].count .. ' ' .. g[1].name) end,   -- GEAR-33
    equip = function(g)
        local hand = ({[16] = ' (main hand)', [17] = ' (off hand)'})[g[1].equipSlot or 0] or ''
        return 'Put on ' .. g[1].name .. hand                        -- GEAR-15 names the hand
    end,
    craft = function(g)
        local n = 0
        for _, s in ipairs(g) do n = n + (s.count or 1) end
        return 'Make ' .. n .. ' ' .. tostring(g[1].name)
    end,
    open = function(g) return 'Open ' .. g[1].name end,
    disenchant = function(g) return 'Disenchant ' .. g[1].name end,
    destroy = function(g) return 'Destroy ' .. g[1].name end,
    login = function(g) return 'Log into ' .. NS.Planner.short(g[1].from) end,
}

function E.rows(out, view)
    local rows = {}
    for _, st in ipairs(out.stops) do
        local groups, gorder = {}, {}
        for _, s in ipairs(st.steps) do
            local gk = s.kind
            if s.kind == 'vendor-buy' or s.kind == 'house-buy' or s.kind == 'equip' or s.kind == 'open'
                or s.kind == 'disenchant' or s.kind == 'destroy' or s.kind == 'craft' then gk = s.kind .. ':' .. tostring(s.item)
                -- BAG-31a: what the gold and the room allow is one row, what waits another (greyed, its own words)
                if (s.kind == 'vendor-buy' or s.kind == 'house-buy') and s.waiting then gk = gk .. ':waits' end
            -- MAIL-04a: what the stamps cover is one row, what waits for gold another (greyed)
            elseif s.kind == 'mail-send' then gk = s.kind .. ':' .. tostring(s.to) .. (s.waiting and ':waits' or '')
            elseif s.kind == 'login' then gk = s.kind .. ':' .. tostring(s.from)
            -- BANK-14: what the room takes is one row, what waits for it another (greyed)
            elseif s.kind == 'bank-take' and s.waiting then gk = 'bank-take:waits'
            -- SELL-18b: a post waiting with its bank take is its own greyed row; what the bags hold still posts.
            -- UI-08e (11-23, his partner at the Ironforge house: "Telling me to post now, and i want to post now, but its telling
            -- me waiting for more gold"; her Copper Ore's bank take waited, under 10s, and greyed all 8 posts with the wrong
            -- words): a post or a sale that waits, for whatever reason, is its own greyed row with its own words
            elseif (s.kind == 'house-sell' or s.kind == 'vendor-sell') and s.waiting then gk = s.kind .. ':waits'
            elseif s.kind == 'bank-put' and s.waiting then gk = 'bank-put:waits'             -- BANK-07b: its own greyed row
            elseif s.kind == 'remind' or not TITLES[s.kind] then gk = s.kind .. ':' .. tostring(s.text) end
            if not groups[gk] then groups[gk] = {}; gorder[#gorder + 1] = gk end
            table.insert(groups[gk], s)
        end
        -- BANK-08: at the bank the plan's own takes come first, what comes out only to be sold after them, room
        -- permitting (the take stops at full bags)
        local takes = groups['bank-take']
        if takes and #takes > 1 then
            local own, sale = {}, {}
            for _, s in ipairs(takes) do
                local w = tostring(s.why or '')
                if SALE_TAKE[w] then sale[#sale + 1] = s else own[#own + 1] = s end
            end
            for _, s in ipairs(sale) do own[#own + 1] = s end
            groups['bank-take'] = own
        end
        -- CITY-08d (11-19, Ashgrove at the Ironforge bank sent 225 yd to Tilli Thistlefuzz under "Sell junk (7)", the trip
        -- being for Simple Wood: "put the main reason for the trip first"): junk riding along at a vendor still a walk
        -- away goes last; at the vendor the sale comes first (the gold and the room for the buy, SELL-16)
        local others = false
        for _, gk in ipairs(gorder) do if groups[gk][1].kind ~= 'vendor-sell' then others = true end end
        local far = st.dist ~= nil and st.dist > E.AT_FEET
        local function rank(k)
            if k == 'vendor-sell' and others and far and st.kind == 'vendor' then return 99 end
            if k == 'bank-put' and st.putFirst then return 3.5 end           -- BANK-14: what frees room leads
            return ROW_ORDER[k] or 20
        end
        local TR = NS.Planner.TIER_RANK
        table.sort(gorder, function(a, b)
            local ka, kb = groups[a][1].kind, groups[b][1].kind
            if rank(ka) ~= rank(kb) then return rank(ka) < rank(kb) end
            -- MAIL-29b (11-20: "primary professsions getr priority over 2ndary if you remember"; Make 6 Linen Bandage
            -- came before Engineering's Rough Blasting Powder): rows of one kind in the plan's tier order, a primary
            -- profession's craft before a secondary one's
            local ta, tb = TR[groups[a][1].tier] or 99, TR[groups[b][1].tier] or 99
            if ta ~= tb then return ta < tb end
            local pa, pb = groups[a][1].primary or 1, groups[b][1].primary or 1
            if pa ~= pb then return pa < pb end
            local wa, wb = groups[a][1].wantN or 1e9, groups[b][1].wantN or 1e9
            if wa ~= wb then return wa < wb end
            return a < b
        end)
        for _, gk in ipairs(gorder) do
            local g = groups[gk]
            local first = g[1]
            local title = TITLES[first.kind] and TITLES[first.kind](g) or first.text or first.kind
            local ahead = true
            local waiting = false
            for _, s in ipairs(g) do
                if s.tier ~= 'ahead' and not s.ahead then ahead = false end      -- CITY-02: flips and crafts to sell too
                if s.waiting then waiting = true end
            end
            local row = {id = st.key .. '|' .. gk, kind = first.kind, title = title, stop = st.key, n = st.n,
                placeName = st.name, place = st.place, dist = st.dist, steps = g, ahead = ahead, spotKey = st.spotKey,
                vein = st.vein,                                                               -- JOURNEY-01..03
                grey = st.grey or first.grey or (waiting and (first.waitText or 'Waits for gold')) or nil, urgent = first.urgent,
                timerEnds = first.timerEnds,                                                  -- QUEST-25
                why = first.why, rule = first.rule}
            rows[#rows + 1] = row
        end
    end
    if out.nextCity > 0 then
        rows[#rows + 1] = {id = 'next-city', kind = 'next-city', title = 'Next city: ' .. out.nextCity .. ' things waiting',
            grey = 'Done in the next town', ahead = false}
    end
    -- Urgent rows lead (FIGHT-18a); then what can be done before what is greyed; then the catch-up
    -- before getting ahead (CITY-02); otherwise the stop order stands.
    local idx = {}
    for i, r in ipairs(rows) do idx[r] = i end
    table.sort(rows, function(a, b)
        if (a.urgent and 1 or 2) ~= (b.urgent and 1 or 2) then return a.urgent and true or false end
        -- QUEST-25: a timed quest's rows come first while its clock runs
        if ((a.timerEnds and not a.grey) and 1 or 2) ~= ((b.timerEnds and not b.grey) and 1 or 2) then
            return (a.timerEnds and not a.grey) and true or false
        end
        if (a.kind == 'spec' and 1 or 2) ~= (b.kind == 'spec' and 1 or 2) then return a.kind == 'spec' end
        -- JOURNEY-01..03: the plan's main vein before every side vein
        if out.planHeader then
            local function lead(r) return (r.vein == 'pit' and 1) or (r.vein == 'main' and 2) or 3 end      -- JOURNEY-05
            if lead(a) ~= lead(b) then return lead(a) < lead(b) end
        end
        if (a.grey and 2 or 1) ~= (b.grey and 2 or 1) then return not a.grey end
        if (a.ahead and 2 or 1) ~= (b.ahead and 2 or 1) then return not a.ahead end
        return idx[a] < idx[b]
    end)
    -- JOURNEY-03: the side veins under their own line, each a row to press when he likes
    if out.planHeader then
        local at
        for i, r in ipairs(rows) do
            if r.vein ~= 'main' and r.vein ~= 'pit' and not r.urgent and not (r.timerEnds and not r.grey) and r.kind ~= 'spec' then
                at = i; break
            end
        end
        if at and at > 1 then
            table.insert(rows, at, {id = 'section:side', kind = 'section', section = true, steps = {},
                title = 'Side veins · optional',
                grey = 'Optional: a click starts one, and once it is done you are back on your level plan'})
        end
    end
    out.rows = rows
    local left, catchUp = 0, 0
    for _, r in ipairs(rows) do
        if not r.grey then
            left = left + 1
            if not r.ahead then catchUp = catchUp + 1 end
        end
    end
    out.left, out.caughtUp = left, catchUp == 0
    out.header = (out.inTown and tostring(out.town) or 'On your journey') .. ' · ' .. left .. ' left'
        .. (out.caughtUp and ' · Caught up' or '')     -- no check glyph: it draws as a box (Q-UI-01)
    if out.planHeader then                                                                -- JOURNEY-01, 06, 07
        out.header = out.planHeader == 'Crafting Mode' and ('Crafting Mode · ' .. left .. ' left') or out.planHeader
    end
    return rows
end
