-- Companion: the daily surface (UI-01). A small movable tracker in the quest tracker's look (UI-16): a
-- header from the errands ("Stormwind City · 7 left · Caught up"), its own arrow (UI-22), about ten
-- rows of a few words then a scroll (round 7, item 3; UI-18), the big secure button with a key binding,
-- "Ready to leave" (CITY-03) and a status line. It only shows NS.errands: rows come and go with the
-- errands, never with a click (UI-06); a click picks a row and the button does the picked row (UI-07).
local _, NS = ...
local G, U = NS.Game, NS.U
local C = {}
NS.Companion = C

NS.UI = NS.UI or {}
local UI = NS.UI
UI.commands = UI.commands or {}

C.ROWS = 10                 -- about ten rows showing, then scroll (round 7, item 3; UI-16's five was earlier)
C.WIDTH = 320
C.HEAD_H, C.ROW_H, C.MORE_H, C.BUTTON_H, C.FOOT_H, C.STATUS_H = 20, 18, 16, 28, 16, 16
C.ARROW_H = 40
-- QUEST-18b (11-24, the One Panel samples: "2. looks fantastic"): the panel's look. A dark glass ground always, a thin
-- edge; the XP line under the header; the NOW card (the arrow, the current quest's objectives, its story, the button);
-- "NEXT" over the rows, a quest row with a thin progress bar.
C.XP_H, C.NOW_H, C.OBJ_H, C.STORY_H, C.NEXT_H = 18, 16, 16, 24, 16
C.OBJ_TEXT_H, C.OBJ_BAR_H = 13, 9   -- QUEST-18c: an objective's line of words (two at most), then its bar
C.OBJ_MAX = 5
C.GLASS = {0.055, 0.067, 0.086, 0.86}
C.EDGE = {1, 1, 1, 0.08}
C.CARD = {0.95, 0.76, 0.31}
C.DONE = {0.36, 0.81, 0.54}
C.BAR_X = 160               -- where an objective's bar starts in the card
C.FARM_H = 46               -- FARM-28: the farm panel's three lines
C.FARM_EVERY = 1            -- seconds between redraws of the farm panel (its minutes and money move slowly)
C.HERE_YARDS = 6            -- "here" in the right column (UI-21) and the arrow (UI-24)
C.STATUS_SECONDS = 60       -- old status lines clear a minute after (UI-13, ours)
C.TICK = 0.5                -- seconds between looks at what moved (the right column, show/hide)
C.REENTER_SECONDS = 120     -- the same town again this soon is not "entering" (CITY-18, ours)
C.DEFAULT_POS = {'RIGHT', 'RIGHT', -330, 120}
C.FRAME = 'ArthasForever2Companion'
C.BUTTON = 'ArthasForever2Button'
C.QUICK_BUTTON = 'ArthasForever2Quick'                -- UI-61
C.QUICK_H = 22

-- The key binding (Q-SEC-19, Q-UI-09): Bindings.xml clicks the named secure button; the labels are set here.
BINDING_HEADER_ARTHASFOREVER2 = 'Arthas Forever 2'
_G['BINDING_NAME_CLICK ' .. C.BUTTON .. ':LeftButton'] = 'Do the picked to-do'
BINDING_NAME_ARTHASFOREVER2_NEXT = 'Pick the next to-do'
BINDING_NAME_ARTHASFOREVER2_PREVIOUS = 'Pick the previous to-do'

local GOLD, WHITE, SOFT, GREY = {1, 0.82, 0}, {1, 1, 1}, {0.80, 0.83, 0.88}, {0.50, 0.50, 0.50}
local ACCENT, MUTED, INK = {0.36, 0.70, 1.0}, {0.13, 0.145, 0.175}, {0.05, 0.06, 0.08}
local RED, FLASH = {1, 0.20, 0.15}, {1, 0.45, 0.08}
-- Q-UI-01: a check mark draws as a box in this client's fonts; the ready-check texture stands in for it.
C.CHECK = '|TInterface\\RaidFrame\\ReadyCheck-Ready:0|t'

-- Everything the companion remembers lives here, never on a frame (Q-UI-03).
local S = {errands = nil, pick = nil, aim = nil, offset = 0, counter = nil, counterNpc = nil, moving = false,
    status = nil, statusAt = 0, town = nil, townLeft = 0, leftAt = nil, leftTown = nil, downAt = nil,
    secureKeys = {}, layoutPending = false, openedWindow = false, shape = nil}
C.state = S
-- UI-47 (11-23, the whole-process review): the row he picked and the one he aimed the arrow at are kept over a /reload
-- (a row gone since is dropped as before, UI-07)
NS.keepers = NS.keepers or {}
NS.keepers[#NS.keepers + 1] = {key = 'companion',
    save = function() return {pick = S.pick, aim = S.aim, lock = S.lock} end,
    load = function(t) S.pick = S.pick or t.pick; S.aim = S.aim or t.aim; S.lock = S.lock or t.lock end}
local W = {rows = {}}       -- the widgets
C.widgets = W

local function inCombat() return G.inCombat() end
local function now() return G.clock() end

local function words(parent, size, color)
    local fs = parent:CreateFontString(nil, 'OVERLAY')
    fs:SetFont(STANDARD_TEXT_FONT or 'Fonts\\FRIZQT__.TTF', size, '')
    fs:SetShadowOffset(1, -1)
    fs:SetShadowColor(0, 0, 0, 1)
    fs:SetTextColor(color[1], color[2], color[3], 1)
    fs:SetJustifyH('LEFT')
    fs:SetWordWrap(false)
    return fs
end
local function tint(fs, c) fs:SetTextColor(c[1], c[2], c[3], 1) end

---------------------------------------------------------------------------------------------------
-- Its own settings, kept for all characters (UI-19): settings['account'].companion =
-- {pos = {point, relPoint, x, y}, locked, folded, off}.

local function own()
    local s = UI.settings and UI.settings('account') or {}
    return s.companion or {}
end
local function setOwn(field, value)
    if not NS.store then return end
    local acct = U.copy(NS.store:get('settings', 'account') or {})
    acct.companion = acct.companion or {}
    acct.companion[field] = value
    NS.store:set('settings', 'account', acct)
end
C.own = own

---------------------------------------------------------------------------------------------------
-- The rows and the pick.

-- UI-61: the list is the errands but the quick ones (S.quickRows: the quick button's), split again as the list changes
local function split()
    local list = S.errands and S.errands.rows
    if not list then S.listRows, S.quickRows, S.splitFor = nil, {}, nil; return end
    if S.splitFor ~= list or S.splitN ~= #list then
        S.splitFor, S.splitN = list, #list
        S.listRows, S.quickRows = C.splitQuick(list)
    end
end
local function rows() split(); return S.listRows or {} end

local function rowById(id)
    if not id then return nil end
    for _, r in ipairs(rows()) do if r.id == id then return r end end
    for _, r in ipairs(S.quickRows or {}) do if r.id == id then return r end end
end
C.rowById = rowById

-- The stop kind of a row ('vendor', 'bank', 'mailbox', 'house', 'trainer', 'here'...).
local function stopKind(r)
    return tostring(r.stop or ''):match('^(%a+)')
end
local function stopNpc(r)
    return tonumber(tostring(r.stop or ''):match('^%a+:(%d+)'))         -- "vendor:1234", "vendor:1234#now"
end

-- A row of the counter that is open (UI-20): junk sells at any vendor; a buy or a lesson only at its
-- own vendor or trainer.
local function counterRow(r)
    if r.grey or not S.counter then return false end
    if stopKind(r) ~= S.counter then return false end
    if r.kind ~= 'vendor-sell' and S.counterNpc and stopNpc(r) and stopNpc(r) ~= S.counterNpc then return false end
    return true
end

-- The first doable row that passes a test: a catch-up row before a getting-ahead one (CITY-02: the
-- catch-up steps first, then "Caught up", then getting ahead for as long as he likes).
local function anyRow() return true end
-- UI-08: a row whose own press can do nothing now (its label greyed: a craft whose reagents are not in
-- the bags yet, "Log into X") is passed over while another row can be done (11-16: "Make 1 Cooked Crab
-- Claw" held the button with "Its reagents are not in your bags" over a vendor's buy). Its kind's own
-- label is asked, not the house's or a running action's, read at most twice a second.
C.GREY_LOOK = 0.5
local greyMemo = {at = nil, rows = nil, by = {}}
local function labelGrey(r)
    if r.kind == 'house-sell' or r.kind == 'house-buy' then return false end
    local t = G.clock()
    if greyMemo.rows ~= rows() or not greyMemo.at or t - greyMemo.at > C.GREY_LOOK then
        greyMemo.at, greyMemo.rows, greyMemo.by = t, rows(), {}
    end
    local v = greyMemo.by[r.id]
    if v == nil then
        local h = NS.Act and NS.Act.kinds and NS.Act.kinds[r.kind]
        v = false
        if h and h.label then
            local ok, _, state = pcall(h.label, r)
            v = ok and state == 'grey' or false
        end
        greyMemo.by[r.id] = v
    end
    return v
end
C.labelGrey = labelGrey

-- UI-40 "Go now" (the player, 11-16: "maybe i got invited to a dungeon and i need to go NOW but i don't want to
-- go unprepared"): only what a fight needs stays doable, nearest first: an urgent row, a repair, and the
-- buys, bank takes and mail that bring fighting supplies (food, drink, potions, ammo, poisons, reagents)
-- or the kit that is never left behind. Everything else stays on the list, greyed "after Go now"
-- (rows never vanish); training too (it takes time). It ends on leaving town, or with "Full list".
C.GO_KINDS = {['vendor-buy'] = true, ['house-buy'] = true, ['bank-take'] = true, ['mail-collect'] = true,
    repair = true, remind = true, ['ammo-slot'] = true}
function C.essential(r)
    if r.urgent or r.kind == 'repair' then return true end
    if r.kind == 'bank-put' and C.dungeonPrep() then return true end       -- DUNGEON-01: the room is the point
    -- UI-40a (11-20: "Go now includes vendoring junk so you have bag space, include it")
    if r.kind == 'vendor-sell' then return true end
    if not C.GO_KINDS[r.kind] then return false end
    for _, s in ipairs(r.steps or {}) do
        local rule = tostring(s.rule or '')
        -- camp items and crafting materials wait: they ride on the fight tier, they are not the fight
        if (s.tier == 'fight' or s.tier == 'must' or s.tier == 'reagents')                -- MONEY-02g: spell reagents
            and not rule:find('^CAMP%-') and not rule:find('^PROF%-') then return true end
    end
    return false
end
function C.goGrey(r) return S.goNow and not r.grey and not C.essential(r) or false end
local function greyed(r) return r.grey or C.goGrey(r) end
C.greyed = greyed

-- strict: only a row whose press can do something (an open window's or counter's rows give way to the
-- rest of the list then: 11-16, a mail row with every stack kept back held the button at the mailbox).
local function firstRow(test, strict)
    for _, r in ipairs(rows()) do if not greyed(r) and not r.ahead and test(r) and not labelGrey(r) then return r end end
    for _, r in ipairs(rows()) do if not greyed(r) and test(r) and not labelGrey(r) then return r end end
    if strict then return nil end
    for _, r in ipairs(rows()) do if not greyed(r) and not r.ahead and test(r) then return r end end
    for _, r in ipairs(rows()) do if not greyed(r) and test(r) then return r end end
    return nil
end

-- MAIL-20a: a row he took out this visit, in a word ("kept back"), from its kind; nil when it is not.
function C.skippedText(r)
    local h = NS.Act and NS.Act.kinds and NS.Act.kinds[r.kind]
    if not (h and h.skipped) then return nil end
    local ok, text = pcall(h.skipped, r)
    return ok and text or nil
end

-- With a profession window open, its crafts lead (PROF-36).
local function windowRow(r)
    local P = NS.Professions
    local cur = P and P.current and P.current()
    if r.grey or r.kind ~= 'craft' then return false end
    if not cur then return (P and P.isUp and P.isUp()) and true or false end      -- PROF-35b: being read
    return NS.Craft and NS.Craft.professionOf and NS.Craft.professionOf(r) == cur or false
end

-- FARM-28 (11-17, his "1 through 6": "the big button comes back to the farm after a box ... and stays the farm after
-- a /reload"): while a farm session runs, a quick job where he stands (a box to pick or open, a piece to put on,
-- loot room) takes the button from the farm row, and the farm row has it back once that job is done.
-- An urgent row (FIELD-05 poison, pulsing orange; FIGHT-18a ammo at one stack, red) takes it too (11-18: "i'm farming but
-- its not popping up to put poisons on").
C.FARM_JOBS = {pick = true, open = true, equip = true, destroy = true, poison = true, comprehend = true,   -- BAG-37
    conjure = true, finder = true}                                                                        -- FIGHT-07b, FARM-44
local function farming() local FG = NS.Farming; return FG ~= nil and FG.session ~= nil and FG.session() ~= nil end
C.farming = farming

-- FARM-04a: whether there is any farming to stop: a session, a farm pick, or its circuit (ROUTE-09).
function C.farmingAny()
    local FG = NS.Farming
    if farming() then return true end
    if FG and FG.picked and FG.picked() then return true end
    return NS.Route ~= nil and NS.Route.state ~= nil and NS.Route.state.walk ~= nil
end

-- FARM-04a: one press ends it all: the session (its summary said), the pick, the circuit and its waypoint (the guide's
-- given back), any trip of ours to it, and the arrow's pin.
function C.stopFarming()
    local FG = NS.Farming
    local pick = FG and FG.picked and FG.picked()
    local had = false
    if farming() then FG.stop('stopped'); had = true end
    if pick and FG.unpick then FG.unpick(); had = true end
    local R = NS.Route
    if R then
        if R.state and R.state.walk then R.endWalk(); had = true end
        if R.leading and R.leading() then R.cancel(); had = true end
        if R.clearCircuitPin and R.clearCircuitPin() then had = true end
    end
    local A = NS.Arrow
    if A and A.state then
        if A.state.pin then A.state.pin = nil; A.state.dirty = true; had = true end
        if A.state.wp and A.pinIsOurs and A.pinIsOurs() then A.clearPin() end
    end
    C.say(had and ('Stopped farming' .. (pick and pick.label and (': ' .. tostring(pick.label)) or '') .. '.') or 'Nothing to stop: you are not farming.')
    C.refresh()
end

-- The big button's row: the picked one, else the open counter's, else the first; never a greyed one (UI-08).
function C.buttonRow()
    -- ROUTE-05a: Shortest Path's quickest step is the Hearthstone: the button uses it
    local hearth = NS.Route and NS.Route.hearthRow and NS.Route.hearthRow()
    if hearth and not inCombat() then return hearth end
    -- ROUTE-05d: its quickest step is one of his teleports: the button casts it
    local tele = NS.Route and NS.Route.teleportRow and NS.Route.teleportRow()
    if tele and not inCombat() then return tele end
    local p = rowById(S.pick)
    if farming() and (not p or p.grey or p.kind == 'farm-spot') then
        local job = firstRow(function(r) return C.FARM_JOBS[r.kind] or r.urgent or false end, true)
        if job then return job end
        if not (p and not p.grey) then
            local farm = firstRow(function(r) return r.kind == 'farm-spot' end, true)
            if farm then return farm end
        end
    end
    -- QUEST-25 ("must immediately be turned in when objectives complete"): a timed quest done: its turn-in has the button
    local due = firstRow(function(r) return r.timerEnds ~= nil and r.kind == 'quest-turnin' end, true)
    if due then return due end
    if p and not p.grey then return p end
    do
        local r = firstRow(windowRow, true)
        if r then return r end
    end
    if S.counter then
        local r = firstRow(counterRow, true)
        if r then return r end
    end
    return firstRow(anyRow)
end

-- The arrow's row: a greyed row clicked (CITY-19: a click still points the arrow), else the button's.
-- UI-25b (11-24: "Constantly stuck pointing to the bank with nothing left todo": a greyed bank row clicked, its aim and
-- waypoint kept over a /reload, UI-47, with nothing to end them): as his hand pin (UI-25), a greyed row's aim has done its
-- work once he is there (C.AIM_THERE of its place); the aim and our waypoint on that place end.
C.AIM_THERE = 25            -- yd: at a place in town, its building (ours)
function C.aimDone(row)
    if not (row and row.grey and row.place and NS.Pos and NS.Arrow and NS.Arrow.locate) then return false end
    local d = NS.Pos.distance(NS.Pos.read(), NS.Arrow.locate(row.place))
    return d ~= nil and d <= C.AIM_THERE
end
-- ROUTE-22 (11-25: "if i click on something it cancels everything and then STICKS to what i click ... until what i
-- click on is done or i right click it"): his clicked row, found again when the list is made anew (its id, else its
-- place and kind); nil once it is gone.
function C.lockRow()
    local l = S.lock
    if not l then return nil end
    local r = rowById(l.id)
    if r then return r end
    for _, x in ipairs(rows()) do
        if x.stop and x.stop == l.stop and x.kind == l.kind and not x.grey then return x end   -- other work there: still his
    end
    return nil
end
function C.locked() return S.lock ~= nil end
function C.lock(row)
    if not row then return end
    S.lock = {id = row.id, stop = row.stop, kind = row.kind, title = tostring(row.placeName or row.title), at = now()}
end
function C.unlock(why)
    if not S.lock then return false end
    S.lock, S.pick, S.aim = nil, nil, nil
    if NS.Route and NS.Route.unpicked then pcall(NS.Route.unpicked) end
    if why then C.say(why) end
    return true
end
-- Its row done: gone from the list for C.LOCK_GONE seconds (a list being made anew never ends it).
C.LOCK_GONE = 1.5           -- seconds (ours)
function C.lockCheck()
    local l = S.lock
    if not l then return end
    if C.lockRow() then l.goneAt = nil; return end
    l.goneAt = l.goneAt or now()
    if now() - l.goneAt < C.LOCK_GONE then return end
    C.unlock('Done: ' .. tostring(l.title) .. '. Your list leads again.')
end

function C.arrowRow()
    local locked = C.lockRow()                                                      -- ROUTE-22: his click leads
    if locked then return locked end
    local aimed = rowById(S.aim)
    if aimed and not aimed.place then S.aim, aimed = nil, nil end                   -- UI-25c: an aim on nothing ends
    if aimed and C.aimDone(aimed) then
        S.aim = nil
        local ast = NS.Arrow and NS.Arrow.state
        if ast and ast.wpTag and ast.wpTag == aimed.stop and NS.Arrow.pinIsOurs and NS.Arrow.pinIsOurs() then
            pcall(NS.Arrow.clearPin)
        end
        aimed = nil
    end
    return aimed or C.buttonRow()
end
-- Send debug: what the arrow follows, and why (11-24: the report could not say what held it on the bank).
function C.leadDebug()
    local ast = NS.Arrow and NS.Arrow.state or {}
    local f = S.following
    local why = (f == nil and 'nothing') or (S.aim and f.id == S.aim and 'a row he clicked')
        or (S.pick and f.id == S.pick and 'a row he picked') or 'the button\'s row'
    return {row = f and f.title or nil, id = f and f.id or nil, grey = f and f.grey or nil, why = why, aim = S.aim,
        pick = S.pick, wpTag = ast.wpTag, wpTagDoable = ast.wpTagDoable,
        pinOurs = NS.Arrow and NS.Arrow.pinIsOurs and NS.Arrow.pinIsOurs() or false,
        manual = ast.pin and ast.pin.manual and true or nil}
end

---------------------------------------------------------------------------------------------------
-- The words on the rows.

function C.headerText()
    local e = S.errands
    if not e then return 'Getting your list ready' end
    if S.goNow then                                                      -- UI-40
        local st = C.readyState()
        local dg = C.dungeonPrep()                                          -- DUNGEON-01
        local label = dg and dg.name or 'Getting ready to leave'                                 -- UI-55
        return st.ready and (label .. ' · ready: go ' .. C.CHECK) or (label .. ' · ' .. #st.catchUp .. ' left')
    end
    local h = tostring(e.header or '')
    if e.planHeader then return h end                                  -- JOURNEY-01: "Level 20 -> 21 · step 4 of 31"
    h = h:gsub('\226\156\147', C.CHECK)              -- the check mark (U+2713) as a texture (Q-UI-01)
    if C.leveling() then h = 'Leveling · ' .. h end                    -- PROF-72
    return h
end

-- The right column (UI-21): "N · name", or "here" within 6 yd; a greyed row's short reason.
-- QUEST-25: a timed quest's time left, "12:34 left" (server time), nil with none; "out of time" once it ran out.
function C.timerText(r)
    local ends = r and (r.timerEnds or (r.steps and r.steps[1] and r.steps[1].timerEnds))
    if not ends then return nil end
    local left = math.floor(ends - G.now())
    if left <= 0 then return 'out of time' end
    if left >= 3600 then return string.format('%d:%02d:%02d left', math.floor(left / 3600), math.floor(left % 3600 / 60), left % 60) end
    return string.format('%d:%02d left', math.floor(left / 60), left % 60)
end
function C.rightText(r, here)
    local clock = C.timerText(r)                                           -- QUEST-25: counting down, before the rest
    if clock then
        local rest = C.rightTextPlain(r, here)
        return clock .. ((rest and rest ~= '') and (' · ' .. rest) or '')
    end
    return C.rightTextPlain(r, here)
end
function C.rightTextPlain(r, here)
    if r.grey then return (tostring(r.grey):match('^([^:]+)')) end
    if C.goGrey(r) then return 'next visit' end                            -- UI-40, UI-55: waits while getting ready
    local kept = C.skippedText(r)                                          -- MAIL-20a
    if kept then return kept end
    if r.stop == 'here' then return 'here' end
    if r.place and here and NS.Pos then
        local p = NS.Arrow and NS.Arrow.locate(r.place) or r.place
        local d = NS.Pos.distance(here, p)
        if d and d <= C.HERE_YARDS then return 'here' end
    end
    if r.n and r.placeName then return r.n .. ' · ' .. r.placeName end
    if r.placeName then return r.placeName end
    return ''
end

-- The line under the rows: how many are out of view (UI-18).
function C.moreText(above, below)
    if above > 0 and below > 0 then return above .. ' above, ' .. below .. ' below' end
    if above > 0 then return above .. ' above: scroll up' end
    if below > 0 then return below .. ' more below: scroll' end
    return ''
end

---------------------------------------------------------------------------------------------------
-- "Ready to leave" (CITY-03): the state at any time; the player decides when to leave. The catch-up
-- rows come first, then "Caught up", then the getting-ahead ones for as long as he likes (CITY-02).

function C.readyState()
    local e = S.errands or {rows = {}}
    local st = {catchUp = {}, ahead = 0, elsewhere = 0, field = 0, inTown = e.inTown, town = e.town}
    for _, r in ipairs(e.rows or {}) do
        if r.kind == 'gather' or r.kind == 'farm-spot' or r.stop == 'field' then st.field = st.field + 1   -- CITY-03: done outside
        elseif r.grey then st.elsewhere = st.elsewhere + 1
        elseif C.goGrey(r) then st.later = (st.later or 0) + 1                       -- UI-40: after Go now
        elseif C.skippedText(r) then st.kept = (st.kept or 0) + 1                    -- MAIL-20a: his choice, not a to-do
        elseif r.ahead then st.ahead = st.ahead + 1
        else st.catchUp[#st.catchUp + 1] = r end
    end
    st.ready = #st.catchUp == 0
    return st
end

function C.readyLines()
    local st = C.readyState()
    local out = {}
    if st.ready then
        out[1] = st.field > 0 and 'Done here: leave whenever you like. Nothing to press: just go.' or 'Ready to leave: caught up.'
    else
        out[1] = 'Not yet: ' .. #st.catchUp .. ' before you leave.'
        for i, r in ipairs(st.catchUp) do
            if i > 6 then out[#out + 1] = '  and ' .. (#st.catchUp - 6) .. ' more'; break end
            out[#out + 1] = '  ' .. tostring(r.title)
        end
    end
    if st.ahead > 0 then out[#out + 1] = 'Getting ahead: ' .. st.ahead .. ' more, if you like.' end
    if st.elsewhere > 0 then out[#out + 1] = 'Not here: ' .. st.elsewhere .. ' for another town.' end
    if (st.kept or 0) > 0 then out[#out + 1] = 'Kept back by you this visit: ' .. st.kept .. '.' end
    if (st.later or 0) > 0 then out[#out + 1] = 'Waiting: ' .. st.later .. ', for the next visit (press Get Ready to Leave Town again for the full list).' end
    if st.field > 0 then out[#out + 1] = 'Out in the world: ' .. st.field .. ' to gather or farm, whenever you like.' end
    return out
end

function C.footText()
    local st = C.readyState()
    if S.goNow then                                                      -- UI-40
        local dg = C.dungeonPrep()                                          -- DUNGEON-01: the room he has made
        if dg then
            local free = NS.Errands and NS.Errands.freeSlots and NS.store and NS.Errands.freeSlots(NS.store, G.charKey())
            local room = (type(free) == 'number' and free < math.huge) and (free .. ' free slots') or 'your bags'
            if st.ready then return 'Ready for ' .. dg.name .. ': ' .. room .. ' ' .. C.CHECK end
            return dg.name .. ': ' .. #st.catchUp .. ' before you go, ' .. room .. ' now'
        end
        if st.ready then return 'Ready: go ' .. C.CHECK end
        return 'Getting ready: ' .. #st.catchUp .. ' before you go'
    end
    if st.ready then return st.field > 0 and 'Done here: leave whenever you like' or ('Ready to leave ' .. C.CHECK) end
    return 'Ready to leave? ' .. #st.catchUp .. ' first'
end

-- PROF-72 (11-21: "a button or something that turns on and off all crafting for leveling right now"): leveling mode.
-- PROF-72a (11-23: "i don't want to have to switch it on and off every time i log into each character"): the switch is
-- the character he plays; a click keeps it for that character, and from then on a character never set levels below 25.
function C.leveling()
    local P = NS.Push
    return NS.store and P and P.levelingOf and P.levelingOf(NS.store:view(), G.charKey()) or false
end
function C.toggleLeveling(on)
    if not NS.store then return end
    if on == nil then on = not C.leveling() end
    local me = G.charKey()
    local s = U.copy(NS.store:get('settings', me) or {})
    s.leveling = on and true or false
    NS.store:set('settings', me, s)
    local acct = U.copy(NS.store:get('settings', 'account') or {})
    if not acct.levelingByLevel or acct.leveling ~= nil then
        acct.levelingByLevel, acct.leveling = true, nil                       -- the old account-wide switch goes
        NS.store:set('settings', 'account', acct)
    end
    if W.lvlText then W.lvlText:SetTextColor(unpack(on and GOLD or SOFT)) end
    C.say(on and 'Leveling mode on for this character: its crafting waits; what it gathers goes to the crafts and the push.'
        or 'Leveling mode off for this character: its crafting is back on the list.')
    if C.refresh then pcall(C.refresh) end
end
NS.commands = NS.commands or {}
NS.commands.leveling = function() C.toggleLeveling() end

-- UI-40: "Go now" on, or back to the full list; said in a line.
-- DUNGEON-01 (11-21: "can we add a 'going to dungeon' type button that puts everything or as much as it can in our bank,
-- sends us to the bank and just gets rid of everything it possibly can except for fighting"; "ask which dungeon"): a
-- right-click on "Go now" asks which dungeon; the pick is kept as this character's dungeonPrep (Rules/Dungeon.lua) and Go
-- now goes on, the bank's put-aways part of getting ready. It ends as he leaves town, or with "Full list".
function C.dungeonPrep()
    local p = NS.store and NS.store:get('dungeonPrep', G.charKey())
    return type(p) == 'table' and p.name and p or nil
end
function C.startDungeon(d)
    -- QUEST-10g (11-24): the trip to its entrance, in town or out
    if d and d.name and NS.DungeonRun and NS.DungeonRun.startTrip then NS.DungeonRun.startTrip(d.name) end
    if not (S.errands and S.errands.inTown) then
        C.say(d and d.name and ('Going to ' .. d.name .. ': the To do leads to its entrance (getting ready is for a town with a bank).')
            or 'Getting ready for a dungeon is for a town with a bank.')
        if C.refresh then C.refresh() end
        return
    end
    local name = d and d.name or 'the dungeon'
    local quests = d and NS.Dungeons and NS.Dungeons.questIds and NS.Dungeons.questIds(d.name) or {}
    NS.store:set('dungeonPrep', G.charKey(), {name = name, quests = quests, at = G.now()})
    C.goNow(true)
    C.say('Getting ready for ' .. name .. ': everything but your fight kit goes in the bank, junk is sold.')
end
function C.endDungeon(quiet)
    if not C.dungeonPrep() then return end
    NS.store:forget('dungeonPrep', G.charKey())
    if not quiet then C.say('Dungeon prep over: the full list is back.') end
end
-- CITY-08g (UI-40, DUNGEON-01: "It ends on leaving town"): Go now lives with the town visit: a /reload in the town keeps
-- it, and the visit's end (another town by flight or hearth too) ends it and the dungeon prep with it.
NS.onLoad = NS.onLoad or {}
table.insert(NS.onLoad, function()
    NS.Sched.onVisitBound(function(v)
        if v and v.goNow and not S.goNow then
            S.goNow = true
            if W.goText then W.goText:SetText('Full list') end
        end
    end)
    NS.Sched.onVisitEnd(function(old)
        if S.goNow or (old and old.goNow) or C.dungeonPrep() then
            S.goNow = nil
            if W.goText then W.goText:SetText('Go now') end
            C.endDungeon(true)
        end
    end)
end)
-- DUNGEON-01b (11-25: "why not just put all the dungeons on the list? organiszed by level and then raids are a differnt
-- group?"): Go to a Dungeon opens Find's Dungeons & Raids panel in its picking mode (UI/Find.lua); pressed again, it closes.
function C.dungeonMenu(anchor)
    local FM = NS.FindMenu
    if not (FM and FM.showDungeons) then return end
    if FM.dungeonsShown and FM.dungeonsShown('go') then FM.hideDungeons(); return end
    FM.showDungeons(anchor or W.frame, 'go')
end
function C.goNow(on)
    if on == nil then on = not S.goNow end
    if on and not (S.errands and S.errands.inTown) then
        C.say('Get Ready to Leave Town is for a town: out here the list already shows only what you can do.')
        return
    end
    S.goNow = on and true or nil
    S.pick = nil
    local v = NS.Sched and NS.Sched.visit                                    -- CITY-08g: kept with the town visit
    if v then v.goNow = S.goNow; pcall(NS.Sched.saveVisit) end
    if W.goText then W.goText:SetText(S.goNow and 'Full list' or 'Go now') end
    if S.goNow then
        local st = C.readyState()
        C.say(#st.catchUp > 0 and ('Getting ready: ' .. #st.catchUp .. ' to do, the nearest first. The rest waits.')
            or 'Ready to leave: you have what you need. Go!')
    else
        C.endDungeon(true)                                                  -- DUNGEON-01
        C.say('The full list is back.')
    end
    C.refresh()
end

-- Pressed: says the state, and keeps a snapshot of this plan (docs/history/FACTS.md, principle 7).
function C.ready()
    for i, l in ipairs(C.readyLines()) do
        if i == 1 then G.say(l) else print(l) end
    end
    if NS.snap then pcall(NS.snap, 'ready to leave') end
end
UI.commands.ready = function() C.ready() end

---------------------------------------------------------------------------------------------------
-- Status lines (UI-13): said under the button, cleared a minute after.

C.FLYING = 'On a flight: To do waits until you land'      -- UI-45
-- UI-52: "Working" shown while Game/Sched.lua says the plan after his press is still being built.
C.SPIN = 6          -- radians a second the mark turns (ours)
C.WORKING = 'Working...'
function C.workTick(el)
    if not W.work then return end
    local on = NS.Sched and NS.Sched.working and NS.Sched.working() or false
    if on then
        S.spin = ((S.spin or 0) + (el or 0) * C.SPIN) % (2 * math.pi)
        if W.workSpin.SetRotation then pcall(W.workSpin.SetRotation, W.workSpin, S.spin) end
        if not W.work:IsShown() then
            W.work:Show()
            if W.buttonText then W.buttonText:SetText(C.WORKING) end                -- UI-52a: the label itself
        end
    elseif W.work:IsShown() then
        W.work:Hide()
        if W.buttonText then W.buttonText:SetText(S.buttonText or '') end
    end
end

function C.say(text)
    S.status, S.statusAt = text, now()
    if W.status then W.status:SetText(text or '') end
end

---------------------------------------------------------------------------------------------------
-- The secure button (UI-09, Q-SEC-11..19). Its attributes change only out of combat (Q-SEC-13).

local function call(fn, ...)
    if type(fn) ~= 'function' then return nil end
    local r = {pcall(fn, ...)}
    if not r[1] then
        if not S.reported then S.reported = true; G.say('companion: ' .. tostring(r[2])) end
        return nil
    end
    return unpack(r, 2, table.maxn(r))
end

-- Put a row's secure attributes on the button (nil clears them); only what changed is set (Q-SEC-11).
-- Q-SEC-15c (11-19, Ashgrove: "window correctly opens but hitting it to actually craft closes the window and does
-- nothing"): the type Q-SEC-15b's gate held back between the halves of a click came back on the next click after the
-- row had stopped casting, so that click cast Enchanting shut and crafted at once: every secure key is cleared when
-- not wanted, and a held type is let go with it.
C.SECURE_KEYS = {'type', 'item', 'spell', 'macrotext', 'macro', 'target-bag', 'target-slot', 'unit'}
function C.applySecure(row, b)
    b = b or W.button
    if not b or inCombat() then return false end
    local want = row and NS.Act and call(NS.Act.secure, row) or nil
    if type(want) ~= 'table' then want = nil end
    if not (want and want.type) then rawset(b, 'afHeldType', nil) end
    local had = rawget(b, 'afKeys') or (b == W.button and S.secureKeys) or {}        -- UI-61: each button its own
    local keys = {}
    for _, k in ipairs(C.SECURE_KEYS) do keys[k] = true end
    for k in pairs(had) do keys[k] = true end
    if want then for k in pairs(want) do keys[k] = true end end
    for k in pairs(keys) do
        local v = want and want[k] or nil
        if b:GetAttribute(k) ~= v then b:SetAttribute(k, v) end
    end
    local now = {}
    if want then for k in pairs(want) do now[k] = true end end
    rawset(b, 'afKeys', now)
    if b == W.button then S.secureKeys = now end
    return want ~= nil
end

-- UI-61 (11-26: "the current key binding should do the 2nd todo if there is one before the 1st todo"): what a press
-- on a button does: the quick button its row; the To do button the quick row first when the press is his key (the
-- mouse not over it), else its own.
function C.pressRow(b)
    if b and b == W.quick then return C.quickRow() end
    local over = b and b.IsMouseOver and b:IsMouseOver()
    -- in a fight the secure aim cannot change: the key does the To do's own then (its aim was set before)
    if over == false and not inCombat() then
        local q = C.quickRow()
        if q then return q end
    end
    return C.buttonRow()
end

-- Before a press: aim it at the row as it stands now (Q-SEC-16: the bags may have been sorted). The up
-- half of a press aims where its down half did, so one press never acts on two rows (Q-SEC-15).
function C.preClick(b, mouse, down)
    if inCombat() then return end
    local typeWas = b and b.GetAttribute and b:GetAttribute('type')
    if G.secureGate(b, down) == false then
        if NS.Craft and NS.Craft.note then NS.Craft.note('click ' .. (down and 'down' or 'up'), 'held back (was ' .. tostring(typeWas) .. ')') end
        return
    end
    local row
    if not down and S.downAt and now() - S.downAt < 2 and S.downRow then row = rowById(S.downRow)
    else row = C.pressRow(b) end
    C.applySecure(row, b)
    if row and row.kind == 'fill' then C.fillBags(row) end                            -- CRATE-14d
    if NS.Craft and NS.Craft.note then
        NS.Craft.note('click ' .. (down and 'down' or 'up'), tostring(row and row.title) .. ': cast ' .. tostring(b:GetAttribute('type'))
            .. ' ' .. tostring(b:GetAttribute('spell') or b:GetAttribute('item') or '') .. ' (was ' .. tostring(typeWas) .. ')')
        -- UI-08c: a row whose kind aims the button but found nothing to aim at says why in the trace
        local h = row and NS.Act and NS.Act.kinds and NS.Act.kinds[row.kind]
        if h and h.secure and b:GetAttribute('type') == nil and NS.Act.whyNoAim then
            NS.Craft.note('no aim', tostring(call(NS.Act.whyNoAim, row)))
        end
    end
end

-- A press. A key or a mouse button may click down and up: one press acts once (Q-SEC-15). When the
-- button carried a secure type, the template acted (Q-SEC-16): the press is told so.
function C.postClick(b, mouse, down)
    local t = now()
    if down then S.downAt = t
    elseif S.downAt and t - S.downAt < 2 then S.downAt, S.downRow = nil, nil; return end
    local row = C.pressRow(b)                                                          -- UI-61
    if NS.QuestTalk and NS.QuestTalk.notePress then pcall(NS.QuestTalk.notePress, row and row.title) end   -- QUEST-06o
    if not down and NS.Route and NS.Route.release then NS.Route.release() end                -- ROUTE-21: his pick
    S.downRow = down and row and row.id or nil
    if not row then C.say(S.errands and S.errands.caughtUp and 'Caught up: nothing to press.' or 'Nothing to do here.'); return end
    local secured = b and b:GetAttribute('type') ~= nil or false
    C.press(row, secured)
end

-- Whether he is still away from a row's place (more than 10 yd; another continent counts as away).
C.AWAY_YARDS = 10
function C.away(row)
    if not (row and row.place) then return false end
    local p = NS.Arrow and NS.Arrow.locate(row.place) or row.place
    local d = NS.Pos.distance(NS.Pos.read(), p)
    return d == nil or d > C.AWAY_YARDS
end

function C.press(row, secured)
    if not (NS.Act and NS.Act.press) then C.say('The actions are not loaded.'); return end
    -- The press answers a result code and, when it has something to say, its words: only the words show.
    local code, why = call(NS.Act.press, row, secured)
    -- ROUTE-02, ROUTE-12: a press on a row away from its place ("Go to the bank"): a far place's trip to Shortest Path
    -- Forever, else our waypoint (ROUTE-13)
    if code == 'away' then
        local routed = NS.Route and NS.Route.go(row, S.errands)
        if not routed and NS.Arrow and row.place and not NS.Arrow.npcRow(row) then                        -- ROUTE-20g
            NS.Arrow.mapPin(NS.Arrow.locate(row.place), row.placeName or row.title, row.title, nil, S.errands and S.errands.inTown and row.stop or nil)
        end
    end
    if type(why) == 'string' and why ~= '' then C.say(why) end
    -- UI-08c: every press's answer goes in the debug trace (the words above show only on the companion)
    if NS.Craft and NS.Craft.note then NS.Craft.note('press', tostring(row and row.title) .. ': ' .. tostring(code) .. (why and (' (' .. tostring(why) .. ')') or '')) end
    C.markRefused(S.errands and S.errands.rows)                               -- UI-08d: a "no" greys it at once
    C.refresh()
end

---------------------------------------------------------------------------------------------------
-- Clicks on the rows (UI-06, UI-07, UI-08).

-- QUEST-22b (11-25: "maybe right clicking should give me options like 'does not offer quest' and 'Not here'"): a pickup
-- row's right-click menu.
function C.questMenu(row, anchor)
    local M = W.qMenu
    if M and M:IsShown() then
        M:Hide()
        if M.rowId == row.id then return end
    end
    local L = NS.Look
    if not M then
        M = CreateFrame('Frame', 'ArthasForever2QuestMenu', UIParent)
        if M.SetFrameStrata then M:SetFrameStrata('DIALOG') end
        if M.SetClampedToScreen then M:SetClampedToScreen(true) end
        if M.EnableMouse then M:EnableMouse(true) end
        if L then L.fill(M, L.BG) end
        M.title = words(M, 12, GOLD)
        M.title:SetPoint('TOPLEFT', 8, -6)
        M.rows = {}
        W.qMenu = M
        L.closeOnOutside(M, function() M:Hide() end)                                         -- UI-44d
        if type(UISpecialFrames) == 'table' then table.insert(UISpecialFrames, 'ArthasForever2QuestMenu') end   -- Escape
    end
    local st = row.steps and row.steps[1] or {}
    local who = tostring(row.placeName or 'The NPC')
    -- QUEST-22d (11-27: "the text was too big for the box it flowed over both edges of the companion"): the quest and
    -- its NPC on the title's two lines, short choices under it, the box as wide as its longest line
    M.title:SetText(tostring(st.questTitle or row.title) .. '\n|cffb0b0b0' .. who .. '|r')
    M.rowId = row.id
    local Nt = NS.QuestNotes
    local entries = {}
    if row.kind == 'quest-pickup' or row.kind == 'quest-turnin' then
        local npc = Nt and Nt.npcOfRow and Nt.npcOfRow(row)
        local marked = npc and NS.store and NS.store:get('notHere', npc)
        if marked then
            entries[#entries + 1] = {text = "They're back", act = function() if Nt.backRow(row) then C.refresh() end end}
        else
            entries[#entries + 1] = {text = 'Not here', act = function() if Nt.notHereRow(row) then C.refresh() end end}
        end
    end
    if row.kind == 'quest-pickup' then
        entries[#entries + 1] = {text = "Here, but no such quest", act = function()
            if Nt.notOfferedRow(row) then C.refresh() end end}
    end
    -- JOURNEY-15 (11-27: "there has to be OPTIONS on the row(s) i'm currently on for like \"Do this quest in the
    -- background\" so i can move on to the next row"; "10. all three"): the plan's choices
    local LP = NS.LevelPlan
    local q = tonumber(st.quest)
    if q and LP and LP.inPlan and LP.inPlan(q) then
        local function done(ok) if ok then if NS.Sched and NS.Sched.errands then pcall(NS.Sched.errands) end; C.refresh() end end
        if row.kind == 'quest-obj' then
            if LP.isBackground(q) then
                entries[#entries + 1] = {text = 'Back in the plan', act = function() done(LP.background(q, false)) end}
            else
                entries[#entries + 1] = {text = 'In the background', act = function() done(LP.background(q, true)) end}
            end
        end
        local k = ((row.kind == 'quest-pickup' and 'pick:') or (row.kind == 'quest-obj' and 'obj:') or 'turn:') .. q
        if not LP.hasStep(k) and row.kind == 'quest-obj' then k = 'turn:' .. q end
        if LP.hasStep(k) then entries[#entries + 1] = {text = 'Later', act = function() done(LP.later(k)) end} end
        if row.kind ~= 'quest-turnin' then
            entries[#entries + 1] = {text = 'Drop', act = function() done(LP.drop(q)) end}
            local inLog = false
            local log = NS.store and NS.store:get('quests', G.charKey())
            for _, e in ipairs(type(log) == 'table' and log.quests or {}) do if tonumber(e.id) == q then inLog = true end end
            if inLog and NS.QuestTalk and NS.QuestTalk.abandon then
                entries[#entries + 1] = {text = 'Drop and abandon', act = function()
                    local ok = LP.drop(q)
                    local _, msg = NS.QuestTalk.abandon({steps = {{quest = q, questTitle = st.questTitle}}, title = row.title})
                    if msg then C.say(tostring(msg)) end
                    done(ok)
                end}
            end
        end
    end
    if #entries == 0 then return end
    local h = 22
    local w = 180
    local tw = M.title.GetStringWidth and M.title:GetStringWidth() or 0
    if tw and tw + 16 > w then w = math.min(360, math.ceil(tw + 16)) end
    if M.title.SetWidth then M.title:SetWidth(w - 16) end
    local top = 38
    for i, e in ipairs(entries) do
        local b = M.rows[i]
        if not b then
            b = L and L.button(M, w - 12, h - 2, '', 11) or CreateFrame('Button', nil, M)
            M.rows[i] = b
        end
        if b.SetSize then b:SetSize(w - 12, h - 2) end
        b:ClearAllPoints()
        b:SetPoint('TOPLEFT', M, 'TOPLEFT', 6, -top - (i - 1) * h)
        local t = rawget(b, 'afText')
        if t then t:SetText(e.text) end
        b:SetScript('OnClick', function() M:Hide(); e.act() end)
        b:Show()
    end
    for i = #entries + 1, #M.rows do M.rows[i]:Hide() end
    M:SetSize(w, top + 6 + #entries * h)
    M:ClearAllPoints()
    M:SetPoint('TOPLEFT', anchor or W.frame, 'BOTTOMLEFT', 0, -2)
    M:Show()
    M.entries = entries
end

function C.click(row, mouse, anchor)
    if not row then return end
    -- QUEST-22 (11-24: "just 'Not here', and it gets logged"): a right-click on a quest's pickup or turn-in row: its NPC is
    -- not there; left out for an hour and noted. QUEST-22b: a pickup's opens the menu (not here, or no such quest)
    -- JOURNEY-15: a turn-in's and a plan's objective's right-click open the menu too (was: a turn-in marked not here at once)
    local st1 = row.steps and row.steps[1]
    local planObj = row.kind == 'quest-obj' and st1 and NS.LevelPlan and NS.LevelPlan.inPlan
        and NS.LevelPlan.inPlan(st1.quest) ~= nil
    if mouse == 'RightButton' and (row.kind == 'quest-pickup' or row.kind == 'quest-turnin' or planObj) and NS.QuestNotes then
        C.questMenu(row, anchor)
        return
    end
    if NS.Arrow then NS.Arrow.dropManual() end           -- a row picked ends his own pin (UI-25)
    if row.grey then
        -- UI-25c (11-24: "stuck, no direction, no pointer, no markers": "Collect Flagon of Mead", greyed "where: unknown",
        -- clicked, held the arrow on nothing): with no place there is nothing to point at; the click only says why
        if not row.place then
            C.say(tostring(row.grey))
            C.refresh()
            return
        end
        -- Never the button's (UI-08); a click still points the arrow (CITY-19) and says why.
        S.aim = row.id
        C.pickOver(row)                                                             -- ROUTE-22: it sticks
        C.say(tostring(row.grey))
        -- ROUTE-12: a far place's trip to Shortest Path Forever, else our waypoint (ROUTE-13)
        local routed = NS.Route and NS.Route.go(row, S.errands)
        if not routed and NS.Arrow and row.place and not NS.Arrow.npcRow(row) then                        -- ROUTE-20g
            NS.Arrow.mapPin(NS.Arrow.locate(row.place), row.placeName or row.title, row.title, nil, S.errands and S.errands.inTown and row.stop or nil)
        end
        C.refresh()
        return
    end
    S.aim = nil
    -- ROUTE-02c (11-18: "how do i clear it and get back to restedxp manually?... just clicking it again removes it"): a
    -- second click on the row his click routed to, while he is still away from it, ends that route; at its place a
    -- second click still does it
    if S.pick == row.id and NS.Route and NS.Route.routing(row) and C.away(row) then
        NS.Route.cancel()
        C.unlock()                                                                  -- ROUTE-22: let go
        S.pick = nil
        C.say('Stopped going to ' .. tostring(row.placeName or row.title) .. '.')
        C.refresh()
        return
    end
    local cur = C.buttonRow()
    if S.pick == row.id and cur and cur.id == row.id then
        -- A click on the picked row does it; a bag item or a spell needs the secure button (UI-09).
        if NS.Tip and NS.Tip.secureOf(row) then
            C.say('Press the big button for this one: the game wants that press.')
        else
            C.press(row, false)
        end
        return
    end
    S.pick = row.id
    C.pickOver(row)                                                                 -- ROUTE-22: it sticks
    -- ROUTE-12: his click hands a far place's trip to Shortest Path Forever, else our waypoint (ROUTE-13; in his town
    -- the arrow's next refresh keeps it, R.townLead)
    local routed = NS.Route and NS.Route.go(row, S.errands)
    if not routed and NS.Arrow and row.place then NS.Arrow.mapPin(NS.Arrow.locate(row.place), row.placeName or row.title, row.title, nil, S.errands and S.errands.inTown and row.stop or nil) end
    C.showRow(row.id)
    C.refresh()
end

-- ROUTE-22: his click on a row: what led before ends (a trip under way, a dungeon trip that is not this row), and it sticks.
function C.pickOver(row)
    local trip = NS.DungeonRun and NS.DungeonRun.trip and NS.DungeonRun.trip()
    if trip and not tostring(row.id or ''):find('dungeon%-trip') then pcall(NS.DungeonRun.go, nil) end
    if NS.Route and NS.Route.leading and NS.Route.leading() and not (NS.Route.routing and NS.Route.routing(row)) then
        pcall(NS.Route.cancel)
    end
    C.lock(row)
end

-- The next or previous row picked (the wheel over the button; the key bindings, UI-18).
function C.step(d)
    local list = {}
    for _, r in ipairs(rows()) do if not greyed(r) then list[#list + 1] = r end end
    if #list == 0 then return end
    local cur, at = C.buttonRow(), 1
    for i, r in ipairs(list) do if cur and r.id == cur.id then at = i end end
    local n = ((at - 1 + (d or 1)) % #list) + 1
    if NS.Arrow then NS.Arrow.dropManual() end
    S.pick, S.aim = list[n].id, nil
    C.showRow(S.pick)
    C.refresh()
end
ArthasForever2Step = function(d) C.step(d) end

-- Scrolling: the rows shown start after S.offset.
function C.scroll(d)
    S.offset = math.max(0, S.offset + (d or 0))
    C.refresh()
end
function C.showRow(id)
    for i, r in ipairs(rows()) do
        if r.id == id then
            if i <= S.offset then S.offset = i - 1
            elseif i > S.offset + C.ROWS then S.offset = i - C.ROWS end
        end
    end
end

---------------------------------------------------------------------------------------------------
-- Building.

local function bar(parent, layer)
    local t = parent:CreateTexture(nil, layer or 'BACKGROUND')
    t:SetAllPoints()
    return t
end
-- A one-pixel edge round `anchor` (a frame or a texture), drawn on `parent`.
local function edges(parent, c, layer, anchor)
    anchor = anchor or parent
    local out = {}
    for i, side in ipairs({'TOP', 'BOTTOM', 'LEFT', 'RIGHT'}) do
        local e = parent:CreateTexture(nil, layer or 'BORDER')
        e:SetColorTexture(c[1], c[2], c[3], c[4])
        if side == 'TOP' or side == 'BOTTOM' then
            e:SetHeight(1)
            e:SetPoint(side .. 'LEFT', anchor, side .. 'LEFT')
            e:SetPoint(side .. 'RIGHT', anchor, side .. 'RIGHT')
        else
            e:SetWidth(1)
            e:SetPoint('TOP' .. side, anchor, 'TOP' .. side)
            e:SetPoint('BOTTOM' .. side, anchor, 'BOTTOM' .. side)
        end
        out[i] = e
    end
    return out
end
local function strip(parent, height, c, layer)
    local t = parent:CreateTexture(nil, layer or 'ARTWORK')
    t:SetHeight(height)
    t:SetColorTexture(c[1], c[2], c[3], c[4] or 1)
    return t
end
local function showAll(list, on) for _, x in ipairs(list) do if on then x:Show() else x:Hide() end end end

-- UI-55b (11-25: "can you just put a hamburger menu inside the top of the companion that expands into the companion with no
-- icons just a brief few words for each thing? its covering up the sleepijng back and sharpening stone"): the actions in a
-- list behind the menu button at the header's left, opened inside the companion, each line a few words with its state.
-- (was UI-55's rail of icons down its left edge, with UI-55a's own line icons)
C.MENU_LINE = 20
local function doneNight()
    local qt = NS.store and NS.store:get('questTrip', G.charKey())
    if type(qt) ~= 'table' then return false end
    local t = qt.back or qt.town or qt.rest
    return type(t) == 'table' and t.night == true
end
C.doneNight = doneNight
-- The menu's lines as they stand now: {key, text, click, grey}.
function C.menuItems()
    local out = {}
    local QR, DR, R = NS.QuestRoute, NS.DungeonRun, NS.Route
    out[#out + 1] = {key = 'leveling', text = 'Leveling mode: ' .. (C.leveling() and 'on' or 'off'), click = function() C.toggleLeveling() end}
    -- JOURNEY-06: Crafting Mode for this character, or off
    local CMd = NS.CraftMode
    if CMd and CMd.crafter then
        local cr = CMd.crafter()
        if not cr then
            out[#out + 1] = {key = 'craftmode', text = 'Crafting Mode: start for this character', click = function() CMd.start() end}
        elseif cr == G.charKey() then
            out[#out + 1] = {key = 'craftmode', text = 'Crafting Mode: stop', click = function() CMd.stop() end}
        else
            out[#out + 1] = {key = 'craftmode', text = 'Crafting Mode: ' .. tostring(NS.Planner.short(cr)) .. ' has it (move it here)',
                click = function() CMd.start() end}
        end
    end
    -- JOURNEY-02: a new level plan from where he stands, only when he asks
    local LP = NS.LevelPlan
    if LP and LP.applies and LP.applies() then
        out[#out + 1] = {key = 'replan', text = 'Replan this level from here', click = function() LP.replan() end}
    end
    local done = QR and QR.doneState and QR.doneState()
    if done then
        out[#out + 1] = {key = 'done', text = 'Back to questing', click = function() QR.doneQuesting(doneNight()) end}
    else
        out[#out + 1] = {key = 'done', text = 'Done questing', click = function() if QR then QR.doneQuesting(false) end end}
        out[#out + 1] = {key = 'night', text = 'Done for the night', click = function() if QR then QR.doneQuesting(true) end end}
    end
    if S.errands and S.errands.inTown then
        out[#out + 1] = {key = 'ready', text = 'Ready to leave town: ' .. ((S.goNow and not C.dungeonPrep()) and 'on' or 'off'),
            click = function() C.goNow() end}
    end
    local trip = DR and DR.trip and DR.trip()
    if trip then
        out[#out + 1] = {key = 'dungeon', text = 'Stop going to ' .. tostring(trip.name),
            click = function()
                DR.go(nil)
                if C.dungeonPrep() then C.goNow(false) end                              -- its getting ready ends too
                C.say('No more trip to ' .. tostring(trip.name) .. '.')
            end}
    elseif C.dungeonPrep() then
        out[#out + 1] = {key = 'dungeon', text = 'Stop getting ready for ' .. tostring(C.dungeonPrep().name or 'the dungeon'),
            click = function() C.goNow(false) end}
    else
        out[#out + 1] = {key = 'dungeon', text = 'Go to a dungeon...', click = function() C.dungeonMenu(W.frame) end, keepOpen = true}
    end
    if R and R.held and R.held() then
        out[#out + 1] = {key = 'stop', text = 'Stopped: pick a row to go again', grey = true}
    else
        out[#out + 1] = {key = 'stop', text = 'Stop: no trip, no pointing', click = function() C.stopAll() end}
    end
    -- QUEST-13o: the adventure with his partner ended or resumed
    local TG = NS.Together
    if TG and TG.active and TG.active() then
        local st = TG.state()
        out[#out + 1] = {key = 'together', text = 'End adventure with ' .. tostring(st and st.name or 'your partner'),
            click = function() TG.endIt() end}
    elseif TG and TG.ended and TG.ended() and TG.state() then
        out[#out + 1] = {key = 'together', text = 'Resume adventure with ' .. tostring(TG.state().name),
            click = function() TG.resume() end}
    end
    out[#out + 1] = {key = 'window', text = 'Main window', click = function() C.openWindow() end}
    out[#out + 1] = {key = 'chars', text = 'Your characters', click = function() if NS.Summary and NS.Summary.toggle then NS.Summary.toggle() end end}
    return out
end
-- ROUTE-21 (11-25: "i can't turn it off"): everything that leads stops and stays stopped until he picks something.
function C.stopAll()
    if NS.Route and NS.Route.hold then pcall(NS.Route.hold) end
    if NS.DungeonRun and NS.DungeonRun.go and (NS.DungeonRun.trip() or NS.DungeonRun.current()) then pcall(NS.DungeonRun.go, nil) end
    if C.dungeonPrep() then C.endDungeon(true) end
    if NS.Arrow and NS.Arrow.unpin then pcall(NS.Arrow.unpin) end
    if NS.Find and NS.Find.stopFollow then pcall(NS.Find.stopFollow) end
    S.aim = nil
    C.say('Stopped: nothing points and no trip starts until you pick a row or press the button.')
    C.refresh()
end
function C.buildMenu()
    if W.menu then return W.menu end
    local L = NS.Look
    local m = CreateFrame('Frame', 'ArthasForever2CompanionMenu', W.frame)
    if m.SetFrameStrata then m:SetFrameStrata('DIALOG') end
    if m.EnableMouse then m:EnableMouse(true) end
    m:SetPoint('TOPLEFT', W.head, 'BOTTOMLEFT', 0, -1)
    m:SetPoint('TOPRIGHT', W.head, 'BOTTOMRIGHT', 0, -1)
    local bg = m:CreateTexture(nil, 'BACKGROUND')
    bg:SetAllPoints()
    bg:SetColorTexture(C.GLASS[1], C.GLASS[2], C.GLASS[3], 0.98)
    edges(m, {1, 0.82, 0, 0.35}, 'BORDER')
    m.lines = {}
    m:Hide()
    W.menu = m
    if L and L.closeOnOutside then L.closeOnOutside(m, function() m:Hide() end, function() return {W.menuBtn} end) end   -- UI-44d
    if type(UISpecialFrames) == 'table' then table.insert(UISpecialFrames, 'ArthasForever2CompanionMenu') end           -- Escape
    return m
end
function C.drawMenu()
    local m = C.buildMenu()
    local items = C.menuItems()
    for i, it in ipairs(items) do
        local ln = m.lines[i]
        if not ln then
            local b = CreateFrame('Button', nil, m)
            b:SetHeight(C.MENU_LINE)
            local hl = b:CreateTexture(nil, 'BACKGROUND')
            hl:SetAllPoints()
            hl:SetColorTexture(1, 0.82, 0, 0.12)
            hl:Hide()
            local t = words(b, 12, WHITE)
            t:SetPoint('LEFT', 10, 0)
            t:SetPoint('RIGHT', -6, 0)
            ln = {button = b, hl = hl, text = t}
            b:SetScript('OnEnter', function() if not ln.item or not ln.item.grey then hl:Show() end end)
            b:SetScript('OnLeave', function() hl:Hide() end)
            b:SetScript('OnClick', function()
                local item = ln.item
                if not item or item.grey or not item.click then return end
                if not item.keepOpen then m:Hide() end
                pcall(item.click)
                if C.refresh then C.refresh() end
                if m:IsShown() then C.drawMenu() end
            end)
            m.lines[i] = ln
        end
        ln.item = it
        ln.text:SetText(it.text)
        if it.grey then ln.text:SetTextColor(SOFT[1], SOFT[2], SOFT[3], 1) else ln.text:SetTextColor(WHITE[1], WHITE[2], WHITE[3], 1) end
        ln.button:ClearAllPoints()
        ln.button:SetPoint('TOPLEFT', m, 'TOPLEFT', 0, -4 - (i - 1) * C.MENU_LINE)
        ln.button:SetPoint('RIGHT', m, 'RIGHT', 0, 0)
        ln.button:Show()
    end
    for i = #items + 1, #m.lines do m.lines[i].button:Hide() end
    m:SetHeight(8 + #items * C.MENU_LINE)
    W.menuItems = items
    return m
end
function C.toggleMenu()
    local m = C.buildMenu()
    if m:IsShown() then m:Hide(); return false end
    C.drawMenu()
    m:Show()
    return true
end

function C.build()
    if W.frame then return W.frame end
    local f = CreateFrame('Frame', C.FRAME, UIParent)
    f:SetSize(C.WIDTH, 200)
    f:SetFrameStrata('MEDIUM')
    f:SetMovable(true)
    f:SetClampedToScreen(true)
    if f.SetDontSavePosition then f:SetDontSavePosition(true) end   -- the account keeps it, not the layout cache
    -- QUEST-18b: a dark glass ground always, a thin edge (was UI-16: the quest tracker's look, a ground only under the mouse)
    W.bg = bar(f)
    W.bg:SetColorTexture(C.GLASS[1], C.GLASS[2], C.GLASS[3], C.GLASS[4])
    W.edges = edges(f, C.EDGE, 'BORDER')
    W.frame = f

    -- The header drags it (UI-19), "Open" shows the big window (UI-17), the fold folds it to the button.
    local h = CreateFrame('Button', nil, f)
    h:SetHeight(C.HEAD_H)
    h:RegisterForDrag('LeftButton')
    h:SetScript('OnDragStart', function() C.startDrag() end)
    h:SetScript('OnDragStop', function() C.endDrag() end)
    -- UI-55b: the menu button, three short lines
    local mb = CreateFrame('Button', nil, h)
    mb:SetSize(16, 16)
    mb:SetPoint('LEFT', 2, 0)
    for k = 0, 2 do
        local t = mb:CreateTexture(nil, 'ARTWORK')
        t:SetColorTexture(SOFT[1], SOFT[2], SOFT[3], 1)
        t:SetSize(12, 2)
        t:SetPoint('TOP', mb, 'TOP', 0, -3 - k * 4)
    end
    mb:SetScript('OnClick', function() C.toggleMenu() end)
    mb:SetScript('OnEnter', function(self)
        GameTooltip:SetOwner(self, 'ANCHOR_BOTTOM')
        GameTooltip:AddLine('Menu', 1, 0.82, 0)
        GameTooltip:Show()
    end)
    mb:SetScript('OnLeave', function() GameTooltip:Hide() end)
    W.menuBtn = mb
    W.title = words(h, 12, GOLD)
    W.title:SetPoint('LEFT', mb, 'RIGHT', 4, 0)
    -- UI-55 (11-25: "the Show/Hide can just be a + and -"): the fold, a − (folds the list) or a + (shows it)
    local fold = CreateFrame('Button', nil, h)
    fold:SetSize(18, 18)
    fold:SetPoint('RIGHT', 0, 0)
    W.foldText = words(fold, 15, SOFT)
    W.foldText:SetPoint('CENTER', 0, 0)
    W.foldText:SetJustifyH('CENTER')
    fold:SetScript('OnClick', function() C.fold() end)
    fold:SetScript('OnEnter', function(self)
        GameTooltip:SetOwner(self, 'ANCHOR_BOTTOM')
        GameTooltip:AddLine(own().folded and 'Show the list' or 'Fold the list', 1, 0.82, 0)
        GameTooltip:Show()
    end)
    fold:SetScript('OnLeave', function() GameTooltip:Hide() end)
    W.fold = fold
    -- FARM-40c (11-20: "can you put like a button or something to toggle HUD on and off on the companion?"): "HUD",
    -- gold while it is switched on for this character, grey while off; a click switches it (as /af hud).
    local hud = CreateFrame('Button', nil, h)
    hud:SetSize(30, 18)
    hud:SetPoint('RIGHT', fold, 'LEFT', -6, 0)
    W.hudText = words(hud, 11, GOLD)
    W.hudText:SetPoint('RIGHT', -2, 0)
    W.hudText:SetJustifyH('RIGHT')
    W.hudText:SetText('HUD')
    hud:RegisterForClicks('LeftButtonUp', 'RightButtonUp')
    hud:SetScript('OnClick', function(self, button)
        if not NS.Hud then return end
        if button == 'RightButton' then NS.Hud.toggleMenu(self) else NS.Hud.toggle() end   -- FARM-40e: what it shows
        C.hudLabel()
    end)
    hud:SetScript('OnEnter', function(self)
        GameTooltip:SetOwner(self, 'ANCHOR_BOTTOM')
        local on = NS.Hud and NS.Hud.switchedOn()
        GameTooltip:AddLine('Ore HUD: ' .. (on and 'on' or 'off'), 1, 0.82, 0)
        GameTooltip:AddLine('The minimap\'s dots in the middle of the screen, out in the world.', 1, 1, 1, true)
        if on and NS.Hud and not NS.Hud.on and NS.Hud.why then GameTooltip:AddLine('Not now: ' .. NS.Hud.why, 0.7, 0.7, 0.7, true) end
        GameTooltip:AddLine('Click to turn it ' .. (on and 'off' or 'on') .. ' for this character.', 0.7, 0.7, 0.7, true)
        GameTooltip:AddLine('Right-click: the Map panel (what the HUD and the minimap show).', 0.7, 0.7, 0.7, true)
        GameTooltip:Show()
    end)
    hud:SetScript('OnLeave', function() GameTooltip:Hide() end)
    W.hud = hud
    C.hudLabel()
    -- "Find" (step E): the Find menu (UI/Find.lua), search first (UI-44e).
    local find = CreateFrame('Button', nil, h)
    find:SetSize(30, 18)
    find:SetPoint('RIGHT', hud, 'LEFT', -6, 0)
    local findText = words(find, 11, GOLD)
    findText:SetPoint('RIGHT', -2, 0)
    findText:SetJustifyH('RIGHT')
    findText:SetText('Find')
    find:SetScript('OnClick', function(self) if NS.FindMenu then NS.FindMenu.toggle(self) end end)
    W.find = find
    -- FARM-04a (11-18: "i still have no idea how to stop the farming session.right clicking the arrow did nothing. i
    -- have to have a way to stop the session"): "Stop" while he farms (a session, a pick or its circuit)
    -- UI-60 (11-26: "maybe you just make me awre that i have new spells to learn?"): the spell book while training waits
    local book = CreateFrame('Button', nil, h)
    book:SetSize(1, 18)
    book:SetPoint('RIGHT', find, 'LEFT', -4, 0)
    book.icon = book:CreateTexture(nil, 'ARTWORK')
    book.icon:SetTexture(C.SPELL_ICON)
    book.icon:SetSize(16, 16)
    book.icon:SetPoint('LEFT', 0, 0)
    book.icon:Hide()
    book.count = words(book, 10, WHITE)
    book.count:SetPoint('BOTTOMRIGHT', book.icon, 'BOTTOMRIGHT', 4, -2)
    book:SetScript('OnClick', function() C.goTrain() end)
    book:SetScript('OnEnter', function(self) C.spellTip(self) end)
    book:SetScript('OnLeave', function() GameTooltip:Hide() end)
    if book.EnableMouse then book:EnableMouse(false) end
    W.spells = book
    local stop = CreateFrame('Button', nil, h)
    stop:SetSize(1, 18)
    stop:SetPoint('RIGHT', book, 'LEFT', -6, 0)
    W.stopText = words(stop, 11, RED)
    W.stopText:SetPoint('RIGHT', -2, 0)
    W.stopText:SetJustifyH('RIGHT')
    stop:SetScript('OnClick', function() C.stopFarming() end)
    W.stop = stop
    W.title:SetPoint('RIGHT', stop, 'LEFT', -4, 0)                -- the town's name gets the rest
    local line = h:CreateTexture(nil, 'ARTWORK')
    line:SetHeight(1)
    line:SetPoint('BOTTOMLEFT')
    line:SetPoint('BOTTOMRIGHT')
    line:SetColorTexture(1, 0.82, 0, 0.35)
    W.head = h

    -- FARM-28: the farm panel, under the header while a farm session runs: the goal's count, the money, the
    -- pace and the last pickup.
    local fp = CreateFrame('Frame', nil, f)
    fp:SetSize(C.WIDTH - 8, C.FARM_H)
    W.farmLines = {}
    for i = 1, 3 do
        local fs = words(fp, i == 1 and 12 or 11, i == 1 and GOLD or SOFT)
        fs:SetPoint('TOPLEFT', 4, -2 - (i - 1) * 14)
        fs:SetPoint('RIGHT', fp, 'RIGHT', -4, 0)
        W.farmLines[i] = fs
    end
    -- FARM-46: a click on the panel: what he farms alone on the map, or every node
    fp:EnableMouse(true)
    fp:SetScript('OnMouseUp', function()
        local FG = NS.Farming
        if FG and FG.toggleTarget then pcall(FG.toggleTarget); C.drawFarm(true) end
    end)
    fp:Hide()
    W.farm = fp

    -- The arrow (UI/Arrow.lua).
    W.arrow = NS.Arrow.build(f, C.WIDTH - 8, C.ARROW_H)

    -- QUEST-18b: the XP line (the bar to the next level, his experience an hour)
    W.xpBg = strip(f, 2, {1, 1, 1, 0.08})
    W.xpFill = strip(f, 2, {C.CARD[1], C.CARD[2], C.CARD[3], 1}, 'OVERLAY')
    W.xpLeft = words(f, 10, SOFT)
    W.xpRight = words(f, 10, SOFT)
    W.xpRight:SetJustifyH('RIGHT')
    -- QUEST-17d: a click on the experience line switches the mode round (Auto, Story, Speed)
    local xb = CreateFrame('Button', nil, f)
    xb:SetHeight(C.XP_H)
    xb:SetScript('OnClick', function()
        if NS.QuestRoute then NS.QuestRoute.cycleMode() end
        C.refresh()
    end)
    xb:SetScript('OnEnter', function(self)
        if not GameTooltip then return end
        GameTooltip:SetOwner(self, 'ANCHOR_BOTTOM')
        GameTooltip:AddLine('Quest mode: ' .. C.modeName(), 1, 0.82, 0)
        GameTooltip:AddLine('Story: every step of each zone\'s story. Speed: the most experience an hour. Auto: story for a '
            .. 'story no character has finished, speed for the rest.', 1, 1, 1, true)
        GameTooltip:AddLine('Click to switch it.', 0.7, 0.7, 0.7, true)
        GameTooltip:Show()
    end)
    xb:SetScript('OnLeave', function() if GameTooltip then GameTooltip:Hide() end end)
    W.xpBtn = xb
    -- the NOW card: its ground and edge under the arrow and the button, its label, the current quest's objectives and
    -- its zone story
    W.card = f:CreateTexture(nil, 'BACKGROUND', nil, 2)
    W.card:SetColorTexture(C.CARD[1], C.CARD[2], C.CARD[3], 0.09)
    W.cardEdges = edges(f, {C.CARD[1], C.CARD[2], C.CARD[3], 0.24}, 'BORDER', W.card)
    W.nowLabel = words(f, 10, GOLD)
    W.nowLabel:SetText('NOW')
    W.objs = {}
    for j = 1, C.OBJ_MAX do
        local o = {label = words(f, 11, SOFT), count = words(f, 11, SOFT)}
        o.count:SetJustifyH('RIGHT')
        o.bg = strip(f, 3, {1, 1, 1, 0.08})
        o.fill = strip(f, 3, {C.CARD[1], C.CARD[2], C.CARD[3], 1}, 'OVERLAY')
        W.objs[j] = o
    end
    W.storyText = words(f, 11, SOFT)
    W.storyBg = strip(f, 4, {1, 1, 1, 0.08})
    W.storyFill = strip(f, 4, {C.DONE[1], C.DONE[2], C.DONE[3], 1}, 'OVERLAY')
    W.partner = words(f, 11, C.PARTNER_BLUE)                                      -- QUEST-18d
    -- QUEST-18e, UI-58: the trip's block: its header, a strip of chips (a leg each, then the stop), the bar under it
    W.trip = {head = words(f, 11, C.TRIP_BLUE), measure = words(f, 11, WHITE), chips = {},
        barBg = strip(f, C.TRIP_BAR_H, {1, 1, 1, 0.07}), bar = strip(f, C.TRIP_BAR_H, C.TRIP_TEAL, 'OVERLAY')}
    W.trip.measure:Hide()
    for i = 1, C.TRIP_CHIPS + 1 do
        W.trip.chips[i] = {bg = strip(f, C.TRIP_CHIP_H - 2, {1, 1, 1, 0.06}), text = words(f, 11, WHITE),
            strike = strip(f, 1, {0.62, 0.66, 0.7, 0.9}, 'OVERLAY')}
    end
    W.nextLabel = words(f, 10, GREY)
    W.nextLabel:SetText('NEXT')

    for i = 1, C.ROWS do
        local r = CreateFrame('Button', nil, f)
        r:SetSize(C.WIDTH - 8, C.ROW_H)
        local hl = bar(r)
        hl:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.16)
        hl:Hide()
        local right = words(r, 11, SOFT)
        right:SetPoint('RIGHT', -2, 0)
        right:SetJustifyH('RIGHT')
        local label = words(r, 12, WHITE)
        label:SetPoint('LEFT', 4, 0)
        label:SetPoint('RIGHT', right, 'LEFT', -6, 0)
        r:RegisterForClicks('LeftButtonUp', 'RightButtonUp')
        r:SetScript('OnClick', function(btn, mouse) C.click(W.rows[i].row, mouse, btn) end)
        r:SetScript('OnEnter', function(self) if W.rows[i].row and NS.Tip then NS.Tip.showRow(self, W.rows[i].row) end end)
        r:SetScript('OnLeave', function() if NS.Tip then NS.Tip.hide() end end)
        r:EnableMouseWheel(true)
        r:SetScript('OnMouseWheel', function(_, d) C.scroll((d or 0) > 0 and -1 or 1) end)
        local pbg = strip(r, 2, {1, 1, 1, 0.06})                          -- QUEST-18b: a quest row's progress
        pbg:SetPoint('BOTTOMLEFT', 4, 0)
        pbg:SetPoint('BOTTOMRIGHT', -2, 0)
        pbg:Hide()
        local pfill = strip(r, 2, {C.CARD[1], C.CARD[2], C.CARD[3], 0.9}, 'OVERLAY')
        pfill:SetPoint('BOTTOMLEFT', 4, 0)
        pfill:Hide()
        W.rows[i] = {frame = r, label = label, right = right, hl = hl, row = false, pbg = pbg, pfill = pfill}
    end
    local more = CreateFrame('Button', nil, f)
    more:SetSize(C.WIDTH - 8, C.MORE_H)
    W.moreText = words(more, 11, SOFT)
    W.moreText:SetPoint('LEFT', 4, 0)
    more:EnableMouseWheel(true)
    more:SetScript('OnMouseWheel', function(_, d) C.scroll((d or 0) > 0 and -1 or 1) end)
    W.more = more

    -- The big button: a secure one, so its key and a click can use a bag item or cast (UI-09, Q-SEC-11).
    local ok, b = pcall(CreateFrame, 'Button', C.BUTTON, f, 'SecureActionButtonTemplate')
    if not (ok and b) then b = CreateFrame('Button', C.BUTTON, f) end
    b:SetSize(C.WIDTH - 8, C.BUTTON_H)
    b:RegisterForClicks('AnyUp', 'AnyDown')                       -- Q-SEC-15
    W.buttonBg = bar(b)
    W.buttonText = words(b, 13, INK)
    W.buttonText:SetPoint('LEFT', 10, 0)
    W.buttonText:SetPoint('RIGHT', -10, 0)
    b:SetScript('PreClick', function(self, mouse, down) C.preClick(self, mouse, down) end)
    b:SetScript('PostClick', function(self, mouse, down) C.postClick(self, mouse, down) end)
    b:EnableMouseWheel(true)
    b:SetScript('OnMouseWheel', function(_, d) C.step((d or 0) > 0 and -1 or 1) end)
    b:SetScript('OnEnter', function(self) local r = C.buttonRow(); if r and NS.Tip then NS.Tip.showRow(self, r) end end)
    b:SetScript('OnLeave', function() if NS.Tip then NS.Tip.hide() end end)
    W.button = b
    -- UI-61: the quick button under it, as secure (an item's use, a spell)
    local okq, qb = pcall(CreateFrame, 'Button', C.QUICK_BUTTON, f, 'SecureActionButtonTemplate')
    if not (okq and qb) then qb = CreateFrame('Button', C.QUICK_BUTTON, f) end
    qb:SetSize(C.WIDTH - 24, C.QUICK_H)
    qb:RegisterForClicks('AnyUp', 'AnyDown')                       -- Q-SEC-15
    qb.bg = bar(qb)
    qb.glow = qb:CreateTexture(nil, 'BACKGROUND')
    qb.glow:SetPoint('TOPLEFT', -2, 2); qb.glow:SetPoint('BOTTOMRIGHT', 2, -2)
    qb.glow:Hide()
    qb.icon = qb:CreateTexture(nil, 'OVERLAY')
    qb.icon:SetSize(C.QUICK_H - 6, C.QUICK_H - 6)
    qb.icon:SetPoint('LEFT', 4, 0)
    qb.text = words(qb, 12, WHITE)
    qb.text:SetPoint('LEFT', 8 + C.QUICK_H - 6, 0)
    qb.text:SetPoint('RIGHT', -34, 0)
    qb.more = words(qb, 11, SOFT)
    qb.more:SetPoint('RIGHT', -8, 0)
    qb.more:SetJustifyH('RIGHT')
    qb:SetScript('PreClick', function(self, mouse, down) C.preClick(self, mouse, down) end)
    qb:SetScript('PostClick', function(self, mouse, down) C.postClick(self, mouse, down) end)
    qb:SetScript('OnEnter', function(self) local r = C.quickRow(); if r and NS.Tip then NS.Tip.showRow(self, r) end end)
    qb:SetScript('OnLeave', function() if NS.Tip then NS.Tip.hide() end end)
    qb:Hide()
    W.quick = qb
    -- UI-52 (11-24: "can you give some kind of animation or waiting visual after a button press until the next todo is
    -- calculated"): "Working" and a turning mark in place of the label while the plan after his press is built
    local wk = CreateFrame('Frame', nil, f)
    wk:SetPoint('TOPLEFT', b, 'TOPLEFT', 0, 0)
    wk:SetPoint('BOTTOMRIGHT', b, 'BOTTOMRIGHT', 0, 0)
    if wk.EnableMouse then wk:EnableMouse(false) end
    if wk.SetFrameLevel and b.GetFrameLevel then pcall(wk.SetFrameLevel, wk, (b:GetFrameLevel() or 1) + 3) end
    -- UI-52a (11-24, "the waiting text was overlapping it"): the words are the label itself; the mark at the right end
    local spin = wk:CreateTexture(nil, 'OVERLAY')
    spin:SetSize(3, 12)
    spin:SetPoint('RIGHT', -14, 0)
    if spin.SetColorTexture then spin:SetColorTexture(INK[1], INK[2], INK[3], 1) end
    wk:Hide()
    W.work, W.workSpin = wk, spin
    local wtick = CreateFrame('Frame', nil, f)
    wtick:SetScript('OnUpdate', function(_, el) C.workTick(el) end)
    -- A border of a colour the button never is, pulsing while its row must not be missed: orange for the
    -- poison row (FIELD-05), red for an urgent one, the ammo at one stack (FIGHT-18a: "the same thing
    -- we do with rogues", in red).
    local glow = f:CreateTexture(nil, 'BACKGROUND')
    glow:SetPoint('TOPLEFT', b, 'TOPLEFT', -3, 3)
    glow:SetPoint('BOTTOMRIGHT', b, 'BOTTOMRIGHT', 3, -3)
    glow:Hide()
    W.glow = glow

    -- Ready to leave (CITY-03): hover for the state, click to say it.
    local foot = CreateFrame('Button', nil, f)
    foot:SetSize(C.WIDTH - 8, C.FOOT_H)
    W.footText = words(foot, 11, SOFT)
    W.footText:SetPoint('LEFT', 4, 0)
    foot:SetScript('OnClick', function() C.ready() end)
    foot:SetScript('OnEnter', function(self)
        local tip = GameTooltip
        if not tip then return end
        tip:SetOwner(self, 'ANCHOR_LEFT')
        tip:ClearLines()
        for i, l in ipairs(C.readyLines()) do
            if i == 1 then tip:SetText(l, GOLD[1], GOLD[2], GOLD[3], 1, true) else tip:AddLine(l, 1, 1, 1, true) end
        end
        tip:Show()
    end)
    foot:SetScript('OnLeave', function() if GameTooltip then GameTooltip:Hide() end end)
    W.foot = foot
    W.status = words(f, 11, SOFT)

    f:SetScript('OnUpdate', function(_, elapsed) C.onUpdate(elapsed) end)
    C.restorePosition()
    C.layout(true)
    return f
end

---------------------------------------------------------------------------------------------------
-- Moving (UI-19): by the header, never in combat (Q-SEC-13, Q-SEC-14), kept for all characters.

function C.startDrag()
    if own().locked or inCombat() or not W.frame then return end
    W.frame:StartMoving()
    S.moving = true
end

-- Only a drag begun here is ended, and never under the combat lock.
function C.endDrag()
    if not (S.moving and W.frame) or inCombat() then return end
    S.moving = false
    W.frame:StopMovingOrSizing()
    C.savePosition()
end

function C.savePosition()
    local ok, point, _, rel, x, y = pcall(W.frame.GetPoint, W.frame, 1)
    if ok and point then setOwn('pos', {point, rel or point, x or 0, y or 0}) end
end

function C.restorePosition()
    if not W.frame or inCombat() then return end
    local p = own().pos
    if type(p) ~= 'table' or not p[1] then p = C.DEFAULT_POS end
    W.frame:ClearAllPoints()
    W.frame:SetPoint(p[1], UIParent, p[2] or p[1], p[3] or 0, p[4] or 0)
end

-- FARM-40c: the header's "HUD" in gold while switched on for this character, grey while off.
function C.hudLabel()
    if not W.hudText then return end
    local c = (NS.Hud and NS.Hud.switchedOn()) and GOLD or GREY
    W.hudText:SetTextColor(c[1], c[2], c[3])
end

function C.fold()
    setOwn('folded', not own().folded or nil)
    C.refresh()
end

-- "Open" (UI-17): the big window, and the companion steps aside until it closes. The big window is a
-- later build; until then its Settings page is what opens.
function C.openWindow()
    S.openedWindow = true
    if NS.Window and NS.Window.show then NS.Window.show() elseif NS.SettingsPage then NS.SettingsPage.show() end
    C.refresh()
end
function C.windowClosed()
    S.openedWindow = false
    C.refresh()
end

-- Shown while it is on, a character is logged in, and no big window is up (UI-15, UI-17).
function C.wanted()
    if not NS.store or own().off then return false end
    if NS.Window and NS.Window.isShown and NS.Window.isShown() then return false end
    if S.openedWindow and NS.SettingsPage and NS.SettingsPage.isShown() then return false end
    return true
end

---------------------------------------------------------------------------------------------------
-- Laying out: never in combat (a frame holding a secure button may not move then, Q-SEC-13); done
-- when combat ends.

-- QUEST-18d (11-24: "I like the partner line, no collapse"): partner mode in one line under the NOW card; nil unlinked.
C.PARTNER_BLUE = {0.46, 0.72, 0.88}
C.CATCH_SOFT = {0.66, 0.80, 0.90}       -- QUEST-13q: her catch-up rows, a softer blue
C.INDENT = 16                           -- QUEST-13q: px her rows sit in
C.PARTNER_H = 16
function C.partnerText()
    local TGw = NS.Together and NS.Together.partnerWords and NS.Together.partnerWords()     -- QUEST-13m
    if TGw then return TGw end
    local st = NS.store
    local p = st and st:get('partner', G.charKey())
    local pp = st and st:get('partnerPlan', G.charKey())
    if type(p) ~= 'table' or not p.name then return nil end
    local name = tostring(p.name)                                     -- in full: "Corwin" alone says nothing
    if type(pp) ~= 'table' then return 'with ' .. name .. ' · comparing your logs' end
    local gap = string.format('%.1f', math.abs(tonumber(pp.gap) or 0))
    local where = (pp.mode == 'behind' and ('you catch up: ' .. gap .. ' levels'))
        or (pp.mode == 'ahead' and (name .. ' catches up: ' .. gap .. ' levels'))
        or (pp.mode == 'far' and ('too far apart: ' .. gap .. ' levels'))
        or ((tonumber(pp.gap) or 0) >= 0.05 and ("they're " .. gap .. ' levels ahead'))
        or ((tonumber(pp.gap) or 0) <= -0.05 and ("they're " .. gap .. ' levels behind'))
        or 'level with you'
    local shared = 0
    for _ in pairs(type(pp.shared) == 'table' and pp.shared or {}) do shared = shared + 1 end
    local share = #(type(pp.share) == 'table' and pp.share or {})
    return 'with ' .. name .. ' · ' .. where .. (shared > 0 and (' · ' .. shared .. ' shared') or '')
        .. (share > 0 and (' · ' .. share .. ' to share') or '')
end

-- QUEST-18e ("i don't want two windows"; "do 1.", 11-24): Shortest Path's journey under way, read from its own API:
-- {goal, left (seconds), legs = {{mode, text, seconds}} from the one under way, done (the legs done, UI-58), part (how
-- far into the trip, 0 to 1)}; nil with no journey.
-- UI-58 (11-25, E1): one strip, every leg: the done ones struck through, the one under way lit, the next ones, the stop.
C.TRIP_BLUE = {0.44, 0.72, 1.0}
C.TRIP_TEAL = {0.09, 0.70, 0.63}
C.TRIP_HEAD_H, C.TRIP_CHIP_H, C.TRIP_BAR_H = 16, 18, 3
C.TRIP_CHIPS = 7            -- chips on the strip at most, then "+N" (ours)
C.TRIP_DONE = 2             -- legs done kept on the strip (ours)
C.TRIP_GAP = 4
C.MODE_WORD = {walk = 'Walk', flight = 'Fly', boat = 'Boat', zeppelin = 'Zeppelin', lift = 'Lift', tram = 'Tram',
    portal = 'Portal', passage = 'Go through', teleport = 'Teleport'}
C.TIMED = {boat = true, zeppelin = true, tram = true, lift = true}   -- its wait for the departure is in its time
local tripMem = {}
function C.tripMemory() return tripMem end
-- The legs that left the front of the list since the last look are done; a new plan with no leg in common is no step.
local function remember(out, key)
    if tripMem.key ~= key then tripMem = {key = key, start = out.left, done = {}, prev = {}, full = {}} end
    local m = tripMem
    for _, l in ipairs(out.legs) do
        if not m.full[l.text] or l.seconds > m.full[l.text] then m.full[l.text] = l.seconds end
    end
    local first = out.legs[1] and out.legs[1].text
    local j
    for k, p in ipairs(m.prev) do if p.text == first then j = k; break end end
    if j and j > 1 then
        for k = 1, j - 1 do
            local p = m.prev[k]
            m.done[#m.done + 1] = {mode = p.mode, text = p.text, seconds = m.full[p.text] or p.seconds}
        end
        while #m.done > C.TRIP_DONE do table.remove(m.done, 1) end
    end
    m.prev = out.legs
    if out.left > (m.start or 0) then m.start = out.left end
    out.done = m.done
    out.part = (m.start and m.start > 0) and math.max(0, math.min(1, 1 - out.left / m.start)) or 0
end
function C.tripInfo()
    local ours = NS.Route and NS.Route.ourTrip and NS.Route.ourTrip()                       -- JOURNEY-09: our legs
    if ours then return ours end
    local api = NS.Route and NS.Route.api and NS.Route.api()
    if not (api and type(api.Journey) == 'function') then return nil end
    local ok, j = pcall(api.Journey)
    if not (ok and type(j) == 'table' and type(j.legs) == 'table' and #j.legs > 0) then return nil end
    if NS.Route.pinTrip and NS.Route.pinTrip(j) then return nil end                 -- ROUTE-20c: its trip to our pin
    local g = type(j.goal) == 'table' and j.goal or {}
    local out = {goal = g.title and tostring(g.title) or 'your stop', left = tonumber(j.secondsLeft) or 0, legs = {}}
    for i, leg in ipairs(j.legs) do
        leg = type(leg) == 'table' and leg or {}
        out.legs[i] = {mode = tostring(leg.mode or ''), text = tostring(leg.text or ''), seconds = tonumber(leg.seconds) or 0}
    end
    remember(out, string.format('%s|%s|%.3f|%.3f', out.goal, tostring(g.map), tonumber(g.x) or 0, tonumber(g.y) or 0))
    return out
end
function C.tripClock(sec)
    sec = math.max(0, math.floor((tonumber(sec) or 0) + 0.5))
    return string.format('%d:%02d', math.floor(sec / 60), sec % 60)
end
function C.tripTime(sec)
    sec = math.max(0, math.floor((tonumber(sec) or 0) + 0.5))
    if sec < 60 then return sec .. ' s' end
    return math.ceil(sec / 60) .. ' min'
end
function C.tripHead(t) return 'To ' .. t.goal .. ' · ' .. C.tripTime(t.left) .. ' left' end
-- A chip's words: "Walk 2 min"; a boat (zeppelin, tram, lift) under way with a clock, "Boat 6:48" (its own words, "Boat
-- to Auberdine", are the companion's line above).
function C.chipWords(leg, now)
    local word = C.MODE_WORD[leg.mode] or (leg.text ~= '' and leg.text) or 'Go'
    if now and C.TIMED[leg.mode] then return word .. ' ' .. C.tripClock(leg.seconds) end
    return word .. ' ' .. C.tripTime(leg.seconds)
end
function C.stopWord(goal)
    goal = tostring(goal or '')
    if #goal <= 14 then return goal end
    local first = goal:match('^(%S+)')
    if first and #first >= 4 and #first <= 14 then return first end
    return goal:sub(1, 12) .. '...'
end
-- The strip's chips in order: {text, state = done/now/next/stop}.
function C.tripChips(t)
    local out = {}
    for _, l in ipairs(t.done or {}) do out[#out + 1] = {text = C.chipWords(l), state = 'done'} end
    for i, l in ipairs(t.legs) do out[#out + 1] = {text = C.chipWords(l, i == 1), state = i == 1 and 'now' or 'next'} end
    out[#out + 1] = {text = C.stopWord(t.goal), state = 'stop'}
    return out
end
C.CHIP_LOOK = {done = {bg = {1, 1, 1, 0.05}, fg = {0.49, 0.53, 0.57}}, now = {bg = {0.31, 0.64, 1, 0.26}, fg = {1, 1, 1}},
    next = {bg = {1, 1, 1, 0.06}, fg = {0.66, 0.69, 0.74}}, stop = {bg = {0.31, 0.64, 1, 0.16}, fg = {0.62, 0.82, 1}},
    more = {bg = {1, 1, 1, 0}, fg = {0.55, 0.58, 0.62}}}
-- The trip's words, chips and bar, drawn again as they move (the layout only when the trip comes or goes).
function C.drawTrip(t)
    local T, f = W.trip, W.frame
    if not (T and t and f and T.top) then return end
    T.head:SetText(C.tripHead(t))
    local avail = C.WIDTH - 20
    local function wide(text)
        T.measure:SetText(text)
        return (tonumber((T.measure:GetStringWidth())) or (#text * 6)) + 12
    end
    local chips = C.tripChips(t)
    local total = -C.TRIP_GAP
    for _, ch in ipairs(chips) do ch.w = wide(ch.text); total = total + ch.w + C.TRIP_GAP end
    while total > avail and chips[1] and chips[1].state == 'done' do                -- the done ones give way first
        total = total - chips[1].w - C.TRIP_GAP
        table.remove(chips, 1)
    end
    local moreW = wide('+9')
    local x, shown = 10, 0
    local function paint(w, ch, at)
        local look = C.CHIP_LOOK[ch.state] or C.CHIP_LOOK.next
        w.bg:ClearAllPoints()
        w.bg:SetPoint('TOPLEFT', f, 'TOPLEFT', at, T.top - 1)
        w.bg:SetWidth(ch.w)
        w.bg:SetColorTexture(look.bg[1], look.bg[2], look.bg[3], look.bg[4])
        w.bg:Show()
        w.text:SetText(ch.text)
        tint(w.text, look.fg)
        w.text:ClearAllPoints()
        w.text:SetPoint('LEFT', w.bg, 'LEFT', 6, 0)
        w.text:Show()
        if ch.state == 'done' then
            w.strike:ClearAllPoints()
            w.strike:SetPoint('LEFT', w.bg, 'LEFT', 5, 0)
            w.strike:SetWidth(math.max(1, ch.w - 10))
            w.strike:Show()
        else
            w.strike:Hide()
        end
    end
    T.shown = {}
    for i, ch in ipairs(chips) do
        local room = avail + 10 - x - (i == #chips and 0 or (moreW + C.TRIP_GAP))
        if shown >= C.TRIP_CHIPS or (ch.w > room and ch.state ~= 'now') then break end
        shown = shown + 1
        paint(T.chips[shown], ch, x)
        T.shown[shown] = {text = ch.text, state = ch.state}
        x = x + ch.w + C.TRIP_GAP
    end
    local left = #chips - shown
    if left > 0 then
        shown = shown + 1
        paint(T.chips[shown], {text = '+' .. left, state = 'more', w = moreW}, x)
        T.shown[shown] = {text = '+' .. left, state = 'more'}
    end
    for i = shown + 1, #T.chips do
        local w = T.chips[i]
        w.bg:Hide(); w.text:Hide(); w.strike:Hide()
    end
    local part = tonumber(t.part) or 0
    T.part = part
    if part > 0 then T.bar:SetWidth(math.max(1, avail * part)); T.bar:Show() else T.bar:Hide() end
end

function C.layout(force)
    if not W.frame then return end
    local folded = own().folded and true or false
    local n = folded and 0 or math.min(C.ROWS, math.max(#rows(), 1))
    local more = not folded and #rows() > C.ROWS
    -- UI-19 (11-18: "when i click hide i still want to see the arrow and text block, hide should just hide the list"):
    -- folded, only the rows go; the arrow and its lines, the farm line and the town's foot stay (and the NOW card)
    local arrowOn = NS.Arrow.hasSomething(C.arrowRow())
    local foot = (S.errands and S.errands.inTown) or false
    local farmOn = farming()
    local card = C.cardInfo(C.buttonRow())
    local nObj, storyOn, xpOn = #card.objs, card.story ~= nil, C.xpInfo() ~= nil
    local names = {}                                                    -- QUEST-18c: a new wording lays it out again
    for _, ob in ipairs(card.objs) do names[#names + 1] = tostring(ob.name or '') end
    local partnerText = C.partnerText()                                           -- QUEST-18d
    local trip = C.tripInfo()                                                     -- QUEST-18e
    local tripShape = trip and 'trip' or 'none'                                   -- UI-58: one strip, one height
    S.tripShape = tripShape
    local quickOn = W.quick ~= nil and W.quick:IsShown()                               -- UI-61
    local shape = table.concat({tostring(folded), n, tostring(more), tostring(arrowOn), tostring(foot), tostring(farmOn),
        nObj, tostring(storyOn), tostring(xpOn), table.concat(names, '/'), tostring(partnerText), tripShape,
        tostring(quickOn)}, '|')
    if shape == S.shape and not force then return end
    if inCombat() then S.layoutPending = true; return end
    S.layoutPending, S.shape = false, shape
    local f, y = W.frame, -4
    local function at(w, x, dy) w:ClearAllPoints(); w:SetPoint('TOPLEFT', f, 'TOPLEFT', x, dy) end
    W.head:ClearAllPoints(); W.head:SetPoint('TOPLEFT', 4, y); W.head:SetPoint('TOPRIGHT', -4, y)
    y = y - C.HEAD_H - 2
    W.foldText:SetText(folded and '+' or '-')                                       -- UI-55: + and -
    -- QUEST-18b: the XP line
    showAll({W.xpBg, W.xpFill, W.xpLeft, W.xpRight, W.xpBtn}, xpOn)
    if xpOn then
        W.xpBtn:ClearAllPoints(); W.xpBtn:SetPoint('TOPLEFT', f, 'TOPLEFT', 6, y); W.xpBtn:SetPoint('RIGHT', f, 'RIGHT', -6, 0)
        W.xpBg:ClearAllPoints(); W.xpBg:SetPoint('TOPLEFT', f, 'TOPLEFT', 8, y - 1); W.xpBg:SetPoint('TOPRIGHT', f, 'TOPRIGHT', -8, y - 1)
        at(W.xpFill, 8, y - 1)
        at(W.xpLeft, 8, y - 5)
        W.xpRight:ClearAllPoints(); W.xpRight:SetPoint('TOPRIGHT', f, 'TOPRIGHT', -8, y - 5)
        y = y - C.XP_H
    end
    W.farm:ClearAllPoints()
    if farmOn then W.farm:SetPoint('TOPLEFT', 4, y); W.farm:Show(); y = y - C.FARM_H else W.farm:Hide() end
    -- QUEST-18b: the NOW card
    local top = y - 2
    y = top - 6
    at(W.nowLabel, 12, y)
    W.nowLabel:SetPoint('RIGHT', f, 'RIGHT', -12, 0)
    y = y - C.NOW_H
    W.arrow:ClearAllPoints()
    if arrowOn then
        if W.arrow.SetWidth then W.arrow:SetWidth(C.WIDTH - 20) end
        W.arrow:SetPoint('TOPLEFT', 8, y); W.arrow:Show(); y = y - C.ARROW_H
    else W.arrow:Hide() end
    -- QUEST-18c (11-24: "i like the full wording"): an objective's words in full on their own line (two at most), its bar
    -- and count under them
    for k, o in ipairs(W.objs) do
        local on = k <= nObj
        showAll({o.label, o.count, o.bg, o.fill}, on)
        if on then
            at(o.label, 14, y - 2)
            o.label:SetWidth(C.WIDTH - 28)
            if o.label.SetWordWrap then o.label:SetWordWrap(true) end
            if o.label.SetMaxLines then o.label:SetMaxLines(2) end
            o.label:SetText(names[k] or '')
            local h = tonumber(o.label.GetStringHeight and o.label:GetStringHeight()) or C.OBJ_TEXT_H
            h = math.max(C.OBJ_TEXT_H, math.min(h, 2 * C.OBJ_TEXT_H))
            y = y - h - 3
            o.count:ClearAllPoints(); o.count:SetPoint('TOPRIGHT', f, 'TOPRIGHT', -14, y + 3)
            o.bg:ClearAllPoints(); o.bg:SetPoint('TOPLEFT', f, 'TOPLEFT', 14, y - 1)
            o.bg:SetPoint('TOPRIGHT', f, 'TOPRIGHT', -56, y - 1)
            at(o.fill, 14, y - 1)
            y = y - C.OBJ_BAR_H
        end
    end
    showAll({W.storyText, W.storyBg, W.storyFill}, storyOn)
    if storyOn then
        at(W.storyText, 14, y - 3)
        W.storyText:SetPoint('RIGHT', f, 'RIGHT', -14, 0)
        W.storyBg:ClearAllPoints(); W.storyBg:SetPoint('TOPLEFT', f, 'TOPLEFT', 14, y - 17)
        W.storyBg:SetPoint('TOPRIGHT', f, 'TOPRIGHT', -14, y - 17)
        at(W.storyFill, 14, y - 17)
        y = y - C.STORY_H
    end
    y = y - 4
    W.button:SetWidth(C.WIDTH - 24)
    W.button:ClearAllPoints(); W.button:SetPoint('TOPLEFT', 12, y); y = y - C.BUTTON_H - 8
    if quickOn then                                                                   -- UI-61: the quick button
        W.quick:ClearAllPoints(); W.quick:SetPoint('TOPLEFT', 12, y + 4); y = y - C.QUICK_H - 4
    end
    W.card:ClearAllPoints()
    W.card:SetPoint('TOPLEFT', f, 'TOPLEFT', 6, top)
    W.card:SetPoint('BOTTOMRIGHT', f, 'TOPRIGHT', -6, y + 2)
    y = y - 4
    -- QUEST-18d: partner mode, one line under the NOW card
    if partnerText then
        W.partner:SetText(partnerText)
        at(W.partner, 10, y - 1)
        W.partner:SetPoint('RIGHT', f, 'RIGHT', -8, 0)
        W.partner:Show()
        y = y - C.PARTNER_H
    else
        W.partner:Hide()
    end
    -- QUEST-18e, UI-58: the trip under way: its header, the strip of legs, the bar
    local T = W.trip
    if trip then
        at(T.head, 10, y - 1); T.head:SetPoint('RIGHT', f, 'RIGHT', -8, 0); T.head:Show()
        y = y - C.TRIP_HEAD_H
        T.top = y
        y = y - C.TRIP_CHIP_H - 2
        T.barBg:ClearAllPoints(); T.barBg:SetPoint('TOPLEFT', f, 'TOPLEFT', 10, y); T.barBg:SetWidth(C.WIDTH - 20)
        T.barBg:Show()
        T.bar:ClearAllPoints(); T.bar:SetPoint('TOPLEFT', f, 'TOPLEFT', 10, y)
        y = y - C.TRIP_BAR_H
        C.drawTrip(trip)
        y = y - 4
    else
        T.head:Hide(); T.barBg:Hide(); T.bar:Hide(); T.top = nil
        for _, w in ipairs(T.chips) do w.bg:Hide(); w.text:Hide(); w.strike:Hide() end
    end
    -- NEXT and the rows
    if n > 0 then at(W.nextLabel, 8, y - 2); W.nextLabel:Show(); y = y - C.NEXT_H else W.nextLabel:Hide() end
    for i, w in ipairs(W.rows) do
        w.frame:ClearAllPoints()
        if i <= n then w.frame:SetPoint('TOPLEFT', 4, y); w.frame:Show(); y = y - C.ROW_H else w.frame:Hide() end
    end
    W.more:ClearAllPoints()
    if more then W.more:SetPoint('TOPLEFT', 4, y); W.more:Show(); y = y - C.MORE_H else W.more:Hide() end
    W.foot:ClearAllPoints()
    if foot then W.foot:SetPoint('TOPLEFT', 4, y); W.foot:Show(); y = y - C.FOOT_H else W.foot:Hide() end
    W.status:ClearAllPoints(); W.status:SetPoint('TOPLEFT', f, 'TOPLEFT', 8, y - 2); W.status:SetPoint('RIGHT', f, 'RIGHT', -6, 0)
    y = y - C.STATUS_H
    f:SetHeight(-y + 4)
end

-- QUEST-18b: what the NOW card holds for a row: a quest's objectives ({name, have, need, done}), its title and, when the
-- quest is a step of a zone story (QUEST-17a), the story: {name (its finale), done, steps}.
function C.cardInfo(row)
    local out = {objs = {}}
    local s = row and row.steps and row.steps[1]
    if not (s and s.quest and (row.kind == 'quest-obj' or row.kind == 'quest-turnin')) then return out end
    for i, o in ipairs(type(s.objs) == 'table' and s.objs or {}) do
        if i <= C.OBJ_MAX then out.objs[i] = o end
    end
    out.quest, out.title = s.quest, s.questTitle
    local QD = NS.QData
    local st = QD and QD.loaded() and QD.storiesOf(s.quest)[1]
    if st then
        local done = NS.QuestsDone and NS.QuestsDone.set() or {}
        local k = 0
        for _, q in ipairs(st.steps) do if done[q] then k = k + 1 end end
        local fin = QD.quest(st.finale)
        out.story = {name = fin and fin.n or '?', done = k, steps = #st.steps}
    end
    return out
end

-- QUEST-18b: his experience: {pct to the next level, level, rate an hour (the pace log) or nil}; nil when unreadable.
function C.xpInfo()
    local cur, max, lvl = G.call('UnitXP', 'player'), G.call('UnitXPMax', 'player'), G.call('UnitLevel', 'player')
    local ok, pct = pcall(function() return cur / max end)
    if not ok or type(pct) ~= 'number' or pct ~= pct or pct < 0 or pct > 1 then return nil end
    return {pct = pct, lvl = tonumber(lvl), rate = NS.Pace and NS.Pace.rate and NS.Pace.rate() or nil}
end

local function commas(n)
    local s = tostring(math.floor(n))
    while true do
        local k
        s, k = s:gsub('^(%d+)(%d%d%d)', '%1,%2')
        if k == 0 then return s end
    end
end
C.commas = commas

local function fillTo(t, width, frac)
    t:SetWidth(math.max(1, width * math.max(0, math.min(1, frac))))
end

-- QUEST-17d: the quest mode's name.
function C.modeName()
    local m = NS.QuestRoute and NS.QuestRoute.mode() or 'auto'
    return m == 'story' and 'Story' or (m == 'speed' and 'Speed' or 'Auto')
end

function C.drawXp()
    local x = C.xpInfo()
    if not x then return end
    W.xpLeft:SetText(string.format('%d%% to %s · %s', math.floor(x.pct * 100), x.lvl and (x.lvl + 1) or 'the next level',
        C.modeName()))
    W.xpRight:SetText(x.rate and (commas(x.rate) .. ' XP an hour') or '')
    fillTo(W.xpFill, C.WIDTH - 16, x.pct)
end

function C.nowText(row, info)
    local clock = C.timerText(row)                                         -- QUEST-25
    return (info.title and ('NOW · ' .. tostring(info.title)) or 'NOW') .. (clock and (' · ' .. clock) or '')
end
function C.drawCard(row)
    local info = C.cardInfo(row)
    S.cardRow, S.cardTitle = row, info.title
    W.nowLabel:SetText(C.nowText(row, info))
    local barW = C.WIDTH - 14 - 56                                     -- QUEST-18c: the bar under its words
    for k, o in ipairs(W.objs) do
        local ob = info.objs[k]
        if ob then
            o.label:SetText(tostring(ob.name or ''))
            local have, need = tonumber(ob.have), tonumber(ob.need)
            o.count:SetText((have and need) and (have .. '/' .. need) or (ob.done and 'done' or ''))
            local frac = ob.done and 1 or ((have and need and need > 0) and have / need or 0)
            fillTo(o.fill, barW, frac)
            local c = ob.done and C.DONE or C.CARD
            o.fill:SetColorTexture(c[1], c[2], c[3], 1)
            tint(o.label, ob.done and GREY or SOFT)
        end
    end
    if info.story then
        local st = info.story
        W.storyText:SetText('Story · ' .. tostring(st.name) .. ' · ' .. st.done .. ' of ' .. st.steps)
        fillTo(W.storyFill, C.WIDTH - 28, st.steps > 0 and st.done / st.steps or 0)
    end
end

---------------------------------------------------------------------------------------------------
-- Drawing.

-- The rows shown: ten from the scroll offset, kept within the list.
local function visible()
    local list = rows()
    S.offset = math.max(0, math.min(S.offset, #list - C.ROWS))
    local out = {}
    for i = 1, math.min(C.ROWS, #list - S.offset) do out[i] = list[S.offset + i] end
    return out, S.offset, #list - S.offset - #out
end
C.visible = visible

-- UI-60 (11-26: "if i'm out questing i don't wanna see something go train for spells ... maybe you just make me awre that
-- i have new spells to learn?"; "1. fine. 2. anywhere with a class trainer. 3. start trip"): what training waits for him
-- (the plan's training reminders, TRAIN-01, TRAIN-12, TRAIN-13): {count, cost, short, level, class, pet, rems}, or nil.
C.SPELL_ICON = 'Interface\\Icons\\INV_Misc_Book_09'
NS.Store.KINDS.trainTold = 'character'          -- UI-60: {level}: the level whose new spells were said in chat
function C.spellsDue()
    local me = G.charKey()
    local out = {count = 0, cost = 0, short = false, rems = {}}
    for _, r in ipairs(NS.plan and NS.plan.reminders or {}) do
        if r.kind == 'train' and r.book and (r.char == nil or r.char == me) then       -- not a recipe's lesson
            local n = type(r.lessons) == 'table' and #r.lessons or 0
            out.count = out.count + math.max(1, n)
            out.cost = out.cost + (tonumber(r.cost) or 0)
            if r.waiting then out.short = true end
            out.rems[#out.rems + 1] = r
            if r.id == 'train-class' then out.class, out.level = r, tonumber(r.level) end
            if r.id == 'train-pet' then out.pet = r end
        end
    end
    return out.count > 0 and out or nil
end
function C.drawSpells()
    local b = W.spells
    if not b then return end
    local d = C.spellsDue()
    S.spellsShown = d
    if not d then
        b:SetWidth(1); b.icon:Hide(); b.count:SetText('')
        if b.EnableMouse then b:EnableMouse(false) end
        return
    end
    b:SetWidth(22); b.icon:Show(); b.count:SetText(tostring(d.count))
    tint(b.count, d.short and RED or WHITE)
    if b.EnableMouse then b:EnableMouse(true) end
    pcall(C.spellsNotice, d)
end
-- One chat line when a level brings new class spells (said once for that level, kept over a /reload).
function C.spellsNotice(d)
    local r = d.class
    if not (r and d.level and NS.store) then return end
    local key = G.charKey()
    local told = NS.store:get('trainTold', key)
    if type(told) == 'table' and (tonumber(told.level) or 0) >= d.level then return end
    NS.store:set('trainTold', key, {level = d.level})
    local names = type(r.lessons) == 'table' and #r.lessons > 0 and table.concat(r.lessons, ', ') or 'new spells'
    C.say(string.format('New spells at level %d: %s · %s. The spell book at the top of the companion takes you to a trainer.',
        d.level, names, U.money(tonumber(r.cost) or 0)))
end
function C.spellTip(owner)
    local d = S.spellsShown
    if not d then return end
    GameTooltip:SetOwner(owner, 'ANCHOR_BOTTOM')
    GameTooltip:AddLine(d.level and ('New spells to learn (level ' .. d.level .. ')') or 'Training to learn', 1, 0.82, 0)
    for _, r in ipairs(d.rems) do GameTooltip:AddLine(tostring(r.why or r.text), 1, 1, 1, true) end
    if d.short then GameTooltip:AddLine('Not enough gold yet: the trip waits until you have it.', 1, 0.35, 0.3, true) end
    GameTooltip:AddLine('Click: go to the nearest trainer.', 0.7, 0.7, 0.7, true)
    GameTooltip:Show()
end
function C.goTrain()
    local d = S.spellsShown
    if not (d and NS.Find and NS.Find.go) then return end
    GameTooltip:Hide()
    if d.class or not d.pet then return NS.Find.go('class') end
    return NS.Find.go('pet')
end

function C.refresh()
    if W.menu and W.menu:IsShown() then pcall(C.drawMenu) end                    -- UI-55b: its states
    pcall(C.lockCheck)                                                               -- ROUTE-22: its row done
    if not W.frame then return end
    local want = C.wanted()
    if not inCombat() then if want then W.frame:Show() else W.frame:Hide() end end
    if not want then return end
    W.title:SetText(C.headerText())
    if W.stop then                                                                   -- FARM-04a
        local on = C.farmingAny()
        W.stopText:SetText(on and 'Stop' or '')
        W.stop:SetWidth(on and 30 or 1)
        if W.stop.EnableMouse then W.stop:EnableMouse(on) end
    end
    pcall(C.drawSpells)                                                              -- UI-60
    local shown, above, below = visible()
    local brow = C.buttonRow()
    local here = NS.Pos and NS.Pos.read() or nil
    for i, w in ipairs(W.rows) do
        local r = shown[i]
        w.row = r or false
        if r then
            w.label:SetText(r.title or '')
            w.rightNow = C.rightText(r, here)
            w.right:SetText(w.rightNow)
            local picked = brow and r.id == brow.id
            local aimed = S.aim == r.id
            local ind = r.indent and C.INDENT or 4                                      -- QUEST-13q: her rows under it
            if w.ind ~= ind then
                w.ind = ind
                w.label:ClearAllPoints()
                w.label:SetPoint('LEFT', ind, 0)
                w.label:SetPoint('RIGHT', w.right, 'LEFT', -6, 0)
            end
            if r.section then tint(w.label, C.PARTNER_BLUE); tint(w.right, SOFT)        -- QUEST-13q: "Catch up: Lenna"
            elseif r.catch then tint(w.label, C.CATCH_SOFT); tint(w.right, GREY)
            elseif greyed(r) or C.skippedText(r) then tint(w.label, GREY); tint(w.right, GREY)   -- MAIL-20a, UI-40: greyed in place
            elseif r.urgent then tint(w.label, RED); tint(w.right, SOFT)
            elseif picked then tint(w.label, ACCENT); tint(w.right, SOFT)
            else tint(w.label, WHITE); tint(w.right, SOFT) end
            if picked or aimed then w.hl:Show() else w.hl:Hide() end
        elseif i == 1 then
            if w.ind ~= 4 then
                w.ind = 4
                w.label:ClearAllPoints(); w.label:SetPoint('LEFT', 4, 0); w.label:SetPoint('RIGHT', w.right, 'LEFT', -6, 0)
            end
            w.label:SetText(S.errands and 'Nothing to do.' or 'Getting your list ready...')
            tint(w.label, SOFT)
            w.right:SetText('')
            w.hl:Hide()
        else
            w.label:SetText(''); w.right:SetText(''); w.hl:Hide()
        end
    end
    W.moreText:SetText(C.moreText(above, below))
    for _, w in ipairs(W.rows) do                                               -- QUEST-18b: a quest row's progress
        local st = w.row and w.row.steps and w.row.steps[1]
        local pr = st and st.prog
        if pr and tonumber(pr[1]) and tonumber(pr[2]) and pr[2] > 0 then
            fillTo(w.pfill, C.WIDTH - 14, pr[1] / pr[2])
            w.pbg:Show(); w.pfill:Show()
        else
            w.pbg:Hide(); w.pfill:Hide()
        end
    end
    C.drawXp()
    C.drawCard(brow)
    C.drawButton(brow)
    W.footText:SetText((S.errands and S.errands.inTown) and C.footText() or '')
    if S.status and now() - S.statusAt >= C.STATUS_SECONDS then S.status = nil end
    W.status:SetText(G.flying() and C.FLYING or S.status or '')                      -- UI-45
    local steady = C.steadyRow()
    S.following = steady
    if NS.Arrow then NS.Arrow.follow(steady) end
    -- ROUTE-02: what the arrow follows routes by itself (UI-42's settled row, so a flash never re-routes): a far farm
    -- spot; in his town our waypoint on the arrow's place (ROUTE-13)
    if NS.Route then
        pcall(NS.Route.auto, steady, S.errands)
        pcall(NS.Route.townLead, steady, S.errands)
    end
    if NS.Plates then pcall(NS.Plates.refresh) end                                  -- ROUTE-14: the numbers overhead
    pcall(C.logTrip, steady)
    C.layout()
    C.drawFarm(true)                                                                 -- FARM-28: once it is laid out
end

-- On the tick: a place waiting out C.ARROW_SETTLE takes the arrow once it has, and a leg is logged once
-- it has led C.TRIP_SETTLE.
function C.settleTick()
    pcall(C.lockCheck)                                                               -- ROUTE-22: its row done
    local steady = C.steadyRow()
    if steady ~= S.following then
        S.following = steady
        if NS.Arrow then NS.Arrow.follow(steady) end
        if NS.Plates then pcall(NS.Plates.refresh) end                              -- ROUTE-14: the bright one moved
    end
    if NS.Route then                                                       -- ROUTE-02, ROUTE-13
        pcall(NS.Route.auto, steady, S.errands)
        pcall(NS.Route.townLead, steady, S.errands)
    end
    pcall(C.logTrip, steady)
end

-- UI-42a: the arrow changes place only once the new place has led for C.ARROW_SETTLE while the old row is still on
-- the list (11-17: after a buy or a mail the plan catches up a moment later, and the arrow flicked to
-- "Buy 11 Crawler Claw" at the house for a second, or between three vendors as he walked).
C.ARROW_SETTLE = 1.0
-- UI-42e (11-22, his partner at Therum Deepforge: the arrow went to the bank 500 yd off and back three times in a minute
-- while she crafted, the craft greyed a moment between casts): at a craft's station, while that craft is on the list,
-- the arrow waits 8 s (ours) before it leads anywhere else; a craft done leaves the list and the arrow moves at once
C.CRAFT_SETTLE = 8
-- UI-42d (11-19, Ashgrove filled a crate at the bank and the arrow sent him to the house, then back to the bank for the
-- sealed crate a moment later; the mailbox and the bank flicked the same way): the row he stands at gone and the plan
-- not caught up with what he just did (its rev under the store's), the arrow stays at that place up to C.CATCH_UP s.
C.CATCH_UP = 6
local followed, cand, candAt, holdAt
local function placeOf(row) return row and tostring(row.placeName or row.stop or row.id) or nil end
function C.steadyRow()
    local row = C.arrowRow()
    local picked = (S.aim and rowById(S.aim)) or (S.pick and rowById(S.pick))   -- his own pick: at once
    if picked or not row or not followed or placeOf(row) == placeOf(followed) then
        followed, cand, holdAt = row, nil, nil
        return row
    end
    local key = placeOf(row)
    if cand ~= key then cand, candAt = key, now() end
    local old = followed.id and rowById(followed.id)
    if not old then
        local stale = NS.store and NS.planRev and NS.planRev < NS.store:rev()
        if stale and followed.place and not C.away(followed) then
            holdAt = holdAt or now()
            if now() - holdAt < C.CATCH_UP then return followed end
        end
    end
    holdAt = nil
    local settle = (old and old.kind == 'craft' and not C.away(old)) and C.CRAFT_SETTLE or C.ARROW_SETTLE   -- UI-42e
    if not old or now() - candAt >= settle then
        followed, cand = row, nil
        return row
    end
    return old
end

-- UI-42 (a read-out, 11-17: "look at my trip history. its like bank > ah > bank > vendor > bank > trainer >
-- bank > trainer"): each time the arrow leads to a new place, where, which row and why, in the saved file.
local lastTrip, tripKey, tripAt
C.TRIP_SETTLE = 1.5        -- a leg is logged once it has led this long (a moment's flash is no trip)
function C.logTrip(row)
    if not (row and NS.store) then return end
    -- UI-42f (11-24: "Take Hillman's Shoulders" logged twice for one walk, a /reload between): the last leg logged for
    -- this character is read back from the log after a reload
    if lastTrip == nil then
        lastTrip = false
        local items = NS.store:log('trips') or {}
        for i = #items, 1, -1 do
            local t = items[i]
            if t.char == G.charKey() then lastTrip = tostring(t.place) .. '|' .. tostring(t.title); break end
        end
    end
    local place = row.placeName or (row.stop ~= 'here' and row.stop) or nil
    if not place then return end
    local key = tostring(place) .. '|' .. tostring(row.title)
    if key == lastTrip then tripKey = nil; return end
    if tripKey ~= key then tripKey, tripAt = key, now(); return end
    if now() - tripAt < C.TRIP_SETTLE then return end
    local samePlace = lastTrip and lastTrip:sub(1, #tostring(place) + 1) == tostring(place) .. '|'
    lastTrip = key
    if samePlace then return end                       -- a new row at the same place is no new trip
    local here = NS.Pos and NS.Pos.read and NS.Pos.read() or {}
    -- UI-42c (11-19, Ashgrove's crates taken, filled and banked over three bank visits, which the log could not explain):
    -- the stop's other rows and the row done where he stands are logged with it
    local also, atFeet = {}, nil
    for _, r in ipairs(S.errands and S.errands.rows or {}) do
        if r ~= row and r.stop == row.stop and #also < 4 then
            also[#also + 1] = tostring(r.title) .. (r.grey and ' [grey]' or '')
        elseif r.stop == 'here' and not atFeet then
            atFeet = tostring(r.title) .. (r.grey and ' [grey]' or '')
        end
    end
    NS.store:append('trips', {char = G.charKey(), place = tostring(place), title = tostring(row.title),
        kind = row.kind, rule = row.rule, why = row.why and tostring(row.why):sub(1, 160) or nil,
        dist = row.dist and math.floor(row.dist) or nil, from = here.sub or here.zone,
        left = S.errands and S.errands.header or nil,
        also = #also > 0 and table.concat(also, '; ') or nil, here = atFeet})
end

-- FARM-28: the farm panel's lines (Game/Farm.lua FG.panel), at most once a second unless a loot moved them; the
-- goal line turns green once it is reached.
local farmAt
function C.farmDirty() farmAt = nil end
function C.drawFarm(force)
    if not (W.farm and W.farm:IsShown()) then return end
    if not force and farmAt and now() - farmAt < C.FARM_EVERY then return end
    farmAt = now()
    local FG = NS.Farming
    local ok, lines, done = false, nil, false
    if FG and FG.panel then ok, lines, done = pcall(FG.panel) end
    for i, fs in ipairs(W.farmLines) do fs:SetText(ok and lines and lines[i] or '') end
    tint(W.farmLines[1], done and {0.4, 0.85, 0.4} or GOLD)
end

-- CRATE-14d (11-27: "the todo button for filling waylaid crates is not opening my bags at the same time for me"): a
-- press on a crate's fill opens the bags, once a press (its down and up halves are one), even after he closed them;
-- in gamepad style a chat line instead (OTHER-14f).
C.FILL_OPEN_GAP = 1         -- seconds: the two halves of one press (ours)
function C.fillBags(row)
    if inCombat() or (S.fillOpenAt and now() - S.fillOpenAt < C.FILL_OPEN_GAP) then return end
    S.fillOpenAt = now()
    if G.gamepadUI() then
        G.say('Open your bags to ' .. tostring(row.title):gsub('^Fill', 'fill') .. '.')
        return
    end
    local open = rawget(_G, 'OpenAllBags')
    if type(open) == 'function' then pcall(open) end
end

-- The button's words and colour from the actions builder (NS.Act.label): ready, busy or grey.
function C.drawButton(row)
    local text, state
    if row then
        if NS.Act and NS.Act.label then text, state = call(NS.Act.label, row) end
        text, state = text or row.title, state or 'ready'
        -- CRATE-14b (11-19: "when you have me fill a waylaid crate, automatically open my bags for me"): the bags open
        -- once when the button turns to a crate's fill (closed again by him, they stay closed for that crate)
        -- CRATE-14c (11-19: "click to fill a crate, which didn't open my bags automatically"; at the bank the button led
        -- with the put): any crate's fill on the list where he stands opens them, once a crate
        local fill
        for _, r in ipairs(rows()) do
            if r.kind == 'fill' and not r.grey and (r.stop == 'here' or not C.away(r)) then fill = r; break end
        end
        if fill and not inCombat() then
            local key = tostring(fill.id) .. '|' .. tostring(fill.steps and fill.steps[1] and fill.steps[1].stack or '')
            if S.bagsOpenedFor ~= key then
                S.bagsOpenedFor = key
                local open = rawget(_G, 'OpenAllBags')
                if G.gamepadUI() then                                       -- OTHER-14f: he opens them
                    G.say('Open your bags to ' .. tostring(fill.title):gsub('^Fill', 'fill') .. '.')
                elseif type(open) == 'function' then pcall(open) end
            end
        end
    else
        local e = S.errands
        text, state = (e and e.caughtUp and e.inTown) and ('Caught up ' .. C.CHECK) or 'Nothing to do', 'grey'
    end
    W.buttonText:SetText((W.work and W.work:IsShown()) and C.WORKING or text or '')          -- UI-52a
    if state == 'ready' then
        W.buttonBg:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 1)
        tint(W.buttonText, INK)
    elseif state == 'busy' then
        W.buttonBg:SetColorTexture(0.25, 0.42, 0.60, 1)
        tint(W.buttonText, WHITE)
    else
        W.buttonBg:SetColorTexture(MUTED[1], MUTED[2], MUTED[3], 0.9)
        tint(W.buttonText, SOFT)
    end
    S.buttonText, S.buttonState = text, state
    -- The border (FIELD-05, FIGHT-18a): the poison row pulses orange, an urgent row (the ammo) red.
    local poison = row and (row.kind == 'poison' or row.flash) and true or false
    local urgent = row and row.urgent and true or false
    S.flashing = poison or urgent
    S.glowColor = poison and 'orange' or (urgent and 'red') or nil
    if poison then
        W.glow:SetColorTexture(FLASH[1], FLASH[2], FLASH[3], 1); W.glow:Show()
    elseif urgent then
        W.glow:SetColorTexture(RED[1], RED[2], RED[3], 1); W.glow:Show()
    else
        W.glow:Hide()
    end
    S.urgent = row and row.urgent and true or false
    if not inCombat() then C.applySecure(row) end
    pcall(C.drawQuick)                                                                -- UI-61
end

-- UI-61: the quick button: its row's words and item icon, "+N" more waiting; hidden with nothing (not in a fight:
-- a secure button's showing waits for its end).
C.QUICK_ICON = 'Interface\\Icons\\INV_Misc_Gear_01'
function C.drawQuick()
    local qb = W.quick
    if not qb then return end
    local r = C.quickRow()
    S.quickShown = r and r.id or nil
    if not r then
        S.quickGlow, S.quickText = nil, nil
        qb.glow:Hide()
        if not inCombat() and qb:IsShown() then qb:Hide(); C.layout() end
        return
    end
    local text = r.title
    if NS.Act and NS.Act.label then
        local t = call(NS.Act.label, r)
        if type(t) == 'string' and t ~= '' then text = t end
    end
    qb.text:SetText(text or '')
    local n = C.quickCount() - 1
    qb.more:SetText(n > 0 and ('+' .. n) or '')
    local st = r.steps and r.steps[1]
    local item = r.item or (st and st.item)
    local icon = item and (G.call('C_Item.GetItemIconByID', U.itemId(item) or item) or G.call('GetItemIcon', U.itemId(item) or item))
    qb.icon:SetTexture(icon or C.QUICK_ICON)
    local poison = r.kind == 'poison' or r.flash
    S.quickGlow = (poison and 'orange') or (r.urgent and 'red') or nil                -- FIELD-05: it pulses
    if S.quickGlow then
        local c = poison and FLASH or RED
        qb.glow:SetColorTexture(c[1], c[2], c[3], 1); qb.glow:Show()
    else
        qb.glow:Hide()
    end
    qb.bg:SetColorTexture(0.16, 0.20, 0.26, 1)
    S.quickText = text
    if not inCombat() then
        C.applySecure(r, qb)
        if not qb:IsShown() then qb:Show(); C.layout() end
    end
end

-- Each frame: the flashing border (QUEST-18b: the ground is always there).
function C.onUpdate()
    if S.flashing and W.glow then W.glow:SetAlpha(0.3 + 0.7 * math.abs(math.sin(now() * 4))) end
    if S.quickGlow and W.quick then W.quick.glow:SetAlpha(0.3 + 0.7 * math.abs(math.sin(now() * 4))) end   -- UI-61
end

-- Every half second: show or hide as the big window comes and goes, the right column's "here", and
-- the status line's minute. Drawn again only when one of them changed (Q-UI-07).
function C.tick()
    if not W.frame then return end
    local want = C.wanted()
    if want ~= W.frame:IsShown() and not inCombat() then C.refresh(); return end
    if not want then return end
    if S.status and now() - S.statusAt >= C.STATUS_SECONDS then S.status = nil; W.status:SetText('') end
    -- The big button's words follow the house and the actions as they move (11-16: it said "Waiting for
    -- the house..." long after the price had come, and a press bought): drawn again when they change.
    local row = C.buttonRow()
    local text, state
    if row and NS.Act and NS.Act.label then text, state = call(NS.Act.label, row) end
    if row and ((text or row.title) ~= S.buttonText or (state or 'ready') ~= S.buttonState) then C.drawButton(row) end
    local here = NS.Pos and NS.Pos.read() or nil
    for _, w in ipairs(W.rows) do
        if w.row then
            local t = C.rightText(w.row, here)
            if t ~= w.rightNow then w.rightNow = t; w.right:SetText(t) end
        end
    end
    if S.cardRow and W.nowLabel and C.timerText(S.cardRow) then                  -- QUEST-25: the NOW card's clock
        W.nowLabel:SetText(C.nowText(S.cardRow, {title = S.cardTitle}))
    end
    if farming() ~= (W.farm and W.farm:IsShown() or false) then C.layout() end       -- FARM-28: a session began or ended
    if now() - (S.tripAt or 0) >= 1 then                                           -- QUEST-18e: once a second
        S.tripAt = now()
        local trip = C.tripInfo()
        local shape = trip and 'trip' or 'none'                                   -- UI-58
        if shape ~= S.tripShape then C.layout() elseif trip then C.drawTrip(trip) end
    end
    C.drawFarm()
    pcall(C.settleTick)
end

---------------------------------------------------------------------------------------------------
-- The errands as they come (NS.Sched.onErrands).

-- Entering a town says once "Town: N stops, the nearest first."; leaving says "Left X with N errands
-- for the next town." or "X done." (CITY-18).
function C.announce(e)
    local town = e.inTown and e.town or nil
    if town == S.town then
        if town then S.townLeft = e.left or 0 end
        return
    end
    local t = G.now()
    if S.town then
        S.leftTown, S.leftAt = S.town, t
        local n = S.townLeft or 0
        if n > 0 then G.say('Left ' .. S.town .. ' with ' .. n .. (n == 1 and ' errand' or ' errands') .. ' for the next town.')
        else G.say(S.town .. ' done.') end
    end
    S.town = town
    if town then
        S.townLeft = e.left or 0
        local again = S.leftTown == town and S.leftAt and t - S.leftAt < C.REENTER_SECONDS
        if not again then
            local stops = 0
            for _, st in ipairs(e.stops or {}) do if st.n and not st.grey then stops = stops + 1 end end
            if stops > 0 then G.say(town .. ': ' .. stops .. (stops == 1 and ' stop' or ' stops') .. ', the nearest first.')
            elseif (e.left or 0) > 0 then G.say(town .. ': ' .. e.left .. (e.left == 1 and ' thing' or ' things') .. ' to do where you stand.')
            else G.say(town .. ': nothing to do here.') end
        end
    end
end

-- UI-08d: a row the game refused this visit greys in place with the game's answer (never the button's, UI-08).
function C.markRefused(list)
    local A = NS.Act
    if not (A and A.refusal) then return end
    for _, r in ipairs(list or {}) do
        if not r.grey then
            local ok, why = pcall(A.refusal, r)
            if ok and why then r.grey, r.refused = why, true end
        end
    end
end

-- UI-61 (11-26: "basically anything outside of the path or journey that just requires a quick click"; "2. no the button
-- should be for just a 'right here right now' thing"): what is done where he stands with one click: the quick button's,
-- never a row of the list nor the To do button's. A crate's fill stays the To do's (its bags open with it, CRATE-14).
C.QUICK = {open = true, comprehend = true, destroy = true, equip = true, ['equip-bag'] = true, pick = true, conjure = true,
    ['ammo-slot'] = true, learn = true, finder = true, poison = true, disenchant = true, ['quest-abandon'] = true,
    ['quest-giveup'] = true}
function C.isQuick(r)
    if not r then return false end
    -- BAG-38c (11-27: "whenever i teleport i'm automattcally in a library i can cast Study in. that should pop up
    -- automaticallly"): standing in the library (the cast's own 30 yd), Study is the quick button's; away, the trip there
    if r.kind == 'study' then
        local I = NS.ExecItems
        return not r.grey and I ~= nil and I.studyAway ~= nil and not I.studyAway(r)
    end
    local here = r.stop == 'here' or r.place == nil
    if C.QUICK[r.kind] then return here or not C.away(r) end
    return r.kind == 'quest-pickup' and here and r.placeName == nil                  -- a quest started from an item
end
function C.splitQuick(list)
    local keep, quick = {}, {}
    for _, r in ipairs(list or {}) do
        if C.isQuick(r) then quick[#quick + 1] = r else keep[#keep + 1] = r end
    end
    return keep, quick
end
-- The quick button's row: an urgent one first, then the first that can be done now.
function C.quickRow()
    rows()
    local list = S.quickRows or {}
    for _, r in ipairs(list) do if r.urgent and not greyed(r) and not labelGrey(r) then return r end end
    for _, r in ipairs(list) do if not greyed(r) and not labelGrey(r) then return r end end
    return nil
end
function C.quickCount()
    rows()
    local n = 0
    for _, r in ipairs(S.quickRows or {}) do if not greyed(r) then n = n + 1 end end
    return n
end

function C.update(e)
    S.errands = e
    S.splitFor = nil                                                                 -- UI-61: split again
    if e then C.markRefused(e.rows) end                                      -- UI-08d
    if W.lvlText then W.lvlText:SetTextColor(unpack(C.leveling() and GOLD or SOFT)) end   -- PROF-72a: this character's
    if W.menu and W.menu:IsShown() then pcall(C.drawMenu) end                    -- UI-55b: its states
    -- A done step's row is gone: the button returns to the first row (UI-07).
    if S.pick and not rowById(S.pick) then S.pick = nil end
    if S.aim and not rowById(S.aim) then S.aim = nil end
    -- UI-40: Go now ends as he leaves town
    if S.goNow and e and not e.inTown then
        S.goNow = nil
        if W.goText then W.goText:SetText('Go now') end
        C.endDungeon(true)                                                  -- DUNGEON-01
    end
    if e then C.announce(e) end
    -- ROUTE-04: Shortest Path Forever's route of ours follows the town's stops
    if NS.Route then pcall(NS.Route.sync, e) end
    C.refresh()
end

if NS.Sched and NS.Sched.onErrands then
    NS.Sched.onErrands(function(e)
        local ok, err = pcall(C.update, e)
        if not ok and not S.reportedUpdate then S.reportedUpdate = true; G.say('companion: ' .. tostring(err)) end
    end)
end

---------------------------------------------------------------------------------------------------
-- Counters (UI-20): while one is open its row leads the button; closing it returns to To do.

local COUNTERS = {MERCHANT_SHOW = 'vendor', MAIL_SHOW = 'mailbox', BANKFRAME_OPENED = 'bank',
    AUCTION_HOUSE_SHOW = 'house', TRAINER_SHOW = 'trainer'}
local CLOSERS = {MERCHANT_CLOSED = 'vendor', MAIL_CLOSED = 'mailbox', BANKFRAME_CLOSED = 'bank',
    AUCTION_HOUSE_CLOSED = 'house', TRAINER_CLOSED = 'trainer'}

function C.counterOpened(kind, npc)
    S.counter, S.counterNpc = kind, npc
    S.pick = nil
    C.refresh()
end
function C.counterClosed(kind)
    if S.counter ~= kind then return end
    S.counter, S.counterNpc = nil, nil
    S.pick = nil
    C.refresh()
end

for event, kind in pairs(COUNTERS) do
    G.on(event, function()
        local npc = NS.Readers and NS.Readers.npc and select(1, NS.Readers.npc()) or nil
        C.counterOpened(kind, npc)
    end)
end
for event, kind in pairs(CLOSERS) do
    G.on(event, function() C.counterClosed(kind) end)
end

-- A fight starting: end a drag now and take the secure aim off while it can still change (Q-SEC-14).
G.on('PLAYER_REGEN_DISABLED', function()
    if S.moving then pcall(C.endDrag) end
    if W.button then C.applySecure(nil) end
end)
G.on('PLAYER_REGEN_ENABLED', function()
    if S.layoutPending then C.layout(true) end
    C.refresh()
end)

G.on('PLAYER_LOGIN', function()
    C.build()
    C.refresh()
    if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(C.TICK, function() pcall(C.tick) end) end
end)

---------------------------------------------------------------------------------------------------
-- /af companion: on or off; lock (hold it still); fold; reset (back to its first place).

-- FARM-04a: /af stop ends the farming (as the header's Stop).
UI.commands.stop = function() C.stopFarming() end

UI.commands.companion = function(arg)
    arg = (arg or ''):lower()
    if arg == 'lock' then
        setOwn('locked', not own().locked or nil)
        G.say(own().locked and 'The companion is locked in place.' or 'The companion drags by its header.')
    elseif arg == 'fold' then
        C.fold()
    elseif arg == 'reset' then
        setOwn('pos', nil)
        C.restorePosition()
        G.say('The companion is back in its first place.')
    else
        setOwn('off', not own().off or nil)
        G.say(own().off and 'The companion is off: /af companion brings it back.' or 'The companion is on.')
    end
    C.refresh()
end

---------------------------------------------------------------------------------------------------
-- In this file, not its own, so a /reload loads it (a new file in the .toc waits for a game restart).
do
-- BuffBar (UI-43): the buffs that are missing, as small square buttons under the companion, never a row nor a
-- red button (11-17: "instead of this big red line and big flashing red todo button can you make like ... square
-- buttons ... below the companion for buffs? like sometimes i have to travel in teh world and i dont' want this
-- giant companion glaring at me to eat food ... we need like a buff buttons section ... a 'missing buff'
-- section"). Each button is one of the plan's reminders marked `buff` (FIELD-11 Well Fed, FIELD-14 the sleeping
-- bag), its item's icon and count; his click uses the item through the secure template (Q-SEC-12), with the
-- attributes the action builder gives (NS.Act.secure). Secure buttons change only out of combat (Q-SEC-13):
-- what changes in a fight waits for its end. Nothing flashes.
local B = {buttons = {}}
NS.BuffBar = B

B.SIZE = 26                 -- the button's side, in pixels (11-17: "make them slightly smaller")
B.GAP = 3
B.MAX = 6                   -- buttons at most (food, sleeping bag, two stones, a kit)
B.ORDER = {eat = 1, sleep = 2, stone = 3, kit = 4}   -- OTHER-08: a weapon stone a hand, an armor kit (Rules/Field.lua)
B.KEYS = {'type', 'item', 'spell', 'macrotext', 'macro'}
-- What his click does, in the tooltip (11-17: the sleeping bag is right-clicked, then placed with the mouse).
B.HOW = {sleep = 'Click it, then click the ground to lay it down.', stone = 'Click to put it on the weapon.',
    kit = 'Click to put it on the piece.'}

local GOLD, SOFT, ACCENT = {1, 0.82, 0}, {0.80, 0.83, 0.88}, {0.36, 0.70, 1.0}

local function call(fn, ...)
    if type(fn) ~= 'function' then return nil end
    local r = {pcall(fn, ...)}
    if not r[1] then return nil end
    return unpack(r, 2, table.maxn(r))
end

-- The missing buffs of the plan in use, for the character played, as rows the actions understand:
-- {id, kind, title, why, buff, item, steps = {{stack, item}}}.
function B.list()
    local plan, me = NS.plan, G.charKey()
    local out = {}
    for _, r in ipairs(plan and plan.reminders or {}) do
        if r.char == me and r.buff then
            -- slot: the weapon a stone goes on (OTHER-08)
            out[#out + 1] = {id = r.id or r.kind, kind = r.kind, title = r.text, why = r.why, buff = r.buff,
                item = r.item, rule = r.rule, slot = r.slot, steps = {{stack = r.stack, item = r.item, slot = r.slot}}}
        end
    end
    table.sort(out, function(a, b)
        local oa, ob = B.ORDER[a.kind] or 9, B.ORDER[b.kind] or 9
        if oa ~= ob then return oa < ob end
        return tostring(a.id) < tostring(b.id)
    end)
    return out
end

local function icon(item)
    local id = U.itemId(item)
    return id and (G.call('C_Item.GetItemIconByID', id) or G.call('GetItemIcon', id)) or nil
end

local function held(item)
    return NS.Act and NS.Act.count and call(NS.Act.count, item) or nil
end

-- A row's secure attributes on a button, every other one cleared (Q-SEC-11: only what changed).
function B.apply(b, row)
    if G.inCombat() then return false end
    local want = row and NS.Act and NS.Act.secure and call(NS.Act.secure, row) or nil
    if type(want) ~= 'table' then want = nil end
    for _, k in ipairs(B.KEYS) do
        local v = want and want[k] or nil
        if b:GetAttribute(k) ~= v then b:SetAttribute(k, v) end
    end
    return want ~= nil
end

function B.tip(b)
    local r = b.row
    if not (r and GameTooltip) then return end
    pcall(function()
        GameTooltip:SetOwner(b, 'ANCHOR_RIGHT')
        GameTooltip:AddLine(tostring(r.buff) .. ' is missing', GOLD[1], GOLD[2], GOLD[3])
        GameTooltip:AddLine(tostring(r.title), 1, 1, 1)
        if r.why then GameTooltip:AddLine(tostring(r.why), SOFT[1], SOFT[2], SOFT[3], true) end
        GameTooltip:AddLine(B.HOW[r.kind] or 'Click to use it.', ACCENT[1], ACCENT[2], ACCENT[3])
        GameTooltip:Show()
    end)
end

local function say(text)
    if NS.Companion and NS.Companion.say then pcall(NS.Companion.say, text) else G.say(text) end
end

function B.build()
    if B.frame then return B.frame end
    local f = CreateFrame('Frame', 'ArthasForever2BuffBar', UIParent)
    f:SetSize(B.SIZE, B.SIZE)
    local cap = f:CreateFontString(nil, 'OVERLAY')
    if cap.SetFont then cap:SetFont(STANDARD_TEXT_FONT or 'Fonts\\FRIZQT__.TTF', 10, '') end
    cap:SetPoint('TOPLEFT', f, 'TOPLEFT', 0, 0)
    cap:SetText('')                    -- no caption: the tooltip says what is missing
    cap:Hide()
    cap:SetTextColor(SOFT[1], SOFT[2], SOFT[3], 1)
    B.caption = cap
    for i = 1, B.MAX do
        local ok, b = pcall(CreateFrame, 'Button', 'ArthasForever2Buff' .. i, f, 'SecureActionButtonTemplate')
        if not (ok and b) then b = CreateFrame('Button', 'ArthasForever2Buff' .. i, f) end
        b:SetSize(B.SIZE, B.SIZE)
        b:SetPoint('BOTTOMLEFT', f, 'BOTTOMLEFT', 0, (i - 1) * (B.SIZE + B.GAP))   -- stacked upward
        -- Q-SEC-15 (11-17: "i was clicking on the sleeping bag buff button and it didn't do anything"): with the
        -- game's ActionButtonUseKeyDown the item is used on the down click, so both are registered
        b:RegisterForClicks('AnyUp', 'AnyDown')
        local edge = b:CreateTexture(nil, 'BACKGROUND')
        edge:SetPoint('TOPLEFT', b, 'TOPLEFT', -1, 1)
        edge:SetPoint('BOTTOMRIGHT', b, 'BOTTOMRIGHT', 1, -1)
        edge:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.8)
        local tex = b:CreateTexture(nil, 'ARTWORK')
        tex:SetAllPoints(b)
        b.icon = tex
        local count = b:CreateFontString(nil, 'OVERLAY')
        if count.SetFont then count:SetFont(STANDARD_TEXT_FONT or 'Fonts\\FRIZQT__.TTF', 11, 'OUTLINE') end
        count:SetPoint('BOTTOMRIGHT', b, 'BOTTOMRIGHT', -2, 2)
        b.count = count
        b:SetScript('PreClick', function(self, _, down)
            if G.secureGate(self, down) == false then return end                    -- Q-SEC-15b: one click acts
            B.apply(self, self.row)                                                 -- Q-SEC-16: the bags may have moved
        end)
        b:SetScript('PostClick', function(self, _, down)
            local t = G.clock()                                                   -- one press acts once (Q-SEC-15)
            if down then self.downAt = t
            elseif self.downAt and t - self.downAt < 2 then self.downAt = nil; return end
            local row = self.row
            if not (row and NS.Act and NS.Act.press) then return end
            local secured = self:GetAttribute('type') ~= nil
            local _, why = call(NS.Act.press, row, secured)
            if type(why) == 'string' and why ~= '' and not secured then say(why) end
        end)
        b:SetScript('OnEnter', function(self) B.tip(self) end)
        b:SetScript('OnLeave', function() if GameTooltip then pcall(GameTooltip.Hide, GameTooltip) end end)
        b:Hide()
        B.buttons[i] = b
    end
    f:Hide()
    B.frame = f
    B.anchor()
    return f
end

-- Under the companion, following it when he moves it; on its own if the companion is not there.
function B.anchor()
    local f = B.frame
    if not f or G.inCombat() then return end
    local comp = NS.Companion and NS.Companion.FRAME and _G[NS.Companion.FRAME]
    f:ClearAllPoints()
    -- outside the companion's bottom-left corner, growing upward (11-17: "expand upward from the bottom left
    -- corner up on the outside of the todo")
    if comp then f:SetPoint('BOTTOMRIGHT', comp, 'BOTTOMLEFT', -4, 0)
    else f:SetPoint('CENTER', UIParent, 'CENTER', 0, -200) end
end

-- The buttons for the missing buffs now; out of combat only (a fight's change waits for its end).
function B.refresh()
    if not B.frame then return end
    if G.inCombat() then B.pending = true; return end
    B.pending = nil
    if not B.anchored and NS.Companion and _G[NS.Companion.FRAME or ''] then B.anchor(); B.anchored = true end
    local list = B.list()
    for i, b in ipairs(B.buttons) do
        local r = list[i]
        b.row = r
        if r then
            B.apply(b, r)
            b.icon:SetTexture(icon(r.item) or 134400)
            local n = held(r.item)
            b.count:SetText((n and n > 1) and tostring(n) or '')
            b:Show()
        else
            B.apply(b, nil)
            b:Hide()
        end
    end
    local n = math.min(#list, B.MAX)
    if n > 0 then
        B.frame:SetHeight(math.max(B.SIZE, n * B.SIZE + (n - 1) * B.GAP))
        B.frame:Show()
    else
        B.frame:Hide()
    end
end

G.on('PLAYER_LOGIN', function()
    pcall(B.build)
    if NS.Sched and NS.Sched.onPlan then NS.Sched.onPlan(function() pcall(B.refresh) end) end
    pcall(B.refresh)
end)
G.on('PLAYER_REGEN_ENABLED', function() pcall(B.anchor); if B.pending then pcall(B.refresh) end end)
G.on('BAG_UPDATE_DELAYED', function() pcall(B.refresh) end)                   -- the item moved: aim again
end
