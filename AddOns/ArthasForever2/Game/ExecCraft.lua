-- ExecCraft: the crafting rows' presses.
--   * "Make N X": one press crafts all that is left of the row, across its steps (PROF-34); with the
--     window shut the press opens it at the recipe first (PROF-35); a recipe not learned is never pressed
--     (PROF-32), nor one gone grey for skill (PROF-31); anvil and forge crafts only at the station
--     (PROF-33); a product with no bag slot waits (BAG-30). Rows hold still while it goes and its count
--     ticks down (UI-11).
--   * "Learn X": the recipe item in the bags, used through the secure big button (PROF-28, UI-09).
--   * "Open your X window": the press opens that window (PROF-37).
-- The game takes a craft only from his own press (Q-SEC-05) and a bag item or a window's spell only from
-- the secure big button (Q-SEC-12, Q-SEC-18). Game/Professions.lua (loaded after this file) reads the
-- windows; every use of it here is at call time.
local ADDON, NS = ...
local G, U, A = NS.Game, NS.U, NS.Act
local K = {single = {}, said = {}, lastCraft = 0, pending = nil, learning = nil, pressing = false, done = {}}
NS.Craft = K

K.BEGIN = 2           -- Q-CRAFT-12: seconds for a cast to begin before a recipe counts as one a press
K.IDLE = 15           -- Q-CRAFT-12: a chain is over 15 s after its last result
K.QUIET = 6           -- Q-EVT-07: no new plan for 6 s after a craft began or ended
K.STOP_REFUSED = 2    -- Q-SEC-06: a refusal this soon after asking to stop keeps stopping to a press
K.PENDING = 120       -- Q-CRAFT-15: a recipe selection waits this long for its window
K.TAUGHT = 10         -- seconds a learn press waits for NEW_RECIPE_LEARNED to say what it taught
K.AT_STATION = 40     -- yards: a station's stop at his feet (as Errands.AT_FEET)
K.GREY_LOOK = 0.5     -- seconds between looks at the colour during a chain (Q-CRAFT-04)
K.SAME_CRAFT = 1.5    -- seconds: a craft result this soon after its cast's success is the same craft

-- The spell that opens each window from the secure button (Q-SEC-18), by id: the name is the client's.
K.OPEN_SPELL = {Alchemy = 2259, Blacksmithing = 2018, Enchanting = 7411, Engineering = 4036,
    Leatherworking = 2108, Tailoring = 3908, Cooking = 2550, ['First Aid'] = 3273, Mining = 2656, Poisons = 2842}
K.OPEN_NAME = {Mining = 'Smelting'}

local function now() return G.clock() end
local function Prof() return NS.Professions end
-- Words for the companion's status line (the press's own words go there too); chat when it is not loaded.
local function tell(text)
    if NS.Companion and type(NS.Companion.say) == 'function' then pcall(NS.Companion.say, text) else G.say(text) end
end
K.tell = tell
local function tellOnce(key, text)
    if K.said[key] then return end
    K.said[key] = true
    tell(text)
end

