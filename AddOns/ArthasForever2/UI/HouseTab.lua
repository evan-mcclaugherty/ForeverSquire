-- HouseTab: the big window's House page (the player, 11-16: "i really liked having a separate tab for the
-- auction house where i could see what is being sold or bought in a list with the current item being
-- sold or bought at the top"). Only the house's work: posts, buys and flips, one line an item, the one
-- the next press does lit at the top of what is left. At the house the window opens on it and its
-- button presses only these rows; vendor, mail and craft rows wait for the companion when the house
-- closes. Away from the house it lists what the next visit does, both posts and buys (he said yes,
-- 11-16), each checked at the house first (CITY-20).
-- A click on a row skips it for this visit: it greys in place with its undo (rows never vanish on a
-- click); a click on a skipped row brings it back. A stuck listing to cancel and relist (AH-26) comes
-- after the posts and buys; a click leaves it to run.
local _, NS = ...
local G, U = NS.Game, NS.U
local HT = {}
NS.HouseTab = HT

HT.ROWS = 18
HT.LINE_H = 20
local W = {lines = {}}
HT.widgets = W
local S = {order = {}, ghost = {}, offset = 0, rows = {}}
HT.state = S

local HOUSE_KINDS = {['house-sell'] = true, ['house-buy'] = true}
local function kindOf(row) return row.kind == 'house-sell' and 'sell' or 'buy' end

