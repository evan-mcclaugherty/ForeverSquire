-- ForeverSquire: the Director (squire/spec/director.md).
-- Builds the To do list from the needs board and the mode in control, and keeps the To do, Quick and buff buttons armed
-- with what is on top. It decides when a need is met, never what it is or what it costs, and never presses anything.
-- It builds again only when something it reads changes, once a frame at most. Around the list (11-29):
--   * ROUTE-04a, ROUTE-22: his pick sticks while the work behind it stands, however far and out of town;
--   * UI-07: a click on the picked row does it (Companion.press); UI-18: the next and previous row picked;
--   * UI-25: a pin he made by hand (his own map pin, a dungeon he picked) leads the way until he is there, picks a row or
--     30 min pass; UI-25b: a greyed pick ends on arriving; UI-25c: a greyed pick with no place takes no aim;
--   * UI-42a, 42b, 42d, 42e: what the way leads to never flicks between stops;
--   * UI-47: the pick, the Stop hold and his pin are kept over a reload, taken back within 30 min;
--   * UI-28: at the auction house only the house's own rows go on the To do;
--   * UI-43: missing buffs on their own buttons; FIGHT-18a, FIELD-05: the alert a row's button shows;
--   * JOURNEY-15: the plan's row menu, "In the background", "Later" and "Drop", through the Companion's one menu.
local _, FS = ...
local D = FS.module('Director', {
    job = 'Builds the To do list from the needs and the mode in control, and keeps the To do and Quick buttons armed.',
    saved = {version = 1, limit = 50000},
})
FS.director = D

-- No Mode (11-28: "i think the suggestions should probably still show right just in case i'm near something"): free
-- play, always there. Urgent needs and what is passed near show, quietly; the rest waits on one line.
local NoMode = FS.module('No Mode', {
    job = 'Free play: no plan; what is urgent now and what you pass near show quietly, the rest waits.',
    mode = {shows = {now = true, way = 'near'}, quiet = true},
})
NoMode:answer('steps', function() return nil end)

local FULL = {now = true, steps = true, soon = 'town', way = 'near', someday = 'idle'}
local URGENCIES = {'now', 'soon', 'way', 'someday'}