-- Q-UNSURE-17, settled 11-16: a campfire repeats like any recipe ("campfires repeat just fine": the
-- game's Create All made both kits). No recipe is one a press by name any more; one that will not
-- repeat is found by its first press (Q-CRAFT-12, K.single).
local function onePress() return false end

---------------------------------------------------------------------------------------------------
-- The recipe a row makes.

-- From the recipes fact: by the step's spell, else by the product (a craft source has no spell);
-- a learned recipe first. A poison before its window is read: the original game's spell (Q-CRAFT-20).
-- Returns spell, recipe entry (nil when not read), profession.
function K.recipe(item, spell, prof)
    local all = NS.store and NS.store:get('recipes', A.me())
    spell = tonumber(spell)
    if type(all) == 'table' then
        if spell then
            for _, p in ipairs(U.keys(all)) do
                local list = all[p]
                if type(list) == 'table' and type(list[spell]) == 'table' then return spell, list[spell], p end
            end
        end
        if item then
            local best
            for _, p in ipairs(U.keys(all)) do
                local list = all[p]
                if type(list) == 'table' and (prof == nil or p == prof) then
                    for id, r in U.spairs(list) do
                        if type(id) == 'number' and type(r) == 'table' and r.item and tostring(r.item) == tostring(item)
                                and (not best or (r.learned and not best.r.learned)) then
                            best = {id = id, r = r, p = p}
                        end
                    end
                end
            end
            if best then return best.id, best.r, best.p end
        end
    end
    local id = U.itemId(item)
    local ps = id and NS.Fight and NS.Fight.POISON_SPELL and NS.Fight.POISON_SPELL[id]
    if ps then return ps, nil, 'Poisons' end
    return spell, nil, prof
end

-- A row in numbers: the product, its recipe, and how many crafts its steps ask for, for skill (tier
-- 'prof') and for everything else. A craft reminder counts crafts; a craft source counts items.
function K.rowInfo(row)
    local steps = row and row.steps or {}
    local first = steps[1] or {}
    local spellHint, profHint
    for _, s in ipairs(steps) do spellHint = spellHint or s.spell; profHint = profHint or s.profession end
    local spell, rec, prof = K.recipe(first.item, spellHint, profHint)
    local qty = rec and tonumber(rec.qty) or 1
    local skill, other, planned = 0, 0, nil
    for _, s in ipairs(steps) do
        local n = tonumber(s.count) or 1
        if not s.reminder then n = math.ceil(n / math.max(1, qty)) end
        -- PROF-31a: a part for another craft (bolts for Simple Kilts) is made at any colour: the skill is
        -- the kilt's. 11-17: "it pulled out the linen cloth to make bolt of linen cloth and now its just
        -- saying move on"
        if (s.tier == 'prof' or s.colour) and not s.part then
            skill = skill + n
            planned = planned or s.colour                  -- PROF-14a: the colour the plan picked it at
        else other = other + n end
    end
    return {item = first.item, spell = spell, rec = rec,
        name = first.name or (first.item and A.name(first.item)) or (rec and rec.name),   -- PROF-01i: an enchant's recipe
        prof = prof or profHint, qty = qty, skill = skill, other = other, planned = planned}
end

-- PROF-14a: a skill craft picked orange or yellow and now green: it ends, and the plan picks again (an
-- orange or yellow one if any gives the point, else this green, PROF-14). A green the plan picked goes on.
-- 11-17: Simple Kilt picked yellow at 90 went green at 95 and all 14 were made: "i thought one of the
-- crafting rules was no green skill ups only yellow and orange"; "obviously green if its necessary"
function K.wentGreen(planned, colour)
    return colour == 'green' and planned ~= nil and planned ~= 'green'
end
K.GREEN_WAIT = 'Green now: the plan picks again'
-- The profession a craft row is made in (for the companion: that window's crafts may lead while it is open).
function K.professionOf(row) return K.rowInfo(row).prof end

---------------------------------------------------------------------------------------------------
-- The window, live.

function K.openOn(prof)
    local p = Prof()
    return (p and prof and p.current() == prof) and true or false
end
-- The recipe is on the open window's list now (Q-CRAFT-05: the window may be switching).
function K.inWindow(spell)
    local ids = G.call('C_TradeSkillUI.GetAllRecipeIDs')
    if type(ids) ~= 'table' then return false end
    for _, id in ipairs(ids) do if id == spell then return true end end
    return false
end
-- Q-CRAFT-04: the window's own colour now.
function K.colour(spell)
    local i = G.call('C_TradeSkillUI.GetRecipeInfo', spell)
    local p = Prof()
    return type(i) == 'table' and p and p.DIFF[i.relativeDifficulty] or nil
end

-- Q-CRAFT-02: select through the frame (search text first, then the list, then the details); OpenRecipe
-- only with no such frame. Always before a craft, never after it.
function K.select(spell, name)
    local frame = _G.TradeSkillFrame
    local function call(obj, method, ...)
        if type(obj) ~= 'table' then return false end
        local f = obj[method]
        if type(f) ~= 'function' then return false end
        return (pcall(f, obj, ...))
    end
    if type(frame) == 'table' and not (frame.IsShown and frame:IsShown() == false) then
        K.note('select', 'TradeSkillFrame')
        call(frame.SearchBox, 'SetText', name or '')
        call(frame, 'SelectRecipe', spell)
        local list = frame.RecipeList
        if type(list) == 'table' then
            if type(list.SelectRecipe) == 'function' then call(list, 'SelectRecipe', spell)
            else call(list, 'SetSelectedRecipeID', spell) end
            call(list, 'ScrollToRecipe', spell)
        end
        call(frame.DetailsFrame, 'SetSelectedRecipeID', spell)
        return true
    end
    -- PROF-35b (11-19, the Enchanting window shut by the craft press): with a window up OpenRecipe is never called (it
    -- opens the profession again); the craft needs no selection
    local p = Prof()
    if p and p.up then K.note('select', 'none: ' .. K.windows()); return false end
    local open = C_TradeSkillUI and C_TradeSkillUI.OpenRecipe
    K.note('select', 'OpenRecipe')
    if type(open) == 'function' then return (pcall(open, spell)) end
    return false
end

-- PROF-35, Q-CRAFT-15: a selection kept until its window shows (up to 120 s); Professions.lua calls this
-- after each read of a window.
function K.applyPending(prof)
    local p = K.pending
    if not p then return end
    if now() - p.at > K.PENDING then K.pending = nil; return end
    if p.prof ~= prof then return end
    K.pending = nil
    K.select(p.spell, p.name)
end

-- The spell the secure button casts to open a window: Poisons always (Q-SEC-18), another when the
-- spellbook knows it.
function K.openSpell(prof)
    local id = K.OPEN_SPELL[prof or '']
    if not id then return nil end
    local name = G.call('C_Spell.GetSpellName', id) or G.call('GetSpellInfo', id) or K.OPEN_NAME[prof] or prof
    if prof == 'Poisons' then return name end
    local sp = NS.store and NS.store:get('spells', A.me())
    if sp and sp.known and sp.known[name] then return name end
    -- PROF-35a (11-19, Ashgrove: "the enchanting window doesn't open when i press the button"): Forever's spellbook
    -- read lists no profession spell (Disenchant neither, and it is cast by name all the same): a profession he has
    -- is cast open by name
    local sk = NS.store and NS.store:get('skills', A.me())
    local r = type(sk) == 'table' and sk[prof]
    if type(r) == 'table' and (tonumber(r.rank) or 0) > 0 then return name end
    return nil
end
-- Q-CRAFT-15: opened from addon code by its skill line.
function K.openWindow(prof, line)
    line = line or (NS.Windows and NS.Windows.LINES[prof or ''])
    local f = C_TradeSkillUI and C_TradeSkillUI.OpenTradeSkill
    if not line or type(f) ~= 'function' then return false end
    return (pcall(f, line))
end

---------------------------------------------------------------------------------------------------
-- What the bags allow.

-- BAG-30, Q-CRAFT-14: a slot for the product: a free ordinary slot (never the reagent bag, Q-BAG-02),
-- or a held stack it lands on.
function K.room(item)
    if not item or A.freeCount() > 0 then return true end
    local info = A.info(item)
    local stack = info and tonumber(info.stack) or 1
    local held = A.count(tostring(item))
    return held > 0 and stack > 1 and held % stack ~= 0
end

-- The requirements the open window lists now: {tools = {{name, met}}, stations = {{name, met}}}.
local function liveReqs(spell)
    local out = {tools = {}, stations = {}}
    local p = Prof()
    local reqs = G.call('C_TradeSkillUI.GetRecipeRequirements', spell)
    for _, q in ipairs(type(reqs) == 'table' and reqs or {}) do
        if type(q) == 'table' and type(q.name) == 'string' and p then
            if q.type == p.REQ_TOOL or (q.type == nil and p.TOOL_ITEMS[q.name]) then out.tools[#out.tools + 1] = q
            elseif q.type == p.REQ_STATION then out.stations[#out.stations + 1] = q end
        end
    end
    return out
end

-- PROF-52, Q-CRAFT-08: a tool must be in the bags (never used up). The window's own word when open.
function K.toolMissing(info, live)
    if live then
        for _, q in ipairs(live.tools) do
            if q.met == false then return q.name end
            if q.met == nil then
                local id = Prof() and Prof().TOOL_ITEMS[q.name]
                if id and A.count(tostring(id)) < 1 then return q.name end
            end
        end
        if #live.tools > 0 then return nil end
    end
    for _, t in ipairs(info.rec and info.rec.tools or {}) do
        if A.count(tostring(t)) < 1 then return A.name(t) end
    end
    return nil
end

-- Q-CRAFT-13: how many crafts the bags' reagents allow (the bank's do not count). Unknown reagents
-- leave it to the game.
function K.craftable(info, live)
    local list = info.rec and info.rec.reagents
    if live then
        local sch = G.call('C_TradeSkillUI.GetRecipeSchematic', info.spell, false)
        local p = Prof()
        if type(sch) == 'table' and p then
            local l = p.reagentsOf(sch)
            if #l > 0 then list = l end
        end
    end
    if type(list) ~= 'table' or #list == 0 then return math.huge end
    local n
    for _, g in ipairs(list) do
        local can = math.floor(A.count(tostring(g.item)) / math.max(1, tonumber(g.count) or 1))
        if not n or can < n then n = can end
    end
    return n or 0
end

-- PROF-33a: a recipe made at a fire (the window's "Cooking Fire") with none near: a campfire kit from the
-- bags is placed first, the weakest first (Rules/Camp.lua's list; CAMP-05 makes more at one left).
-- The player, 11-16: "how can i make it here? there is no fire here?"
function K.isFire(name) return type(name) == 'string' and name:lower():find('fire', 1, true) ~= nil end
function K.campfireAt()
    for _, f in ipairs(NS.Camp and NS.Camp.CAMPFIRES or {}) do
        local key = tostring(f[1])
        for _, bag in ipairs(A.bags()) do
            for slot = 1, A.size(bag) do
                local it = A.slot(bag, slot)
                if it and it.key == key and not it.locked then return bag, slot, key end
            end
        end
    end
end

-- PROF-33: an anvil or forge craft's stop (the blacksmith trainer) more than a few yards off.
function K.far(row)
    if not (row and row.place and NS.Pos) then return false end
    local p = NS.Arrow and NS.Arrow.locate and NS.Arrow.locate(row.place) or row.place
    local d = NS.Pos.distance(NS.Pos.read(), p)
    return d ~= nil and d > K.AT_STATION
end

-- What a craft row's press would do now: info, and 'make' | 'open' | 'fire' | 'wait' | 'away', with words.
function K.state(row)
    local info = K.rowInfo(row)
    if not info.item then
        -- PROF-01i (11-28, Ashgrove in Crafting Mode at "Make 1 Enchant Bracer - Minor Spirit", the button "Nothing to make"
        -- and nothing else to do: "he's not crafting anything and is stuck doing nothing"): an enchant makes no item; the
        -- press opens its window at it (K.pending selects it) and he casts it onto his own gear by hand
        if not (info.spell and info.prof and info.rec) then return info, 'wait', 'Nothing to make' end
        info.byHand = true
        if info.rec.learned == false then return info, 'wait', tostring(info.rec.name or info.name) .. ' is not learned yet' end
        if not K.openOn(info.prof) then return info, 'open' end
        return info, 'wait', K.BY_HAND .. tostring(info.name) .. ' from your ' .. tostring(info.prof) .. ' window onto your own gear'
    end
    if not info.spell then
        if info.prof then return info, 'open' end
        return info, 'wait', 'Open the window that makes it'
    end
    if info.rec and info.rec.learned == false then                           -- PROF-32, Q-CRAFT-03
        return info, 'wait', tostring(info.rec.name or info.name) .. ' is not learned yet'
    end
    local open = K.openOn(info.prof)
    local colour = (open and K.colour(info.spell)) or (info.rec and info.rec.diff)
    info.grey = colour == 'grey'
    info.green = K.wentGreen(info.planned, colour)                             -- PROF-14a
    -- PROF-31: a grey recipe is never pressed for skill; what it makes for other needs still is
    local n = info.other + ((info.grey or info.green) and 0 or info.skill)
    if n <= 0 then return info, 'wait', info.green and K.GREEN_WAIT or 'No skill from it now: the plan moves on' end
    -- UI-11: the rows are held while crafting, so what this row made since its plan comes off here
    info.done = K.done[row.id] or 0
    n = n - info.done
    if n <= 0 then return info, 'wait', 'Made: the list catches up in a moment' end
    info.single = onePress(info.item) or K.single[info.spell] or false
    if info.rec and info.rec.station and not open and K.far(row) then             -- PROF-33
        return info, 'away', 'Go to ' .. tostring(row.placeName or ('an ' .. tostring(info.rec.station):lower()))
    end
    if open and not K.inWindow(info.spell) then
        return info, 'wait', 'Not in your ' .. tostring(info.prof) .. ' window'
    end
    local live = open and liveReqs(info.spell) or nil
    local tool = K.toolMissing(info, live)
    if tool then return info, 'wait', tostring(tool) .. ' is not in your bags' end
    local fire
    local capital = NS.Pos and NS.Pos.town and select(2, NS.Pos.town()) or false
    for _, q in ipairs(live and live.stations or {}) do
        if q.met == false then
            if K.isFire(q.name) then fire = q.name                                       -- PROF-33a
            else return info, 'wait', 'Make it at the ' .. q.name:lower() end              -- PROF-33
        elseif q.met == true and K.isFire(q.name) and capital and NS.Readers and NS.Readers.place then
            pcall(NS.Readers.place, 'fire')            -- PROF-33b: a city's fire stays put: remembered here
        end
    end
    -- PROF-33b: no campfire in a capital (11-16: "you can't place a campfire in a city"): to its fire
    if fire and capital then
        return info, 'away', 'Cook it at a fire: go to ' .. tostring(row.placeName or 'your cooking trainer')
    end
    local can = K.craftable(info, open)
    if can <= 0 then return info, 'wait', 'Its reagents are not in your bags' end
    if not K.room(info.item) then return info, 'wait', 'Bags full: make room first' end     -- BAG-30
    info.n = math.min(n, can)
    if fire then
        local bag, slot, key = K.campfireAt()
        if not bag then return info, 'wait', 'Cook it at a fire: no campfire kit in your bags' end
        info.fire = {bag = bag, slot = slot, item = key}
        return info, 'fire'
    end
    if open then return info, 'make' end
    -- a window just shown is named by its read a beat later: a cast now could shut it again
    local p = Prof()
    if p and p.isUp() and p.current() == nil then return info, 'wait', K.READING end
    return info, 'open'
end
K.READING = 'Reading the window...'
K.BY_HAND = 'By hand: cast '                -- PROF-01i: an enchant's row once its window is open

---------------------------------------------------------------------------------------------------
-- The craft trace (11-19, Ashgrove: "the window opens ... but when you do the enchant it closes the window again"): each
-- big-button click (whether it carried a cast), each craft press (what the addon saw), the window's events, the game
-- calls that open, close or craft, and each hide of the window with the code that hid it, for Send debug.
K.TRACE = 80
K.trace = {}
local function caller()
    local ds = rawget(_G, 'debugstack')
    if type(ds) ~= 'function' then return '?' end
    local ok, s = pcall(ds, 3, 8, 0)
    if not ok or type(s) ~= 'string' then return '?' end
    for addon, file in s:gmatch('AddOns[/\\]([^/\\]+)[/\\]([^:%]"]+)') do
        if not (addon == 'ArthasForever2' and file:find('ExecCraft', 1, true)) then return addon .. '/' .. file end
    end
    return 'the game'
end
K.caller = caller
function K.note(ev, detail)
    local t, at = K.trace, now()
    detail = detail ~= nil and tostring(detail) or nil
    local last = t[#t]
    if last and last.ev == ev and last.d == detail and at - last.last < 2 then
        last.n, last.last = last.n + 1, at
        return
    end
    t[#t + 1] = {at = at, last = at, ev = ev, d = detail, n = 1}
    while #t > K.TRACE do table.remove(t, 1) end
end
function K.traceDebug()
    local out, at = {}, now()
    for i, e in ipairs(K.trace) do
        out[i] = {ago = math.floor((at - e.at) * 10 + 0.5) / 10, ev = e.ev, d = e.d, n = e.n,
            span = math.floor((e.last - e.at) * 10 + 0.5) / 10}
    end
    return out
end
-- What the windows look like now, in a few words.
function K.windows()
    local function st(name)
        local f = rawget(_G, name)
        if type(f) ~= 'table' then return name .. ' none' end
        local ok, shown = pcall(f.IsShown, f)
        return name .. (ok and (shown and ' shown' or ' hidden') or ' ?')
    end
    local p = Prof()
    return st('TradeSkillFrame') .. ', ' .. st('ProfessionsFrame') .. ', up ' .. tostring(p and p.up) .. ', named '
        .. tostring(p and p.profession)
end
for _, ev in ipairs({'TRADE_SKILL_SHOW', 'TRADE_SKILL_CLOSE', 'TRADE_SKILL_LIST_UPDATE', 'TRADE_SKILL_CRAFT_BEGIN',
    'ADDON_ACTION_BLOCKED', 'ADDON_ACTION_FORBIDDEN'}) do
    A.on(ev, function(_, a, b) K.note(ev, (a ~= nil or b ~= nil) and (tostring(a) .. ' ' .. tostring(b)) or nil) end)
end
for _, ev in ipairs({'UNIT_SPELLCAST_START', 'UNIT_SPELLCAST_STOP', 'UNIT_SPELLCAST_SUCCEEDED', 'UNIT_SPELLCAST_FAILED',
    'UNIT_SPELLCAST_INTERRUPTED'}) do
    A.on(ev, function(_, unit, _, spell) if unit == 'player' then K.note(ev, spell) end end)
end
A.on('UI_ERROR_MESSAGE', function(_, a, b) K.note('UI_ERROR_MESSAGE', tostring(b or a)) end)
local hooked = {}
local function hookFrame(name)
    local f = rawget(_G, name)
    if hooked[name] or type(f) ~= 'table' or type(f.HookScript) ~= 'function' then return end
    hooked[name] = true
    pcall(f.HookScript, f, 'OnHide', function() pcall(K.note, name .. ' hidden', 'by ' .. caller()) end)
    pcall(f.HookScript, f, 'OnShow', function() pcall(K.note, name .. ' shown', nil) end)
end
local function hookCalls()
    if type(hooksecurefunc) ~= 'function' then return end
    local ts = rawget(_G, 'C_TradeSkillUI')
    for _, fn in ipairs({'CraftRecipe', 'OpenRecipe', 'OpenTradeSkill', 'CloseTradeSkill'}) do
        if type(ts) == 'table' and type(ts[fn]) == 'function' and not hooked['ts.' .. fn] then
            hooked['ts.' .. fn] = true
            pcall(hooksecurefunc, ts, fn, function(x, y) pcall(K.note, fn, tostring(x) .. ' ' .. tostring(y) .. ' by ' .. caller()) end)
        end
    end
    for _, fn in ipairs({'CastSpellByName', 'CloseTradeSkill', 'HideUIPanel'}) do
        if type(rawget(_G, fn)) == 'function' and not hooked[fn] then
            hooked[fn] = true
            pcall(hooksecurefunc, fn, function(x) pcall(K.note, fn, tostring(type(x) == 'table' and (x.GetName and x:GetName()) or x) .. ' by ' .. caller()) end)
        end
    end
end
A.on('PLAYER_LOGIN', function() pcall(hookCalls); hookFrame('TradeSkillFrame'); hookFrame('ProfessionsFrame') end)
A.on('ADDON_LOADED', function() hookFrame('TradeSkillFrame'); hookFrame('ProfessionsFrame') end)
A.on('TRADE_SKILL_SHOW', function() hookFrame('TradeSkillFrame'); hookFrame('ProfessionsFrame') end)


---------------------------------------------------------------------------------------------------
-- The craft: one CraftRecipe for all that is left (one cast for a recipe that will not repeat), then its
-- results counted from the game's events until done, a stop, or 15 s of nothing.

function K.busy()
    local b = NS.Exec.busy
    return (b ~= nil and b.def.name == 'craft') or false
end
-- UI-11, Q-EVT-07: crafting now, or within 6 s of a craft beginning or ending with a window open.
function K.holding()
    if K.busy() then return true end
    local p = Prof()
    return (p ~= nil and p.isUp() and now() - (K.lastCraft or 0) < K.QUIET) or false
end

-- UI-11: the row's count ticks down in place; one redraw a result (Q-EVT-07).
function K.tick(s)
    local e = NS.errands
    local left = math.max(0, (s.total or s.asked or 0) - (s.made or 0))
    for _, r in ipairs(e and e.rows or {}) do
        if r.id == s.rowId and r.kind == 'craft' then r.title = 'Make ' .. left .. ' ' .. tostring(s.product) end
    end
    if NS.Companion and type(NS.Companion.refresh) == 'function' then pcall(NS.Companion.refresh) end
end
local function made(s, t)
    s.made = (s.made or 0) + 1
    K.done[s.rowId] = (K.done[s.rowId] or 0) + 1
    s.idleAt, K.lastCraft = t, t
    s.lookedAt = nil                     -- a skill point may have turned it grey: look now (Q-CRAFT-04)
    K.tick(s)
end

-- Q-SEC-06: a chain gone grey is asked to stop once; a game that keeps stopping to a press is told so.
function K.stop()
    local seen = NS.store and NS.store.db.observed['Q-SEC-06']
    local f = C_TradeSkillUI and C_TradeSkillUI.StopRecipeRepeat
    if seen or type(f) ~= 'function' then tell('Stop crafting: press Esc or move.'); return end
    K.stopAskedAt = now()
    pcall(f)
end
local function refused(_, addon)
    if addon == ADDON and K.stopAskedAt and now() - K.stopAskedAt <= K.STOP_REFUSED then
        K.stopAskedAt = nil
        if NS.store then NS.store:observe('Q-SEC-06', 'refused') end
        G.say('Stop crafting: press Esc or move.')
    end
end
A.on('ADDON_ACTION_BLOCKED', refused)
A.on('ADDON_ACTION_FORBIDDEN', refused)

-- The checks right before the craft: its window, the recipe on it, still worth it for skill.
function K.check(s)
    if not K.openOn(s.prof) or not K.inWindow(s.spell) then return false, 'Its window is not open' end
    if s.skillOnly then
        local colour = K.colour(s.spell)
        if colour == 'grey' then return false, 'No skill from it now: the plan moves on' end
        if K.wentGreen(s.planned, colour) then return false, K.GREEN_WAIT end    -- PROF-14a
    end
    return true
end

A.define{name = 'craft', press = true, retries = 0, timeout = 3600, poll = 'TRADE_SKILL_LIST_UPDATE',
    events = {'TRADE_SKILL_LIST_UPDATE', 'TRADE_SKILL_CRAFT_BEGIN', 'UNIT_SPELLCAST_START', 'UNIT_SPELLCAST_SUCCEEDED',
        'UNIT_SPELLCAST_FAILED', 'UNIT_SPELLCAST_INTERRUPTED', 'TRADE_SKILL_ITEM_CRAFTED_RESULT', 'UI_ERROR_MESSAGE'},
    check = function(s) return K.check(s) end,
    act = function(s)
        s.at, s.made, s.began, s.idleAt, s.refused = now(), 0, false, nil, nil
        s.asked = s.single and 1 or s.n
        if not K.pressing then s.refused = 'press again'; return end           -- Q-SEC-05: never from a timer
        K.note('craft press', tostring(s.product) .. ' x' .. tostring(s.asked) .. ' spell ' .. tostring(s.spell) .. '; ' .. K.windows())
        K.select(s.spell, s.name)                                              -- Q-CRAFT-02: before, never after
        local f = C_TradeSkillUI and C_TradeSkillUI.CraftRecipe
        local okC, errC = false, 'no CraftRecipe'
        if type(f) == 'function' then okC, errC = pcall(f, s.spell, s.asked) end
        K.note('craft call', okC and ('ok; ' .. K.windows()) or tostring(errC))
        if not okC then s.refused = 'the game refused'; return end
        K.lastCraft = now()
    end,
    confirm = function(s, event, a1, a2, a3)
        if s.refused then return false, s.refused end
        local t = now()
        if event == 'TRADE_SKILL_CRAFT_BEGIN' or (event == 'UNIT_SPELLCAST_START' and a1 == 'player') then
            s.began, s.idleAt, K.lastCraft = true, t, t
        elseif event == 'TRADE_SKILL_ITEM_CRAFTED_RESULT' then
            -- Q-CRAFT-22: the result's own recipe first; one with no id is the press's
            local id = type(a1) == 'table' and tonumber(a1.recipeID) or nil
            if id == nil or id == s.spell then
                local same = not K.sawResult and s.viaCast and t - s.viaCast < K.SAME_CRAFT
                K.sawResult = true
                if not same then made(s, t) end
            end
        elseif event == 'UNIT_SPELLCAST_SUCCEEDED' then
            -- Q-SPELL-14: (unit, castGUID, spellID); counted only until the craft results are seen to come
            if a1 == 'player' and tonumber(a3) == s.spell and not K.sawResult then s.viaCast = t; made(s, t) end
        elseif event == 'UNIT_SPELLCAST_INTERRUPTED' or event == 'UNIT_SPELLCAST_FAILED' then
            if a1 == 'player' and (a3 == nil or tonumber(a3) == s.spell) then s.stopped = true; return true end
        elseif event == 'UI_ERROR_MESSAGE' and not s.began and s.made == 0 then
            local text = a2 or a1                                              -- Q-EVT-14: (type, text)
            if type(text) == 'string' and text ~= '' then return false, text end
        end
        if s.made >= s.asked then return true end
        if not s.began and s.made == 0 and t - s.at >= K.BEGIN then
            -- Q-CRAFT-12: several asked and no cast began: this recipe goes one a press, for the session
            if s.asked > 1 then K.single[s.spell] = true; s.onePress = true; return true end
            if t - s.at >= K.BEGIN * 2 then return false, 'nothing happened' end
        end
        if (s.began or s.made > 0) and t - (s.idleAt or s.at) >= K.IDLE then s.stopped = true; return true end
        -- PROF-31, Q-CRAFT-04: the colour during the chain; grey ends a chain made for skill, and green
        -- one picked orange or yellow (PROF-14a)
        if s.skillOnly and (s.lookedAt == nil or t - s.lookedAt >= K.GREY_LOOK) then
            s.lookedAt = t
            local colour = K.colour(s.spell)
            if colour == 'grey' then s.grey = true; K.stop(); return true end
            if K.wentGreen(s.planned, colour) then s.green = true; K.stop(); return true end
        end
    end,
    after = function(s, result)
        K.lastCraft = now()
        K.tick(s)
        if result == 'done' then
            if s.onePress then
                tellOnce('one:' .. s.spell, tostring(s.product) .. ': the window makes one a press; press again for each.')
            elseif s.grey then
                tellOnce('grey:' .. s.spell, tostring(s.name) .. ' gives no more skill: the plan moves on.')
            elseif s.green then
                tellOnce('green:' .. s.spell, string.format('%s turned green after %d: stopped; the plan picks an orange or yellow one (green only if none gives the point).',
                    tostring(s.name), s.made or 0))
            elseif s.stopped and s.made < s.asked then
                tell(string.format('Stopped making %s: %d of %d made. Press again for the rest.', tostring(s.product), s.made, s.asked))
            end
        end
        local p = Prof()
        if p and p.readSoon then p.readSoon(s.grey or s.green or false) end   -- the colours after the skill-ups
    end,
    say = function(s, why) return 'Could not make ' .. tostring(s.product) .. ' (' .. tostring(why) .. ').' end,
}

-- A craft from the game's own button with a window open holds the rows too (Q-CRAFT-22, Q-EVT-07).
local function craftSeen()
    local p = Prof()
    if p and p.isUp() then K.lastCraft = now() end
end
A.on('UNIT_SPELLCAST_START', function(_, unit) if unit == 'player' then craftSeen() end end)
A.on('TRADE_SKILL_CRAFT_BEGIN', craftSeen)
A.on('TRADE_SKILL_ITEM_CRAFTED_RESULT', craftSeen)

local function words(info, what, why)
    local name = tostring(info.name)
    if what == 'make' then
        if info.single and info.n > 1 then return 'Make 1 of ' .. info.n .. ' ' .. name end
        return 'Make ' .. info.n .. ' ' .. name
    elseif what == 'open' then
        if info.byHand then return 'Open ' .. tostring(info.prof) .. ': ' .. name .. ' (cast by hand)' end   -- PROF-01i
        return 'Open ' .. tostring(info.prof) .. ': make ' .. name
    elseif what == 'fire' then
        return 'Place a campfire to make ' .. name                             -- PROF-33a
    end
    return why
end

A.kind('craft', {defs = {'craft'},
    label = function(row)
        local info, what, why = K.state(row)
        if why == K.READING then return why, 'busy' end                        -- PROF-35b: the button stays on it
        if what == 'wait' then return why, 'grey' end
        -- PROF-33b, PROF-33c, UI-08b (11-21, his partner in Stormwind: "Make 10 Boiled Clams" was stop 1 at the cooking trainer's fire,
        -- 348 yd away, and the button held a greyed "Fishing to 150 for the tournament": "when am i going to craft and use
        -- this stuff in my bags?"): away from its fire or anvil, the press is the trip there ("Go to X")
        if what == 'away' then return why, 'ready' end
        return words(info, what), 'ready'
    end,
    -- PROF-35: the window shut, the button opens it (the Poisons window only so, Q-SEC-18)
    secure = function(row)
        local info, what = K.state(row)
        if what == 'open' then
            local spell = K.openSpell(info.prof)
            if spell then return {type = 'spell', spell = spell} end
        elseif what == 'fire' then                                             -- PROF-33a, Q-SEC-12
            return {type = 'item', item = info.fire.bag .. ' ' .. info.fire.slot}
        end
    end,
    press = function(row, secured)
        if NS.Exec.busy then return 'busy', 'Wait for the last action to finish' end
        local info, what, why = K.state(row)
        if why == K.READING then return 'busy', why end
        if what == 'wait' then
            if info.byHand and K.openOn(info.prof) then pcall(K.select, info.spell, info.name) end   -- PROF-01i
            return 'skip', why
        end
        if what == 'away' then return 'away', why end                         -- PROF-33b: routed there (ROUTE-02)
        if what == 'fire' then
            if secured then return 'secure', 'Placing a campfire: press again to cook once it burns' end
            return 'secure', 'Press the big button: the game wants your own press for this one'
        end
        local name = info.rec and info.rec.name or info.name
        if what == 'open' then
            K.pending = {spell = info.spell, name = name, prof = info.prof, at = now()}
            local opening = 'Opening your ' .. tostring(info.prof) .. ' window: press again to make it'
            if info.byHand then opening = 'Opening your ' .. tostring(info.prof) .. ' window at it: cast it by hand onto your own gear' end
            if secured then return 'secure', opening end
            -- PROF-35a: a click that cannot cast tries the skill line; the big button casts it open
            local castable = K.openSpell(info.prof)
            if castable and info.prof == 'Poisons' then                         -- Q-SEC-18: his click only
                return 'secure', 'Press the big button: the game wants your own press for this one'
            end
            if K.openWindow(info.prof) then
                return 'shown', castable and (opening .. ' (if it did not open, press the big button)') or opening
            end
            if castable then return 'secure', 'Press the big button: the game wants your own press for this one' end
            return 'skip', 'Open your ' .. tostring(info.prof) .. ' window, then press again'
        end
        local step = {spell = info.spell, item = info.item, name = name, product = info.name, prof = info.prof,
            n = info.n, single = info.single, skillOnly = info.other == 0, planned = info.planned, rowId = row.id,
            total = math.max(0, info.other + info.skill - info.done)}
        local ok, no = K.check(step)
        if not ok then return 'skip', no end
        K.pressing = true                                                      -- Q-SEC-05: inside his press
        local okStart, res = pcall(A.start, {kind = 'craft', jobs = {{name = 'craft', step = step}},
            label = function() return 'Making ' .. (step.made or 0) .. ' of ' .. (step.asked or step.n) .. ' ' .. tostring(info.name) end})
        K.pressing = false
        if not okStart then error(res) end
        return res, words(info, 'make')
    end,
})

---------------------------------------------------------------------------------------------------
-- PROF-28: a recipe in the bags, learned by his press on the secure button (Q-SEC-12: a use from addon
-- code is forbidden). The press aims at the stack where it is now (Q-SEC-16).
local function learnAt(row)
    for _, s in ipairs(row and row.steps or {}) do
        local _, place, bag, slot = A.parse(s.stack)
        if place == 'bags' then
            local it = A.slot(bag, slot)
            if it and it.key == tostring(s.item) and not it.locked then return s, bag, slot end
        end
    end
    for _, s in ipairs(row and row.steps or {}) do
        local key = s.item and tostring(s.item)
        if key then
            for _, bag in ipairs(A.bags()) do
                for slot = 1, A.size(bag) do
                    local it = A.slot(bag, slot)
                    if it and it.key == key and not it.locked then return s, bag, slot end
                end
            end
        end
    end
end
K.learnAt = learnAt
-- The recipe item a learn press used a moment ago (Professions.lua records what taught a recipe).
function K.taught()
    local l = K.learning
    if l and now() - l.at <= K.TAUGHT then return l.item end
end

A.kind('learn', {
    label = function(row)
        if learnAt(row) then return row.title, 'ready' end
        return 'The recipe is not in your bags', 'grey'
    end,
    secure = function(row)
        local _, bag, slot = learnAt(row)
        if bag then return {type = 'item', item = bag .. ' ' .. slot} end
    end,
    press = function(row, secured)
        local s = learnAt(row)
        if not s then return 'skip', 'The recipe is not in your bags' end
        if not secured then return 'secure', 'Press the big button: the game wants your own press to learn it' end
        K.learning = {item = tostring(s.item), at = now()}
        return 'secure', 'Learning ' .. tostring(s.name or A.name(s.item))
    end,
})

---------------------------------------------------------------------------------------------------
-- PROF-37: "Open your X window": the secure cast of its spell, else the client's own call (Q-CRAFT-15).
local function windowOf(row)
    for _, s in ipairs(row and row.steps or {}) do
        if s.profession then return s.profession, s.skillLine end
    end
end
A.kind('open-window', {
    label = function(row)
        local prof = windowOf(row)
        if prof and Prof() and Prof().isUp() and Prof().current() == nil then return 'Reading the window...', 'busy' end
        return row.title, 'ready'
    end,
    secure = function(row)
        local prof = windowOf(row)
        if prof and not K.openOn(prof) then
            local spell = K.openSpell(prof)
            if spell then return {type = 'spell', spell = spell} end
        end
    end,
    press = function(row, secured)
        local prof, line = windowOf(row)
        if not prof then return 'nothing' end
        if K.openOn(prof) then return 'nothing', 'Reading your ' .. prof .. ' window' end
        if secured then return 'secure', 'Opening your ' .. prof .. ' window' end
        if K.openSpell(prof) then return 'secure', 'Press the big button: the game wants your own press for this one' end
        if K.openWindow(prof, line) then return 'shown', 'Opening your ' .. prof .. ' window' end
        return 'skip', 'Open your ' .. prof .. ' window from your spellbook'
    end,
})

---------------------------------------------------------------------------------------------------
-- A new plan's rows count what was made: the held counts start again.
if NS.Sched and type(NS.Sched.onPlan) == 'function' then NS.Sched.onPlan(function() K.done = {} end) end

-- CAMP-05: the camp refills under way, kept after each plan so a refill once begun runs to five
-- (Rules/Camp.lua C.fillState). Only once the windows are read (before that nothing is made).
function K.keepFill()
    local Cp, FG = NS.Camp, NS.Farming
    if not (Cp and Cp.fillState and FG and FG.ctx and NS.store) then return end
    local ctx = FG.ctx()
    if not Cp.wanted(ctx, ctx.char) then return end
    local new = Cp.fillState(ctx)
    local cur = NS.store:get('campFill', ctx.char)
    if cur == nil or not U.deepEqual(cur, new) then NS.store:set('campFill', ctx.char, new) end
end
if NS.Sched and type(NS.Sched.onPlan) == 'function' then NS.Sched.onPlan(function() pcall(K.keepFill) end) end

-- UI-11, Q-EVT-07: no new plan, so no reshuffled rows, while a craft run casts and for 6 s after.
-- Sched has no hold of its own yet (asked for in the step D report); until then its frame step is
-- wrapped here, and a Sched.hold, once it exists, is used instead.
if NS.Sched then
    if type(NS.Sched.hold) == 'function' then
        NS.Sched.hold(K.holding)
    elseif type(NS.Sched.step) == 'function' then
        local step = NS.Sched.step
        NS.Sched.step = function(...)
            if K.holding() then return end
            return step(...)
        end
    end
end
