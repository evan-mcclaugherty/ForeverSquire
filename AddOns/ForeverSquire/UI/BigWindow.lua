-- ForeverSquire UI: the Big window (squire/spec/bigwindow.md; ArthasForever2's UI/Window.lua, HouseTab.lua, Browse.lua's
-- Places, Professions.lua and DungeonsTab.lua: UI-15, UI-28..UI-32, AH-25, AH-26, AH-28a, AH-57, UI-08e, PROF-68,
-- PROF-70, QUEST-10b). A movable window with pages:
--   House        only the house's work: posts, buys and flips, one line an item, the line To do presses next lit; the
--                stuck listings to cancel and what is still being checked under them; away, the next visit's.
--   Browse       every item vendors of his side sell and the house prices, searchable like the game's Browse Auctions;
--                a click shows an item's vendors nearest first, each leading there (UI-28c).
--   Professions  each character's crafts, their routes stretch by stretch, the 150 push and the crafts waiting for it.
--   Vendors      places, trainers (a picker by profession) and vendors, nearest first; a click pins the place (UI-32).
--   Three Corners  what Merchant's Favor buys, by craft and what it makes, its cost and who can buy it (UI-47).
--   Make money   Gold's plan, his gold an hour, the crafts to sell, the flips; the Make Money board and the run planner
--                one click away.
--   Dungeons     each dungeon in reach, its quests and where each stands, its bosses; Entrance pins it (QUEST-10b).
-- It only shows what the modules answer and announce, and sends only clicks: a post skipped, a listing left to run, a
-- place pinned (Find makes it his errand), the Make Money board opened. It keeps only its own looks: where it sits and
-- the page open. It opens by itself at the auction house (UI-15), else by hand (the Companion's menu, /fs window), and it
-- redraws only on the modules' announcements, never on a timer. Built from the game adapter's UI kit.
local _, FS = ...
local B = FS.module('Big window', {
    job = "The big window: the house's work, each craft's route and the 150 push, places and trainers to go to, "
        .. 'making money and the dungeons. It only shows; it keeps where it sits and the page open.',
    saved = {version = 1, limit = 4000},
})
FS.bigWindow = B
-- The House page's clicks reach their owners as those already listen for them (Services/Selling.lua, Relisting.lua).
local SellClicks = FS.module('Selling panel', {
    job = "The House page's click on a post: skipped this visit, or back on the list (AH-25).",
})
local RelistClicks = FS.module('Relisting panel', {
    job = "The House page's click on a stuck listing: left to run this visit, or back on the list (AH-26).",
})
local BuyClicks = FS.module('Buying panel', {
    job = "The House page's click on a buy: skipped this visit, or back on the list (AH-25, AH-57).",
})

B.WIDTH, B.HEIGHT = 760, 520
B.BAR, B.PAD = 28, 10
B.PAGE_W = B.WIDTH - 2 * B.PAD                     -- 740
B.PAGE_H = B.HEIGHT - B.BAR - 6 - B.PAD            -- 476
B.ROW_H = 18
B.LEFT_W = 180                                     -- a page's left list (professions, kinds of place, dungeons)
B.RIGHT_X = B.LEFT_W + 10
B.RIGHT_W = B.PAGE_W - B.RIGHT_X                   -- 550
B.TABS = {{key = 'house', title = 'House'}, {key = 'browse', title = 'Browse'}, {key = 'professions', title = 'Professions'},
          {key = 'vendors', title = 'Vendors'}, {key = 'corners', title = 'Three Corners'}, {key = 'money', title = 'Make money'},
          {key = 'dungeons', title = 'Dungeons'}}
B.TAB_W, B.TAB_GAP = 60, 4                         -- seven tabs between the title and Close (UI-28c: Browse), each as
                                                   -- wide as its words (at least TAB_W), TAB_GAP apart
B.SKIPPED = 'skipped by you'                       -- Selling's own word for his skip (Services/Selling.lua S.SKIPPED)
B.MATERIALS = 12                                   -- materials a route shows, the most gold first (ArthasForever2's)
B.HOUSE_OWNERS = {Selling = true, Buying = true, Relisting = true, Auction = true}
B.PROFESSIONS = {'Alchemy', 'Blacksmithing', 'Enchanting', 'Engineering', 'Leatherworking', 'Tailoring', 'Herbalism',
                 'Mining', 'Skinning', 'Cooking', 'First Aid', 'Fishing'}

local ui = FS.game.ui
local W = {pages = {}, tabs = {}}
B.widgets = W                                      -- what the tests look at
local current = 'house'
local byHouse, moving, queued = false, false, false

local C = {gold = {1, 0.82, 0.2}, accent = {0.44, 0.76, 0.8}, white = {1, 1, 1}, soft = {0.8, 0.83, 0.88},
           grey = {0.5, 0.5, 0.5}, red = {1, 0.35, 0.29}, good = {0.45, 0.85, 0.45}, ink = {0.05, 0.06, 0.08}}
local LIT_BG, DARK_BG = {0.44, 0.76, 0.8, 0.9}, {0.16, 0.2, 0.26, 0.9}

---------------------------------------------------------------------------------------------------------- words
local function tint(fs, c) fs:SetTextColor(c[1], c[2], c[3]) end
local function say(words) FS.game.say(words) end
local function me() return FS.ask('Characters', 'me') or {} end
local function nameOf(item) return FS.ask('Item data', 'name', FS.game.itemId(item)) or ('item ' .. tostring(item)) end
local function shortName(key) return tostring(key or '?'):match('^(.-)%-') or tostring(key or '?') end
local function atHouse() return FS.ask('Auction', 'houseOpen') == true end

function B.money(c)
    if c == nil then return '' end
    local own = FS.ask('House prices', 'money', c)
    if own then return own end
    c = math.floor(c)
    local g, s, cc = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
    if g > 0 then return s > 0 and string.format('%dg %ds', g, s) or (g .. 'g') end
    if s > 0 then return cc > 0 and string.format('%ds %dc', s, cc) or (s .. 's') end
    return cc .. 'c'
end
-- UI-30: counts are short (236k).
function B.short(n)
    n = tonumber(n)
    if not n then return '' end
    if n >= 1e6 then return (string.format('%.1fM', n / 1e6):gsub('%.0M', 'M')) end
    if n >= 1e4 then return math.floor(n / 1000 + 0.5) .. 'k' end
    if n >= 1000 then return (string.format('%.1fk', n / 1000):gsub('%.0k', 'k')) end
    if n > 0 and n < 1 then return '<1' end
    return tostring(math.floor(n + 0.5))
end

---------------------------------------------------------------------------------------------------------- widgets
-- 11-28 (his first session: texts past their windows): every text here has its width and stays inside it; a long one is
-- cut short with "..." and its full words are on the hover.
local function text(parent, font, width, x, y, justify, lines)
    local t = ui.text(parent, font, width, lines or 1)
    t:SetPoint('TOPLEFT', parent, 'TOPLEFT', x, -y)
    if justify and t.SetJustifyH then t:SetJustifyH(justify) end
    return t
end

local function button(parent, w, h, words, font)
    local b = ui.button(parent)
    b:SetSize(w, h)
    b.bg = ui.texture(b)
    b.bg:SetAllPoints()
    b.bg:SetColorTexture(DARK_BG[1], DARK_BG[2], DARK_BG[3], DARK_BG[4])
    b.text = ui.text(b, font or 'small', w - 6, 1)
    b.text:SetPoint('CENTER', b, 'CENTER', 0, 0)
    if b.text.SetJustifyH then b.text:SetJustifyH('CENTER') end
    b.text:SetText(words or '')
    return b
end
local function lit(b, on)
    local c = on and LIT_BG or DARK_BG
    b.bg:SetColorTexture(c[1], c[2], c[3], c[4])
    tint(b.text, on and C.ink or C.white)
end

local function wheel(f, fn)
    if f.EnableMouseWheel then f:EnableMouseWheel(true) end
    f:SetScript('OnMouseWheel', function(_, d) fn(-(d or 0) * 3) end)
end

-- A list of lines under column heads. cols = {{key, title, x, w, justify, font}}: each line a button holding a cell a
-- column, every cell inside its column (UI-30: prices right-aligned in their own column).
local function makeList(parent, x, y, width, n, cols, onScroll)
    local L = {rows = {}, cols = cols, n = n, offset = 0, entries = {}, width = width}
    local headed = false
    for _, c in ipairs(cols) do
        if c.title then
            headed = true
            local h = text(parent, 'small', c.w, x + c.x, y, c.justify)
            h:SetText(c.title)
            tint(h, C.accent)
        end
    end
    local top = y + (headed and 16 or 0)
    for i = 1, n do
        local r = ui.button(parent)
        r:SetSize(width, B.ROW_H)
        r:SetPoint('TOPLEFT', parent, 'TOPLEFT', x, -(top + (i - 1) * B.ROW_H))
        r.bg = ui.texture(r)
        r.bg:SetAllPoints()
        r.bg:SetColorTexture(LIT_BG[1], LIT_BG[2], LIT_BG[3], LIT_BG[4])
        r.bg:Hide()
        r.cells = {}
        for _, c in ipairs(cols) do
            local t = ui.text(r, c.font or 'small', c.w, 1)
            t:SetPoint('LEFT', r, 'LEFT', c.x, 0)
            if c.justify and t.SetJustifyH then t:SetJustifyH(c.justify) end
            r.cells[c.key] = t
        end
        r:SetScript('OnClick', function(self)
            local e = self.entry
            local item = e and (e.dress or e.link)
            if item and ui.itemModifiedClick(item) then return end                -- UI-28d: Ctrl tries it on, Shift links it
            if e and e.click then e.click(e) end
        end)
        r:SetScript('OnEnter', function(self)
            local e = self.entry
            if e and e.link then ui.itemTooltip(self, e.link, e.tip and e.tip[2])          -- an item: the game's own tooltip
            elseif e and e.tip then ui.tooltip(self, e.tip[1], e.tip[2]) end
        end)
        r:SetScript('OnLeave', function() ui.hideTooltip() end)
        if onScroll then wheel(r, onScroll) end
        r:Hide()
        L.rows[i] = r
    end
    L.bottom = top + n * B.ROW_H
    return L
end

-- Draws entries {cells = {key = words}, tone, tones = {key = colour}, lit, tip = {title, lines}, click} from the list's
-- offset; returns how many are below. A long list (Browse) gives only the lines shown and its length as `n`.
local function fill(L, entries)
    L.entries = entries
    local count = entries.n or #entries
    L.offset = math.max(0, math.min(L.offset, count - L.n))
    for i, r in ipairs(L.rows) do
        local e = entries[L.offset + i]
        r.entry = e
        if e then
            for _, c in ipairs(L.cols) do
                local t = r.cells[c.key]
                t:SetText(e.cells[c.key] or '')
                tint(t, e.lit and C.ink or ((e.tones and e.tones[c.key]) or e.tone or C.white))
            end
            if e.lit then r.bg:Show() else r.bg:Hide() end
            r:Show()
        else
            r:Hide()
        end
    end
    return math.max(0, count - L.offset - L.n)
end

-- A page's left list: a button an entry, its name and a line under it ({key, label, sub, tip}), the picked one lit.
local function makeLeft(parent, n, onPick, onScroll)
    local L = {buttons = {}, offset = 0, n = n, items = {}}
    for i = 1, n do
        local b = ui.button(parent)
        b:SetSize(B.LEFT_W - 4, 30)
        b:SetPoint('TOPLEFT', parent, 'TOPLEFT', 0, -((i - 1) * 32))
        b.bg = ui.texture(b)
        b.bg:SetAllPoints()
        b.bg:SetColorTexture(DARK_BG[1], DARK_BG[2], DARK_BG[3], DARK_BG[4])
        b.label = ui.text(b, 'normal', B.LEFT_W - 16, 1)
        b.label:SetPoint('TOPLEFT', b, 'TOPLEFT', 6, -3)
        b.sub = ui.text(b, 'grey', B.LEFT_W - 16, 1)
        b.sub:SetPoint('TOPLEFT', b, 'TOPLEFT', 6, -17)
        b:SetScript('OnClick', function(self) if self.key then onPick(self.key) end end)
        b:SetScript('OnEnter', function(self) if self.item then ui.tooltip(self, self.item.label, {self.item.sub, self.item.tip}) end end)
        b:SetScript('OnLeave', function() ui.hideTooltip() end)
        wheel(b, onScroll)
        b:Hide()
        L.buttons[i] = b
    end
    return L
end
local function drawLeft(L, items, pick)
    L.items = items
    L.offset = math.max(0, math.min(L.offset, #items - L.n))
    for i, b in ipairs(L.buttons) do
        local it = items[L.offset + i]
        b.item = it
        if it then
            b.key = it.key
            b.label:SetText(it.label or '')
            b.sub:SetText(it.sub or '')
            local on = it.key == pick
            local c = on and LIT_BG or DARK_BG
            b.bg:SetColorTexture(c[1], c[2], c[3], c[4])
            tint(b.label, on and C.ink or C.white)
            tint(b.sub, on and C.ink or C.soft)
            b:Show()
        else
            b.key = nil
            b:Hide()
        end
    end
end

local function page(key)
    local p = ui.frame(nil, W.frame)
    p:SetSize(B.PAGE_W, B.PAGE_H)
    p:SetPoint('TOPLEFT', W.frame, 'TOPLEFT', B.PAD, -(B.BAR + 6))
    p:EnableMouse(true)
    p:Hide()
    W.pages[key] = p
    return p
end

local DRAW, BUILD = {}, {}

function B.draw()
    if not (W.frame and W.frame:IsShown()) then return end
    local fn = DRAW[current]
    if fn then fn() end
end
-- One redraw a frame at most, of the page shown, when what it shows was announced to change.
local function soon(which)
    if queued or not (W.frame and W.frame:IsShown()) or (which and which ~= current) then return end
    queued = true
    B:task(function() queued = false; B.draw() end, {label = 'big window', combat = true})
end
B.soon = soon

-------------------------------------------------------------------------------------------------- the House page
-- UI-28: only the house's work, one line an item: the posts (Bags' 'house' fates: what the house's own check within the
-- hour said yes to, AH-01, CITY-20), the buys and flips (Buying's wants and their plans), then the stuck listings to
-- cancel (AH-26), then what is still being checked (AH-28a). At the house the line the To do button presses next is
-- lit; away, the next visit's posts, buys and checks. Rows keep their place: a post skipped or left for the visit
-- stays, greyed with why (AH-25, AH-57, UI-08e, rows never vanish on a click), until Selling's visit ends.
local H = {seen = {}, at = {}, count = 0}
B.HOUSE_COLS = {{key = 'verb', title = 'Action', x = 6, w = 64}, {key = 'name', title = 'Item', x = 74, w = 232},
    {key = 'n', title = 'Qty', x = 310, w = 44, justify = 'RIGHT'}, {key = 'unit', title = 'Each', x = 358, w = 80, justify = 'RIGHT'},
    {key = 'total', title = 'Total', x = 442, w = 80, justify = 'RIGHT'}, {key = 'note', title = 'Why', x = 530, w = 204}}
-- UI-15b (12-05, "can you please keep this auction house tab where i put it please i keep moving it and it goes right back on the right of the auction house window. and make it smaller vertically please."): the House page is a shorter window, its
-- lines a dozen (the wheel scrolls the rest); the other pages keep the whole height
B.HOUSE_ROWS = 12
B.HOUSE_PAGE_H = 22 + 16 + B.HOUSE_ROWS * B.ROW_H + 6 + 30           -- the head, the column heads, the lines, the foot
B.HOUSE_HEIGHT = B.BAR + 6 + B.HOUSE_PAGE_H + B.PAD
local KIND_ORDER = {post = 1, buy = 2, cancel = 3, check = 4}
local STATE_RANK = {ready = 1, busy = 2, wait = 3, next = 4, check = 5, grey = 6}

-- The posts, by item, the most worth first as Selling posts them, each at the price Selling would ask (its `sells`
-- answer: the unit, and the count one listing takes, AH-09, AH-24).
function B.posts()
    local by, out = {}, {}
    for _, f in ipairs(FS.ask('Bags', 'fates') or {}) do
        if f.fate == 'house' then
            local g = by[f.item]
            if not g then
                g = {item = f.item, name = f.name, count = 0, value = 0, why = f.why}
                by[f.item] = g
                out[#out + 1] = g
            end
            g.count = g.count + (f.count or 1)
            g.value = g.value + (f.value or 0)
        end
    end
    table.sort(out, function(a, b) if a.value ~= b.value then return a.value > b.value end return a.item < b.item end)
    for _, g in ipairs(out) do
        g.name = g.name or nameOf(g.item)
        local s = FS.ask('Selling', 'sells', {item = g.item, count = g.count})
        if type(s) == 'table' and s.fate == 'house' then g.unit, g.posts = s.unit, s.posts end
    end
    return out
end

-- A buy's state from its plan's step (Buying's B.plan, AH-52, AH-53, AH-57): 'ready' (the next press does it), 'busy'
-- (the house is answering), 'next' (away: at the next visit), 'grey' (it waits, with why).
local function buyState(p, at)
    local step = p.step
    if step == 'search' or step == 'quote' or step == 'buy' or step == 'bid' then
        if not at then
            return 'next', step == 'search' and 'its price is checked at the house first (CITY-20)' or 'listed at its price within the hour'
        end
        if step == 'search' then return 'ready', 'searched first (AH-53)' end
        if step == 'quote' then return 'ready', 'its price is asked first (AH-52)' end
        return 'ready', 'within your limit'
    end
    if step == 'pricing' then return 'busy', 'the house is answering the price' end
    if step == 'poor' then
        return 'grey', 'waits for gold: ' .. B.money(p.total or 0) .. ', you have ' .. B.money(me().money or 0)
    end
    if step == 'gold' then return 'grey', 'waits for gold: ' .. tostring(p.why or 'Gold has not paid for it yet') end
    if step == 'bought' then return 'grey', 'bought: on its way by mail (AH-49)' end
    if step == 'passed' and p.why == B.SKIPPED then return 'grey', 'skipped by you: click to bring it back' end
    if step == 'passed' then return 'grey', tostring(p.why or 'passed') .. ': next visit (AH-57)' end
    return 'grey', tostring(p.why or 'none at your price') .. ': next visit (AH-57)'
end

function B.houseRows()
    local at = atHouse()
    local list, _, _, topId = FS.ask('Director', 'list')
    local dir = {}
    for _, r in ipairs(list or {}) do dir[r.id] = r end
    local live, byKey = {}, {}
    local function add(e) live[#live + 1] = e; byKey[e.kind .. '|' .. tostring(e.item)] = e end
    -- the posts
    local postRow = dir['Selling:post']
    for _, g in ipairs(B.posts()) do
        local e = {id = 'post|' .. tostring(g.item), kind = 'post', verb = 'Post', item = g.item, name = g.name,
                   n = g.posts or g.count, unit = g.unit, why = g.why}
        e.total = (e.unit and e.n) and e.unit * e.n or nil
        -- AH-25 (12-01, found by the tests: since the bags' fates are kept up to 10 s, OTHER-11f, a post he skipped was
        -- still listed and showed as ready): a post Selling holds back is greyed in place with why, at once
        local passed = FS.ask('Selling', 'passed', g.item)
        if passed then
            e.state = 'grey'
            e.note = passed.why == B.SKIPPED and 'skipped by you: click to bring it back'
                or (tostring(passed.why or 'left') .. ': next visit (AH-25)')
        elseif not at then
            e.state, e.note = 'next', 'the house said yes within the hour (CITY-20)'
        elseif postRow and postRow.wait then
            -- UI-28b (12-06): the house at work (the checks, a scan, an answer) is said once, in the heading; the post
            -- keeps its own why
            e.state, e.note = 'wait', (postRow.working and g.why) or postRow.wait
        elseif postRow and tostring(postRow.words):find('Check the price of ' .. tostring(g.name), 1, true) then
            e.state, e.note = 'ready', 'its price is checked again first (AH-23)'
        else
            e.state, e.note = 'ready', g.why
        end
        add(e)
    end
    -- the buys and flips: one line an item (two plans wanting it are one line, its presses one after the other)
    for _, w in ipairs(FS.ask('Buying', 'wants') or {}) do
        local p = FS.ask('Buying', 'plan', w.id) or {}
        local state, note = buyState(p, at)
        local row = dir['Buying:buy:' .. tostring(w.id)]
        if at and row and row.wait and state == 'ready' then state, note = 'wait', (row.working and note) or row.wait end   -- UI-28b
        local key = 'buy|' .. tostring(w.item)
        local e = byKey[key]
        if not e then
            e = {id = key, kind = 'buy', verb = w.flip and 'Flip' or 'Buy', item = tostring(w.item), name = p.name or nameOf(w.item),
                 n = 0, ids = {}, whys = {}, state = state, note = note}
            add(e)
        elseif (STATE_RANK[state] or 9) < (STATE_RANK[e.state] or 9) then
            e.state, e.note = state, note
        end
        e.ids[#e.ids + 1] = w.id
        e.n = e.n + (p.n or p.need or w.count or 0)
        if p.total then e.total = (e.total or 0) + p.total end
        e.unit = e.unit or p.unit or ((p.total and p.n and p.n > 0) and math.floor(p.total / p.n + 0.5)) or nil
        e.cap = e.cap or p.cap
        e.whys[#e.whys + 1] = tostring(w.why or 'For your list')
        if w.flip then e.verb = 'Flip' end
    end
    if at then
        -- AH-26: the stuck listings, after the posts and buys; one he left to run stays greyed
        local cancelRow = dir['Relisting:cancel']
        for _, r in ipairs(FS.ask('Relisting', 'rows', true) or {}) do
            local e = {id = 'cancel|' .. tostring(r.auction), kind = 'cancel', verb = 'Cancel', item = r.item, name = r.name,
                       n = r.qty, unit = r.unit, auction = r.auction, left = r.left, why = r.why}
            e.total = (r.unit or 0) * (r.qty or 1)
            if r.left then e.state, e.note = 'grey', 'left to run this visit: click to bring it back'
            elseif cancelRow and cancelRow.wait and not cancelRow.working then e.state, e.note = 'wait', cancelRow.wait
            elseif cancelRow and cancelRow.wait then e.state, e.note = 'wait', 'stuck: relists at ' .. B.money(r.target) .. ' each (AH-26)'
            else e.state, e.note = 'ready', 'stuck: relists at ' .. B.money(r.target) .. ' each (AH-26)' end
            live[#live + 1] = e
        end
        -- AH-28a: what is still being checked, the one searched now first; an item with its own line shows it there
        for _, c in ipairs(FS.ask('House checks', 'checking') or {}) do
            local key = tostring(c.key)
            if not (byKey['post|' .. key] or byKey['buy|' .. key] or byKey['check|' .. key]) then
                add({id = 'check|' .. key, kind = 'check', verb = c.now and 'Searching' or 'Check', item = key,
                     name = c.name or nameOf(key), state = 'check', note = tostring(c.why or ''), why = c.why})
            end
        end
    else
        -- away: what the next visit checks (the bags' and the bank's things worth posting, a possible flip)
        local checks = {}
        for _, name in ipairs(FS.answering('houseChecks')) do
            if name ~= 'Buying' then
                for _, c in ipairs(FS.ask(name, 'houseChecks') or {}) do
                    local key = tostring(c.item)
                    if not checks[key] then checks[key] = {item = key, why = c.why, order = c.order or 9} end
                end
            end
        end
        local sorted = {}
        for _, c in pairs(checks) do c.name = nameOf(c.item); sorted[#sorted + 1] = c end
        table.sort(sorted, function(a, b) if a.order ~= b.order then return a.order < b.order end return a.name < b.name end)
        for _, c in ipairs(sorted) do
            if not (byKey['post|' .. c.item] or byKey['buy|' .. c.item]) then
                add({id = 'check|' .. c.item, kind = 'check', verb = 'Check', item = c.item, name = c.name, state = 'next',
                     note = tostring(c.why or ''), why = c.why})
            end
        end
    end
    -- rows never vanish on a click: a post skipped or left this visit stays, greyed with why, while Selling holds it
    local here = {}
    for _, e in ipairs(live) do here[e.id] = true end
    for id, old in pairs(H.seen) do
        if not here[id] then
            local p = old.kind == 'post' and FS.ask('Selling', 'passed', old.item)
            if p then
                local g = {}
                for k, v in pairs(old) do g[k] = v end
                g.state, g.ghost, g.lit = 'grey', true, nil
                g.note = p.why == B.SKIPPED and 'skipped by you: click to bring it back'
                    or (tostring(p.why or 'left') .. ': next visit (AH-25)')
                live[#live + 1] = g
            else
                H.seen[id], H.at[id] = nil, nil
            end
        end
    end
    for _, e in ipairs(live) do
        if not H.at[e.id] then H.count = H.count + 1; H.at[e.id] = H.count end
        if not e.ghost then H.seen[e.id] = e end
    end
    table.sort(live, function(a, b)
        local ka, kb = KIND_ORDER[a.kind] or 9, KIND_ORDER[b.kind] or 9
        if ka ~= kb then return ka < kb end
        return H.at[a.id] < H.at[b.id]
    end)
    -- the line the To do button presses next (the house's row on top of the list), lit
    local top = topId and dir[topId] or nil
    local litId
    if at and top then
        if top.owner == 'Selling' then
            for _, e in ipairs(live) do
                if e.kind == 'post' and not e.ghost and e.state == 'ready' and tostring(top.words):find(tostring(e.name), 1, true) then
                    litId = e.id
                    break
                end
            end
            if not litId then
                for _, e in ipairs(live) do if e.kind == 'post' and e.state == 'ready' then litId = e.id; break end end
            end
        elseif top.owner == 'Buying' and tostring(top.key):find('^buy:') then
            local want = tostring(top.key):sub(5)
            for _, e in ipairs(live) do
                for _, id in ipairs(e.kind == 'buy' and e.ids or {}) do if tostring(id) == want then litId = e.id end end
            end
        elseif top.owner == 'Relisting' then
            for _, e in ipairs(live) do if e.kind == 'cancel' and not e.left then litId = e.id; break end end
        end
    end
    for _, e in ipairs(live) do e.lit = (litId ~= nil and e.id == litId) or nil end
    return live, top
end

-- A click: a post is skipped this visit, or brought back (AH-25); a stuck listing is left to run, or brought back
-- (AH-26); a buy or a check says where it stands. Each says so in one chat line; the row stays where it is.
function B.houseClick(e)
    if e.kind == 'post' then
        local p = FS.ask('Selling', 'passed', e.item)
        if p and p.why ~= B.SKIPPED then
            say(tostring(e.name) .. ': ' .. tostring(p.why) .. '; left for this visit (AH-25).')
        else
            SellClicks:announce('skip', e.item)
            local now = FS.ask('Selling', 'passed', e.item)
            say(now and (tostring(e.name) .. ': skipped this visit (click it again to bring it back).')
                or (tostring(e.name) .. ': back on the list.'))
        end
    elseif e.kind == 'cancel' then
        RelistClicks:announce('leave', e.auction)
        say(e.left and (tostring(e.name) .. ': back on the list.')
            or (tostring(e.name) .. ': left to run this visit (click it again to bring it back).'))
    elseif e.kind == 'buy' then
        -- AH-25, AH-57: his skip goes to Buying ('Buying panel.skip'); a buy the house passed says why
        local p = FS.ask('Buying', 'passed', e.item)
        if p and p.why ~= B.SKIPPED then
            say(tostring(e.name) .. ': ' .. tostring(p.why) .. '; next visit (AH-57).')
        else
            BuyClicks:announce('skip', e.item)
            local now = FS.ask('Buying', 'passed', e.item)
            say(now and (tostring(e.name) .. ': skipped this visit (click it again to bring it back).')
                or (tostring(e.name) .. ': back on the list.'))
        end
    else
        say(tostring(e.name) .. ': its price is being checked (' .. tostring(e.note) .. ').')
    end
    B.draw()
end

local STATE_TONE = {ready = C.white, busy = C.soft, wait = C.soft, next = C.soft, check = C.soft, grey = C.grey}
local CLICK_WORDS = {post = 'A click skips it this visit; a second click brings it back.',
                     buy = 'A click skips it this visit; a second click brings it back.',
                     cancel = 'A click leaves it to run this visit; a second click brings it back.'}
local function houseEntry(e)
    local tip = {}
    if e.n and e.n > 0 then tip[#tip + 1] = string.format('%s %d %s', e.verb, e.n, tostring(e.name)) end
    if e.unit then tip[#tip + 1] = 'Each: ' .. B.money(e.unit) .. (e.total and ('  ·  total: ' .. B.money(e.total)) or '') end
    if e.cap and not e.unit then tip[#tip + 1] = 'Your limit: ' .. B.money(e.cap) .. ' each (AH-43)' end
    if e.note and e.note ~= '' then tip[#tip + 1] = e.note end
    for _, w in ipairs(e.whys or {}) do tip[#tip + 1] = w end
    if e.why and e.why ~= e.note and not e.whys then tip[#tip + 1] = tostring(e.why) end
    if CLICK_WORDS[e.kind] then tip[#tip + 1] = CLICK_WORDS[e.kind] end
    return {cells = {verb = e.verb, name = tostring(e.name), n = (e.n and e.n > 0) and B.short(e.n) or '',
                     unit = e.unit and B.money(e.unit) or '', total = e.total and B.money(e.total) or '', note = e.note or ''},
            tone = STATE_TONE[e.state] or C.white, tones = {note = e.state == 'ready' and C.soft or nil}, lit = e.lit,
            tip = {tostring(e.name), tip}, click = function() B.houseClick(e) end, row = e,
            dress = e.item and tostring(e.item):match('^%d+') and tostring(e.item) or nil}                     -- UI-28d
end

BUILD.house = function(p)
    local P = {}
    W.house = P
    p:SetSize(B.PAGE_W, B.HOUSE_PAGE_H)                                             -- UI-15b
    P.head = text(p, 'normal', B.PAGE_W - 12, 6, 0)
    P.list = makeList(p, 0, 22, B.PAGE_W, B.HOUSE_ROWS, B.HOUSE_COLS, function(d) P.list.offset = P.list.offset + d; B.draw() end)
    P.foot = text(p, 'grey', B.PAGE_W - 12, 6, P.list.bottom + 6, nil, 2)
    wheel(p, function(d) P.list.offset = P.list.offset + d; B.draw() end)
end

DRAW.house = function()
    local P = W.house
    local rows, top = B.houseRows()
    local at = atHouse()
    local left = at and (FS.ask('House checks', 'left') or 0) or 0
    local st = at and FS.ask('Auction', 'status') or nil
    local busy = at and FS.ask('Director', 'houseBusy')
    if at and left > 0 then
        P.head:SetText(string.format('Checking prices first: %d left. Posts and buys start once every check is done (AH-27).', left))
    elseif type(busy) == 'table' and busy.words and not (st and st.kind == 'scanning') then
        P.head:SetText(tostring(busy.words))                                                -- UI-28b: said once, here
    elseif at then
        P.head:SetText('At the auction house' .. ((st and st.text) and ('  ·  ' .. st.text) or ''))
    else
        P.head:SetText('Your next visit to the auction house: every price is checked there first (CITY-20)')
    end
    tint(P.head, C.gold)
    local entries = {}
    for _, e in ipairs(rows) do entries[#entries + 1] = houseEntry(e) end
    local more = fill(P.list, entries)
    local foot
    if #rows == 0 then
        if at and st and (st.kind == 'scanning' or st.kind == 'waiting') then
            foot = 'Nothing left to post or buy. Stay while the house is scanned: closing it stops the scan (AH-37).'
        elseif at then
            foot = 'Nothing to post or buy here: close the house to go on with your list.'
        else
            foot = 'Nothing waits for the house.'
        end
    else
        foot = (more > 0 and (more .. ' more below: scroll.  ') or '')
            .. 'A click on a post or a buy skips it this visit, on a stuck listing leaves it to run; a second click brings it back.'
    end
    if at and top and not B.HOUSE_OWNERS[top.owner] then foot = foot .. '  Your To do button does first: ' .. tostring(top.words) end
    P.foot:SetText(foot)
end

-------------------------------------------------------------------------------------------- the Professions page
-- PROF-68 (ArthasForever2's Professions tab): each profession a character levels, its route stretch by stretch to its
-- end, how far along, the lessons and patterns on the way, the materials the rest takes against what is held and where
-- the rest comes from, the gold still to spend, and what blocks it, in red. The 150 push (MONEY-02b, PROF-70): while
-- Crafting Mode stands, its crafter's legacy crafts go to 150 by the gold up front and every other craft waits for it.
local PR = {pick = nil}
local PROF_RANK = {Alchemy = 1, Blacksmithing = 1, Engineering = 1, Enchanting = 1, Leatherworking = 1, Tailoring = 1,
                   Cooking = 2, ['First Aid'] = 4}

-- Every leveled profession's route (Craft routes' routes, and the push's): {key, char, prof, skill, route, push, paused,
-- suggested, pushWords}.
function B.crafts()
    local out, seen = {}, {}
    local crafter = FS.ask('Crafting', 'crafter')
    local cand = FS.ask('Craft routes', 'candidate')
    local target = crafter and FS.ask('Craft routes', 'push', crafter) or nil
    local function pushWords(p)
        local names = {}
        for _, c in ipairs(p and p.crafts or {}) do names[#names + 1] = string.format('%s %d', c.prof, c.skill or 0) end
        return table.concat(names, ', ')
    end
    local function add(char, prof)
        local k = char .. '|' .. prof
        if seen[k] then return end
        seen[k] = true
        local r = FS.ask('Craft routes', 'route', char, prof)
        if not r then return end
        local e = {key = k, char = char, prof = prof, route = r}
        e.skill = FS.ask('Professions', 'skill', prof, char) or r.from
        local push = FS.ask('Craft routes', 'push', char)
        for _, c in ipairs(push and push.crafts or {}) do if c.prof == prof then e.isPush = true end end
        if crafter then
            if char == crafter and e.isPush then e.push = true
            elseif target then e.paused = true; e.pushWords = shortName(crafter) .. "'s " .. pushWords(target) end
        elseif cand and cand.char == char and e.isPush then
            e.suggested = true
            e.pushWords = pushWords(cand)
        end
        out[#out + 1] = e
    end
    for k in pairs(FS.ask('Craft routes', 'routes') or {}) do
        local char, prof = tostring(k):match('^(.-)|(.+)$')
        if char then add(char, prof) end
    end
    for char, p in pairs(FS.ask('Craft routes', 'pushAll') or {}) do
        for _, c in ipairs(p.crafts or {}) do add(char, c.prof) end
    end
    table.sort(out, function(a, b)
        if (a.push or false) ~= (b.push or false) then return a.push == true end
        local ra, rb = PROF_RANK[a.prof] or 5, PROF_RANK[b.prof] or 5
        if ra ~= rb then return ra < rb end
        if a.prof ~= b.prof then return a.prof < b.prof end
        return a.char < b.char
    end)
    return out
end

local COLOURS = {'orange', 'yellow', 'green'}
local HOW = {house = 'the house', vendor = 'a vendor', gather = 'gathered', held = 'held only', make = 'made'}
-- One profession's lines: {kind = 'head'|'row', text, a, b, tone}.
function B.craftLines(e)
    local out = {}
    local function head(t, a, b) out[#out + 1] = {kind = 'head', text = t, a = a or '', b = b or ''} end
    local function row(t, a, b, tone) out[#out + 1] = {kind = 'row', text = t, a = a or '', b = b or '', tone = tone} end
    if not e then
        row('No profession to level yet: none read on your characters, or each one switched off in Settings.', '', '', 'grey')
        return out
    end
    local r = e.route
    head(string.format('%s  ·  %s  %s to %d', e.prof, shortName(e.char), tostring(e.skill or r.from or '?'), r.to or 300))
    if r.gathering then
        row(string.format('%s levels %s by gathering: no route of crafts.', shortName(e.char), e.prof), '', '', 'grey')
        return out
    end
    if e.push then
        row('The 150 push: this route is ranked by the gold it takes up front (PROF-70)', '', '', 'gold')
        row('Gold up front to 150 (what is held counted free)', B.money(r.pocketTo150 or 0), '', 'gold')
        if (r.backTo150 or 0) > 0 then                                                    -- PROF-70b
            row('  back from what it makes (a vendor, or the house where it sells)', B.money(math.floor(r.backTo150 + 0.5)), '', 'soft')
        end
        if (r.gatherTo150 or 0) > 0 then row('  of it, could be gathered or farmed instead', B.money(r.gatherTo150), '', 'soft') end
    elseif e.paused then
        row('Waits for the 150 push: ' .. tostring(e.pushWords) .. ' to 150 come first (Crafting Mode)', '', '', 'grey')
    elseif e.suggested then
        row('The 150 push would take this character first: ' .. tostring(e.pushWords) .. ' to 150. Its To do offers Crafting Mode.',
            '', '', 'gold')
    end
    -- PROF-61a: what his crafts give a craft, once measured
    local parts = {}
    for _, col in ipairs(COLOURS) do
        local k, m = FS.ask('Craft routes', 'correction', e.prof, col)
        if m and (m.n or 0) >= 20 and k then
            parts[#parts + 1] = string.format('%s %.2f a craft (%d)', col, (m.ups or 0) / math.max(1e-9, m.n), math.floor((m.n or 0) + 0.5))
        end
    end
    if #parts > 0 then row('Points your crafts give: ' .. table.concat(parts, ', '), '', '', 'soft') end
    if (r.from or 0) < 150 and (r.to or 300) > 150 then row('Parts and lessons to 150', B.money(r.spendTo150 or 0), '', 'gold') end
    row('Parts and lessons to ' .. tostring(r.to or 300), B.money(r.spend or 0), '', 'gold')
    row('Back from sales his scans confirmed', B.money(r.back or 0), '', 'soft')
    head('The route', 'crafts', 'gold')
    -- the rank trainings and the lessons and patterns learned on the way, each before the stretch it falls in
    local li, ti = 1, 1
    local function before(upTo)
        while true do
            local tr = r.trainings and r.trainings[ti]
            local l = r.learns and r.learns[li]
            if tr and upTo and tr.at >= upTo then tr = nil end
            if l and upTo and l.at >= upTo then l = nil end
            if not (tr or l) then return end
            if l and (not tr or l.at <= tr.at) then
                row('  Learn ' .. tostring(l.name), l.how == 'trainer' and 'trainer' or (l.how == 'vendor' and 'vendor pattern' or tostring(l.how)),
                    B.money(l.fee or 0), 'soft')
                li = li + 1
            else
                row(string.format('At %d: train %s %s (level %d)', tr.at, tostring(tr.word), e.prof, tr.level or 0), '', '', 'soft')
                ti = ti + 1
            end
        end
    end
    for _, sg in ipairs(r.segments or {}) do
        before(sg.to)
        local cols = {}
        for _, col in ipairs(COLOURS) do if sg.colours and sg.colours[col] then cols[#cols + 1] = col end end
        local greenOnly = sg.colours and sg.colours.green and not sg.colours.yellow and not sg.colours.orange
        row(string.format('%d-%d  %s', sg.from, sg.to, tostring(sg.recipe)),
            string.format('%d · %s', math.ceil((sg.crafts or 0) - 1e-6), table.concat(cols, '/')), B.money(sg.gold or 0),
            greenOnly and 'bad' or nil)
    end
    before(nil)
    for _, b in ipairs(r.blockers or {}) do
        if (b.at or 0) > 0 then row('Stuck at ' .. b.at .. ': ' .. tostring(b.why), '', '', 'bad') end
    end
    local items = {}
    for item, s in pairs(r.sources or {}) do items[#items + 1] = {item = item, s = s} end
    table.sort(items, function(a, b)
        local ga, gb = (a.s.need or 0) * (a.s.cost or 0), (b.s.need or 0) * (b.s.cost or 0)
        if ga ~= gb then return ga > gb end
        return tostring(a.item) < tostring(b.item)
    end)
    if #items > 0 then
        head('Materials the rest takes', 'from', 'each')
        for i = 1, math.min(#items, B.MATERIALS) do
            local x = items[i]
            row(string.format('%s: %d (held %d)', nameOf(x.item), x.s.need or 0, x.s.held or 0), HOW[x.s.how] or tostring(x.s.how or ''),
                x.s.cost and B.money(math.floor(x.s.cost + 0.5)) or '', (x.s.short or 0) > 0 and 'bad' or nil)
        end
        if #items > B.MATERIALS then row(string.format('and %d more', #items - B.MATERIALS), '', '', 'grey') end
    end
    for _, b in ipairs(r.blockers or {}) do
        if (b.at or 0) == 0 then row(tostring(b.why), '', '', 'bad') end
    end
    return out
end

local TONES = {good = C.good, bad = C.red, grey = C.grey, gold = C.gold, soft = C.soft}
local function lineEntries(lines)
    local out = {}
    for _, l in ipairs(lines) do
        local tone = l.kind == 'head' and C.gold or (TONES[l.tone] or C.white)
        local side = l.kind == 'head' and C.accent or (l.tone == 'bad' and C.red or C.soft)
        out[#out + 1] = {cells = {label = l.text, a = l.a, b = l.b}, tone = tone, tones = {a = side, b = side},
                         tip = {l.text, {(l.a ~= '' and l.a or nil), (l.b ~= '' and l.b or nil)}}}
    end
    return out
end
B.LINE_COLS = {{key = 'label', x = 4, w = 314}, {key = 'a', x = 322, w = 110, justify = 'RIGHT'},
               {key = 'b', x = 436, w = 110, justify = 'RIGHT'}}

BUILD.professions = function(p)
    local P = {}
    W.professions = P
    P.left = makeLeft(p, 14, function(key) PR.pick = key; P.list.offset = 0; B.draw() end,
        function(d) P.left.offset = P.left.offset + math.floor(d / 3); B.draw() end)
    P.sub = text(p, 'grey', B.RIGHT_W - 8, B.RIGHT_X + 4, 0)
    P.sub:SetText("Each craft's route to 300: the cheapest point at each skill, from Forever's own recipe list (PROF-62)")
    P.list = makeList(p, B.RIGHT_X, 18, B.RIGHT_W, 23, B.LINE_COLS, function(d) P.list.offset = P.list.offset + d; B.draw() end)
    P.foot = text(p, 'grey', B.RIGHT_W - 8, B.RIGHT_X + 4, P.list.bottom + 4, nil, 2)
    P.foot:SetText('Red: a green-only stretch, or what blocks the route. Worked out again as skills, recipes and prices change.')
end

DRAW.professions = function()
    local P = W.professions
    local list = B.crafts()
    local cur
    for _, e in ipairs(list) do if e.key == PR.pick then cur = e end end
    cur = cur or list[1]
    PR.pick = cur and cur.key or nil
    local items = {}
    for _, e in ipairs(list) do
        local sub = shortName(e.char) .. (e.skill and (' · ' .. e.skill) or '')
        if e.push then sub = sub .. ' · the 150 push' elseif e.paused then sub = sub .. ' · waits' end
        items[#items + 1] = {key = e.key, label = e.prof, sub = sub}
    end
    drawLeft(P.left, items, PR.pick)
    fill(P.list, lineEntries(B.craftLines(cur)))
end

------------------------------------------------------------------------------------------------ the Vendors page
-- UI-32 (ArthasForever2's Browse Places): places, trainers and vendors by kind, nearest first, each with how far and
-- where; the profession trainers by a picker of the professions. A click pins the place: Find makes it his own errand
-- (urgency Now, asked), which the arrow and Trips lead to (Shortest Path for a far one, ROUTE-12), until he arrives or
-- presses Stop (UI-25, UI-39). Where his characters met an NPC it stands where they met it (DATA-14); the rest is
-- QuestieDB's and the guide's, of his side and the neutral towns'.
local V = {kind = 'p:bank', prof = nil, cache = {}, status = ''}
local function classOf() return me().class end
local function className()
    local c = tostring(classOf() or '')
    return c:sub(1, 1):upper() .. c:sub(2):lower()
end
local function sideOk(side)
    local mine = me().side or 'A'
    return side == nil or side == 'AH' or tostring(side):find(mine, 1, true) ~= nil
end
local function fromNpc(id, out, seen)
    id = tonumber(id)
    if not id or seen[id] then return end
    local n = FS.ask('World', 'npc', id)
    if n and n.map and n.x and sideOk(n.side) then
        seen[id] = true
        out[#out + 1] = {npc = id, name = n.name or ('NPC ' .. id), from = n.from,
                         place = {map = n.map, x = n.x, y = n.y, name = n.name, npc = id}}
    end
end
local function titled(service, title, out, seen)
    for _, n in ipairs(FS.ask('Quest data', 'serving', service, me().side or 'A') or {}) do
        if title == nil or n.title == title then fromNpc(n.id, out, seen) end
    end
end
local function trainers(tag, title, out, seen)
    for _, t in ipairs(FS.ask('World', 'trainersOf', tag) or {}) do if sideOk(t.side) then fromNpc(t.npc, out, seen) end end
    if title then titled('TRAINER', title, out, seen) end
end
local function met(kind, out, seen)
    for _, n in ipairs(FS.ask('World', 'met', kind) or {}) do
        if not seen[n.npc] and n.map then
            seen[n.npc] = true
            out[#out + 1] = {npc = n.npc, name = n.name, from = 'met', place = {map = n.map, x = n.x, y = n.y, name = n.name, npc = n.npc}}
        end
    end
end
local function placesOf(kind, out, seen)
    for _, id in ipairs(FS.ask('World', 'places', kind) or {}) do fromNpc(id, out, seen) end
end
local function guideKind(kind, out, seen)
    for _, id in ipairs(FS.ask('World', 'kind', kind) or {}) do fromNpc(id, out, seen) end
end

-- The menu: {key, words, class (only for), notClass, find = fn(out, seen)}.
B.PLACE_MENU = {
    {head = 'Places'},
    {key = 'p:mailbox', words = 'Mailbox', find = function(out)
        for _, p in ipairs(FS.ask('World', 'places', 'mailbox') or {}) do
            if p.map and p.x and sideOk(p.side) then out[#out + 1] = {name = 'Mailbox', place = {map = p.map, x = p.x, y = p.y, name = 'Mailbox'}} end
        end
    end},
    {key = 'p:bank', words = 'Bank', find = function(out, seen) placesOf('bank', out, seen) end},
    {key = 'p:house', words = 'Auction house', find = function(out, seen)
        placesOf('house', out, seen)
        for i = #out, 1, -1 do if FS.ask('Auction', 'neutral', out[i].name) then table.remove(out, i) end end   -- AH-63
    end},
    {key = 'p:repair', words = 'Repair', find = function(out, seen) placesOf('repair', out, seen) end},
    {key = 'p:flight', words = 'Flight master', find = function(out, seen) placesOf('flight', out, seen) end},
    {key = 'p:inn', words = 'Innkeeper', find = function(out, seen) placesOf('inn', out, seen) end},
    {key = 'p:stable', words = 'Stable master', class = 'HUNTER', find = function(out, seen) placesOf('stable', out, seen) end},
    {head = 'Trainers'},
    {key = 't:class', words = 'Class trainer', find = function(out, seen)
        trainers('class:' .. tostring(classOf()), className() .. ' Trainer', out, seen)                       -- TRAIN-06
    end},
    {key = 't:profession', words = 'Profession trainer \226\128\186', find = function(out, seen)
        trainers(V.prof, tostring(V.prof) .. ' Trainer', out, seen)
    end},
    {key = 't:weapon', words = 'Weapon master', find = function(out, seen) trainers('weapon', 'Weapon Master', out, seen) end},
    {key = 't:pet', words = 'Pet trainer', class = 'HUNTER', find = function(out, seen) trainers('pet', 'Pet Trainer', out, seen) end},
    {head = 'Vendors'},
    {key = 'v:any', words = 'Closest vendor', find = function(out, seen)                                      -- UI-44b
        met('vendor', out, seen)
        titled('VENDOR', nil, out, seen)
    end},
    {key = 'v:food', words = 'Food and drink', find = function(out, seen) guideKind('food', out, seen) end},
    {key = 'v:ammo', words = 'Ammo', class = 'HUNTER', find = function(out, seen) guideKind('ammo', out, seen) end},
    {key = 'v:poison', words = 'Poison supplies', class = 'ROGUE', find = function(out, seen) guideKind('poison', out, seen) end},
    {key = 'v:reagent', words = 'Class reagents', notClass = {WARRIOR = true, HUNTER = true, ROGUE = true},
     find = function(out, seen) guideKind('reagent', out, seen) end},
    {key = 'v:trade', words = 'Trade supplies', find = function(out, seen) guideKind('trade', out, seen) end},
    {key = 'v:fishing', words = 'Fishing supplies', find = function(out, seen) guideKind('fishing', out, seen) end},
    {key = 'v:weapon', words = 'Weapons', find = function(out, seen) guideKind('weapon', out, seen) end},
    {key = 'v:armor', words = 'Armor', find = function(out, seen) guideKind('armor', out, seen) end},
    {key = 'v:bag', words = 'Bags', find = function(out, seen) guideKind('bag', out, seen) end},
}
local function menuEntry(key)
    for _, m in ipairs(B.PLACE_MENU) do if m.key == key then return m end end
end
local function forClass(m)
    local c = classOf()
    if m.class and m.class ~= c then return false end
    if m.notClass and c and m.notClass[c] then return false end
    return true
end
-- The first profession the character has, for the picker's first look; else the first of the list.
local function firstProfession()
    local skills = FS.ask('Characters', 'skills') or {}
    for _, p in ipairs(B.PROFESSIONS) do
        local s = skills[p]
        if type(s) == 'table' and (s.rank or 0) > 0 then return p end
    end
    return B.PROFESSIONS[1]
end

local mapNames
local function whereText(place)
    if not place then return '' end
    mapNames = mapNames or FS.ask('Quest data', 'mapNames') or {}
    local zone = mapNames[place.map] or ('map ' .. tostring(place.map))
    if place.x and place.y then return string.format('%s (%d, %d)', zone, math.floor(place.x + 0.5), math.floor(place.y + 0.5)) end
    return zone
end

-- A kind's places, nearest first: {name, place, from, yd, min}. The candidates are read once a kind (the session), the
-- distances on every look.
function B.places(key, prof)
    local m = menuEntry(key)
    if not (m and m.find) then return {} end
    local ck = key .. '|' .. tostring(prof)
    local list = V.cache[ck]
    if not list then
        list = {}
        local saved = V.prof
        V.prof = prof or V.prof
        m.find(list, {})
        V.prof = saved
        V.cache[ck] = list
    end
    for _, c in ipairs(list) do
        c.yd = FS.ask('Travel', 'yards', c.place)
        c.min = FS.ask('Travel', 'minutes', c.place)
    end
    table.sort(list, function(a, b)
        if (a.yd ~= nil) ~= (b.yd ~= nil) then return a.yd ~= nil end
        if a.yd and b.yd and a.yd ~= b.yd then return a.yd < b.yd end
        if (a.from == 'met') ~= (b.from == 'met') then return a.from == 'met' end
        if tostring(a.name) ~= tostring(b.name) then return tostring(a.name) < tostring(b.name) end
        return tostring(a.npc) < tostring(b.npc)
    end)
    return list
end

local function minutesText(m)
    if not m then return '' end
    if m < 1 then return '<1 min' end
    return math.floor(m + 0.5) .. ' min'
end

-- UI-32: a click pins the place; Find makes it his own errand.
function B.pin(c, kindWords)
    if not (c and c.place and c.place.map) then return end
    local where = whereText(c.place)
    B:announce('pin', {kind = 'place', name = c.name, words = c.name, place = c.place,
                       why = 'You picked it on the big window: ' .. tostring(kindWords or c.name) .. ', ' .. where})
    local how = c.yd and (B.short(c.yd) .. ' yd' .. (c.min and (', about ' .. minutesText(c.min)) or '')) or 'far away'
    V.status = string.format('%s: %s, %s. The arrow leads there; Stop on the companion ends it.', tostring(c.name), how, where)
    say(V.status)
    B.draw()
end

B.PLACE_COLS = {{key = 'yd', title = 'Yards', x = 0, w = 56, justify = 'RIGHT'}, {key = 'min', title = 'Minutes', x = 62, w = 54, justify = 'RIGHT'},
                {key = 'name', title = 'Name', x = 124, w = 196}, {key = 'where', title = 'Where', x = 326, w = 220}}
BUILD.vendors = function(p)
    local P = {}
    W.vendors = P
    P.menu = makeList(p, 0, 0, B.LEFT_W, 24, {{key = 'words', x = 6, w = B.LEFT_W - 12}},
        function(d) P.menu.offset = P.menu.offset + d; B.draw() end)
    P.head = text(p, 'normal', B.RIGHT_W - 8, B.RIGHT_X + 4, 0)
    P.picker = {}
    for i, prof in ipairs(B.PROFESSIONS) do
        local col, line = (i - 1) % 6, math.floor((i - 1) / 6)
        local b = button(p, 88, 18, prof)
        b:SetPoint('TOPLEFT', p, 'TOPLEFT', B.RIGHT_X + col * 91, -(20 + line * 20))
        b.prof = prof
        b:SetScript('OnClick', function(self) V.prof = self.prof; P.list.offset = 0; B.draw() end)
        b:Hide()
        P.picker[i] = b
    end
    P.list = makeList(p, B.RIGHT_X, 64, B.RIGHT_W, 20, B.PLACE_COLS, function(d) P.list.offset = P.list.offset + d; B.draw() end)
    P.status = text(p, 'grey', B.RIGHT_W - 8, B.RIGHT_X + 4, P.list.bottom + 6, nil, 2)
end

DRAW.vendors = function()
    local P = W.vendors
    V.prof = V.prof or firstProfession()
    local menu = {}
    for _, m in ipairs(B.PLACE_MENU) do
        if m.head then
            menu[#menu + 1] = {cells = {words = m.head}, tone = C.gold}
        elseif forClass(m) then
            menu[#menu + 1] = {cells = {words = '   ' .. m.words}, lit = m.key == V.kind or nil, tone = C.white,
                               tip = {m.words, {m.key == 't:profession' and 'Pick a profession above the list' or 'Nearest first; a click on one leads there'}},
                               click = function() V.kind = m.key; P.list.offset = 0; B.draw() end}
        end
    end
    fill(P.menu, menu)
    local m = menuEntry(V.kind) or menuEntry('p:bank')
    local prof = V.kind == 't:profession' and V.prof or nil
    for _, b in ipairs(P.picker) do
        if V.kind == 't:profession' then lit(b, b.prof == V.prof); b:Show() else b:Hide() end
    end
    local list = B.places(V.kind, prof)
    local kindWords = prof and (prof .. ' trainer') or m.words
    P.head:SetText(#list > 0 and string.format('%s: %d known, nearest first. A click leads there.', kindWords, #list)
        or (kindWords .. ': none known of your side yet.'))
    tint(P.head, C.gold)
    local entries = {}
    for _, c in ipairs(list) do
        entries[#entries + 1] = {cells = {yd = c.yd and B.short(c.yd) or 'far', min = minutesText(c.min), name = tostring(c.name),
                                          where = whereText(c.place)},
                                 tone = c.from == 'met' and C.white or C.soft, tones = {yd = C.soft, min = C.soft},
                                 tip = {tostring(c.name), {whereText(c.place), c.from == 'met' and 'Where your characters met it'
                                     or ('From ' .. tostring(c.from or 'the data')), 'A click leads there (Stop ends it).'}},
                                 click = function() B.pin(c, kindWords) end}
    end
    fill(P.list, entries)
    P.status:SetText(V.status ~= '' and V.status or 'Met NPCs in white, the data\'s in grey. Far ones go to Shortest Path (ROUTE-12).')
end

------------------------------------------------------------------------------------------------- the Browse page
-- UI-28c (ArthasForever2's Browse.lua, rebuilt 12-07: "i used to be able to search through vendors for items like the
-- auction house do you rmember? like find all vendor items had an auction like click and search?"): every item a vendor
-- of his side sells and every item the house has a price for, searchable like the game's Browse Auctions in our own look.
-- A category tree on the left; over the list a search box, Vendors / Auction house / Usable and a level range; columns
-- Price, From, Name, Level and Sells (a day), a click on a head sorting and again reversing. One line an item: its price
-- the cheaper of a vendor's (World's vendorPrice: a vendor he read, at his rate; else the guide's on his continent,
-- DATA-12) and the house's usual (DATA-03: the 7-day low, else the reference), From saying who sells it. A click shows
-- it under the list: a vendor's price, the house's usual and how many sell a day, what a vendor pays, and its vendors
-- nearest first, a click on one leading there (UI-32's pin); Alt-click on a line leads to its nearest vendor (UI-38).
-- The items are read once a session when Browse is first opened, a few hundred a frame (B.BROWSE_MS), and again when a
-- vendor is read or the feed is new; nothing is loaded from the server (OTHER-11y): an item neither the game nor the
-- item list knows stays out, counted.
local BR = {text = '', node = nil, expanded = {}, vendors = true, ah = true, usable = false, lo = nil, hi = nil,
            sort = 'price', desc = false, selected = nil, results = nil, sig = nil, status = ''}
B.browse = BR
B.BROWSE_ROWS, B.BROWSE_SELLERS = 13, 6
B.BROWSE_CHUNK, B.BROWSE_MS = 200, 3                -- items a step while reading, ms a frame (the price index's pace)
B.BROWSE_DEBOUNCE = 0.25                            -- seconds of quiet typing before the list follows
B.BROWSE_WAIT = 600                                 -- frames it waits for the feed's index before reading without it
B.QUALITY = {[0] = {0.62, 0.62, 0.62}, [1] = {1, 1, 1}, [2] = {0.12, 1, 0}, [3] = {0, 0.44, 0.87}, [4] = {0.64, 0.21, 0.93},
             [5] = {1, 0.5, 0}}
-- The item list's slot numbers (VMaNGOS inventory types) as the game names them.
B.INVTYPE = {[1] = 'INVTYPE_HEAD', [2] = 'INVTYPE_NECK', [3] = 'INVTYPE_SHOULDER', [4] = 'INVTYPE_BODY', [5] = 'INVTYPE_CHEST',
    [6] = 'INVTYPE_WAIST', [7] = 'INVTYPE_LEGS', [8] = 'INVTYPE_FEET', [9] = 'INVTYPE_WRIST', [10] = 'INVTYPE_HAND',
    [11] = 'INVTYPE_FINGER', [12] = 'INVTYPE_TRINKET', [13] = 'INVTYPE_WEAPON', [14] = 'INVTYPE_SHIELD', [15] = 'INVTYPE_RANGED',
    [16] = 'INVTYPE_CLOAK', [17] = 'INVTYPE_2HWEAPON', [18] = 'INVTYPE_BAG', [19] = 'INVTYPE_TABARD', [20] = 'INVTYPE_ROBE',
    [21] = 'INVTYPE_WEAPONMAINHAND', [22] = 'INVTYPE_WEAPONOFFHAND', [23] = 'INVTYPE_HOLDABLE', [24] = 'INVTYPE_AMMO',
    [25] = 'INVTYPE_THROWN', [26] = 'INVTYPE_RANGEDRIGHT', [27] = 'INVTYPE_QUIVER', [28] = 'INVTYPE_RELIC'}

-- The category tree (ArthasForever2's): the game's classes and subclasses, armor by type and slot.
local function bnode(words, cls, sub, children, slots) return {words = words, cls = cls, sub = sub, children = children, slots = slots} end
local function slotSet(...) local t = {}; for _, v in ipairs({...}) do t[v] = true end; return t end
local BSLOT = {Head = slotSet('INVTYPE_HEAD'), Shoulder = slotSet('INVTYPE_SHOULDER'), Chest = slotSet('INVTYPE_CHEST', 'INVTYPE_ROBE'),
    Wrist = slotSet('INVTYPE_WRIST'), Hands = slotSet('INVTYPE_HAND'), Waist = slotSet('INVTYPE_WAIST'),
    Legs = slotSet('INVTYPE_LEGS'), Feet = slotSet('INVTYPE_FEET'), Back = slotSet('INVTYPE_CLOAK'), Neck = slotSet('INVTYPE_NECK'),
    Finger = slotSet('INVTYPE_FINGER'), Trinket = slotSet('INVTYPE_TRINKET'), ['Held In Off-hand'] = slotSet('INVTYPE_HOLDABLE'),
    Shirt = slotSet('INVTYPE_BODY'), Tabard = slotSet('INVTYPE_TABARD')}
local ARMOR_SLOTS = {'Head', 'Shoulder', 'Chest', 'Wrist', 'Hands', 'Waist', 'Legs', 'Feet'}
local function subsOf(cls, list)
    local out = {}
    for _, e in ipairs(list) do out[#out + 1] = bnode(e[1], cls, e[2]) end
    return out
end
local function armorType(words, sub, extra)
    local kids = {}
    for _, s in ipairs(ARMOR_SLOTS) do kids[#kids + 1] = bnode(s, 4, sub, nil, BSLOT[s]) end
    for _, s in ipairs(extra or {}) do kids[#kids + 1] = bnode(s, 4, sub, nil, BSLOT[s]) end
    return bnode(words, 4, sub, kids)
end
B.BROWSE_TREE = {
    bnode('Weapons', 2, nil, subsOf(2, {{'One-Handed Axes', 0}, {'Two-Handed Axes', 1}, {'Bows', 2}, {'Guns', 3},
        {'One-Handed Maces', 4}, {'Two-Handed Maces', 5}, {'Polearms', 6}, {'One-Handed Swords', 7}, {'Two-Handed Swords', 8},
        {'Staves', 10}, {'Fist Weapons', 13}, {'Miscellaneous', 14}, {'Daggers', 15}, {'Thrown', 16}, {'Crossbows', 18},
        {'Wands', 19}, {'Fishing Poles', 20}})),
    bnode('Armor', 4, nil, {
        bnode('Miscellaneous', 4, 0, {bnode('Neck', 4, 0, nil, BSLOT.Neck), bnode('Finger', 4, 0, nil, BSLOT.Finger),
            bnode('Trinket', 4, 0, nil, BSLOT.Trinket), bnode('Held In Off-hand', 4, 0, nil, BSLOT['Held In Off-hand']),
            bnode('Shirt', 4, 0, nil, BSLOT.Shirt), bnode('Tabard', 4, 0, nil, BSLOT.Tabard)}),
        armorType('Cloth', 1, {'Back'}), armorType('Leather', 2), armorType('Mail', 3), armorType('Plate', 4),
        bnode('Shields', 4, 6), bnode('Librams', 4, 7), bnode('Idols', 4, 8), bnode('Totems', 4, 9)}),
    bnode('Containers', 1, nil, subsOf(1, {{'Bag', 0}, {'Soul Bag', 1}, {'Herb Bag', 2}, {'Enchanting Bag', 3},
        {'Engineering Bag', 4}})),
    bnode('Consumables', 0, nil, subsOf(0, {{'Food & Drink', 5}, {'Potion', 1}, {'Elixir', 2}, {'Flask', 3}, {'Scroll', 4},
        {'Item Enhancement', 6}, {'Bandage', 7}, {'Other', 8}})),
    bnode('Trade Goods', 7, nil, subsOf(7, {{'Cloth', 5}, {'Leather', 6}, {'Metal & Stone', 7}, {'Cooking', 8}, {'Herb', 9},
        {'Elemental', 10}, {'Enchanting', 12}, {'Parts', 1}, {'Explosives', 2}, {'Devices', 3}, {'Other', 11}})),
    bnode('Ammo', 6, nil, subsOf(6, {{'Arrows', 2}, {'Bullets', 3}})),
    bnode('Quivers', 11, nil, subsOf(11, {{'Quiver', 2}, {'Ammo Pouch', 3}})),
    bnode('Recipes', 9, nil, subsOf(9, {{'Book', 0}, {'Leatherworking', 1}, {'Tailoring', 2}, {'Engineering', 3},
        {'Blacksmithing', 4}, {'Cooking', 5}, {'Alchemy', 6}, {'First Aid', 7}, {'Enchanting', 8}, {'Fishing', 9}})),
    bnode('Reagents', 5, nil),
    bnode('Miscellaneous', 15, nil),
}
B.BROWSE_TREE[4].children[8].alsoSub = 0             -- "Other" takes the old catch-all subclass 0 too
B.BROWSE_TREE[5].children[11].alsoSub = 0
local function keyTree(list, prefix)
    for i, n in ipairs(list) do
        n.key = prefix .. i
        if n.children then keyTree(n.children, n.key .. '.') end
    end
end
keyTree(B.BROWSE_TREE, '')
local function findNode(key, list)
    for _, n in ipairs(list or B.BROWSE_TREE) do
        if n.key == key then return n end
        local c = n.children and findNode(key, n.children)
        if c then return c end
    end
end

-- The items, in columns (no table an item): read by a task a few hundred a frame.
local U = {n = 0, ready = false, building = false, stale = false, unknown = 0, at = {}}
B.browseItems = U
local function readItems()
    local nu = {n = 0, id = {}, name = {}, lname = {}, q = {}, req = {}, cls = {}, sub = {}, equip = {}, bound = {}, house = {},
                day = {}, sold = {}, vend = {}, pays = {}, at = {}, unknown = 0}
    local steps = 0
    local function step() steps = steps + 1; if steps % B.BROWSE_CHUNK == 0 then coroutine.yield() end end
    local mkt = FS.ask('House checks', 'market')
    local sold = FS.ask('World', 'soldItems') or {}
    local keys = FS.ask('Prices', 'keys')
    local waits = 0
    while keys == false and waits < B.BROWSE_WAIT do                 -- the feed's index is being built: a frame at a time
        waits = waits + 1
        coroutine.yield('wait')
        keys = FS.ask('Prices', 'keys')
    end
    nu.partial = keys == false or nil                 -- still not ready: read again when it is
    local house, day = {}, {}
    for _, key in ipairs(type(keys) == 'table' and keys or {}) do
        step()
        local id = not tostring(key):find(':', 1, true) and tonumber(key)   -- the plain key; a roll's ("id:suffix") is its kin's
        if id then
            local low7, ref, soldDay, v = FS.ask('Prices', 'fields', key, mkt, 'low7', 'ref', 'soldDay', 'v')
            local u = (tonumber(low7) or 0) > 0 and tonumber(low7) or tonumber(ref)
            if u and u > 0 then
                house[id] = u
                local s, sp = tonumber(soldDay), tonumber(v)
                day[id] = (s and s >= 0 and s / 100) or (sp and sp >= 0 and sp / 100 * 24) or false
            end
        end
    end
    local ids, seen = {}, {}
    for id in pairs(sold) do if not seen[id] then seen[id] = true; ids[#ids + 1] = id end end
    for id in pairs(house) do if not seen[id] then seen[id] = true; ids[#ids + 1] = id end end
    table.sort(ids)
    local rows = FS.ask('Item data', 'rows') or {}
    for _, id in ipairs(ids) do
        step()
        local info = rows[id] or FS.ask('Item data', 'listed', id)   -- the game's answer when it holds the item; never a load
        if info and info.name then
            local i = nu.n + 1
            nu.n = i
            local kind = FS.game.itemKind(id)                        -- the game's own kind over the 1.12 list's
            nu.id[i], nu.name[i], nu.lname[i], nu.at[id] = id, info.name, tostring(info.name):lower(), i
            nu.q[i], nu.req[i] = tonumber(info.quality) or 1, tonumber(info.reqLevel) or 0
            nu.cls[i] = kind and kind.class or info.classId
            nu.sub[i] = kind and kind.sub or info.subclassId
            nu.equip[i] = (kind and kind.equip) or (info.equipLoc ~= '' and info.equipLoc) or B.INVTYPE[tonumber(info.slot) or 0] or false
            nu.bound[i] = info.bound == true or tonumber(info.bind) == 1
            nu.house[i] = (not nu.bound[i] and house[id]) or false
            nu.day[i] = nu.house[i] and day[id] or false
            nu.pays[i] = tonumber(info.sellPrice) or 0
            nu.sold[i] = sold[id] == true
            local vp = nu.sold[i] and FS.ask('World', 'vendorPrice', id)
            nu.vend[i] = type(vp) == 'table' and vp.unit or false
        else
            nu.unknown = nu.unknown + 1
        end
    end
    return nu
end
local readRev = 0
local function startItems()
    if U.building then return end
    U.building, U.stale = true, false
    local co = coroutine.create(readItems)
    B:task(function()
        local t0 = FS.game.ms()
        repeat
            local ok, res = coroutine.resume(co)
            if not ok then U.building = false; error(res) end
            if res == 'wait' then return true end                       -- the next frame
            if coroutine.status(co) == 'dead' then
                local stale = U.stale
                for k in pairs(U) do U[k] = nil end
                for k, v in pairs(res) do U[k] = v end
                readRev = readRev + 1
                U.ready, U.building, U.rev, U.stale = true, false, readRev, stale or res.partial or false
                BR.results, BR.sig = nil, nil
                soon('browse')
                return nil
            end
        until FS.game.ms() - t0 >= B.BROWSE_MS
        return true
    end, {label = 'browse items'})
end

local function inNode(i, n)
    if n.cls ~= nil and U.cls[i] ~= n.cls then return false end
    if n.sub ~= nil and U.sub[i] ~= n.sub and not (n.alsoSub ~= nil and U.sub[i] == n.alsoSub) then return false end
    if n.slots and not n.slots[U.equip[i] or ''] then return false end
    return true
end
-- Usable: the character playing can use it now: its level, and its armor and weapons (GEAR-05's canWear).
local function usableNow(i, class, level)
    if (U.req[i] or 0) > level then return false end
    local c = U.cls[i]
    if c ~= 2 and c ~= 4 then return true end
    return FS.ask('Gear', 'canWear', class, level, {class = c, sub = U.sub[i], equip = U.equip[i] or nil}) ~= false
end
-- A line's price (the cheaper of the vendor's and the house's of the ones shown) and who sells it.
local function priceOf(i)
    local v = BR.vendors and U.sold[i] and U.vend[i] or nil
    local h = BR.ah and U.house[i] or nil
    if v and h then return math.min(v, h) end
    return v or h
end
local function fromOf(i)
    local v, h = BR.vendors and U.sold[i], BR.ah and U.house[i]
    if v and h then return 'Both' end
    return v and 'Vendor' or 'AH'
end

-- Every item in the order picked, sorted once a sort (and its Vendors / Auction house, which set the price): what he
-- types and picks then only filters it, in that order (12-07: sorting the whole list on each search was ~10 ms).
local order = {sig = nil, list = nil, price = nil}
local function sortedAll()
    local sig = table.concat({BR.sort, tostring(BR.desc), tostring(BR.vendors), tostring(BR.ah), tostring(U.rev)}, '|')
    if order.sig == sig then return order.list, order.price end
    local all, price = {}, {}
    for i = 1, U.n or 0 do all[i] = i; price[i] = priceOf(i) or false end
    local key, desc = BR.sort, BR.desc
    table.sort(all, function(a, b)
        local x, y
        if key == 'name' then x, y = U.lname[a], U.lname[b]
        elseif key == 'level' then x, y = U.req[a] or 0, U.req[b] or 0
        elseif key == 'sells' then x, y = U.day[a] or nil, U.day[b] or nil
        else x, y = price[a] or nil, price[b] or nil end
        if x == nil and y ~= nil then return false end                    -- unknown last, either way round
        if y == nil and x ~= nil then return true end
        if x ~= nil and x ~= y then if desc then return x > y end return x < y end
        if U.lname[a] ~= U.lname[b] then return U.lname[a] < U.lname[b] end
        return U.id[a] < U.id[b]
    end)
    order.sig, order.list, order.price = sig, all, price
    return all, price
end

-- The lines that pass the filters, in the order picked; worked out again only when what it reads changed.
function B.browseQuery()
    local my = me()
    local level = tonumber(my.level) or 1
    local sig = table.concat({tostring(BR.node), BR.text:lower(), tostring(BR.lo), tostring(BR.hi), tostring(BR.usable),
        tostring(BR.vendors), tostring(BR.ah), BR.sort, tostring(BR.desc), tostring(U.rev), tostring(my.class), level}, '|')
    if BR.results and BR.sig == sig then return BR.results end
    local all, price = sortedAll()
    local n = BR.node and findNode(BR.node) or nil
    local needle = BR.text:lower():gsub('^%s+', ''):gsub('%s+$', '')
    if needle == '' then needle = nil end
    local out = {}
    for _, i in ipairs(all) do
        local ok = (BR.vendors and U.sold[i]) or (BR.ah and U.house[i])
        if ok and n then ok = inNode(i, n) end
        if ok and needle then ok = U.lname[i]:find(needle, 1, true) ~= nil end
        if ok and BR.lo then ok = (U.req[i] or 0) >= BR.lo end
        if ok and BR.hi then ok = (U.req[i] or 0) <= BR.hi end
        if ok and BR.usable then ok = usableNow(i, my.class, level) end
        if ok then out[#out + 1] = i end
    end
    BR.results, BR.sig = {list = out, price = price}, sig
    return BR.results
end

-- An item's vendors, nearest first: {npc, name, from, place, price (his, at that vendor), yd, min}.
function B.browseSellers(id)
    local out = {}
    for _, npc in ipairs(FS.ask('World', 'vendorsOf', id) or {}) do
        local n = FS.ask('World', 'npc', npc)
        if n and n.map and n.x then
            local place = {map = n.map, x = n.x, y = n.y, name = n.name, npc = npc}
            out[#out + 1] = {npc = npc, name = n.name or ('NPC ' .. tostring(npc)), from = n.from, place = place,
                             price = FS.ask('World', 'priceAt', npc, id), yd = FS.ask('Travel', 'yards', place),
                             min = FS.ask('Travel', 'minutes', place)}
        end
    end
    table.sort(out, function(a, b)
        if (a.yd ~= nil) ~= (b.yd ~= nil) then return a.yd ~= nil end
        if a.yd and b.yd and a.yd ~= b.yd then return a.yd < b.yd end
        if (a.from == 'met') ~= (b.from == 'met') then return a.from == 'met' end
        return tostring(a.npc) < tostring(b.npc)
    end)
    return out
end

local function priceText(p)
    if p == nil or p == false then return '' end
    if p <= 0 then return '<1c' end                    -- ammo: under a copper each
    return B.money(p)
end

-- UI-38: Alt-click leads to its nearest vendor; a click shows it under the list.
function B.browseClick(i)
    local id, name = U.id[i], U.name[i]
    if not id then return end
    if ui.altDown and ui.altDown() then
        local c = B.browseSellers(id)[1]
        if c then B.pin(c, name); BR.status = V.status; B.draw(); return end
        BR.status = tostring(name) .. ': no vendor of your side sells it.'
        say(BR.status)
    end
    BR.selected = id
    B.draw()
end

function B.browseSort(key)
    if not B.SORT_WORDS[key] then return end                   -- From is not a sort
    if BR.sort == key then BR.desc = not BR.desc else BR.sort, BR.desc = key, key == 'sells' end
    B.draw()
end

-- Open at Browse with the words in the box (Find's last line, UI-44f).
function B.openBrowse(words)
    if not W.frame then return end
    BR.text, BR.node, BR.selected = tostring(words or ''), nil, nil
    local P = W.browse
    if P and P.search then P.search:SetText(BR.text); ui.hintCheck(P.search) end
    if P and P.list then P.list.offset = 0 end
    B.show('browse', false)
end

local typed = 0
local function later()
    typed = typed + 1
    local t = typed
    B:after(B.BROWSE_DEBOUNCE, function() if typed == t then if W.browse then W.browse.list.offset = 0 end; B.draw() end end,
        'browse typing')
end

B.BROWSE_COLS = {{key = 'price', x = 0, w = 70, justify = 'RIGHT'}, {key = 'from', x = 78, w = 44},
                 {key = 'name', x = 128, w = 262}, {key = 'level', x = 394, w = 36, justify = 'RIGHT'},
                 {key = 'sells', x = 436, w = 108, justify = 'RIGHT'}}
B.BROWSE_HEADS = {price = 'Price', from = 'From', name = 'Name', level = 'Level', sells = 'Sells a day'}
B.SORT_WORDS = {price = {'low', 'high'}, name = {'A-Z', 'Z-A'}, level = {'low', 'high'}, sells = {'slow', 'fast'}}
B.SELLER_COLS = {{key = 'name', x = 4, w = 150}, {key = 'yd', x = 158, w = 70, justify = 'RIGHT'},
                 {key = 'price', x = 232, w = 60, justify = 'RIGHT'}}
BUILD.browse = function(p)
    local P = {}
    W.browse = P
    P.menu = makeList(p, 0, 0, B.LEFT_W, 24, {{key = 'words', x = 6, w = B.LEFT_W - 12}},
        function(d) P.menu.offset = P.menu.offset + d; B.draw() end)
    local x = B.RIGHT_X
    P.search = ui.editBox(p, 'Search items\226\128\166')
    P.search:SetSize(176, 20)
    P.search:SetPoint('TOPLEFT', p, 'TOPLEFT', x, 0)
    if P.search.hint then ui.fit(P.search.hint, 164, 1) end
    if P.search.SetMaxLetters then P.search:SetMaxLetters(40) end
    P.search:SetScript('OnTextChanged', function(self, user)
        ui.hintCheck(self)
        if user then BR.text = self:GetText() or ''; later() end
    end)
    P.search:SetScript('OnEnterPressed', function(self) self:ClearFocus(); BR.text = self:GetText() or ''; P.list.offset = 0; B.draw() end)
    P.toggles = {}
    local tx = x + 182
    for _, t in ipairs({{'vendors', 'Vendors', 58, 'What a vendor of your side sells'},
                        {'ah', 'Auction house', 86, "What the house has a usual price for"},
                        {'usable', 'Usable', 52, 'Only what you can use now: your level, armor and weapons'}}) do
        local b = button(p, t[3], 20, t[2])
        b:SetPoint('TOPLEFT', p, 'TOPLEFT', tx, 0)
        b.key, b.tip = t[1], t[4]
        b:SetScript('OnClick', function(self) BR[self.key] = not BR[self.key]; P.list.offset = 0; B.draw() end)
        b:SetScript('OnEnter', function(self) ui.tooltip(self, self.text:GetText(), {self.tip}) end)
        b:SetScript('OnLeave', function() ui.hideTooltip() end)
        P.toggles[t[1]] = b
        tx = tx + t[3] + 4
    end
    local lw = text(p, 'small', 32, tx + 2, 4)
    lw:SetText('Level')
    local function levelBox(at, which)
        local e = ui.editBox(p)
        e:SetSize(28, 20)
        e:SetPoint('TOPLEFT', p, 'TOPLEFT', at, 0)
        if e.SetMaxLetters then e:SetMaxLetters(2) end
        if e.SetNumeric then e:SetNumeric(true) end
        e:SetScript('OnTextChanged', function(self, user) if user then BR[which] = tonumber(self:GetText() or ''); later() end end)
        e:SetScript('OnEnterPressed', function(self) self:ClearFocus() end)
        return e
    end
    P.lo = levelBox(tx + 36, 'lo')
    local to = text(p, 'small', 14, tx + 67, 4)
    to:SetText('to')
    P.hi = levelBox(tx + 82, 'hi')
    P.count = text(p, 'grey', B.RIGHT_W - 4, x + 2, 25)
    P.heads = {}
    for _, c in ipairs(B.BROWSE_COLS) do
        local h = ui.button(p)
        h:SetSize(c.w, 16)
        h:SetPoint('TOPLEFT', p, 'TOPLEFT', x + c.x, -40)
        h.text = ui.text(h, 'small', c.w, 1)
        h.text:SetPoint('LEFT', h, 'LEFT', 0, 0)
        if c.justify and h.text.SetJustifyH then h.text:SetJustifyH(c.justify) end
        h.key = c.key
        if B.SORT_WORDS[c.key] then h:SetScript('OnClick', function(self) B.browseSort(self.key) end) end
        P.heads[c.key] = h
    end
    P.list = makeList(p, x, 58, B.RIGHT_W, B.BROWSE_ROWS, B.BROWSE_COLS,
        function(d) P.list.offset = P.list.offset + d; B.draw() end)
    P.more = text(p, 'grey', B.RIGHT_W - 4, x + 2, P.list.bottom + 2)
    P.detail = {}
    for i = 1, 6 do P.detail[i] = text(p, i == 1 and 'normal' or 'small', 250, x + 2, 316 + (i - 1) * 17) end
    P.sellHead = text(p, 'small', 292, x + 258, 316)
    P.sellers = makeList(p, x + 254, 332, 296, B.BROWSE_SELLERS, B.SELLER_COLS,
        function(d) P.sellers.offset = P.sellers.offset + d; B.draw() end)
    P.status = text(p, 'grey', B.RIGHT_W - 4, x + 2, P.sellers.bottom + 4, nil, 2)
end

local function browseMenu()
    local out = {{cells = {words = 'All items'}, lit = BR.node == nil or nil, tone = C.gold,
                  click = function() BR.node = nil; W.browse.list.offset = 0; B.draw() end}}
    local function walk(list, depth)
        for _, n in ipairs(list) do
            local mark = n.children and (BR.expanded[n.key] and '- ' or '+ ') or '   '
            out[#out + 1] = {cells = {words = string.rep('   ', depth) .. mark .. n.words}, lit = BR.node == n.key or nil,
                             tone = depth == 0 and C.white or C.soft,
                             click = function()
                                 if n.children then BR.expanded[n.key] = not BR.expanded[n.key] or nil end
                                 -- a second click on a picked leaf drops it (every item again)
                                 BR.node = (BR.node == n.key and not n.children) and nil or n.key
                                 W.browse.list.offset = 0
                                 B.draw()
                             end}
            if n.children and BR.expanded[n.key] then walk(n.children, depth + 1) end
        end
    end
    walk(B.BROWSE_TREE, 0)
    return out
end

local function drawBrowseDetails(P)
    local i = BR.selected and U.at and U.at[BR.selected]
    local lines, sellers = {}, {}
    if i then
        local id, name = U.id[i], U.name[i]
        lines[1] = {name, B.QUALITY[U.q[i] or 1] or C.white}
        if U.sold[i] then
            lines[#lines + 1] = {U.vend[i] and ('A vendor sells it: ' .. priceText(U.vend[i]) .. ' each')
                or 'Vendors sell it (no price known on your continent)', C.soft}
        else
            lines[#lines + 1] = {'No vendor of your side sells it', C.grey}
        end
        if U.bound[i] then
            lines[#lines + 1] = {'The house cannot take it (it binds)', C.grey}
        elseif U.house[i] then
            lines[#lines + 1] = {'Usual at the house: ' .. B.money(U.house[i])
                .. (U.day[i] and (', about ' .. B.short(U.day[i]) .. ' sold a day') or ''), C.soft}
        else
            lines[#lines + 1] = {'No house price yet', C.grey}
        end
        if (U.pays[i] or 0) > 0 then lines[#lines + 1] = {'A vendor pays ' .. B.money(U.pays[i]), C.soft} end
        if (U.req[i] or 0) > 1 then lines[#lines + 1] = {'Needs level ' .. U.req[i], C.soft} end
        for _, c in ipairs(U.sold[i] and B.browseSellers(id) or {}) do
            sellers[#sellers + 1] = {cells = {name = tostring(c.name), yd = c.yd and (B.short(c.yd) .. ' yd') or whereText(c.place),
                                              price = c.price and priceText(c.price) or ''},
                                     tone = c.from == 'met' and C.white or C.soft, tones = {yd = C.soft},
                                     tip = {tostring(c.name), {whereText(c.place), c.from == 'met' and 'Where your characters met it'
                                         or ('From ' .. tostring(c.from or 'the data')), 'A click leads there (Stop ends it).'}},
                                     click = function() B.pin(c, name); BR.status = V.status; B.draw() end}
        end
    end
    for k, t in ipairs(P.detail) do
        local l = lines[k]
        t:SetText(l and l[1] or (k == 1 and not i and 'Click an item for its vendors and prices.' or ''))
        tint(t, l and l[2] or C.soft)
    end
    P.sellHead:SetText(i and U.sold[i] and (#sellers > 0 and 'Its vendors, nearest first (a click leads there)'
        or 'Where its vendors stand is not known') or '')
    tint(P.sellHead, C.gold)
    fill(P.sellers, sellers)
end

DRAW.browse = function()
    local P = W.browse
    fill(P.menu, browseMenu())
    for k, b in pairs(P.toggles) do lit(b, BR[k] == true) end
    for k, h in pairs(P.heads) do
        local words = B.BROWSE_HEADS[k]
        if BR.sort == k and B.SORT_WORDS[k] then words = words .. ' (' .. (BR.desc and B.SORT_WORDS[k][2] or B.SORT_WORDS[k][1]) .. ')' end
        h.text:SetText(words)
        tint(h.text, BR.sort == k and C.gold or C.accent)
    end
    if (not U.ready or U.stale) and not U.building then startItems() end
    if not U.ready then
        P.count:SetText('Reading what the vendors sell and the house\'s prices\226\128\166')
        fill(P.list, {})
        P.more:SetText('')
        drawBrowseDetails(P)
        P.status:SetText('')
        return
    end
    local r = B.browseQuery()
    local n = #r.list
    -- only the lines shown are made (12-07: a line for each of ~6,700 items was ~26 ms)
    P.list.offset = math.max(0, math.min(P.list.offset, n - B.BROWSE_ROWS))
    local entries = {n = n}
    for k = P.list.offset + 1, math.min(n, P.list.offset + B.BROWSE_ROWS) do
        local i = r.list[k]
        local q = B.QUALITY[U.q[i] or 1] or C.white
        entries[k] = {cells = {price = priceText(r.price[i]), from = fromOf(i), name = U.name[i],
                                          level = (U.req[i] or 0) > 0 and tostring(U.req[i]) or '',
                                          sells = U.day[i] and B.short(U.day[i]) or ''},
                                 tones = {name = q, from = C.soft, level = C.soft, sells = C.soft},
                                 lit = U.id[i] == BR.selected or nil, link = 'item:' .. U.id[i],
                                 tip = {U.name[i], {'A click shows its vendors and prices; Alt-click leads to its nearest vendor; '
                                     .. 'Ctrl-click tries it on; Shift-click links it in chat.'}},
                                 click = function() B.browseClick(i) end}
    end
    fill(P.list, entries)
    P.count:SetText(string.format('%d item%s%s', n, n == 1 and '' or 's', (U.unknown or 0) > 0
        and string.format('  (%d more the game has not shown you yet)', U.unknown) or ''))
    local more = ''
    if not BR.vendors and not BR.ah then more = 'Light Vendors or Auction house above the list.'
    elseif n == 0 then more = 'Nothing matches.'
    elseif n > B.BROWSE_ROWS then
        more = string.format('%d-%d of %d: scroll for more', P.list.offset + 1, math.min(n, P.list.offset + B.BROWSE_ROWS), n)
    end
    P.more:SetText(more)
    drawBrowseDetails(P)
    P.status:SetText(BR.status ~= '' and BR.status or
        "Price: a vendor's (at your rate) or the house's usual, the cheaper. Ctrl-click tries an item on (the dressing room).")
end

------------------------------------------------------------------------------------------ the Three Corners page
-- UI-47 (ArthasForever2's ThreeCorners.lua; 11-17: "i'd like a Three Corners browser by Craft and then by whatever
-- subcategory ... each with their own cost so i know how much it is"): what the Commerce Authority sells for Merchant's
-- Favor, by craft and under it by what it makes, each with its Favor cost (the cheapest vendor's), the standing it asks
-- (guessed from the price tiers, CRATE-20), who knows it or could learn it, the gold a day its product earns (CRATE-19a,
-- Merchant's Favor's gold-first list) and whether the character playing can buy it now. The Favor prices are Merchant's
-- Favor's (`offers`: each vendor's own read, CRATE-22, over ArthasForever2's); the recipes sold for Favor are Forever's
-- recipe list's (Recipe data's `fav`). Hover says what it is; Alt-click leads to its vendor (UI-38).
local TC = {craft = nil}
B.CORNER_ORDER = {'Leatherworking', 'Tailoring', 'Blacksmithing', 'Engineering', 'Alchemy', 'Enchanting', 'Cooking',
                  'First Aid', 'Fishing', 'Other'}
B.CORNER_GROUPS = {'Head', 'Neck', 'Shoulders', 'Cloaks', 'Chest', 'Shirts', 'Bracers', 'Gloves', 'Belts', 'Legs', 'Boots',
                   'Rings', 'Trinkets', 'Weapons', 'Off-hands', 'Shields', 'Ranged', 'Ammo', 'Bags', 'Armor kits',
                   'Potions and elixirs', 'Food', 'Bandages', 'Consumables', 'Reagents and parts', 'Tabards', 'Other',
                   'Not loaded yet'}
B.STANDING = {[1] = 'Hated', [2] = 'Hostile', [3] = 'Unfriendly', [4] = 'Neutral', [5] = 'Friendly', [6] = 'Honored',
              [7] = 'Revered', [8] = 'Exalted'}                      -- the game's standings (Merchant's Favor's own names)
B.CORNER_COLS = {{key = 'name', title = 'Item', x = 4, w = 174}, {key = 'standing', title = 'Standing', x = 182, w = 56},
                 {key = 'who', title = 'Who', x = 242, w = 96}, {key = 'gold', title = 'Gold a day', x = 342, w = 78, justify = 'RIGHT'},
                 {key = 'you', title = 'You', x = 424, w = 80}, {key = 'favor', title = 'Favor', x = 508, w = 38, justify = 'RIGHT'}}
-- What a made item is (ArthasForever2's TC.groupOf): its slot for gear (the game's slot name, or the item list's slot
-- number), else its kind.
local SLOT_GROUP = {INVTYPE_HEAD = 'Head', INVTYPE_NECK = 'Neck', INVTYPE_SHOULDER = 'Shoulders', INVTYPE_CLOAK = 'Cloaks',
    INVTYPE_CHEST = 'Chest', INVTYPE_ROBE = 'Chest', INVTYPE_BODY = 'Shirts', INVTYPE_WRIST = 'Bracers', INVTYPE_HAND = 'Gloves',
    INVTYPE_WAIST = 'Belts', INVTYPE_LEGS = 'Legs', INVTYPE_FEET = 'Boots', INVTYPE_FINGER = 'Rings', INVTYPE_TRINKET = 'Trinkets',
    INVTYPE_WEAPON = 'Weapons', INVTYPE_2HWEAPON = 'Weapons', INVTYPE_WEAPONMAINHAND = 'Weapons', INVTYPE_WEAPONOFFHAND = 'Weapons',
    INVTYPE_HOLDABLE = 'Off-hands', INVTYPE_SHIELD = 'Shields', INVTYPE_RANGED = 'Ranged', INVTYPE_RANGEDRIGHT = 'Ranged',
    INVTYPE_THROWN = 'Ranged', INVTYPE_AMMO = 'Ammo', INVTYPE_TABARD = 'Tabards', INVTYPE_BAG = 'Bags', INVTYPE_QUIVER = 'Bags'}
local SLOT_NUMBER = {[1] = 'Head', [2] = 'Neck', [3] = 'Shoulders', [4] = 'Shirts', [5] = 'Chest', [6] = 'Belts', [7] = 'Legs',
    [8] = 'Boots', [9] = 'Bracers', [10] = 'Gloves', [11] = 'Rings', [12] = 'Trinkets', [13] = 'Weapons', [14] = 'Shields',
    [15] = 'Ranged', [16] = 'Cloaks', [17] = 'Weapons', [18] = 'Bags', [19] = 'Tabards', [20] = 'Chest', [21] = 'Weapons',
    [22] = 'Weapons', [23] = 'Off-hands', [24] = 'Ammo', [25] = 'Ranged', [26] = 'Ranged', [27] = 'Bags'}
function B.groupOf(info)
    if not info then return 'Not loaded yet' end
    if info.name and tostring(info.name):find('Armor Kit', 1, true) then return 'Armor kits' end
    local slot = (info.equipLoc and SLOT_GROUP[info.equipLoc]) or SLOT_NUMBER[tonumber(info.slot) or -1]
    if slot then return slot end
    local c, s = info.classId, info.subclassId
    if c == 1 or c == 11 then return 'Bags' end
    if c == 0 then
        if s == 1 or s == 2 or s == 3 then return 'Potions and elixirs' end
        if s == 5 then return 'Food' end
        if s == 7 then return 'Bandages' end
        if s == 6 then return 'Armor kits' end
        return 'Consumables'
    end
    if c == 7 or c == 5 then return 'Reagents and parts' end
    if c == 6 then return 'Ammo' end
    if c == 2 then return 'Weapons' end
    return 'Other'
end

-- Every recipe sold for Favor whose price a vendor showed, filed by craft and group: {rows, byCraft = {[craft] =
-- {[group] = {rows}}}, counts = {[craft] = n}, crafters = {[craft] = {[char] = true}}, nick (a name in a narrow column)}.
function B.corners()
    local chars = {}
    for key in pairs(FS.ask('Characters', 'all') or {}) do chars[#chars + 1] = key end
    table.sort(chars)
    -- his characters share their first name ("Corwin Bumblewit", "Corwin Tidwell"): then the last name says who
    local firsts, nFirst = {}, 0
    for _, c in ipairs(chars) do
        local f = shortName(c):match('^(%S+)')
        if f and not firsts[f] then firsts[f] = true; nFirst = nFirst + 1 end
    end
    local function nick(c)
        local name = shortName(c)
        local rest = name:match('^%S+%s+(.+)$')
        return (nFirst == 1 and rest) or name
    end
    local books, crafters = {}, {}
    local function knownBy(prof, r)
        local out = {}
        for _, c in ipairs(chars) do
            local k = prof .. '|' .. c
            local b = books[k]
            if b == nil then
                b = false
                local book = FS.ask('Professions', 'book', prof, c)
                if type(book) == 'table' then
                    b = {spells = {}, items = {}}
                    for sp, e in pairs(book) do
                        if type(sp) == 'number' and type(e) == 'table' and e.learned then
                            b.spells[sp] = true
                            if e.item then b.items[tostring(FS.game.itemId(e.item) or e.item)] = true end
                        end
                    end
                end
                books[k] = b
            end
            if b and ((r.s and b.spells[r.s]) or (r.i and b.items[tostring(r.i)])) then out[c] = true end
        end
        return out
    end
    local function craftersOf(prof)
        if crafters[prof] then return crafters[prof] end
        local out = {}
        for _, c in ipairs(chars) do
            local s = FS.ask('Professions', 'skill', prof, c) or FS.ask('Characters', 'skill', prof, c)
            if s and s > 0 then out[c] = true end
        end
        crafters[prof] = out
        return out
    end
    -- CRATE-19a: the gold-first list of the character playing (Merchant's Favor's): what each recipe's product earns
    local earns = {}
    for _, x in ipairs(FS.ask("Merchant's Favor", 'recipes') or {}) do earns[tostring(x.item)] = x end
    local inOrder = {}
    for _, c in ipairs(B.CORNER_ORDER) do inOrder[c] = true end
    local out = {rows = {}, byCraft = {}, counts = {}, crafters = {}, nick = nick}
    for _, prof in ipairs(FS.ask('Recipe data', 'professions') or {}) do
        for _, r in ipairs(FS.ask('Recipe data', 'recipes', prof) or {}) do
            local o = r.fav and r.ri and (FS.ask("Merchant's Favor", 'offers', r.ri) or {})[1]
            if o then
                local craft = inOrder[prof] and prof or 'Other'
                local name = FS.ask('Item data', 'name', r.ri)
                if not name or name:find('^item %d') then name = r.rn or name or ('item ' .. tostring(r.ri)) end
                local pinfo = r.i and FS.ask('Item data', 'item', r.i) or nil
                local pname = r.i and FS.ask('Item data', 'name', r.i)
                if not pname or pname:find('^item %d') then pname = r.n end
                local row = {item = tostring(r.ri), favor = o.favor, npc = o.npc, vendor = o.name, standing = o.standing,
                             craft = craft, prof = prof, name = name, product = r.i and tostring(r.i), productName = pname,
                             group = B.groupOf(pinfo), knownBy = knownBy(prof, r), crafters = craftersOf(prof),
                             earn = earns[tostring(r.ri)], binds = pinfo and (pinfo.bind == 1 or pinfo.bound == true) or nil}
                out.rows[#out.rows + 1] = row
                local byGroup = out.byCraft[craft] or {}
                out.byCraft[craft] = byGroup
                byGroup[row.group] = byGroup[row.group] or {}
                table.insert(byGroup[row.group], row)
                out.counts[craft] = (out.counts[craft] or 0) + 1
                out.crafters[craft] = out.crafters[craft] or row.crafters
            end
        end
    end
    for _, groups in pairs(out.byCraft) do
        for _, list in pairs(groups) do
            table.sort(list, function(a, b)
                if a.favor ~= b.favor then return a.favor < b.favor end
                return tostring(a.name) < tostring(b.name)
            end)
        end
    end
    return out
end

-- The character playing against one: {words, tone}.
function B.cornerStatus(r)
    if r.knownBy[me().key or ''] then return 'Known', 'grey' end
    local amount, standing = FS.ask("Merchant's Favor", 'favor')
    if not amount then return 'Favor not read', 'grey' end
    if r.standing and standing and standing < r.standing then return 'Needs ' .. tostring(B.STANDING[r.standing] or r.standing), 'bad' end
    if amount >= r.favor then return 'Can buy', 'good' end
    return (r.favor - amount) .. ' short', 'soft'
end
local function cornerWho(r, nick)
    local known = {}
    for c in pairs(r.knownBy) do known[#known + 1] = nick(c) end
    table.sort(known)
    if #known > 0 then return 'Known: ' .. table.concat(known, ', '), 'grey' end
    local can = {}
    for c in pairs(r.crafters or {}) do can[#can + 1] = nick(c) end
    table.sort(can)
    if #can > 0 then return 'For ' .. table.concat(can, ', '), 'soft' end
    return 'No ' .. tostring(r.prof) .. ' here', 'grey'
end
-- CRATE-19a: what its product earns a day for the character playing, and how fast that pays its Favor back.
local function cornerGold(r)
    local e = r.earn
    if e and (e.day or 0) > 0 then
        return B.money(e.day) .. (e.payback and string.format(', %.0fd', e.payback) or ''), (e.payback and e.payback <= 30) and 'good' or 'soft'
    end
    if r.binds then return 'Binds: yours only', 'grey' end
    return '', 'grey'
end

-- The craft shown: his pick, else the first with items that the character playing has, else the first with items.
local function cornerCraft(d)
    if TC.craft and (d.counts[TC.craft] or 0) > 0 then return TC.craft end
    local mine = me().key
    for _, c in ipairs(B.CORNER_ORDER) do
        if (d.counts[c] or 0) > 0 and d.crafters[c] and d.crafters[c][mine] then return c end
    end
    for _, c in ipairs(B.CORNER_ORDER) do if (d.counts[c] or 0) > 0 then return c end end
    return TC.craft or B.CORNER_ORDER[1]
end

-- UI-38: Alt-click leads to its vendor (Find makes it his errand); a click says where it is sold.
function B.cornerClick(r)
    if ui.altDown and ui.altDown() then
        local n = r.npc and FS.ask('World', 'npc', r.npc)
        if not (n and n.map and n.x) then say(tostring(r.name) .. ': where ' .. tostring(r.vendor or 'its vendor') .. ' stands is not known yet.'); return end
        local place = {map = n.map, x = n.x, y = n.y, name = r.vendor or n.name, npc = r.npc}
        B.pin({name = r.vendor or n.name, place = place, yd = FS.ask('Travel', 'yards', place), min = FS.ask('Travel', 'minutes', place)},
            tostring(r.name))
        return
    end
    local tip = FS.ask("Merchant's Favor", 'tip', r.item)
    say(tostring(r.name) .. ': ' .. tostring(tip or (r.favor .. ' at ' .. tostring(r.vendor or 'its vendor'))) .. '. Alt-click leads there.')
end

function B.cornerLines(d, craft)
    local out = {}
    local groups = d.byCraft[craft] or {}
    for _, g in ipairs(B.CORNER_GROUPS) do
        local list = groups[g]
        if list and #list > 0 then
            out[#out + 1] = {cells = {name = g .. '  (' .. #list .. ')'}, tone = C.gold}
            for _, r in ipairs(list) do
                local status, stone = B.cornerStatus(r)
                local who, wtone = cornerWho(r, d.nick)
                local gold, gtone = cornerGold(r)
                local stand = r.standing and B.STANDING[r.standing] or ''
                local tip = {string.format("%d Merchant's Favor at %s", r.favor, tostring(r.vendor or 'its vendor'))}
                if r.standing then tip[#tip + 1] = 'Asks ' .. stand .. ' standing (guessed from its price, CRATE-20)' end
                if r.productName then tip[#tip + 1] = 'Makes ' .. tostring(r.productName) end
                tip[#tip + 1] = who
                if gold ~= '' then tip[#tip + 1] = 'Its product earns ' .. gold .. ' a day (CRATE-19a)'
                else tip[#tip + 1] = "Not on Merchant's Favor's gold-first list: it binds, its sales are not proven, it pays back too slowly, or it is known (CRATE-19a)" end
                tip[#tip + 1] = shortName(me().key) .. ': ' .. status
                tip[#tip + 1] = 'Alt-click leads to its vendor.'
                local known = r.knownBy[me().key or '']
                local tone = {good = C.good, bad = C.red, grey = C.grey, soft = C.soft}
                out[#out + 1] = {cells = {name = '  ' .. tostring(r.name), standing = stand, who = who, gold = gold, you = status,
                                          favor = tostring(r.favor)},
                                 tone = known and C.grey or C.white,
                                 tones = {standing = C.soft, who = tone[wtone], gold = tone[gtone], you = tone[stone],
                                          favor = stone == 'good' and C.good or C.gold},
                                 tip = {tostring(r.name), tip}, click = function() B.cornerClick(r) end, row = r,
                                 dress = r.product}                                       -- UI-28d: what it makes
            end
        end
    end
    return out
end

BUILD.corners = function(p)
    local P = {}
    W.corners = P
    P.left = makeLeft(p, #B.CORNER_ORDER, function(key) TC.craft = key; P.list.offset = 0; B.draw() end, function() end)
    P.head = text(p, 'normal', B.RIGHT_W - 8, B.RIGHT_X + 4, 0)
    P.sub = text(p, 'grey', B.RIGHT_W - 8, B.RIGHT_X + 4, 18)
    P.sub:SetText("What the Commerce Authority sells for Merchant's Favor, by craft (UI-47)")
    P.list = makeList(p, B.RIGHT_X, 36, B.RIGHT_W, 21, B.CORNER_COLS, function(d) P.list.offset = P.list.offset + d; B.draw() end)
    P.foot = text(p, 'grey', B.RIGHT_W - 8, B.RIGHT_X + 4, P.list.bottom + 4, nil, 2)
end

DRAW.corners = function()
    local P = W.corners
    local d = B.corners()
    local craft = cornerCraft(d)
    TC.shown = craft
    local items = {}
    for _, c in ipairs(B.CORNER_ORDER) do
        local n = d.counts[c] or 0
        items[#items + 1] = {key = c, label = c, sub = n > 0 and (n .. ' for Favor') or 'none read yet'}
    end
    drawLeft(P.left, items, craft)
    local amount, standing = FS.ask("Merchant's Favor", 'favor')
    local who = shortName(me().key)
    P.head:SetText(amount and string.format("%s: %d Merchant's Favor%s", who, amount,
        (standing and B.STANDING[standing]) and ('  ·  ' .. B.STANDING[standing]) or '') or (who .. ": Merchant's Favor not read yet"))
    tint(P.head, C.gold)
    local entries = B.cornerLines(d, craft)
    local more = fill(P.list, entries)
    if #d.rows == 0 then
        P.foot:SetText('Visit a Favor vendor at Three Corners to fill this list: its prices are read there (CRATE-22).')
    else
        P.foot:SetText((more > 0 and (more .. ' more below: scroll.  ') or '')
            .. 'Alt-click: lead the arrow to its vendor. Prices as each vendor showed them; standing guessed from the price tiers.')
    end
end

--------------------------------------------------------------------------------------------- the Make money page
-- Gold's plan: what gold pays for, the most minutes saved a copper first (needs by value, 11-28); his gold an hour; what
-- is kept and never spent (the reserve: the next spells and repairs). The crafts to sell, one line a crafting profession
-- (Crafts to sell's board: MONEY-29b, PROF-41..43). The flips: the banker's at the house (AH-58) and the vendor flips
-- (AH-61), a click on one leading to its vendor. The Make Money board (farming for the plans and for gold, MONEY-29) and
-- the run planner (FARM-31) are their own windows, one click away (no second copy of either here).
B.MONEY_COLS = {{key = 'what', title = 'What', x = 4, w = 330}, {key = 'cost', title = 'Gold', x = 338, w = 80, justify = 'RIGHT'},
                {key = 'saves', title = 'Saves', x = 422, w = 70, justify = 'RIGHT'}, {key = 'state', title = 'Now', x = 498, w = 238}}
B.CRAFT_LEVELS = {'Buy all', 'Make parts', 'Also gather'}   -- PROF-42's three amounts of work (Crafts to sell's S.LEVELS)

function B.moneyLines()
    local out = {}
    out[#out + 1] = {head = 'What gold pays for, the most minutes saved a copper first; the reserve is never spent'}
    local plan = FS.ask('Gold', 'plan') or {}
    for _, a in ipairs(plan) do
        out[#out + 1] = {what = tostring(a.words or a.id), cost = a.cost, saves = a.minutes, paid = a.paid,
                         state = a.paid and 'paid for' or tostring(a.waits or 'waits'), why = a.why, by = a.by}
    end
    if #plan == 0 then out[#out + 1] = {what = 'Nothing asks for gold now.', state = ''} end
    -- MONEY-29b: a line for each crafting profession: its best craft to sell, or that none clears its bar
    local board = FS.ask('Crafts to sell', 'board')
    if board then
        out[#out + 1] = {head = 'Crafts to sell: the best of each profession, at what your scans saw it sell for (PROF-41, 43)'}
        local profs = {}
        for prof in pairs(board.profs or {}) do profs[#profs + 1] = prof end
        table.sort(profs)
        if #profs == 0 then out[#out + 1] = {what = 'Worked out a moment after your professions are read.', state = ''} end
        for _, prof in ipairs(profs) do
            local r = board.profs[prof]
            if r then
                local lv = (r.levels and r.levels[r.best]) or {}
                local n = (lv.n or r.batch or 1) * (r.qty or 1)
                out[#out + 1] = {what = string.format('%s: %d %s (%s)', prof, n, tostring(r.name), shortName(r.char)),
                    cost = lv.gold, paid = not board.waits, craft = true,
                    state = board.waits or string.format('about %s profit today (%s)', B.money(r.today or 0),
                        tostring(B.CRAFT_LEVELS[r.best] or '')),
                    why = string.format('%s each at the house; %s profit a craft; a batch of %d crafts%s', B.money(r.price or 0),
                        B.money(lv.profit or 0), lv.n or r.batch or 1, r.learn and ' (to learn first)' or '')}
            else
                out[#out + 1] = {what = prof .. ': no craft to sell', state = 'none proven to sell at a profit (PROF-42, 43)'}
            end
        end
    end
    local flips = FS.ask('Flips', 'flips') or {}
    if #flips > 0 then
        out[#out + 1] = {head = 'Flips planned: bought under the usual price and sold again (AH-58)'}
        for _, f in ipairs(flips) do
            out[#out + 1] = {what = string.format('Flip %d %s', f.count or 0, nameOf(f.item)), cost = f.cost,
                             state = 'about ' .. B.money(f.profit or 0) .. ' profit', why = f.why, flip = true}
        end
    end
    -- AH-61: bought from a vendor under what the house pays, and sold there; a click leads to the vendor
    local vflips = FS.ask('Flips', 'vendorFlips') or {}
    if #vflips > 0 then
        out[#out + 1] = {head = 'Vendor flips: bought from a vendor under what the house pays, and sold there (AH-61)'}
        for _, f in ipairs(vflips) do
            out[#out + 1] = {what = string.format('Buy %d %s from %s', f.count or 0, nameOf(f.item), tostring(f.vendorName or 'a vendor')),
                             cost = f.cost, state = 'about ' .. B.money(f.profit or 0) .. ' profit', why = f.why, flip = true,
                             place = f.place, vendor = f.vendorName}
        end
    end
    return out
end

BUILD.money = function(p)
    local P = {}
    W.money = P
    P.rate = text(p, 'normal', B.PAGE_W - 12, 6, 0)
    P.kept = text(p, 'small', B.PAGE_W - 12, 6, 20)
    P.board = button(p, 200, 20, 'Open the Make Money board', 'small')
    P.board:SetPoint('TOPLEFT', p, 'TOPLEFT', 6, -40)
    P.board:SetScript('OnClick', function() B:announce('money') end)
    P.plan = button(p, 170, 20, 'Plan a gathering run', 'small')               -- the run planner (FARM-31, /fsrun)
    P.plan:SetPoint('TOPLEFT', p, 'TOPLEFT', 212, -40)
    P.plan:SetScript('OnClick', function() B:announce('plan') end)
    P.boardWhy = text(p, 'grey', B.PAGE_W - 400, 392, 44)
    P.boardWhy:SetText('Where to farm for your plans and for gold (MONEY-29)')
    P.list = makeList(p, 0, 66, B.PAGE_W, 20, B.MONEY_COLS, function(d) P.list.offset = P.list.offset + d; B.draw() end)
    P.foot = text(p, 'grey', B.PAGE_W - 12, 6, P.list.bottom + 4)
end

DRAW.money = function()
    local P = W.money
    local rate = FS.ask('Gold', 'rate')
    P.rate:SetText(rate and ('Your gold an hour: ' .. B.money(rate) .. ' (over your last 10 played hours; gold mailed between your characters never counts)')
        or 'Your gold an hour: not measured yet (an hour of play first)')
    tint(P.rate, C.gold)
    local reserve, training, repairs = FS.ask('Gold', 'reserve')
    P.kept:SetText(string.format('Kept, never spent: %s (your next spells %s, repairs %s)  ·  free to spend: %s',
        B.money(reserve or 0), B.money(training or 0), B.money(repairs or 0), B.money(FS.ask('Gold', 'spendable') or 0)))
    tint(P.kept, C.soft)
    local entries = {}
    for _, l in ipairs(B.moneyLines()) do
        if l.head then
            entries[#entries + 1] = {cells = {what = l.head}, tone = C.gold}
        else
            local tip, parts = {}, {l.why, l.by and ('Asked by ' .. tostring(l.by)) or false, l.state,
                                    l.place and 'A click leads to the vendor (Stop ends it).' or false}
            for i = 1, 4 do if parts[i] and parts[i] ~= '' then tip[#tip + 1] = tostring(parts[i]) end end
            entries[#entries + 1] = {cells = {what = l.what, cost = l.cost and B.money(l.cost) or '',
                                              saves = l.saves and (B.short(l.saves) .. ' min') or '', state = l.state},
                                     tone = (l.paid or l.flip) and C.white or C.grey,
                                     tones = {state = (l.paid and not l.craft) and C.good or C.soft},
                                     tip = {l.what, tip},
                                     click = l.place and function()
                                         B.pin({name = l.vendor or l.place.name, place = l.place, yd = FS.ask('Travel', 'yards', l.place),
                                                min = FS.ask('Travel', 'minutes', l.place)}, l.what)
                                     end or nil}
        end
    end
    local more = fill(P.list, entries)
    P.foot:SetText(more > 0 and (more .. ' more below: scroll.') or '')
end

------------------------------------------------------------------------------------------------ the Dungeons page
-- QUEST-10b (ArthasForever2's Dungeons tab): on the left each dungeon of his side that starts no more than 10 levels over
-- him, by its level range, with how far along it is; on the right the one picked: its range and the level it is best
-- at, its entrance, the runs made (QUEST-10f), each of its quests he can take with where it stands, then its bosses in
-- the order of the run (QUEST-10e). Entrance leads there (UI-44a), as a pin.
local DG = {pick = nil}
local KIND_WORD = {log = 'in your log', pick = 'to pick up', step = 'a step first', level = 'later', done = 'done',
                   closed = 'closed', inside = 'inside', item = 'from an item', unknown = 'the journal'}
local KIND_TONE = {log = 'good', pick = 'gold', step = 'gold', level = 'grey', done = 'grey', closed = 'bad', inside = 'soft',
                   item = 'soft', unknown = 'soft'}
local KIND_ORDER2 = {log = 1, pick = 2, step = 3, level = 4, inside = 5, item = 6, unknown = 7, closed = 8, done = 9}

function B.dungeonLines(e)
    local out = {}
    local function head(t, a, b) out[#out + 1] = {kind = 'head', text = t, a = a or '', b = b or ''} end
    local function row(t, a, b, tone) out[#out + 1] = {kind = 'row', text = t, a = a or '', b = b or '', tone = tone} end
    if not e then
        row('No dungeon of your side starts within 10 levels of you.', '', '', 'soft')
        return out
    end
    head(string.format('%s  ·  levels %s-%s  ·  best at %s', e.name, tostring(e.lo or '?'), tostring(e.hi or '?'), tostring(e.best or '?')))
    local ent = FS.ask('Dungeons', 'entrance', e.name)
    row('Entrance: ' .. (ent and whereText(ent) or 'not known yet') .. ((ent and ent.how and ent.how ~= '') and (' (' .. ent.how .. ')') or ''),
        '', '', 'soft')
    row((e.runs or 0) > 0 and ('Run ' .. e.runs .. (e.runs == 1 and ' time' or ' times')) or 'Never run: every dungeon at least once',
        '', '', (e.runs or 0) > 0 and 'soft' or 'gold')
    local list = {}
    for _, s in ipairs(e.states or {}) do list[#list + 1] = s end
    table.sort(list, function(a, b)
        if KIND_ORDER2[a.kind] ~= KIND_ORDER2[b.kind] then return (KIND_ORDER2[a.kind] or 99) < (KIND_ORDER2[b.kind] or 99) end
        if (a.level or 0) ~= (b.level or 0) then return (a.level or 0) < (b.level or 0) end
        return tostring(a.title) < tostring(b.title)
    end)
    head('Quests (' .. #list .. ')', 'level', 'where it stands')
    for _, s in ipairs(list) do
        row(tostring(s.title) .. ': ' .. tostring(s.text or ''), s.level and ('level ' .. s.level) or '', KIND_WORD[s.kind] or tostring(s.kind),
            KIND_TONE[s.kind])
    end
    local order = FS.ask('Dungeons', 'runOrder', e.name) or {}
    if #order > 0 then
        head('Bosses, in the order of the run (QUEST-10e)')
        for _, b in ipairs(order) do row(b.n .. '. ' .. tostring(b.name) .. (b.rare and ' (rare)' or ''), '', '', nil) end
    end
    return out
end

function B.goDungeon(e)
    local ent = e and FS.ask('Dungeons', 'entrance', e.name)
    if not ent then say(tostring(e and e.name or 'This dungeon') .. ': its entrance is not known yet.'); return end
    B.pin({name = e.name .. ' entrance', place = {map = ent.map, x = ent.x, y = ent.y, name = e.name .. ' entrance'},
           yd = FS.ask('Travel', 'yards', ent), min = FS.ask('Travel', 'minutes', ent)}, e.name)
end

BUILD.dungeons = function(p)
    local P = {}
    W.dungeons = P
    P.left = makeLeft(p, 14, function(key) DG.pick = key; P.list.offset = 0; B.draw() end,
        function(d) P.left.offset = P.left.offset + math.floor(d / 3); B.draw() end)
    P.go = button(p, 90, 18, 'Entrance', 'small')
    P.go:SetPoint('TOPLEFT', p, 'TOPLEFT', B.PAGE_W - 92, 0)
    P.go:SetScript('OnClick', function() B.goDungeon(DG.entry) end)
    P.sub = text(p, 'grey', B.RIGHT_W - 104, B.RIGHT_X + 4, 2)
    P.sub:SetText('Your dungeons: their quests and where each stands (QUEST-10b)')
    P.list = makeList(p, B.RIGHT_X, 22, B.RIGHT_W, 23, B.LINE_COLS, function(d) P.list.offset = P.list.offset + d; B.draw() end)
end

DRAW.dungeons = function()
    local P = W.dungeons
    local board = FS.ask('Dungeons', 'board') or {}
    local cur
    for _, e in ipairs(board) do if e.name == DG.pick then cur = e end end
    cur = cur or board[1]
    DG.pick, DG.entry = cur and cur.name or nil, cur
    local items = {}
    for _, e in ipairs(board) do
        items[#items + 1] = {key = e.name, label = e.name, sub = string.format('%s-%s · %s', tostring(e.lo or '?'), tostring(e.hi or '?'),
            tostring(e.status or ''))}
    end
    drawLeft(P.left, items, DG.pick)
    if cur then P.go:Show() else P.go:Hide() end
    fill(P.list, lineEntries(B.dungeonLines(cur)))
end

------------------------------------------------------------------------------------------------------ the window
-- Where it sits, by its top left corner when the game says (the House page's shorter window grows and shrinks below it)
local function pointOf(f)
    local l, t = f.GetLeft and f:GetLeft(), f.GetTop and f:GetTop()
    if l and t then return {'TOPLEFT', 'BOTTOMLEFT', l, t} end
    local point, _, rel, x, y = f:GetPoint()
    if point then return {point, rel or point, x or 0, y or 0} end
end
-- UI-15a (12-05, "can you please keep this auction house tab where i put it please i keep moving it and it goes right back on the right of the auction house window. and make it smaller vertically please."): a move at the house is kept as the house's
-- place (beside the house's window only until he moves it there); away, his own place as before
local function remember()
    local p = pointOf(W.frame)
    if not p then return end
    if byHouse then B:saved().housePoint = p else B:saved().point = p end
end
local function place()
    local f = W.frame
    f:ClearAllPoints()
    local s = B:saved()
    local hp = byHouse and s and s.housePoint
    if hp then f:SetPoint(hp[1], ui.root(), hp[2], hp[3], hp[4]); return end                 -- UI-15a
    local hf = byHouse and ui.houseFrame and ui.houseFrame() or nil
    if hf then f:SetPoint('TOPLEFT', hf, 'TOPRIGHT', 8, 0); return end
    local p = s and s.point
    if p then f:SetPoint(p[1], ui.root(), p[2], p[3], p[4]) else f:SetPoint('CENTER', ui.root(), 'CENTER', 0, 40) end
end

local function build()
    local f = ui.window(ui.frame('ForeverSquireBigWindow'))
    W.frame = f
    f:SetSize(B.WIDTH, B.HEIGHT)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:SetClampedToScreen(true)
    local bg = ui.texture(f)
    bg:SetAllPoints()
    bg:SetColorTexture(0.04, 0.05, 0.07, 0.97)
    -- the bar drags it and holds the title, the tabs and Close
    local bar = ui.button(f)
    bar:SetSize(B.WIDTH, B.BAR)
    bar:SetPoint('TOPLEFT', f, 'TOPLEFT', 0, 0)
    bar:RegisterForDrag('LeftButton')
    bar:SetScript('OnDragStart', function() moving = true; f:StartMoving() end)
    bar:SetScript('OnDragStop', function()
        if moving then moving = false; f:StopMovingOrSizing(); remember() end
    end)
    local edge = ui.texture(bar, 'ARTWORK')
    edge:SetPoint('BOTTOMLEFT', bar, 'BOTTOMLEFT', 0, 0)
    edge:SetSize(B.WIDTH, 1)
    edge:SetColorTexture(1, 0.82, 0.2, 0.35)
    W.bar = bar
    W.title = ui.text(bar, 'title', 124, 1)
    W.title:SetPoint('LEFT', bar, 'LEFT', 10, 0)
    W.title:SetText('ForeverSquire')
    tint(W.title, C.accent)
    local x = 138
    for _, t in ipairs(B.TABS) do
        local b = button(bar, B.TAB_W, 20, t.title)
        local tx = b.text                                  -- its whole words' width (the game's unbounded one when it has it)
        local full = (tx.GetUnboundedStringWidth and tx:GetUnboundedStringWidth()) or (tx.GetStringWidth and tx:GetStringWidth()) or 0
        local w = math.max(B.TAB_W, math.ceil(full + 14))
        b:SetWidth(w)
        ui.fit(b.text, w - 6, 1)
        if b.text.SetJustifyH then b.text:SetJustifyH('CENTER') end
        b:SetPoint('LEFT', bar, 'LEFT', x, 0)
        b.key = t.key
        b:SetScript('OnClick', function(self) B.select(self.key) end)
        W.tabs[t.key] = b
        x = x + w + B.TAB_GAP
    end
    W.close = button(bar, 48, 20, 'Close')
    W.close:SetPoint('RIGHT', bar, 'RIGHT', -8, 0)
    W.close:SetScript('OnClick', function() B.hide() end)
    f:SetScript('OnHide', function() byHouse = false end)     -- Escape too (UISpecialFrames)
    for _, t in ipairs(B.TABS) do BUILD[t.key](page(t.key)) end
    local s = B:saved()
    current = (s and W.pages[s.tab or '']) and s.tab or 'house'
    f:Hide()
    place()
end

function B.select(key)
    if not W.frame then return end
    if not W.pages[key] then key = 'house' end
    current = key
    local h = key == 'house' and B.HOUSE_HEIGHT or B.HEIGHT                                -- UI-15b
    if W.frame:GetHeight() ~= h then W.frame:SetHeight(h) end
    for k, p in pairs(W.pages) do if k == key then p:Show() else p:Hide() end end
    for k, b in pairs(W.tabs) do lit(b, k == key) end
    local s = B:saved()
    if s then s.tab = key end
    B.draw()
end

-- house: opened by the auction house (UI-15), beside its window, and closed with it.
function B.show(key, house)
    if not W.frame then return end
    if house ~= nil then byHouse = house and true or false end
    place()
    W.frame:Show()
    B.select(key or current)
end
function B.hide()
    if W.frame then W.frame:Hide() end
    byHouse = false
end
function B.toggle(key)
    if not W.frame then return end
    if W.frame:IsShown() and (not key or key == current) then B.hide() else B.show(key, false) end
end
function B.shown() return W.frame ~= nil and W.frame:IsShown() and true or false end
function B.current() return current end

B.WORDS = {house = 'house', auction = 'house', ah = 'house', professions = 'professions', crafts = 'professions',
           routes = 'professions', vendors = 'vendors', trainers = 'vendors', places = 'vendors', money = 'money',
           gold = 'money', dungeons = 'dungeons', corners = 'corners', favor = 'corners', three = 'corners',
           browse = 'browse', items = 'browse', search = 'browse', shop = 'browse'}

------------------------------------------------------------------------------------------------------- listening
B:listen('Core.ready', build)
B:listen('Companion.window', function() B.toggle() end)
B:listen('Debug.window', function(word) B.toggle(B.WORDS[tostring(word or ''):lower()]) end)
-- UI-15: the auction house opens it, on the House page; never at a neutral house (AH-63, Auction's houseOpen)
B:listen('AUCTION_HOUSE_SHOW', function()
    if not W.frame or not atHouse() then return end
    if W.frame:IsShown() then B.select('house') else B.show('house', true) end
end)
B:listen('AUCTION_HOUSE_CLOSED', function()
    if not W.frame then return end
    if byHouse and W.frame:IsShown() then B.hide() else soon('house') end
end)
-- CITY-08g: leaving the town ends the house's visit, and with it the rows kept greyed
B:listen('Travel.changed', function(inTown)
    if inTown == false then H.seen, H.at = {}, {} end
    soon('house')
    soon('vendors')
end)
B:listen('Director.list', function() if atHouse() then soon('house') end end)
for _, e in ipairs({'House checks.started', 'House checks.checked', 'House checks.stopped', 'House checks.searching',
                    'House checks.unanswered', 'Auction.scanStarted', 'Auction.scanned', 'Auction.scanStopped', 'Selling.posted',
                    'Buying.bought', 'Buying.spendChanged', 'Bought.changed', 'Relisting.cancelled', 'Characters.bags',
                    'Characters.bank', 'Bags.wants'}) do
    B:listen(e, function() soon('house') end)
end
for _, e in ipairs({'Craft routes.built', 'Crafting.changed', 'Characters.skills', 'Professions.read'}) do
    B:listen(e, function() soon('professions') end)
end
for _, e in ipairs({'Gold.plan', 'Crafts to sell.board', 'Flips.vendorFlips'}) do
    B:listen(e, function() soon('money') end)
end
for _, e in ipairs({"Merchant's Favor.costs", "Merchant's Favor.changed", 'Item data.loaded', 'Professions.read',
                    'Characters.skills'}) do
    B:listen(e, function() soon('corners') end)
end
for _, e in ipairs({'Quests.logChanged', 'Quests.doneChanged', 'Characters.levelUp', 'Dungeons.entered', 'Dungeons.left'}) do
    B:listen(e, function() soon('dungeons') end)
end
-- UI-28c: Browse reads its items again when a vendor is read or the feed's index is ready; Find's last line opens it
B:listen('World.vendor', function() B.browseItems.stale = true; soon('browse') end)
B:listen('Prices.indexed', function() if B.browseItems.partial then B.browseItems.stale = true; soon('browse') end end)
B:listen('Characters.levelUp', function() soon('browse') end)
B:listen('Find.browse', function(words) B.openBrowse(words) end)

B:answer('debug', function()
    return {built = W.frame ~= nil, shown = B.shown(), page = current, byHouse = byHouse, seen = H.count}
end)