-- Numbers. "Ours" are adjustable (RULES.md).
D.KEEP_FOR = 1800            -- UI-47: seconds the pick and the Stop hold are taken back after a reload or logout (ours)
D.PIN_FOR = 1800             -- UI-25: seconds a pin he made by hand leads (ours)
D.DUNGEON_FOR = 3 * 3600     -- JOURNEY-08h: a dungeon he picked alone, its quests first: QUEST-10g's 3 hours
D.THERE = 25                 -- UI-25, 25b, ROUTE-04: yd from a pin or a greyed pick's place that count as there
D.PICK_GONE = 1.5            -- ROUTE-22: seconds a pick's row may be gone (its module raising it anew) before it lets go
D.SETTLE = 1.0               -- UI-42a: seconds a new place leads before the way moves there, the old row still listed
D.CRAFT_SETTLE = 8           -- UI-42e: at a craft's station, while that craft is listed (ours)
D.CATCH_UP = 6               -- UI-42d: seconds the way stays at a stop just done while the needs catch up (ours)
D.CATCH_QUIET = 1.0          -- UI-42d: the needs have caught up once nothing changed for this long (ours)
D.AT_STOP = 10               -- UI-42d, 42e: yd from a place that count as standing at it
D.NEARER = 40                -- UI-42b: yd nearer another stop must be to take over out of town (ours)
D.BUFFS_MAX = 6              -- UI-43: buff buttons at most (food, sleeping bag, two stones, a kit and one more)
D.LEFT_ROWS = 2              -- UI-53: To do rows kept as what a character was working on (ArthasForever2's SM.TOP)

-- FIGHT-18a, FIELD-05 (11-16: "with 1 stack left of ammo do the same thing we do with rogues and turn the action button
-- border red"): the alert a row's button shows, by the module and key that raise it; a need may say its own `alert`
-- ('red': the To do's edge turns red; 'pulse': the Quick button's edge pulses orange).
D.ALERTS = {Hunter = {ammoLow = 'red'}, Rogue = {poison = 'pulse'}}
-- UI-43 (11-17: "a buff buttons section that we can click to remember to eat and sleep in our sleeping bag"): a missing
-- buff is a button of its own, never a row nor the Quick button's; by the module and key, or the need's own `buff` (the
-- buff's name). Its place on the bar: `order`, else this.
D.BUFFS = {['Experience food'] = {eat = 'Well Fed'}}
D.BUFF_ORDER = {['Well Fed'] = 1, ['Sleeping bag'] = 2, ['Well-Rested'] = 2, ['Weapon stone'] = 3, ['Armor kit'] = 4,
                  ['Shield spike'] = 5}
-- UI-28: the house's own rows (Errands' kinds), the only ones on the To do while the auction house is open.
D.HOUSE_KINDS = {house = true, ['house-buy'] = true, ['house-sell'] = true}
D.HOUSE_OWNERS = {Selling = true, Buying = true, Relisting = true, Auction = true, Flips = true, ['House checks'] = true}

local rows, byId, waiting, quickRow, buffRows = {}, {}, {}, nil, {}
-- JOURNEY-19: the town's errands (the Quick button's while leveling), by the module that raises them
D.ERRANDS = {Vendor = true, Mail = true, Bank = true, Buying = true, Selling = true, Relisting = true, Auction = true,
             ['House checks'] = true, Flips = true, ['Job board'] = true, Supplies = true, Library = true, Training = true,
             Professions = true, Tailoring = true, Potions = true, Cooking = true, ['First Aid'] = true, Enchanting = true,
             Crafting = true, Camping = true, ["Merchant's Favor"] = true, Bags = true, ['Crafts to sell'] = true,
             Gold = true, Favor = true}
local lastSig, armed = nil, {}
for i = 1, D.BUFFS_MAX do armed['Buff ' .. i] = false end     -- no button made until a buff needs one
local dirty = false
local held = false
local pickGone                                                -- {id, at}: his pick's row went away at
local lastNeedsAt = 0                                         -- UI-42d: when the needs last changed

local function now() return FS.game.now() end
local function clock() return FS.game.time() end
local function say(text) FS.game.say(text) end

-- MODE-01, MODE-02 (11-29: "Crafting mode is an account switch ... literally make a toggle switch with leveling and
-- crafting on either side, can only be 1 of the 2. and then farming supports both leveling and crafting mode"): the
-- switch's side is the account's (Crafting Mode on, else Leveling); a character's own activity (Farming, Free play, or
-- Party taking over, MODE-03) leads its list over it, and never changes the switch.
-- A mode is a character's own (Farming, Party, No Mode) unless it says it is one of the switch's sides (`side`).
local function isActivity(name)
    local m = name and FS.modeOf(name)
    return m ~= nil and not m.side and FS.state(name) == 'ready'
end
D.isActivity = isActivity
local function goal() return FS.ask('Crafting', 'on') == true and 'Crafting' or 'Leveling' end
local function activity()
    local s = D:charSaved()
    local a = s and s.mode
    if isActivity(a) then return a end
    return nil
end
local trip                                                    -- JOURNEY-08h: below
local function current()
    local a = activity()
    if a then return a end
    local g = goal()
    -- DUNGEON-08c: a dungeon he picked leads this character on either side of the switch (Leveling's trip rows), as
    -- Farming does; the push goes on for the others and comes back when the trip ends
    if g == 'Crafting' and trip and trip() and FS.modeOf('Leveling') and FS.state('Leveling') == 'ready' then return 'Leveling' end
    if FS.modeOf(g) and FS.state(g) == 'ready' then return g end
    return 'No Mode'
end
-- What leads and the switch's side, said once either changes ('Director.mode'): every listener reads both.
local told = {}
local function tell(force)
    local m, g = current(), goal()
    if not force and told.m == m and told.g == g then return false end
    told.m, told.g = m, g
    D:announce('mode', m)
    return true
end
-- A mode's hides: a set, or a function giving one (Farming's depend on the switch's side, FARM-50b).
local function hidesOf(mode)
    local h = mode and mode.hides
    if type(h) == 'function' then h = h() end
    return h
end

local function inTown()
    local t = FS.ask('Travel', 'inTown')
    if t ~= nil then return t end
    return FS.game.resting()
end

local function placeOf(r)
    local p = type(r) == 'table' and r.place
    if type(p) == 'table' and p.map and p.x and p.y then return p end
    return nil
end
local function yards(p) return p and FS.ask('Travel', 'yards', p) or nil end
local function thereYards() return FS.setting('Trips', 'pinYards') or D.THERE end

local function isNear(r)
    if r.near then return true end
    return r.place ~= nil and FS.ask('Travel', 'near', r.place) == true
end

-- UI-41 (11-16: "i hit the button anyway and it vendored it instead"): a bag item used while a vendor, the bank, the
-- mailbox or the auction house is open is sold, banked, attached or listed instead. Such a row waits "Close the vendor
-- first" while one is open; To do, the Quick button and the buff buttons never arm it.
D.COUNTERS = {MERCHANT_SHOW = 'vendor', BANKFRAME_OPENED = 'bank', MAIL_SHOW = 'mailbox', AUCTION_HOUSE_SHOW = 'auction house'}
D.COUNTER_CLOSE = {MERCHANT_CLOSED = 'vendor', BANKFRAME_CLOSED = 'bank', MAIL_CLOSED = 'mailbox',
                   ['Game.mailHidden'] = 'mailbox', AUCTION_HOUSE_CLOSED = 'auction house'}
local countersOpen = {}
local function openCounter()
    for _, name in ipairs({'vendor', 'bank', 'mailbox', 'auction house'}) do if countersOpen[name] then return name end end
end
-- UI-66 (11-30 later: "you keep saying 'buy 1 thing' can you just SAY what it is we are going for???", "like 'More
-- arrows'", "Food", "Water"): a row's what, short, for the lines that count rows: its words before the place and the
-- reason (" · ", ": "), without the leading "Buy "
function D.shortWords(words)
    local w = tostring(words or '')
    w = w:match('^(.-) · ') or w
    w = w:match('^(.-): ') or w
    w = w:gsub('^Buy ', '')
    return w
end
-- The names of a list of rows, at most `most`, then "+N more".
function D.namesOf(rows, most)
    most = most or 3
    local out, seen = {}, {}
    for _, r in ipairs(rows) do
        local w = D.shortWords(r.words)
        if w ~= '' and not seen[w] then
            seen[w] = true
            out[#out + 1] = w
        end
    end
    local n = #out
    while #out > most do table.remove(out) end
    local s = table.concat(out, ', ')
    if n > most then s = s .. ' +' .. (n - most) .. ' more' end
    return s
end

local function counterWait(n)
    local a = n and n.act
    if n.wait or type(a) ~= 'table' or a.type ~= 'item' then return nil end
    local c = openCounter()
    return c and ('Close the ' .. c .. ' first (UI-41)') or nil
end
D.counterWait = counterWait

local function rowOf(owner, key, n, kind)
    local alerts = D.ALERTS[owner]
    return {id = owner .. ':' .. key, owner = owner, key = key, kind = kind, words = n.words, why = n.why,
            urgency = n.urgency, place = n.place, minutes = n.minutes, act = n.act, wait = n.wait or counterWait(n), near = n.near,
            kit = n.kit, asked = n.asked, look = n.look, errand = n.errand, ahead = n.ahead, button = n.button,
            overShares = n.overShares,                             -- QUEST-13y: a Sync he asked for
            asErrand = n.asErrand,                                 -- JOURNEY-19h: a journey owner's right-here thing
            makesRoom = n.makesRoom, fillsBags = n.fillsBags,      -- BAG-09a: what makes room, what fills the bags
            quiet = n.quiet,                                       -- QUEST-29k: the To do's only when he picks it
            working = n.working,                                   -- UI-28b: the house at work on it {words, frac}
            quickCalm = n.quickCalm,                               -- QUEST-06z: its Quick rank out of a fight
            pickTag = n.pickTag,                                   -- UI-25d: the one thing a pick of the row is of
            tag = n.tag, sub = n.sub,                              -- QUEST-29g: "CLASS QUEST", and its reward's line
            tagColor = n.tagColor, timed = n.timed, timeLeft = n.timeLeft,   -- QUEST-25b: a timed quest's look
            way = n.way,                                           -- ROUTE-25b: its quest step, for Way in's menu
            leftTitle = n.leftTitle,                               -- JOURNEY-08n: a trip quest not finished, its end line
            flyTo = n.flyTo,                                       -- ROUTE-23a: a flight leg's node, for the glow
            alert = n.alert or (alerts and alerts[key]) or nil, item = n.item,
            partOf = n.partOf,                                     -- UI-64: the bigger plan a row serves (its tooltip)
            goal = n.goal,                                         -- QUEST-06w: the quest's own words (its tooltip)
            storyOf = n.storyOf,                                   -- QUEST-06x: its quest, whose story the tooltip reads
            section = (n.section == 'way' and 'way')               -- UI-67b: On your way's (a mode's step says so)
                or (D.ERRANDS[owner] and 'errands' or nil)}       -- UI-67: the blue section's (town errands)
end

local function copy(t)
    local out = {}
    for k, v in pairs(t) do out[k] = v end
    return out
end

local function cheapest(a, b)
    local ma, mb = a.minutes or 0, b.minutes or 0
    if ma ~= mb then return ma < mb end
    return a.id < b.id
end

local function signature(list, wait, quick, mode, pick, buffs)
    local parts = {mode, tostring(pick), quick and (quick.id .. '|' .. quick.words .. '|' .. tostring(quick.alert)) or '-'}
    for _, u in ipairs(URGENCIES) do parts[#parts + 1] = u .. wait[u] end
    for _, b in ipairs(buffs) do parts[#parts + 1] = 'buff ' .. b.id .. '|' .. b.words end
    for _, r in ipairs(list) do
        parts[#parts + 1] = r.id .. '|' .. r.words .. '|' .. tostring(r.wait) .. '|' .. tostring(r.why) .. '|'
            .. tostring(r.stop) .. '|' .. tostring(r.alert)
    end
    return table.concat(parts, '\n')
end

local function actionOf(r)
    if not r then return nil end
    local a = {id = r.id}
    for k, v in pairs(r.act or {}) do a[k] = v end
    if r.keyless then a.keyless = true end                       -- JOURNEY-19a: the mouse's only, never his key's
    return a
end

-- 11-29 (Tidwell's Tailoring: "pressing the button again to craft closes the window"): a row keeps its id while its
-- action changes ("Open Tailoring" casts the window's spell; reading it, nothing; "Make N" its own press), so the button
-- is armed again whenever the action changes, not only the row
local armedSig = {}
local function actSig(r)
    if not r then return 'none' end
    local keys = {}
    for k in pairs(r.act or {}) do keys[#keys + 1] = tostring(k) end
    table.sort(keys)
    local parts = {tostring(r.id), r.keyless and 'keyless' or ''}
    for _, k in ipairs(keys) do parts[#parts + 1] = k .. '=' .. tostring(r.act[k]) end
    return table.concat(parts, '|')
end
local function arm(button, r)
    local id = r and r.id or false
    local sig = actSig(r)
    if armed[button] == id and armedSig[button] == sig then return end
    armed[button], armedSig[button] = id, sig
    if r then FS.game.arm(button, actionOf(r)) else FS.game.disarm(button) end
end

-- JOURNEY-19a (12-01: "only quests and journey get the main todo button"): leveling, the owners whose rows are the
-- journey's (the plan's steps, its quests, a dungeon run, the way and its trips, the app's sync, the party); every other
-- row is the errands' (the blue section, the Quick button's).
-- JOURNEY-19f (12-04, "fix the 2nd todo should have nothing with questing, that is for the other secondary stuff, the
-- main todo is for quests": "Pick up Beat Bartleby · Bartleby" on the Quick button and as the Ironforge errands' stop 1):
-- a class quest to pick up (QUEST-29) is the journey's, never an errand
D.JOURNEY = {Leveling = true, Quests = true, Dungeons = true, Travel = true, Trips = true, Find = true, Tooltip = true,
             ['Desktop link'] = true, Party = true, ['Party link'] = true, ['Class kit'] = true}
-- JOURNEY-19m: in Crafting Mode the errands that supply the push (its parts out of the bank, bought at the house or a
-- vendor, waiting in the mail, the helpers' jobs) stay in the To do's walk with the crafts
D.PUSH_SUPPLY = {Bank = true, Buying = true, Mail = true, ['House checks'] = true, ['Job board'] = true,
                 ['Vendor:shop'] = true}
function D.suppliesPush(r)
    return D.PUSH_SUPPLY[r.owner or ''] == true or D.PUSH_SUPPLY[tostring(r.id)] == true
end
-- JOURNEY-19: an errand he stands at (30 yd), or a counter's row with no place (the open vendor's, the open mailbox's).
-- A row with no place that is no town errand (JOURNEY-19a) is never "here": it only fills an empty Quick button.
-- JOURNEY-19o (12-13: "sell junk has LAST priority over the 2nd todo button, upgraded items in your bag to equip come first,
-- taletns come first... etc."): selling junk is the Quick button's last: never over a quick thing (a piece to put on, a
-- talent point...) nor another errand he stands at; at a vendor it still comes before an errand elsewhere, and his pick
-- of it leads as any pick
function D.lastOnQuick(r)
    return r.owner == 'Vendor' and r.key == 'sell'
end

function D.errandHere(r)
    local p = placeOf(r)
    if not p then return D.ERRANDS[r.owner or ''] == true or r.asErrand == true end                 -- JOURNEY-19h
    local d = yards(p)
    return d ~= nil and d <= D.AT_STOP * 3
end

-- JOURNEY-19q (12-14, Grimsby in town, the vendor window open, the Quick button on "Mail things" for the mailbox nearby:
-- "i couldn't sell at a vendor with the todo because when i opened the vendor it was stuck on trying to mail things ...
-- wherever i'm at should always pop up with what i'm at whether vendor, mail, etc."): the counter whose window he has
-- open (the vendor, the mailbox, the bank), read from the windows themselves (OTHER-11e), is where he is: its own errand
-- is the Quick button's over an errand elsewhere, however near. Its first by the stop's order (E.ROW_ORDER), selling junk
-- its last (JOURNEY-19o); junk at the vendor still waits behind a quick thing (a piece to put on, a talent point), as
-- 19o has it. The Sync's reload keeps the lead it has (JOURNEY-19i).
-- JOURNEY-19r (12-14, asked "Do you want the auction house and the class trainer windows to work the same way?": "yes"):
-- the trainer's window too (its own lessons only: a row for another trainer is not this window's), and the house (its
-- first row is the To do's, UI-28: the Quick button takes its next, else only a quick thing, never an errand elsewhere).
D.WINDOWS = {{'vendor', {'MerchantFrame'}}, {'mailbox', {'MailFrame'}}, {'bank', {'BankFrame'}},
             {'trainer', {'ClassTrainerFrame', 'TrainerFrame'}}}
D.WINDOW_OWNERS = {vendor = 'Vendor', mailbox = 'Mail', bank = 'Bank', trainer = 'Training'}
D.WINDOW_KINDS = {vendor = {['vendor-sell'] = true, ['vendor-buy'] = true, repair = true},
                  mailbox = {['mail-collect'] = true, ['mail-send'] = true},
                  bank = {bank = true, ['bank-put'] = true, ['bank-take'] = true},
                  trainer = {train = true}}
function D.windowOpen()
    if FS.ask('Auction', 'houseOpen') == true then return 'auction house' end                     -- JOURNEY-19r
    for _, w in ipairs(D.WINDOWS) do
        if FS.game.framesShown(w[2]) then return w[1] end
    end
    return nil
end
-- JOURNEY-19r: a trainer's row is this window's when it names no trainer or this one
local function thisTrainer(r)
    local p = type(r.place) == 'table' and r.place or nil
    if not (p and p.npc) then return true end
    local npc = FS.game.npc()
    return npc == nil or tonumber(p.npc) == npc
end
function D.atWindow(errands)
    local win = D.windowOpen()
    if not win then return nil end
    if win == 'auction house' then                                                               -- JOURNEY-19r
        local first
        for _, r in ipairs(errands) do
            if not r.wait and not r.quiet and D.isHouse(r) then
                if first then return r end
                first = r
            end
        end
        return first
    end
    local E = FS.errands
    local best, bestRank
    for _, r in ipairs(errands) do
        if not r.wait and not r.quiet then
            local kind = E and E.kindOf and E.kindOf(r)
            if (r.owner == D.WINDOW_OWNERS[win] or (kind and D.WINDOW_KINDS[win][kind]))
                    and (win ~= 'trainer' or thisTrainer(r)) then
                local rank = (D.lastOnQuick(r) and 1000) or (E and E.ROW_ORDER and E.ROW_ORDER[kind]) or 50
                if not best or rank < bestRank then best, bestRank = r, rank end
            end
        end
    end
    return best
end

-- UI-28 (11-16: "its button presses only these, the rest waits for the companion"): a row of the house's own work.
function D.isHouse(r)
    if D.HOUSE_OWNERS[r.owner or ''] then return true end
    local kind = FS.errands and FS.errands.kindOf and FS.errands.kindOf(r)
    return kind ~= nil and D.HOUSE_KINDS[kind] == true
end

------------------------------------------------------------------------------------------- the plan's row menu
-- JOURNEY-15 (11-27: "there has to be OPTIONS on the row(s) i'm currently on for like \"Do this quest in the
-- background\" so i can move on to the next row"; "10. all three"): what he chose on the mode's step rows, applied to the
-- steps as the mode gives them. In the background and Later last while the journey does (its stamp); a dropped quest is
-- kept for the character, so his next plans can leave it out (`planEdits`).
local function planState(name)
    local s = D:charSaved()
    if not s then return {bg = {}, later = {}, n = 0}, {} end
    local j = FS.ask(name, 'journey')
    local stamp = type(j) == 'table' and j.stamp or nil
    local p = s.plan
    if type(p) ~= 'table' or p.mode ~= name or p.stamp ~= stamp then
        p = {mode = name, stamp = stamp, bg = {}, later = {}, n = 0}
        s.plan = p
    end
    s.dropped = type(s.dropped) == 'table' and s.dropped or {}
    s.tooHard = type(s.tooHard) == 'table' and s.tooHard or {}
    return p, s.dropped, s.tooHard
end
-- JOURNEY-30: the level a quest he put off as too hard waits for, while he is under it; at it, the mark goes, a chat line
-- says the quest is back, and Leveling asks for a new plan with it (`hardBack`).
local function heldTo(id)
    local s = D:charSaved()
    local hard = s and type(s.tooHard) == 'table' and s.tooHard
    local n = hard and tonumber(hard[id])
    if not n then return nil end
    local me = FS.ask('Characters', 'me') or {}
    local lvl = tonumber(me.level)
    if lvl and lvl >= n then
        hard[id] = nil
        s.hardBack = type(s.hardBack) == 'table' and s.hardBack or {}
        s.hardBack[id] = n
        local qd = FS.ask('Quest data', 'quest', id)
        local t = type(qd) == 'table' and qd.n or ('Quest ' .. id)
        say(tostring(t) .. ', put off as too hard, is back in your plan at level ' .. n .. ' (JOURNEY-30).')
        D:announce('hardBack', id, n)
        return nil
    end
    return n
end
D.heldTo = heldTo
local function questOf(owner, key)
    local q = FS.ask(owner, 'questOf', key)
    if type(q) ~= 'table' or not tonumber(q.quest) then return nil end
    return q, tonumber(q.quest)
end

-- JOURNEY-15b (12-16, Brightwell in Darkshire, Look to the Stars picked up, "Later" on its Bronze Tube: "now its telling me
-- to pick up the quest i just picked up alreay"): the pickup of a quest that needs one put off Later (the quest data's
-- earlier quests, QUEST-28d), while that one is not turned in, goes Later with it, and so its own steps and the chain
-- behind it: the sequence of the one it waits on.
local function laterNeed(q, id, lateOf)
    if not next(lateOf) or q.kind ~= 'pick' then return nil end
    local d = FS.ask('Quest data', 'quest', id)
    if type(d) ~= 'table' then return nil end
    local function done(p) return FS.ask('Quests', 'done', p) == true end
    local p1 = type(d.p1) == 'table' and d.p1 or {}
    if #p1 > 0 then                                                                     -- one of them is enough
        local seq, open = nil, false
        for _, p in ipairs(p1) do
            p = tonumber(p)
            if p and done(p) then open = true elseif p and lateOf[p] then seq = seq or lateOf[p] end
        end
        if seq and not open then return seq end
    end
    for _, p in ipairs(type(d.pg) == 'table' and d.pg or {}) do                         -- each of them
        p = tonumber(p)
        if p and lateOf[p] and not done(p) then return lateOf[p] end
    end
    return nil
end

-- The steps with his choices on them: a dropped quest's steps left out; a step put off Later (and its quest's steps after
-- it, and the chain's next quests waiting on it, JOURNEY-15b) at the end, in the order he put them off; a background
-- objective greyed in place, so the To do moves on.
function D.applyPlan(name, steps)
    if #steps == 0 or #FS.answering('questOf') == 0 then return steps end
    local plan, dropped = planState(name)
    local out, late, lateOf = {}, {}, {}
    for _, r in ipairs(steps) do
        local q, id = questOf(name, r.key)
        local seq = plan.later[r.key] or (id and lateOf[id]) or (id and laterNeed(q, id, lateOf))
        local back = id and heldTo(id)
        if id and dropped[id] then
            -- crossed off the plan (JOURNEY-15's Drop)
        elseif back then
            -- JOURNEY-30: too hard for now: greyed in place till the level he picked, the To do moves on
            r.wait = 'Too hard for now: back in your plan at level ' .. back
            r.tooHard = back
            out[#out + 1] = r
        elseif seq then
            if id then lateOf[id] = seq end
            late[#late + 1] = {r = r, seq = seq, i = #late}
        else
            if id and q.kind == 'obj' and plan.bg[id] then
                r.wait = r.wait or 'In the background: do it as you pass by; the plan moves on'
                r.background = true
            end
            out[#out + 1] = r
        end
    end
    table.sort(late, function(a, b) if a.seq ~= b.seq then return a.seq < b.seq end return a.i < b.i end)
    for _, e in ipairs(late) do out[#out + 1] = e.r end
    return out
end

-- The menu's entries on a step row of the mode in control (the Companion's one right-click menu, QUEST-22b): an
-- objective "In the background" (or "Back in the plan"), any step "Later", a pickup or an objective "Drop", and one in his
-- quest log "Drop and abandon". A pickup's "Not here" and "Here, but no such quest" are Quests' own entries.
function D.rowMenu(row)
    if type(row) ~= 'table' or row.kind ~= 'step' or row.owner ~= current() then return nil end
    local q, id = questOf(row.owner, row.key)
    if not id or not (q.kind == 'pick' or q.kind == 'obj' or q.kind == 'turn') then return nil end
    local plan = planState(row.owner)
    local items = {}
    if q.kind == 'obj' then
        items[#items + 1] = plan.bg[id] and {words = 'Back in the plan', id = 'fore'} or {words = 'In the background', id = 'bg'}
    end
    items[#items + 1] = {words = 'Later', id = 'later'}
    if q.kind ~= 'turn' then
        local back = heldTo(id)                                                         -- JOURNEY-30
        if back then
            items[#items + 1] = {words = 'Ready now (put off to level ' .. back .. ')', id = 'ready'}
        else
            items[#items + 1] = {words = 'Too hard for now...', id = 'hard', sub = D.hardLevels(id),
                                 subTitle = 'Too hard for now: back in your plan at'}
        end
        items[#items + 1] = {words = 'Drop', id = 'drop'}
        -- JOURNEY-15a (12-02, the Duskwood Missions: "they are never there and i keep dropping them but they keep coming
        -- back": eighteen quests of Field Captain Palandar, each drop let the next one in): every quest of its giver at once
        local n = q.kind == 'pick' and tonumber(q.npc) and FS.ask('Quest data', 'npc', tonumber(q.npc))
        local starts = type(n) == 'table' and type(n.starts) == 'table' and n.starts or nil
        if starts and #starts > 1 then
            items[#items + 1] = {words = 'Drop all ' .. #starts .. ' quests of ' .. tostring(q.who or n.name or 'this giver'),
                                 id = 'dropGiver'}
        end
        if q.kind == 'obj' and FS.ask('Quests', 'inLog', id) == true then
            items[#items + 1] = {words = 'Drop and abandon', id = 'abandon'}
        end
    end
    return {title = q.kind == 'obj' and {tostring(q.title or ('Quest ' .. id))} or nil, items = items}
end

-- JOURNEY-30 (11-30 later: "let the user decide what level to come back to it at and give them options when he right
-- clicks"): the levels Too hard for now offers: his next three, then the quest's own level when it is higher (else the
-- fourth), the quest's own marked "(its level)".
function D.hardLevels(id)
    local me = FS.ask('Characters', 'me') or {}
    local lvl = tonumber(me.level) or 1
    local qd = FS.ask('Quest data', 'quest', id)
    local ql = type(qd) == 'table' and tonumber(qd.l) or nil
    local out = {}
    for n = lvl + 1, lvl + 3 do out[#out + 1] = n end
    out[#out + 1] = (ql and ql > lvl + 3) and ql or (lvl + 4)
    local items = {}
    for _, n in ipairs(out) do
        items[#items + 1] = {words = 'Level ' .. n .. (n == ql and ' (its level)' or ''), id = 'hard:' .. n}
    end
    return items
end

function D.planPick(owner, key, choice)
    local q, id = questOf(owner, key)
    if not id then return false end
    local plan, dropped, hard = planState(owner)
    local title = tostring(q.title or ('Quest ' .. id))
    if choice == 'bg' then
        plan.bg[id] = true
        say('In the background: ' .. title .. '. Do it as you pass by; the plan moves on (JOURNEY-15).')
    elseif choice == 'fore' then
        plan.bg[id] = nil
        say(title .. ' is back in the plan.')
    elseif choice == 'later' then
        plan.n = (plan.n or 0) + 1
        plan.later[key] = plan.n
        say('Later: ' .. title .. ' moves to the end of your steps (JOURNEY-15).')
    elseif tostring(choice):match('^hard:%d+$') then                                     -- JOURNEY-30
        local n = tonumber(tostring(choice):match('^hard:(%d+)$'))
        hard[id] = n
        say('Too hard for now: ' .. title .. ' waits in your plan until level ' .. n .. ' (JOURNEY-30). Right-click it '
            .. 'for Ready now.')
    elseif choice == 'ready' then
        hard[id] = nil
        say(title .. ' is back in your plan.')
    elseif choice == 'dropGiver' then                                                     -- JOURNEY-15a
        local n = tonumber(q.npc) and FS.ask('Quest data', 'npc', tonumber(q.npc))
        local count = 0
        for _, qid in ipairs(type(n) == 'table' and type(n.starts) == 'table' and n.starts or {}) do
            qid = tonumber(qid)
            if qid and not dropped[qid] then dropped[qid] = clock(); count = count + 1 end
        end
        say('Dropped ' .. count .. ' quests of ' .. tostring(q.who or (n and n.name) or 'that giver')
            .. ': crossed off your plan and left out of the next ones (JOURNEY-15a).')
    elseif choice == 'drop' or choice == 'abandon' then
        dropped[id] = clock()
        say('Dropped ' .. title .. ': crossed off your plan and left out of the next ones (JOURNEY-15).')
        -- "Drop and abandon": Quests abandons it, inside this click, as its own row's press does
        if choice == 'abandon' then D:announce('pressed', 'Quests', 'abandon:' .. id, 'menu') end
    else
        return false
    end
    D:announce('planEdited', owner, key, choice)
    D.schedule()
    return true
end

-------------------------------------------------------------------------------------------------- the list
local function leftRows(s, list)
    -- UI-53a, QUEST-12e: what this character was working on, kept while he plays (its first rows that can be done)
    local words = {}
    for _, r in ipairs(list) do
        if not r.wait and #words < D.LEFT_ROWS then words[#words + 1] = r.words end
    end
    local sig = table.concat(words, '\n')
    if #words > 0 and s.leftSig ~= sig then s.left, s.leftSig, s.leftAt = words, sig, clock() end
end

-- CRAFT-MODE-01: a need the mode in control does not show at all: its module's own, or a craft Professions makes for it
-- ("craft:<module>:...").
function D.hidden(hides, e)
    -- MONEY-13e (12-03, Farstride farming in Ironforge, the pack planned but not shown: "its not"): a need that says so
    -- shows whatever the mode hides (the starter pack's letter and buys while he farms)
    if type(e.need) == 'table' and e.need.anyMode then return false end
    if hides[e.owner] then return true end
    if e.owner == 'Professions' then
        local sub = tostring(e.key):match('^craft:([^:]+):')
        return sub ~= nil and hides[sub] == true
    end
    return false
end

function D.build()
    dirty = false
    tell()                                         -- DUNGEON-08c: a trip on the Crafting side changes what leads
    local name = current()
    local mode = FS.modeOf(name) or {}
    local shows = mode.shows or FULL
    local saved = D:charSaved()
    local list, wait = {}, {now = 0, soon = 0, way = 0, someday = 0}
    local waitRows = {}                                                         -- UI-66: what the Waiting line names
    local function held(r) waitRows[#waitRows + 1] = r end
    local buckets = {now = {}, soon = {}, way = {}, someday = {}}
    local all = {}                                       -- every need's row, shown or not (ROUTE-04a)
    local quick, quickRank, quickOrd, quickOwner
    local calm = false                                   -- QUEST-06z: a quick thing ranked apart out of a fight
    local fighting = D.locking or FS.game.inCombat()
    local buffs = {}
    local hides = hidesOf(mode)
    for _, e in ipairs(FS.needs.list()) do
      if not (hides and D.hidden(hides, e)) then                            -- CRAFT-MODE-01
        local n = e.need
        local kinds = D.BUFFS[e.owner]
        local buff = n.buff or (kinds and kinds[e.key])
        if buff then
            if not (n.wait or counterWait(n)) then
                local r = rowOf(e.owner, e.key, n, 'buff')
                r.buff, r.order = buff, n.order or D.BUFF_ORDER[buff] or 9
                buffs[#buffs + 1] = r
            end
        elseif n.quick then
            -- QUEST-22e: a quick thing of the moment (`quickFirst`: "Not here" at the giver's spot) goes before the rest.
            -- QUEST-06y (12-05, "can't click on my well item in my bags because its being taken buy lenna follow me": the Well Water Sample Kit at the Jansen
            -- Stead well lost the button to "Lenna: follow me", the board going by owner A to Z): `quickFirst = 2`, a
            -- quest's item at its place, next; the rest by the board's order
            local rank = n.quickFirst == true and 1 or tonumber(n.quickFirst) or 9
            -- QUEST-06z (12-06, his pick "Talent first, out of combat" to: "how am i supposed to use a todo to get the
            -- talent point here?": Extra-Destructive Explosives at their place held the Quick button, QUEST-06y): out of
            -- a fight its `quickCalm` rank (a free talent point's: ahead of a quest's item, after "Not here")
            if n.quickCalm then
                calm = true
                if not fighting then rank = tonumber(n.quickCalm) or rank end
            end
            -- QUEST-15k (12-11: "i still have Hall of Thanes level 15 quest that you aren't having me abandon first"):
            -- within a rank and one owner its `quickOrder`, lowest first (the quests to let go: the lowest level first)
            local ord = tonumber(n.quickOrder) or 0
            if not (n.wait or counterWait(n)) and (not quick or rank < quickRank
                    or (rank == quickRank and e.owner == quickOwner and ord < quickOrd)) then
                quick, quickRank, quickOrd, quickOwner = rowOf(e.owner, e.key, n, 'quick'), rank, ord, e.owner
            end
        else
            local r = rowOf(e.owner, e.key, n, n.urgency)
            all[r.id] = r
            table.insert(buckets[n.urgency], r)
        end
      end
    end
    table.sort(buffs, function(a, b) if a.order ~= b.order then return a.order < b.order end return a.id < b.id end)
    for _, u in ipairs(URGENCIES) do table.sort(buckets[u], cheapest) end
    local function add(l) for _, r in ipairs(l) do list[#list + 1] = r end end
    if shows.now then add(buckets.now) else wait.now = #buckets.now; for _, r in ipairs(buckets.now) do held(r) end end
    if shows.steps then
        local steps = {}
        for i, s in ipairs(FS.ask(name, 'steps') or {}) do
            if type(s) == 'table' and type(s.words) == 'string' then
                steps[#steps + 1] = rowOf(name, s.key or ('step' .. i), s, 'step')
            end
        end
        for _, r in ipairs(D.applyPlan(name, steps)) do list[#list + 1] = r end            -- JOURNEY-15
    end
    if shows.soon == 'town' and inTown() then
        add(buckets.soon)
    elseif shows.kit then
        for _, r in ipairs(buckets.soon) do
            if r.kit then list[#list + 1] = r else wait.soon = wait.soon + 1; held(r) end
        end
    else
        wait.soon = #buckets.soon
        for _, r in ipairs(buckets.soon) do held(r) end
    end
    for _, r in ipairs(buckets.way) do
        if shows.way and (shows.way ~= 'near' or isNear(r)) then list[#list + 1] = r else wait.way = wait.way + 1; held(r) end
    end
    if shows.someday and #list == 0 then add(buckets.someday)
    else wait.someday = #buckets.someday; for _, r in ipairs(buckets.someday) do held(r) end end
    D.waitNames = D.namesOf(waitRows)
    -- Errands (squire/spec/errands.md): in a town, the town's rows as the visit's walk, each with its stop's number;
    -- what this town cannot do leaves the list for its "Next city" line. It never changes an urgency.
    list = FS.ask('Errands', 'order', list, {town = inTown(), mode = name, shows = shows}) or list
    -- DUNGEON-08a (12-17: "not show my other quests from leveling"): while a dungeon holds the list its class quest's
    -- pickup (Class kit, QUEST-29k) waits, as the journey's steps do; it comes back when the trip ends
    if (name == 'Leveling' or name == 'Party') and FS.ask(name, 'dungeonHolds') then
        local keep = {}
        for _, r in ipairs(list) do
            if r.owner == 'Class kit' and not r.asked then
                if wait[r.kind] then wait[r.kind] = wait[r.kind] + 1 end
                held(r)
            else keep[#keep + 1] = r end
        end
        list = keep
    end
    -- JOURNEY-19 (11-30: "you have it backwards, quests are first, they should always be showing where to go next in my
    -- journey, its the mailbox, repair, vendors.. etc that should be where quests are now and i pick them up as needed";
    -- "put the blue stuff like mail, repair, vendor, on the smaller todo button, keep the quest stuff in the main todo"):
    -- leveling, the list is what must be done now (no errand), the journey's steps, the rest, then the town's errands;
    -- the To do leads the journey, the Quick button the errand (the one he stands at, an open counter's, else the next)
    -- JOURNEY-19a (12-01: "only quests and journey get the main todo button, destroying goes to the 2nd todo"): what is
    -- not the journey's (D.JOURNEY's owners, a row he asked for, a trip's own button) is with the errands: the blue
    -- section, the Quick button's, never the To do's while a quest step is left
    local errandSet, errandQuick, errandHere = {}, nil, false
    local syncWait                                                -- JOURNEY-19n: the Sync while the app works on it
    -- JOURNEY-19c (12-02, in a party: "Sell junk ... Gavin Gnarltree" on the To do: "i think we just need to copy over
    -- the todo button behavior of non party mode. the top todo if just for qeusting right?"): Party's list as Leveling's
    -- JOURNEY-19l (12-07, asked "Should Farming also stop putting town errands before the farm?": "yes farming should
    -- too"): Farming's too, its town errands (D.ERRANDS' owners, a Sync) on the Quick button and in the errands, the farm
    -- the To do's; the rest of its list stays as it was
    local farming = name == 'Farming'
    -- JOURNEY-19m (12-09, Lenna in Crafting Mode in Stormwind, the flight path's stop pushed back by a repair, a new
    -- listing and the mail: "shes in crafting modes errands are irrelevent"): the push's own list keeps the To do, in its
    -- order; an errand that does not supply it (a repair, a flight path, junk to sell, the house's sales, a Sync) is the
    -- Quick button's and the Errands section's, whenever she likes
    if name == 'Crafting' then
        local keep, errands = {}, {}
        for _, r in ipairs(list) do
            local owner = r.owner or ''
            local errand = owner ~= name and not (r.asked or r.button) and not D.suppliesPush(r)
                and (D.ERRANDS[owner] or r.asErrand or owner == 'Travel' or owner == 'Desktop link')
            if errand then errands[#errands + 1] = r; errandSet[r.id] = true; r.section = 'errands'
            else keep[#keep + 1] = r end
        end
        list = keep
        for _, r in ipairs(errands) do list[#list + 1] = r end
        local here, nextE, picked, sync, junk
        local syncStep = (FS.ask('Desktop link', 'sync') or {}).step
        for _, r in ipairs(errands) do
            if r.owner == 'Desktop link' and not sync and not r.wait then sync = r end
            if r.owner == 'Desktop link' and r.wait and syncStep == 'waiting' then syncWait = syncWait or r end   -- JOURNEY-19n
            if not r.wait then
                if r.id == saved.pick then picked = r end
                -- FARM-21b: a quiet errand (gathering on the way) is the Quick button's only when he picks it
                if D.lastOnQuick(r) then junk = junk or r                                -- JOURNEY-19o
                elseif not r.quiet then
                    nextE = nextE or r
                    if not here and D.errandHere(r) then here = r end
                end
            end
        end
        local atWin = D.atWindow(errands)                                           -- JOURNEY-19q
        errandQuick = sync or atWin or here or picked or (junk and D.errandHere(junk) and junk) or syncWait or nextE or junk  -- 19p
        errandHere = sync ~= nil or (atWin ~= nil and not D.lastOnQuick(atWin)) or (atWin == nil and here ~= nil)
    end
    if name == 'Leveling' or name == 'Party' or farming then
        local first, quests, other, errands = {}, {}, {}, {}
        for _, r in ipairs(list) do
            if r.owner == name then r.stop = nil; quests[#quests + 1] = r
            elseif D.ERRANDS[r.owner or ''] or r.asErrand
                    or (not farming and not (D.JOURNEY[r.owner or ''] or r.asked or r.button)) then
                errands[#errands + 1] = r; errandSet[r.id] = true; r.section = 'errands'
            elseif r.kind == 'now' and not (r.owner == 'Class kit' and (r.wait or r.quiet)) then  -- QUEST-29k: after
                if r.owner == 'Class kit' then r.stop = nil end                        -- JOURNEY-19f: no town stop
                first[#first + 1] = r
            else other[#other + 1] = r end
        end
        list = {}
        for _, part in ipairs({first, quests, other, errands}) do for _, r in ipairs(part) do list[#list + 1] = r end end
        local here, nextE, picked, sync, junk
        -- JOURNEY-19i: the Sync's reload leads the Quick button over every errand; one the app has not answered after
        -- two reloads stays in the errands, greyed
        -- JOURNEY-19n (12-11, reloaded at the auction house: "the 2nd todo button is completely occupied. why can't it
        -- just pop up when its ready instead of forcing me to do nothing?"): while the app works on it the Sync waits
        -- greyed in the errands and leaves the button to the rest; it takes the button when its reload is ready, and
        -- is the button's greyed only when nothing else is
        local syncStep = (FS.ask('Desktop link', 'sync') or {}).step
        for _, r in ipairs(errands) do
            if r.owner == 'Desktop link' and not sync and not r.wait then sync = r end
            if r.owner == 'Desktop link' and r.wait and syncStep == 'waiting' then syncWait = syncWait or r end
            if not r.wait then
                if r.id == saved.pick then picked = r end
                -- FARM-21b: a quiet errand (gathering on the way) is the Quick button's only when he picks it
                if D.lastOnQuick(r) then junk = junk or r                                -- JOURNEY-19o
                elseif not r.quiet then
                    nextE = nextE or r
                    if not here and D.errandHere(r) then here = r end
                end
            end
        end
        -- JOURNEY-19p (12-13, a new leveling path asked in Stormwind, "Collect your mail" on the Quick button, the mailbox
        -- 65 yd off, while the app worked: "on a sync the 2nd todo needs to show some kind of waiting action button for
        -- the 2nd sync"): the waiting Sync, its wait counted down, is the button's over an errand away from him; an
        -- errand he stands at (JOURNEY-19n: the auction house), his pick, and a quick thing of the moment keep it
        local atWin = D.atWindow(errands)                                           -- JOURNEY-19q
        errandQuick = sync or atWin or here or picked or (junk and D.errandHere(junk) and junk) or syncWait or nextE or junk  -- 19a, 19o
        errandHere = sync ~= nil or (atWin ~= nil and not D.lastOnQuick(atWin)) or (atWin == nil and here ~= nil)
    end
    D.errandIds = errandSet

    -- JOURNEY-18c (12-04, Thumpwell in Kharanos, a new leveling path just asked: "the sync taking over the todo should have top
-- priority so i can reload": the To do kept "Pick up The Shade of Elura · Elanaria", his pick from Beat Bartleby's
-- row two class quests before): the Sync of a path he
    -- asked for is the list's first row and the To do's, over everything
    for i, r in ipairs(list) do
        if r.overShares and not r.wait then
            if i > 1 then table.insert(list, 1, table.remove(list, i)) end
            break
        end
    end
    local index = {}
    for _, r in ipairs(list) do index[r.id] = r end
    -- ROUTE-04a (11-19, Ashgrove in Lakeshire: "Train level 20 spells" clicked, then gone a few steps out of town; "when i
    -- clicked on a row i expect that to take me there and it to stick right?"): his pick stays on the list, however far
    -- and out of town, while the need behind it stands; a row only changing form (folding into "Next city") never ends it.
    local pick = saved.pick
    if pick and not index[pick] and all[pick] then
        local r = all[pick]
        local at = #list + 1
        for i, x in ipairs(list) do if x.kind ~= 'now' then at = i; break end end
        table.insert(list, at, r)
        index[pick] = r
        if wait[r.kind] and wait[r.kind] > 0 then wait[r.kind] = wait[r.kind] - 1 end
    end
    -- UI-25c (11-24, Idlewood: "stuck, no direction, no pointer, no markers"): a greyed pick with no place takes no aim
    if pick and index[pick] and index[pick].wait and not placeOf(index[pick]) then saved.pick, pick = nil, nil end
    -- UI-25d (12-04, Thumpwell in Kharanos, a new leveling path just asked: "the sync taking over the todo should have top
-- priority so i can reload": the To do kept "Pick up The Shade of Elura · Elanaria", his pick from Beat Bartleby's
-- row two class quests before): a pick of a row
    -- that names one thing (the class quest to pick up: its quest) lets go once the row names another
    if pick and index[pick] and index[pick].pickTag ~= nil and saved.pickOf ~= index[pick].pickTag then
        saved.pick, saved.pickOf, pick = nil, nil, nil
    end
    -- ROUTE-22: a pick whose work is done lets go; a list being made anew (its row gone a moment) never ends it
    if pick and not index[pick] then
        if not (pickGone and pickGone.id == pick) then pickGone = {id = pick, at = now()} end
        if now() - pickGone.at >= D.PICK_GONE then
            saved.pick, pickGone = nil, nil
        else
            D:after(D.PICK_GONE, D.schedule, 'pick gone')
        end
    else
        pickGone = nil
    end
    -- JOURNEY-19: an errand right here (an open counter's, the stop he stands at) takes the Quick button over a quick
    -- thing; the next errand only when there is none
    local plainQuick = quick                                                  -- UI-61c: the quick thing under the errand
    -- JOURNEY-19g: a row of the journey's he can do now (no errand): the To do's; none, the To do has nothing to press
    local journeyReady = false
    for _, r in ipairs(list) do if not r.wait and not errandSet[r.id] and not r.quiet then journeyReady = true; break end end
    -- BAG-09a (12-14, Sparkwright in Ironforge with his bags full of scrolls: "wouldn't comprehend scroll to free up bag
    -- space"; the Quick button said "Collect your mail" 30 yd from the mailbox for three minutes while he read 20 scrolls
    -- by hand): with the bags tight (full, or the mail holding more than they take), a quick thing that makes room right
    -- here (a scroll to read, a bag to put on) keeps the Quick button over an errand that fills them (the mail's things)
    local roomFirst = errandQuick and quick and quick.makesRoom and errandQuick.fillsBags
        and FS.ask('Mail', 'bagsTight') == true
    if errandQuick and not roomFirst then
        if errandHere or not quick then
            quick = errandQuick
            quick.quickErrand = true
            -- JOURNEY-19a: an errand away from him is the mouse's (a click leads there); his key does the To do's quest
            -- step, never walks him off to it (UI-61: the key's Quick is a right-here thing). JOURNEY-19g: with no
            -- journey row to do, his key presses it (it leads him there), as the mouse does
            quick.keyless = (not errandHere and journeyReady) or nil
        end
    end
    if quick then index[quick.id] = quick end
    for _, b in ipairs(buffs) do index[b.id] = b end
    rows, byId, waiting, quickRow, buffRows = list, index, wait, quick, buffs
    D.calmWaiting = calm
    D.tripIdsSeen(list)                                                                 -- JOURNEY-08m
    D.tripAfter()                                                                       -- JOURNEY-08n

    local top
    if FS.ask('Auction', 'houseOpen') == true then
        -- UI-28: at the house only the house's own work is the To do's; the rest waits for the house to close
        for _, r in ipairs(list) do if not r.wait and D.isHouse(r) then top = r; break end end
    else
        top = saved.pick and index[saved.pick]
        -- JOURNEY-19a: an errand he picked (its row, or the Quick button pressed away from it) leads the way, the To do
        -- keeps the quest step. JOURNEY-19g (12-06, Party in Stormwind: "why is buy potion not in the 2nd todo? didn't we
        -- already establish the 1st todo was ONLY for the journey steps?": "Buy 1 thing · Charys Yserian" on the To do,
        -- the Quick button empty, while the party's steps waited for his leaving errands): an errand is never the To do's,
        -- not even with every journey row greyed; it stays on the Quick button and the To do says so, greyed
        if top and errandSet[top.id] then top = nil end
        if not top or top.wait then
            top = nil
            -- QUEST-29k (12-07: "these class quests are getting in the way of everything"): a quiet row (a class quest:
            -- his to do when he likes) is never the To do's by itself, only once he picks it
            for _, r in ipairs(list) do
                if not r.wait and not errandSet[r.id] and not r.quiet then top = r; break end            -- JOURNEY-19
            end
        end
        -- ROUTE-05a/d (Trips): the trip's leg under way's own action (the Hearthstone, a teleport) takes the To do over his pick
        for _, r in ipairs(list) do if r.button and not r.wait and not errandSet[r.id] then top = r; break end end
        -- QUEST-13y (12-03, Party: "i grouped with lenna and the todo won't turn into the sync for a new route": three shares
        -- held the To do, QUEST-13r; his pick: "Asked path first"): the Sync of a path he asked for (Menu > New path) takes
        -- it over the shares; a Sync of our own asking stays behind them. JOURNEY-18c: over everything else too, below
    end
    for _, r in ipairs(list) do if r.overShares and not r.wait then top = r; break end end      -- JOURNEY-18c
    D.topId = top and top.id or nil
    -- UI-28a (12-06, "going through the list at the auction, todo saying "Nothing more at the house".... but its currently
    -- DOING something. so put what its doing on the todo when its searching or something"): at the house with nothing to
    -- press, the To do names what the house is busy with, greyed (the first of the house's waiting rows: a check, a scan,
    -- an answer to a post or a price); pressing it still does nothing
    -- UI-28b (12-06, at the Stormwind house: "i dont need to see "Every check of the visit runs..." everywhere a thousand times...  And the todo button being grayed out would be nice to see a waiting action on the button instead of just grayed out words.": the To do greyed "Buy Gooey Spider Cake: too dear, next
    -- visit" while the checks ran): only the house's work under way (a row's `working`: the checks, a scan, an answer to
    -- a post, a price or a cancel), never a row waiting for the next visit or for gold; it is shown working, not greyed
    D.houseBusy = nil
    if not top and FS.ask('Auction', 'houseOpen') == true then
        for _, r in ipairs(list) do
            if r.wait and r.working and D.isHouse(r) then
                local w = type(r.working) == 'table' and r.working or {}
                D.houseBusy = {words = w.words or r.words, wait = r.wait, owner = r.owner, frac = tonumber(w.frac), working = true}
                break
            end
        end
    end
    -- JOURNEY-19g: no journey row to do and errands left: the To do says where the errands are, on the button below.
    -- JOURNEY-19j (12-07: "errrands should never hold up the main todo button for questing in any mode"): it never says
    -- they come first (was: "Your errands first: N left"), as nothing of the journey waits for them
    D.idleWords = nil
    if not top and not D.houseBusy and errandQuick then
        local n = 0
        for _, r in ipairs(list) do if errandSet[r.id] and not r.wait then n = n + 1 end end
        D.idleWords = {words = string.format('Nothing on your %s right now · %d %s on the button below',
                                             name == 'Crafting' and 'push' or 'journey', n, n == 1 and 'errand' or 'errands'),
                       wait = name == 'Crafting'
                           and 'Errands never hold the push: they are the button below, whenever you like (JOURNEY-19m)'
                           or 'Your errands never hold your journey: they are the button below, whenever you like (JOURNEY-19j)'}
    end
    -- UI-61c (11-30 later: "both don't need this on their todo": the house's buy on the To do, UI-28, and on the Quick as
    -- the errand he stands at, JOURNEY-19): a row the To do does is never the Quick's too; the Quick keeps its own quick
    -- thing, else it is empty
    if quick and top and quick.id == top.id then
        quick = (plainQuick and plainQuick.id ~= top.id) and plainQuick or nil
        if not quick and syncWait and syncWait.id ~= top.id then quick = syncWait end                   -- JOURNEY-19n
        if quick then index[quick.id] = quick end
        quickRow = quick
    end
    leftRows(saved, list)
    local sig = signature(list, wait, quick, name, saved.pick, buffs) .. '\n' .. tostring(D.topId)
    arm('To do', top)
    arm('Quick', quick)
    for i = 1, D.BUFFS_MAX do arm('Buff ' .. i, buffs[i]) end
    if sig ~= lastSig then
        lastSig = sig
        -- the top row is what the To do button does: a UI labels the button with it, never guesses
        D:announce('list', D.view(), D.waitingView(), D.topId, quickRow and copy(quickRow), D.buffsView())
    end
end

local function schedule()
    if dirty then return end
    dirty = true
    D:task(D.build, {label = 'list', combat = true, first = true})       -- OTHER-11h: the To do itself
end
D.schedule = schedule
-- QUEST-06z: a fight begins with a quick thing of its calm rank on the Quick button (a talent point): the list is built
-- once more before the lock (Q-SEC-14), so the quest's item has the button for the fight; at its end, built again.
FS.game.beforeLock(function()
    if not (quickRow and quickRow.quickCalm) then return end
    D.locking = true
    local ok, err = pcall(D.build)
    D.locking = false
    if not ok then FS.game.say('ForeverSquire: the Quick button could not change before the fight (' .. tostring(err) .. ')') end
end)
D:listen('PLAYER_REGEN_ENABLED', function() if D.calmWaiting then schedule() end end)
-- Tell the list again, unchanged, so what reads the way asks again (a lead that settled, a pin that ended).
local function retell()
    lastSig = nil
    schedule()
end

function D.view()
    local out = {}
    local pick = D:charSaved() and D:charSaved().pick
    for i, r in ipairs(rows) do
        local c = copy(r)
        c.picked = r.id == pick or nil
        out[i] = c
    end
    return out
end

function D.waitingView() return copy(waiting) end
D:answer('waitingNames', function() return D.waitNames end)                     -- UI-66
function D.buffsView()
    local out = {}
    for i, b in ipairs(buffRows) do out[i] = copy(b) end
    return out
end

D:answer('list', function() return D.view(), D.waitingView(), quickRow and copy(quickRow), D.topId, D.buffsView() end)
D:answer('houseBusy', function() return D.houseBusy end)                          -- UI-28a
D:answer('idleWords', function() return D.idleWords end)                          -- JOURNEY-19g
-- ROUTE-05e: whether a row is on the list now, shown or waiting (read in place, nothing copied)
D:answer('hasRow', function(id)
    for _, r in ipairs(rows) do if r.id == id then return true end end
    for _, r in ipairs(waiting) do if r.id == id then return true end end
    return false
end)
D:answer('buffs', D.buffsView)

------------------------------------------------------------------------------------------- his own pin (UI-25)
-- UI-25 (11-14: "when i select an item i need from the vendors tab and click i no longer get an arrow to where they are
-- located"): a pin he made by hand leads the way until he is there (25 yd, ROUTE-04's), picks a row, or 30 min pass. Two
-- kinds: his own map pin (the game's waypoint, when it is not ours), and a dungeon he picked from the Companion's menu
-- (UI-55b's "Go to a dungeon..."). Kept over a reload for its full time (UI-47).
D.PINS_KEPT = 5              -- UI-25: his last map pins remembered, so one given back (ROUTE-03a) keeps its own time
local function sameSpot(a, b)
    return a ~= nil and b ~= nil and a.map == b.map and math.abs((a.x or 0) - (b.x or 0)) < 0.05
        and math.abs((a.y or 0) - (b.y or 0)) < 0.05
end
-- His map pins as made: {map, x, y, at, ended}. A pin given back to the game after ours replaced it is the same pin: it
-- leads only for what is left of its 30 minutes, and never again once it ended (he got there, picked a row, Stop).
local function pastPin(place)
    local s = D:charSaved()
    for _, e in ipairs(s and type(s.pins) == 'table' and s.pins or {}) do if sameSpot(e, place) then return e end end
    return nil
end
-- JOURNEY-08n: a dungeon trip has a place of its own (s.trip), beside his map pin (s.hand): a pin he puts on the map, a
-- row he clicks or a Find never ends it (they ended it unsaid while the two shared one place)
local function forget(s, h)
    if not (s and h) then return end
    if s.trip == h then s.trip = nil; return end
    if s.hand == h then s.hand = nil end
    local e = h.kind == 'map' and pastPin(h.place)
    if e then e.ended = true end
end
local function moveTrip(s)                                   -- a trip saved before JOURNEY-08n, in his pin's place
    if s and type(s.hand) == 'table' and s.hand.kind == 'dungeon' then s.trip, s.hand = s.hand, nil end
end
-- JOURNEY-08m (12-16, Brightwell: "in between resets i think go to a dungeon dropped and i was doing regular quests
-- thinking they were dungeon quests": Excavation Site: Wetlands, picked at 13:31, ended by itself at 16:31 with Fire Taboo,
-- step 2 of Rethiel's chain, half done; nothing said it): a dungeon trip's 3 hours count from the last time he worked one
-- of its quests (taken, an objective's count up, done, turned in: D.tripWorked), never while he works them; when it ends
-- by the clock, the chat says so.
-- his own map pin (UI-25): 30 minutes
local function hand()
    local s = D:charSaved()
    moveTrip(s)
    local h = s and s.hand
    if type(h) ~= 'table' or not placeOf(h) then return nil end
    if clock() - (tonumber(h.at) or 0) > D.PIN_FOR then forget(s, h); return nil end
    return h
end
D.hand = hand
-- a dungeon he picked alone (JOURNEY-08h): 3 hours from the last time he worked one of its quests (JOURNEY-08m)
function trip()
    local s = D:charSaved()
    moveTrip(s)
    local h = s and s.trip
    if type(h) ~= 'table' or not placeOf(h) then return nil end
    local from = math.max(tonumber(h.at) or 0, tonumber(h.last) or 0)                   -- JOURNEY-08m
    if clock() - from > D.DUNGEON_FOR then
        s.trip = nil
        say(string.format('Going to %s ended: 3 hours with none of its quests worked on. The Dungeon button picks it '
                          .. 'again (JOURNEY-08m).', tostring(h.dungeon or h.words or 'the dungeon')))
        return nil
    end
    return h
end
D.trip = trip
-- JOURNEY-08m: the quests the trip has shown (its rows' quests, kept with the pick) and his work on one of them, or on any
-- quest of its dungeon (JOURNEY-08n: in the run and after it)
function D.tripIdsSeen(list)
    local s = D:charSaved()
    local h = s and s.trip
    if type(h) ~= 'table' then return end
    h.ids = type(h.ids) == 'table' and h.ids or {}
    for _, r in ipairs(list) do
        local n = D.tripRow(r) and tonumber(tostring(r.key or ''):match('(%d+)$'))
        if n then h.ids[n] = true end
    end
end
function D.tripWorked(id)
    id = tonumber(id)
    local h = id and trip()
    if not h then return end
    if (type(h.ids) == 'table' and h.ids[id]) or FS.ask('Dungeons', 'ofQuest', id) == h.dungeon then h.last = clock() end
end
for _, ev in ipairs({'accepted', 'turnedIn', 'objectiveDone', 'complete', 'progress'}) do
    D:listen('Quests.' .. ev, function(id) D.tripWorked(id) end)
end
local function endHand()
    local s = D:charSaved()
    if not (s and s.hand) then return end
    forget(s, s.hand)
    retell()
end
D.endHand = endHand
local function endTrip(why)
    local s = D:charSaved()
    if not (s and s.trip) then return end
    s.trip = nil
    if why then say(why) end
    retell()
end
D.endTrip = endTrip
-- JOURNEY-08n: in the dungeon he picked, the trip is in its run (inside, the run's own rows lead, QUEST-10e); out of it
-- again, alive, its turn-ins lead (Leveling's trip rows); with none left the trip ends and the chat says so. A quest of it
-- not finished in the run keeps it while he stands by the entrance (back in, maybe); D.AFTER_AWAY yards off, it ends.
D.AFTER_AWAY = 100
local function inTripDungeon(h)
    for _, n in ipairs(FS.ask('Dungeons', 'here') or {}) do if n == h.dungeon then return true end end
    return false
end
function D.tripAfter()
    local h = trip()
    if not h then return end
    if inTripDungeon(h) then
        if not h.ran then h.ran, h.last = clock(), clock() end
        return
    end
    if not h.ran or current() ~= 'Leveling' or FS.game.dead() then return end
    local lead, left = false, {}
    for _, r in ipairs(rows) do
        if D.tripRow(r) then
            if not r.wait then lead = true end
            if tostring(r.key or ''):match('^dleft') then left[#left + 1] = tostring(r.leftTitle or r.words) end
        end
    end
    if lead then return end
    if #left > 0 then
        local d = yards(h.place)
        if d and d < D.AFTER_AWAY then return end
    end
    local name = tostring(h.dungeon or h.words or 'the dungeon')
    if h.auto and #left == 0 and not (type(h.ids) == 'table' and next(h.ids)) then              -- DUNGEON-08b
        endTrip(string.format('Out of %s: none of its quests to turn in. Dungeon mode off (DUNGEON-08b).', name))
        return
    end
    endTrip(#left == 0
        and string.format('Going to %s done: every quest of it is turned in (JOURNEY-08n).', name)
        or string.format('Going to %s done: what was ready is turned in. Not finished in the run, kept in your log for '
                         .. 'another run: %s (JOURNEY-08n).', name, table.concat(left, ', ')))
end
-- DUNGEON-08b (12-17: "it needs to just STAY in dungeon mode when i'm IN the dungeon and not show my other quests from
-- leveling"): going into a dungeon with none picked (alone, the switch's side leading) picks it, already in its run, so
-- the Dungeon button lights and, out again, its turn-ins lead (JOURNEY-08n)
function D.autoTrip(name)
    if not name or trip() or current() ~= 'Leveling' or FS.ask('Party', 'takesDungeon') then return false end
    local ent = FS.ask('Dungeons', 'entrance', name)
    if not (type(ent) == 'table' and ent.map and ent.x and ent.y) then return false end
    local s = D:charSaved()
    local t = clock()
    s.trip = {place = {map = ent.map, x = ent.x, y = ent.y, name = name .. ' entrance'}, words = name, kind = 'dungeon',
              dungeon = name, at = t, ran = t, last = t, auto = true,
              why = 'You went into ' .. name .. ': Dungeon mode, its run, then its turn-ins (DUNGEON-08b)'}
    say(string.format('In %s: Dungeon mode on. Its run leads; out again, its turn-ins. The Dungeon button stops it.', name))
    retell()
    return true
end
-- DUNGEON-08: the dungeon picked, for the companion's Dungeon button: the one for both while Party leads (in its run too),
-- else his own trip; nil when none
function D.dungeonPick()
    local g = FS.ask('Party', 'go')
    if type(g) == 'table' and g.name then return {name = tostring(g.name), both = true, ran = g.ran} end
    local h = trip()
    if h then return {name = tostring(h.dungeon or h.words), ran = h.ran, auto = h.auto} end
    return nil
end
local function handRow(h)
    return {id = 'Director:pin', owner = 'Director', key = 'pin', kind = 'pin', words = h.words, place = copy(h.place),
            why = h.why, picked = true, asked = true, hand = h.kind}
end
-- A place he picked (a dungeon from the Companion's menu): his own pin. Stop's hold lets go (ROUTE-21: a pick).
function D.pinPlace(place, words, kind, why)
    if not (type(place) == 'table' and placeOf({place = place})) then return false end
    local s = D:charSaved()
    local p = copy(place)
    p.name = p.name or words
    local h = {place = p, words = words or p.name or 'Your pin', kind = kind or 'pin', why = why, at = clock()}
    if h.kind == 'dungeon' then s.trip = h else s.hand = h end                           -- JOURNEY-08n
    s.held = nil
    held = false
    retell()
    return true
end
-- The game's waypoint changed: one that is not ours (Trips' pin) nor his pin already is his own map pin; his map pin gone
-- from the game ends it. Read a frame later, so a pin Trips just set is known as ours.
function D.waypointChanged()
    local s = D:charSaved()
    if not s then return end
    local wp = FS.game.userWaypoint()
    local h = hand()
    if not wp then
        if h and h.kind == 'map' then endHand() end
        return
    end
    if h and sameSpot(wp, h.place) then return end
    local ours = FS.ask('Trips', 'pin')
    if type(ours) == 'table' and sameSpot(wp, ours.place) then return end
    if FS.ask('Trips', 'isOurs', wp) then return end                -- ROUTE-03c: a place ours pinned before, never his
    local past = pastPin(wp)
    if past and (past.ended or clock() - (past.at or 0) > D.PIN_FOR) then return end      -- given back: done with
    if not past then
        s.pins = type(s.pins) == 'table' and s.pins or {}
        past = {map = wp.map, x = wp.x, y = wp.y, at = clock()}
        table.insert(s.pins, past)
        while #s.pins > D.PINS_KEPT do table.remove(s.pins, 1) end
    end
    s.hand = {place = {map = wp.map, x = wp.x, y = wp.y, name = 'Your map pin'}, words = 'Your map pin', kind = 'map',
              why = 'A pin you put on the map: it leads until you are there, pick a row, or 30 minutes pass (UI-25)',
              at = past.at}
    s.held = nil
    held = false
    retell()
end

---------------------------------------------------------------------------------------------- the way (UI-42)
-- UI-42a (11-17: after a buy or a mail the plan catches up a moment later, and the arrow flicked to "Buy 11 Crawler Claw"
-- at the house for a second), 42b (11-17: "it told me to buy course thread and it just went off on its own again"), 42d
-- (11-19: "many times back and forth between vendor, bank, and ah"), 42e (11-22, his partner at Therum Deepforge: the arrow
-- to the bank 500 yd off and back three times in a minute while she crafted): the place the list leads to moves only
-- once the new place has led a second while the old row is still listed (8 s at a craft's station while that craft is
-- listed), never to a stop only a little nearer out of town (40 yd), and stays up to 6 s at a stop he just did while the
-- needs catch up. His own pick, a Find errand or his pin move it at once.
local followed, followedOwn, cand, candAt, holdAt, remindAt
local function stopKey(r)
    if not r then return nil end
    if FS.errands and FS.errands.groupOf then return FS.errands.groupOf(r) end
    local p = placeOf(r)
    return p and string.format('%s:%.1f:%.1f', tostring(p.map), p.x, p.y) or 'here'
end
local function isCraft(r) return FS.errands and FS.errands.kindOf and FS.errands.kindOf(r) == 'craft' end
local function atPlace(r)
    local p = placeOf(r)
    if not p then return true end                            -- done where he stands
    local d = yards(p)
    return d ~= nil and d <= D.AT_STOP
end
local function remind(after)
    local at = now() + after
    if remindAt and remindAt > now() and remindAt <= at + 0.05 then return end
    remindAt = at
    D:after(after + 0.05, function() remindAt = nil; retell() end, 'the way settles')
end
local NEED_KINDS = {now = true, soon = true, way = true, someday = true}
function D.steady(lead, own)
    local t = now()
    -- his own pick, Find errand or pin moves it at once, and so does its end (his action, never the plan catching up)
    if own or not followed or followedOwn then
        followed, followedOwn, cand, holdAt = lead, own, nil, nil
        return lead
    end
    if lead and stopKey(lead) == stopKey(followed) then
        followed, cand, holdAt = lead, nil, nil
        return lead
    end
    local old = byId[followed.id]
    if old and (old.kind == 'quick' or old.kind == 'buff') then old = nil end
    if not old then
        -- UI-42d: the stop he stands at just done; the needs it brings may come a moment later
        if followed.kind ~= 'pin' and not isCraft(followed) and placeOf(followed) and atPlace(followed)
            and t - lastNeedsAt < D.CATCH_QUIET then
            holdAt = holdAt or t
            if t - holdAt < D.CATCH_UP then
                remind(math.min(D.CATCH_QUIET, D.CATCH_UP - (t - holdAt)))
                return followed
            end
        end
        followed, cand, holdAt = lead, nil, nil
        return lead
    end
    holdAt = nil
    if not lead then
        followed, cand = nil, nil
        return nil
    end
    -- UI-42b: out of town a stop of the same kind takes over only when it is 40 yd nearer (in a town the visit's journey
    -- decides, CITY-08a)
    if NEED_KINDS[old.kind] and old.kind == lead.kind and not old.wait and placeOf(old) and placeOf(lead) and not inTown() then
        local a, b = yards(old.place), yards(lead.place)
        if a and b and b + D.NEARER >= a then
            cand = nil
            return copy(old)
        end
    end
    local key = stopKey(lead)
    if cand ~= key then cand, candAt = key, t end
    local settle = (isCraft(old) and atPlace(old)) and D.CRAFT_SETTLE or D.SETTLE           -- UI-42e
    if t - candAt >= settle then
        followed, cand = lead, nil
        return lead
    end
    remind(settle - (t - candAt))
    return copy(old)
end

-- What the way leads to (the arrow, arrival, Shortest Path): his pin, else the row he picked, else one he asked for
-- himself (Find), else the top row; in a quiet mode only the first three. ROUTE-21 (11-25: "i can't turn it off"):
-- after his Stop nothing leads until he picks something, asks Find, presses To do or changes the mode.
local function hold(on)
    if held == on then return end
    held = on
    local s = D:charSaved()
    if s then s.held = on and clock() or nil end           -- UI-47: kept over a reload
    retell()                                               -- the list is told again, so what shows the way redraws
end
-- JOURNEY-08h: a dungeon he picked alone leads its quests first, the mode's trip rows (Leveling's), then its entrance
D.TRIP_KEYS = {'^dpick%d+$', '^dturn%d+$', '^ddo%d+$', '^dgo$', '^dleft%d+$'}               -- dleft: JOURNEY-08n
function D.tripRow(r)
    if type(r) ~= 'table' or r.owner ~= current() then return false end
    local k = tostring(r.key or '')
    for _, p in ipairs(D.TRIP_KEYS) do if k:match(p) then return true end end
    return false
end
-- JOURNEY-08n: his map pin leads first (UI-25), then a row he clicked (the trip waits behind it), then the trip's first
-- row; before the run its entrance after them, in the run and after it never (inside, the run's rows lead)
function D.leading()
    if held then return nil end
    local h = hand()
    if h then return D.steady(handRow(h), true) end
    local pick = D:charSaved() and D:charSaved().pick
    local tr = trip()
    if tr then                                                                            -- JOURNEY-08h
        local p = pick and byId[pick]
        if not p or (p.wait and not placeOf(p)) then
            for _, r in ipairs(rows) do if D.tripRow(r) and not r.wait then return D.steady(r) end end
            if not tr.ran then return D.steady(handRow(tr), true) end
        end
    end
    local asked, top, picked
    for _, r in ipairs(rows) do
        if r.id == pick then picked = r end
        if r.asked and not asked then asked = r end
        if r.id == D.topId then top = r end
    end
    -- UI-25c: a greyed pick with no place takes no aim; the way stays the button's row's
    if picked and not (picked.wait and not placeOf(picked)) then
        local c = copy(picked)
        c.picked = true
        return D.steady(c, true)
    end
    if asked then return D.steady(copy(asked), true) end
    if (FS.modeOf(current()) or {}).quiet then return D.steady(nil, true) end
    -- JOURNEY-19g: the To do with nothing of the journey to do: the way leads to the Quick button's errand
    if not top and quickRow and quickRow.quickErrand and not quickRow.wait then top = quickRow end
    return D.steady(top and copy(top) or nil, false)
end
-- OTHER-11i (12-01): the compass, the HUD and the beacon each asked every frame; once a frame while nothing it reads moved
local leadMemo = {}
D.LEAD_KEEP = 1
function D.leadingNow()
    local s = D:charSaved()
    local h = s and s.hand
    local tr = s and s.trip                                                             -- JOURNEY-08n
    local m = leadMemo
    -- standing for D.LEAD_KEEP seconds at most (a pin's half hour and a settling lead go by the clock)
    if m.at and now() - m.at < D.LEAD_KEEP and m.clock and math.abs(clock() - m.clock) < D.LEAD_KEEP and m.rows == rows
            and m.top == D.topId and m.held == held and m.pick == (s and s.pick)
            and m.hand == h and m.handAt == (type(h) == 'table' and h.at or nil)
            and m.trip == tr and m.ran == (type(tr) == 'table' and tr.ran or nil) then
        return m.v
    end
    local v = D.leading()
    leadMemo = {at = now(), clock = clock(), rows = rows, top = D.topId, held = held, pick = s and s.pick, hand = h,
                handAt = type(h) == 'table' and h.at or nil, trip = tr, ran = type(tr) == 'table' and tr.ran or nil, v = v}
    return v
end
D:answer('leading', D.leadingNow)
D:answer('pickId', function() local s = D:charSaved(); return s and s.pick end)          -- QUEST-29k: the row he picked
-- OTHER-11o (12-02): Travel's arrival check (twice a second on the move) asked the whole list, every row copied, for one
-- row: the one he picked, else the button's; read in place, its id, owner, key and place (read-only)
D:answer('arrival', function()
    local pick = D:charSaved() and D:charSaved().pick
    local found
    for _, r in ipairs(rows) do
        if pick and r.id == pick then found = r; break end
        if not found and r.id == D.topId then found = r end
    end
    if not found and quickRow and quickRow.quickErrand and not quickRow.wait then found = quickRow end   -- JOURNEY-19g
    if found then return found.id, found.owner, found.key, found.place end
end)
D:answer('mode', current)
D:answer('goal', goal)                         -- MODE-01: 'Leveling' or 'Crafting', the whole account's
D:answer('activity', activity)                 -- MODE-02: this character's own (Farming, Party, No Mode), else nothing
-- CRAFT-MODE-01, FARM-50: the modules the mode in control hides ({[module] = true}), nothing when it hides none; Vendor
-- and Bank leave their stock alone too
D:answer('hides', function() return hidesOf(FS.modeOf(current())) end)
D:answer('modes', function() return FS.modes() end)
D:answer('held', function() return held end)
D:answer('pin', function() local h = trip() or hand(); return h and copy(h) or nil end)        -- JOURNEY-08n: the trip first
D:answer('dungeon', function() return D.dungeonPick() end)                                    -- DUNGEON-08
D:answer('rowMenu', D.rowMenu)
-- JOURNEY-30: the quests put off as too hard whose level came (id: level), for Leveling's ask of a new plan; one five
-- levels behind him is forgotten
D:answer('hardBack', function()
    local s = D:charSaved()
    local b = s and type(s.hardBack) == 'table' and s.hardBack
    if not b then return nil end
    local lvl = tonumber((FS.ask('Characters', 'me') or {}).level) or 0
    for id, n in pairs(b) do if (tonumber(n) or 0) + 5 < lvl then b[id] = nil end end
    return copy(b)
end)
-- JOURNEY-15: what he chose on the plan, for the mode and the journey compiler (his next plans leave a dropped one out).
D:answer('planEdits', function()
    local name = current()
    local plan, dropped, hard = planState(name)
    return {mode = name, background = copy(plan.bg), later = copy(plan.later), dropped = copy(dropped),
            tooHard = copy(hard)}
end)
-- UI-53: what a character was working on when it left (its first rows), for the characters window.
D:answer('left', function(key)
    local s = (not key or key == FS.game.me()) and D:charSaved() or (D:charsSaved() or {})[key]
    return type(s) == 'table' and s.left and copy(s.left) or nil, type(s) == 'table' and s.leftAt or nil
end)
D:answer('debug', function()
    local h = trip() or hand()
    return {mode = current(), goal = goal(), activity = activity(), rows = #rows, waiting = copy(waiting), quick = quickRow and quickRow.id,
            pick = D:charSaved() and D:charSaved().pick, armed = copy(armed), held = held, buffs = #buffRows,
            pin = h and string.format('%s (%s) map %s %.1f %.1f', tostring(h.words), tostring(h.kind), tostring(h.place.map),
                                      h.place.x or 0, h.place.y or 0) or nil,
            trip = h and h.kind == 'dungeon' and {ran = h.ran, there = h.there, at = h.at, last = h.last} or nil,   -- JOURNEY-08n
            following = followed and followed.id or nil, settling = cand, holding = holdAt and true or nil}
end)

-- A mode may take control by itself and give it back (Party, 11-28: "Party takes over from the mode he was in; End,
-- Resume, and leaving the party give the mode back"): the mode it took over from is kept, and given back only while the
-- one that took over is still in control. A mode he picks himself keeps the one he left the same way.
-- MODE-03: what it took over from is this character's own activity (nothing: the switch's side), never the switch.
local function switch(name)
    local s = D:charSaved()
    if not (s and FS.modeOf(name) and FS.state(name) == 'ready') or current() == name then return end
    s.before, s.takenBy = activity(), name
    s.mode, s.pick = name, nil
    hold(false)
    tell(true)
    schedule()
end
local function giveBack(name)
    local s = D:charSaved()
    if not s or s.takenBy ~= name or current() ~= name then return end
    local back = s.before
    s.before, s.takenBy = nil, nil
    s.mode, s.pick = (back and isActivity(back) and back ~= name) and back or nil, nil
    hold(false)
    tell(true)
    schedule()
end

-- UI-47 (11-23, the whole-process review; ROUTE-21: "the hold is kept over a /reload"): the pick and the Stop hold are
-- taken back at this character's next login within 30 minutes; his pin keeps its own 30 minutes.
D.def.init = function(m)
    local s = m:charSaved()
    if not s then return end
    if s.keptAt and clock() - s.keptAt > D.KEEP_FOR then s.pick, s.held = nil, nil end
    held = s.held ~= nil
    -- MODE-01 (11-29): Leveling and Crafting are the account's switch now, not a character's pick
    if s.mode == 'Leveling' or s.mode == 'Crafting' then s.mode = nil end
    if s.before == 'Leveling' or s.before == 'Crafting' then s.before = nil end
end
D.def.beforeSave = function(m)
    local s = m:charSaved()
    if s then s.keptAt = clock() end
end

-- What changes the list; nothing else wakes the Director.
D:listen('Core.ready', schedule)
-- A mode tells its steps changed with '<mode>.steps', and takes control or gives it back with '<mode>.takeOver' and
-- '<mode>.giveBack'.
D:listen('Core.ready', function()
    for _, name in ipairs(FS.modes()) do
        D:listen(name .. '.steps', schedule)
        D:listen(name .. '.redraw', schedule)      -- OTHER-11aj: its words alone moved (the party line), not its steps
        D:listen(name .. '.takeOver', function() switch(name) end)
        D:listen(name .. '.giveBack', function() giveBack(name) end)
        -- QUEST-25: a mode's row that takes the button now (a timed quest's turn-in, its objectives just done): picked
        -- for him, over a row he picked
        D:listen(name .. '.lead', function(key)
            if name ~= current() or not key then return end
            D:charSaved().pick = name .. ':' .. tostring(key)
            hold(false)
            schedule()
        end)
    end
end)
D:listen('Needs.changed', function() lastNeedsAt = now(); schedule() end)
D:listen('Core.moduleSwitched', schedule)
D:listen('Core.moduleStopped', schedule)
D:listen('PLAYER_UPDATE_RESTING', schedule)
D:listen('Travel.changed', schedule)
D:listen('Errands.changed', schedule)                -- a visit begun or ended, a counter closed, Go now
D:listen('TRAINER_SHOW', schedule)                   -- JOURNEY-19r: the trainer's window is where he is
D:listen('TRAINER_CLOSED', schedule)
for _, e in ipairs({'AUCTION_HOUSE_SHOW', 'AUCTION_HOUSE_CLOSED'}) do D:listen(e, schedule) end      -- UI-28
for e, name in pairs(D.COUNTERS) do D:listen(e, function() countersOpen[name] = true; schedule() end) end         -- UI-41
for e, name in pairs(D.COUNTER_CLOSE) do D:listen(e, function() countersOpen[name] = nil; schedule() end) end
D:listen('USER_WAYPOINT_UPDATED', function() D:after(0, D.waypointChanged, 'his pin') end)            -- UI-25
-- UI-25, UI-25b: his pin, or a greyed pick's place, reached (within 25 yd) ends it. Only while one stands.
D:listen('Travel.moved', function()
    local s = D:charSaved()
    if not s then return end
    local h = hand()
    if h then
        local d = yards(h.place)
        if d and d <= thereYards() then endHand() end
    end
    -- JOURNEY-08n: at its entrance the trip goes on (was: it ended there): its run, then its turn-ins
    local tr = trip()
    if tr and not tr.ran and not tr.there then
        local d = yards(tr.place)
        if d and d <= thereYards() then
            tr.there = clock()
            say('At ' .. tostring(tr.words) .. '. After the run, its turn-ins lead (JOURNEY-08n).')
        end
    end
    local r = s.pick and byId[s.pick]
    if r and r.wait and placeOf(r) then
        local d = yards(r.place)
        if d and d <= thereYards() then
            s.pick = nil
            retell()
        end
    end
end)

-- The buttons' presses (the game adapter reports them): the owner acts, or learns its secure action ran.
D:listen('Game.pressed', function(id, button)
    local r = byId[id]
    -- JOURNEY-19: the Quick button's errand while he is away from it: the way leads there (his pick), as a click on its row
    if r and r.quickErrand and button ~= 'row' then
        local p = placeOf(r)
        local d = p and yards(p)
        if p and not (d and d <= D.AT_STOP * 3) then D.pick(r.id); return end
    end
    if r then
        if r.kind ~= 'quick' and r.kind ~= 'buff' then hold(false) end
        -- JOURNEY-19a: the To do's quest step pressed while an errand he picked leads the way: the way is the quest's again
        local s = D:charSaved()
        if button == 'To do' and id == D.topId and s and s.pick and s.pick ~= id and D.errandIds and D.errandIds[s.pick] then
            s.pick = nil
            retell()
        end
        D:announce('pressed', r.owner, r.key, button)
    end
end)

-- What a UI sends.
-- QUEST-29e (12-04, Thumpwell in Kharanos: "i see the warrior class quest but i click on a row to do it and nothing
-- happens": the To do led "Pick up Beat Bartleby · Bartleby", our pin on the Deeprun Tram, while the HUD named
-- Restabilization Cog 0/8 and a click had nothing to do so far off): a click on a quest row far
-- off that changes nothing on screen (it leads already, or the press has nothing to do there) says where it is, how far,
-- and the way's leg now
D.FAR_SAY = {Leveling = true, ['Class kit'] = true, Quests = true}
D.FAR_SAY_YARDS = 30
function D.sayWhere(r)
    local p = placeOf(r)
    if not (p and D.FAR_SAY[r.owner or ''] and not r.act) then return false end
    local d = yards(p)
    if d and d <= D.FAR_SAY_YARDS then return false end
    local names = FS.ask('Quest data', 'mapNames')
    local zone = (names and names[p.map]) or (FS.game.mapName and FS.game.mapName(p.map)) or nil
    local way = FS.ask('Trips', 'way')
    local leg = type(way) == 'table' and way.id == r.id and way.words or nil
    say(string.format('%s: %s%s (%.0f, %.0f). %s', tostring(r.words), d and (math.floor(d + 0.5) .. ' yd off, ') or '',
        zone or ('map ' .. tostring(p.map)), p.x or 0, p.y or 0,
        leg and ('Now: ' .. tostring(leg) .. ' (your pin and the HUD show it).') or 'Your pin and the HUD show the way.'))
    return true
end
local function picked(id)
    local r = byId[id]
    if not r or r.kind == 'quick' or r.kind == 'buff' then return end
    -- UI-25c: a greyed row with no place takes no aim; the click only says why
    if r.wait and not placeOf(r) then
        say(tostring(r.words) .. ': ' .. tostring(r.wait) .. '.')
        return
    end
    local was = D.leadingNow()
    if was and was.id == id then D.sayWhere(r) end                                  -- QUEST-29e: it leads already
    D:charSaved().pick = id
    D:charSaved().pickOf = r.pickTag                                                -- UI-25d
    if hand() then forget(D:charSaved(), hand()) end       -- UI-25: a row picked ends his own pin
    hold(false)
    retell()
end
D.pick = picked
D:listen('Companion.pick', picked)
D:listen('Map route.pick', picked)                 -- UI-57/ROUTE-22: a click on a stop on the world map, as on its row
-- UI-07 (11-10: "the big button should switch to whatever todo i have selected"): a click on the picked row does it, as
-- the To do's press would; a bag item or a spell needs the secure button itself (UI-09).
D:listen('Companion.press', function(id)
    local r = byId[id]
    if not r or r.kind == 'quick' or r.kind == 'buff' then return end
    if id ~= D.topId then
        if r.wait then say(tostring(r.words) .. ': ' .. tostring(r.wait) .. '.')
        elseif FS.ask('Auction', 'houseOpen') == true then say('At the auction house the To do does the house\'s work first (UI-28).')
        else picked(id) end
        return
    end
    if r.act and r.act.type then
        say('Press the To do button for this one: the game wants that press.')
        return
    end
    hold(false)
    D:announce('pressed', r.owner, r.key, 'row')
    D.sayWhere(r)                                                                   -- QUEST-29e: nothing to do so far off
end)
-- UI-18: the next or the previous row that can be done, picked (the wheel over the To do, the key bindings).
function D.step(d)
    local list = {}
    for _, r in ipairs(rows) do if not r.wait then list[#list + 1] = r end end
    if #list == 0 then return end
    local at = 1
    for i, r in ipairs(list) do if r.id == D.topId then at = i end end
    picked(list[((at - 1 + (tonumber(d) or 1)) % #list) + 1].id)
end
D:listen('Companion.step', D.step)
D:listen('Game.step', D.step)
D:listen('Companion.stop', function()
    local s = D:charSaved()
    s.pick = nil
    forget(s, s.hand)
    local tr = trip()                                                                      -- JOURNEY-08h: Stop ends it
    if tr then endTrip('No more trip to ' .. tostring(tr.words) .. '.') end
    hold(true)
    schedule()
end)
-- JOURNEY-08n: in and out of the dungeon he picked, and back from the dead after it
D:listen('Dungeons.entered', function(name)
    local tr = trip()
    if tr and inTripDungeon(tr) then tr.ran = tr.ran or clock(); tr.last = clock() end
    if not tr then D.autoTrip(name) end                                                    -- DUNGEON-08b
    schedule()
end)
D:listen('Dungeons.left', schedule)
for _, e in ipairs({'PLAYER_DEAD', 'PLAYER_ALIVE', 'PLAYER_UNGHOST'}) do D:listen(e, schedule) end   -- DUNGEON-08a: dead too
D:listen('Find.picked', function()
    if hand() then forget(D:charSaved(), hand()) end       -- UI-25: a new ask of his ends his pin (never the trip, JOURNEY-08n)
    hold(false)
end)
-- UI-55b: "Go to a dungeon..." from the Companion's menu: its entrance is his pin; nothing stops "Stop going to X".
D:listen('Companion.dungeon', function(r)
    if type(r) == 'table' and FS.ask('Party', 'takesDungeon') then return end    -- JOURNEY-08a: Party's, for both
    if type(r) ~= 'table' then
        local tr = trip()
        if tr then endTrip('No more trip to ' .. tostring(tr.words) .. '.') end
        return
    end
    local name = r.name or r.words
    -- DUNGEON-08c: Dungeon, Farming and Free play are one at a time: a dungeon picked turns his Farming or Free play off
    local was = activity()
    if D.pinPlace(r.place, tostring(name), 'dungeon',
                  r.why or ('You picked ' .. tostring(name) .. ' with the Dungeon button: its quests, the run, its turn-ins (DUNGEON-08)')) then
        if was == 'Farming' or was == 'No Mode' then
            local s0 = D:charSaved()
            s0.mode, s0.before, s0.takenBy, s0.pick = nil, nil, nil, nil
            say(string.format('%s off: %s leads.', was == 'No Mode' and 'Free play' or was, tostring(name)))
        end
        -- JOURNEY-08h: where he picked it (its pickups on the way are reckoned from here) and which dungeon
        local hh, here = D:charSaved().trip, FS.ask('Travel', 'here') or {}
        hh.dungeon = tostring(name)
        if here.map and here.x then hh.from = {map = here.map, x = here.x, y = here.y} end
        local d = yards(r.place)
        say('Going to ' .. tostring(name) .. (d and (': ' .. math.floor(d + 0.5) .. ' yd') or '')
            .. '. Its quests first, then the run, then its turn-ins. The Dungeon button stops it.')
    else
        say(tostring(name) .. ': no entrance is known for it, so nothing is pointed at.')
    end
end)
-- QUEST-29j: a class quest he is not doing is dropped from his plans too (the app's next one leaves it out, JOURNEY-15)
D:listen('Class kit.declined', function(ids)
    local s = D:charSaved()
    if not s then return end
    s.dropped = type(s.dropped) == 'table' and s.dropped or {}
    for _, id in ipairs(type(ids) == 'table' and ids or {}) do if tonumber(id) then s.dropped[tonumber(id)] = clock() end end
    D:announce('planEdited', 'Class kit', 'classQuest', 'decline')
    D.schedule()
end)
D:listen('Companion.rowMenuPick', function(by, owner, key, choice)
    if by == 'Director' then D.planPick(owner, key, choice) end
end)
-- MODE-01: the companion's switch flips the account's side (Crafting Mode starts or stops; its news tells the mode),
-- leaving each character's own mode on.
D:listen('Companion.switch', function(side)
    if (side == 'Leveling' or side == 'Crafting') and goal() ~= side then D:announce('switch', side) end
end)
-- A mode picked: Leveling or Crafting puts this character on that side (its own mode ends; the switch goes there);
-- MODE-02: Farming or Free play is this character's own (`toggle`, the companion's buttons: off again when it is on);
-- MODE-03: Party's button ends it, or resumes it.
D:listen('Companion.mode', function(name, toggle)
    local s = D:charSaved()
    if not s then return end
    if name == 'Leveling' or name == 'Crafting' then
        local was = activity()
        if was then s.mode, s.before, s.takenBy, s.pick = nil, nil, nil, nil; hold(false) end
        if was == 'No Mode' or was == 'Farming' then                            -- MODE-02a: said, as the chip's click
            say(string.format('%s off: %s leads again.', was == 'No Mode' and 'Free play' or was, name))
        end
        if goal() ~= name then D:announce('switch', name) end
        tell(true)
        schedule()
        return
    end
    if not isActivity(name) then return end
    if name == 'Party' then
        if current() == 'Party' then                                 -- End: back to what Party took over from
            local back = s.before
            s.mode = (back and isActivity(back) and back ~= 'Party') and back or nil
        else                                                         -- Resume: Party takes over again
            s.before, s.mode = activity(), 'Party'
        end
        s.takenBy = s.mode == 'Party' and 'Party' or nil
        if s.mode ~= 'Party' then s.before = nil end
    else
        if toggle and activity() == name then s.mode = nil else s.mode = name end
        s.before, s.takenBy = nil, nil
        local tr = s.mode == name and (name == 'Farming' or name == 'No Mode') and trip()     -- DUNGEON-08c: one at a time
        if tr then
            s.trip = nil
            say(string.format('No more trip to %s: %s is on.', tostring(tr.dungeon or tr.words),
                              name == 'No Mode' and 'Free play' or name))
        end
    end
    s.pick = nil
    hold(false)
    tell(true)
    schedule()
end)
D:listen('Crafting.changed', function() if tell() then schedule() end end)