-- The house rows, one an item: the errands' rows where they have them (the house stop in a town), split
-- by item (the errands make one "Post 11 at the house" row of all the posts); else the plan's steps
-- for the next visit.
function HT.collect()
    local byId, order = {}, {}
    local function add(kind, st, base)
        local id = kind .. '|' .. tostring(st.item)
        local r = byId[id]
        if not r then
            r = {id = id, kind = kind, item = tostring(st.item), steps = {}, grey = base and base.grey or nil,
                placeName = base and base.placeName, place = base and base.place, stop = base and base.stop,
                why = st.why or (base and base.why), rule = st.rule or (base and base.rule)}
            r.title = (kind == 'house-sell' and 'Post ' or 'Buy ') .. tostring(st.name or U.itemName(st.item))
            byId[id] = r
            order[#order + 1] = r
        end
        r.steps[#r.steps + 1] = st
    end
    local e = NS.errands
    local any = false
    for _, row in ipairs(e and e.rows or {}) do
        if HOUSE_KINDS[row.kind] then
            any = true
            for _, st in ipairs(row.steps or {}) do add(row.kind, st, row) end
        end
    end
    if not any and not (NS.House and NS.House.open) and NS.Errands and NS.Errands.steps and NS.plan and NS.planView then
        local ok, steps = pcall(NS.Errands.steps, NS.plan, NS.planView, G.charKey())
        for _, st in ipairs(ok and steps or {}) do
            if HOUSE_KINDS[st.kind] then add(st.kind, st, nil) end
        end
    end
    -- AH-26: a stuck listing to cancel and relist, after the posts and buys (only once nothing else waits
    -- to sell); one he left to run stays, greyed
    local H = NS.House
    if H and H.open and H.cancelRows then
        local ok, list = pcall(H.cancelRows, true)
        for _, r in ipairs(ok and list or {}) do order[#order + 1] = r end
    end
    return order
end

-- What the page shows, in a steady order: rows keep their place; done rows go; a row he skipped stays,
-- greyed, while its pass lasts.
function HT.rows()
    local live = HT.collect()
    local byId = {}
    for _, r in ipairs(live) do byId[r.id] = r end
    local H = NS.House
    for id, g in pairs(S.ghost) do
        if not (H and H.isPassed and H.isPassed(kindOf(g), g.item)) then S.ghost[id] = nil end
    end
    local keep, seen = {}, {}
    for _, id in ipairs(S.order) do
        if (byId[id] or S.ghost[id]) and not seen[id] then keep[#keep + 1] = id; seen[id] = true end
    end
    for _, r in ipairs(live) do
        if not seen[r.id] then keep[#keep + 1] = r.id; seen[r.id] = true end
    end
    S.order = keep
    local out = {}
    for _, id in ipairs(keep) do
        local r = byId[id]
        local d
        if r then
            local ok, x = pcall(H and H.describe or error, r)
            d = ok and x or {state = 'grey', note = 'could not be read', n = 0}
            if S.ghost[id] then d.state, d.note = 'grey', 'skipped by you: click to bring it back' end
        else
            r = S.ghost[id]
            d = {state = 'grey', n = r.n or 0, verb = r.kind == 'house-sell' and 'Post' or 'Buy', note = 'skipped by you: click to bring it back'}
        end
        out[#out + 1] = {row = r, d = d}
    end
    -- AH-28a: what the house is still checking, under the posts and buys, the one searched now first
    -- (11-17: "it still looking for other items. can you put those in?"); an item with its own row shows
    -- its check there
    if H and H.open and H.checking then
        local have = {}
        for _, x in ipairs(out) do have[tostring(x.row.item)] = true end
        local ok, list = pcall(H.checking)
        for _, c in ipairs(ok and list or {}) do
            if not have[c.key] then
                out[#out + 1] = {row = {id = 'check|' .. c.key, kind = 'house-check', item = c.key, title = c.name, why = c.why},
                    d = {state = 'check', verb = c.now and 'Searching' or 'Check', n = 0, note = c.why or ''}}
            end
        end
    end
    S.rows = out
    return out
end

-- The row the next press does: the first one left that is not greyed (ready, or still checking).
function HT.current()
    for _, x in ipairs(S.rows) do
        if (x.d.state == 'ready' or x.d.state == 'busy') and not S.ghost[x.row.id] then return x.row end
    end
    return nil
end

-- A click: skip a row for this visit, or bring a skipped one back.
function HT.click(i)
    local x = S.rows[S.offset + i]
    if not x then return end
    local H = NS.House
    local r = x.row
    local say = NS.Companion and NS.Companion.say or G.say
    if r.kind == 'house-cancel' and H and H.leave then
        -- AH-26: a click leaves the listing to run this visit, greyed in place; a second click brings it back
        if H.isLeft(r.auction) then
            H.unleave(r.auction)
            say(tostring(r.title) .. ': back on the list')
        else
            H.leave(r.auction)
            say(tostring(r.title) .. ': left to run this visit (click it again to bring it back)')
        end
    elseif S.ghost[r.id] then
        S.ghost[r.id] = nil
        if H and H.unpass then H.unpass(kindOf(r), r.item) end
        say(tostring(r.title) .. ': back on the list')
    elseif x.d.state == 'check' then
        say(tostring(r.title) .. ': its price is being checked (' .. tostring(x.d.note) .. ')')
    elseif x.d.state == 'grey' then
        say(tostring(r.title) .. ': ' .. tostring(x.d.note or 'nothing to do now'))
    elseif x.d.state == 'next' then
        say(tostring(r.title) .. ': done at the auction house, after its price is checked there')
    else
        S.ghost[r.id] = {id = r.id, kind = r.kind, item = r.item, title = r.title, n = x.d.n}
        if H and H.pass then H.pass(kindOf(r), r.item, H.SKIPPED or 'skipped by you') end   -- his own: no BANK-08 trip
        say(tostring(r.title) .. ': skipped this visit (click it again to bring it back)')
    end
    HT.refresh()
    if NS.Window and NS.Window.drawHouse then pcall(NS.Window.drawHouse, true) end
end

---------------------------------------------------------------------------------------------------
-- Drawing.

function HT.build(parent)
    local L = NS.Look
    W.parent = parent
    W.head = L.words(parent, 13, L.GOLD)
    W.head:SetPoint('TOPLEFT', 6, -4)
    W.head:SetPoint('RIGHT', parent, 'RIGHT', -6, 0)
    local cols = {{'verb', 'Action', 6, 60}, {'name', 'Item', 70, 250}, {'n', 'Qty', 324, 46, 'RIGHT'},
        {'unit', 'Each', 374, 80, 'RIGHT'}, {'total', 'Total', 458, 80, 'RIGHT'}, {'note', 'Why', 556, 280}}
    HT.COLS = cols
    for _, c in ipairs(cols) do
        local fs = L.words(parent, 11, L.ACCENT, c[5])
        fs:SetPoint('TOPLEFT', c[3], -26)
        fs:SetWidth(c[4])
        fs:SetText(c[2])
    end
    for i = 1, HT.ROWS do
        local b = CreateFrame('Button', nil, parent)
        b:SetHeight(HT.LINE_H)
        b:SetPoint('TOPLEFT', 0, -44 - (i - 1) * HT.LINE_H)
        b:SetPoint('RIGHT', parent, 'RIGHT', 0, 0)
        b:RegisterForClicks('LeftButtonUp')
        local bg = L.fill(b, L.ACCENT, 'BACKGROUND')
        bg:Hide()
        local line = {button = b, bg = bg, cells = {}}
        for _, c in ipairs(cols) do
            local fs = L.words(b, 12, L.WHITE, c[5])
            fs:SetPoint('LEFT', c[3], 0)
            fs:SetWidth(c[4])
            line.cells[c[1]] = fs
        end
        local idx = i
        b:SetScript('OnClick', function() HT.click(idx) end)
        b:SetScript('OnEnter', function(self)
            local x = S.rows[S.offset + idx]
            if x and NS.Tip and NS.Tip.showRow then pcall(NS.Tip.showRow, self, x.row) end
        end)
        b:SetScript('OnLeave', function() if NS.Tip and NS.Tip.hide then NS.Tip.hide() end end)
        W.lines[i] = line
    end
    if parent.EnableMouseWheel then parent:EnableMouseWheel(true) end
    parent:SetScript('OnMouseWheel', function(_, d) HT.scroll(-(d or 0)) end)
    W.foot = L.words(parent, 11, L.SOFT)
    W.foot:SetPoint('TOPLEFT', 6, -48 - HT.ROWS * HT.LINE_H)
    W.foot:SetPoint('RIGHT', parent, 'RIGHT', -6, 0)
    HT.refresh()
end

function HT.scroll(d)
    S.offset = math.max(0, math.min(S.offset + (d or 0), math.max(0, #S.rows - HT.ROWS)))
    HT.draw()
end

local function money(c) return c and U.money(c) or '' end

function HT.headText()
    local H = NS.House
    if H and H.open then
        if H.neutral then return "A neutral house: nothing is done here" end
        local st = H.status and H.status() or {}
        if st.text then return st.text end
        return 'At the auction house'
    end
    return 'Your next visit to the auction house (each price is checked there first)'
end

function HT.draw()
    if not W.parent then return end
    local L = NS.Look
    W.head:SetText(HT.headText())
    local cur = HT.current()
    for i, line in ipairs(W.lines) do
        local x = S.rows[S.offset + i]
        if not x then
            line.button:Hide()
        else
            line.button:Show()
            local d, r = x.d, x.row
            local name = r.title and r.title:gsub('^Post ', ''):gsub('^Buy ', ''):gsub('^Cancel ', '') or ''
            local flip = r.rule and tostring(r.rule):find('^AH%-5[89]') ~= nil
            line.cells.verb:SetText(flip and 'Flip' or (d.verb or ''))
            line.cells.name:SetText(name)
            line.cells.n:SetText(d.n and d.n > 0 and tostring(d.n) or '')
            line.cells.unit:SetText(money(d.unit))
            line.cells.total:SetText(money(d.total))
            line.cells.note:SetText(d.note or tostring(r.why or ''))
            local lit = cur ~= nil and r.id == cur.id
            if lit then line.bg:Show() else line.bg:Hide() end
            local c = lit and L.INK or ((d.state == 'grey') and L.GREY or ((d.state == 'next' or d.state == 'check') and L.SOFT or L.WHITE))
            for _, fs in pairs(line.cells) do L.tint(fs, c) end
        end
    end
    local n, work = #S.rows, 0
    for _, x in ipairs(S.rows) do if x.d.state ~= 'check' then work = work + 1 end end
    if n > 0 and work == 0 then
        W.foot:SetText('Checking prices first: what is worth posting or buying shows here as each answer comes.')
    elseif n == 0 then
        local open = NS.House and NS.House.open
        -- AH-37: never "close" while the full scan runs or is about to (closing the house stops it)
        local scan = open and NS.Window and NS.Window.scanNow and NS.Window.scanNow()
        W.foot:SetText((scan and 'Nothing left to post or buy. Stay while the house is scanned: closing it stops the scan.')
            or (open and 'Nothing to post or buy here: close the house to go on with your list')
            or 'Nothing waits for the house')
    else
        local more = n - S.offset - HT.ROWS
        W.foot:SetText((more > 0 and (more .. ' more below: scroll.  ') or '') ..
            'A click skips a row for this visit; a click on a skipped row brings it back.')
    end
end

function HT.refresh()
    if not W.parent then return end
    HT.rows()
    S.offset = math.min(S.offset, math.max(0, #S.rows - HT.ROWS))
    HT.draw()
end

-- Twice a second while shown at the house: its answers change the words without a new plan (away, the
-- plan's changes redraw it).
function HT.tick()
    if NS.House and NS.House.open then HT.refresh() end
end

NS.WindowTabs = NS.WindowTabs or {}
table.insert(NS.WindowTabs, {key = 'house', title = 'House', order = 0, build = HT.build, refresh = HT.refresh, tick = HT.tick})
