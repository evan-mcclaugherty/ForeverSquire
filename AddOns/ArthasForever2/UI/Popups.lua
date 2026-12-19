-- Popups: the vendor sale and the mail shown first (SELL-09, SELL-10, MAIL-20). Only for looking and
-- checking: a click takes an item out for this visit, greyed in place (a row never moves or vanishes),
-- and a second click puts it back; the next press, or the popup's own button, does the rest. NS.Act.press
-- calls NS.Popups.show on the visit's first vendor-sell or mail-send press.
-- SELL-09a (11-18: "can you actually make the 'sell to vendor item way coolor?"): the sale in sections (his holding
-- bin, Check these, Gear, Crafting materials, Other, Junk last), each line with its icon, its name in its quality's
-- colour and a box: ticked, it is in his holding bin (BAG-33, Game/Hold.lua).
local _, NS = ...
local G, U = NS.Game, NS.U
local P = {}
NS.Popups = P

P.ROWS = 16
P.WIDTH, P.ROW_H = 400, 18
P.CHECK_VALUE = 5000         -- SELL-09a: a sale of 50s or more is worth a second look (ours, adjustable)
-- SELL-09a: the sale's sections, top to bottom.
P.SECTIONS = {
    {key = 'bin', title = 'Your holding bin'},
    {key = 'check', title = 'Check these'},
    {key = 'gear', title = 'Gear'},
    {key = 'craft', title = 'Crafting materials'},
    {key = 'other', title = 'Other'},
    {key = 'junk', title = 'Junk'},
}
-- Item classes: weapon 2, armor 4 (gear); trade goods 7, reagent 5, recipe 9 (crafting).
P.GEAR_CLASS = {[2] = true, [4] = true}
P.CRAFT_CLASS = {[5] = true, [7] = true, [9] = true}
P.VISIT = {sell = 'sell', mail = 'mail'}     -- the visit's click lists (NS.Visit.skip)

local INK, GOLD, SOFT, GREY = {1, 1, 1}, {1, 0.82, 0}, {0.80, 0.83, 0.88}, {0.45, 0.45, 0.45}

-- The open list: kind, the row it came from, the entries and the lines drawn from them.
local S = {kind = nil, row = nil, entries = {}, lines = {}, offset = 0}
P.state = S

local function short(char) return NS.Planner.short(char) end

-- A gold-only line of a letter (MAIL-20: the gold): an entry with no item.
local function goldOf(e) return (not e.item) and (e.money or e.gold or e.value) or nil end

local function isOut(e)
    if not e.item then return false end
    if NS.Visit and NS.Visit.isSkipped then return NS.Visit.isSkipped(P.VISIT[S.kind], e.item) and true or false end
    return e.out and true or false
end
P.isOut = isOut

-- The entries in order. Sale: most worth first (SELL-09). Mail: letter by letter, each letter's gold
-- then its stacks, most worth first (MAIL-20).
local function order(kind, list)
    local out = {}
    for i, e in ipairs(list or {}) do
        local c = {}
        for k, v in pairs(e) do c[k] = v end
        c.seq = i
        out[#out + 1] = c
    end
    table.sort(out, function(a, b)
        if kind == 'mail' and tostring(a.to) ~= tostring(b.to) then return tostring(a.to) < tostring(b.to) end
        if kind == 'mail' and (goldOf(a) ~= nil) ~= (goldOf(b) ~= nil) then return goldOf(a) ~= nil end
        if (a.value or 0) ~= (b.value or 0) then return (a.value or 0) > (b.value or 0) end
        return a.seq < b.seq
    end)
    return out
end

-- An item's read info: the fact, else the client's (quality, class).
local function infoOf(item)
    local id = U.itemId(item)
    local info = id and NS.store and NS.store:get('iteminfo', tostring(id))
    if info then return info end
    if not id then return nil end
    local name, _, q = G.call('C_Item.GetItemInfo', id)
    local _, _, _, _, _, cls, sub = G.call('C_Item.GetItemInfoInstant', id)
    if not (name or cls) then return nil end
    return {name = name, quality = q, class = cls, sub = sub}
end
P.infoOf = infoOf

-- SELL-09a: the section a sale's line goes in. What he bought himself is in his bin (BAG-33), never on the sale.
function P.sectionOf(e)
    local info = infoOf(e.item) or {}
    if (info.quality or 1) == 0 then return 'junk' end
    if (e.value or 0) >= P.CHECK_VALUE then return 'check' end
    if P.GEAR_CLASS[info.class or -1] then return 'gear' end
    if P.CRAFT_CLASS[info.class or -1] then return 'craft' end
    return 'other'
end

-- SELL-09b (11-20: "stuff like mining pick, crafting tools, etc.... they don't need to show up on the sell list as kept
-- because those are just kept forever right? that list is more for like temporary holds"): what the rules keep for good
-- anyway (a profession tool, the field kit, Flint and Tinder, totems, camp items, the rogue kit, keys, class reagents,
-- a scroll for the mage: Rules/Bag.lua's neverSell) is not listed in the bin; it stays kept all the same.
function P.keptForever(ctx, item)
    local L, B = NS.Lib, NS.Bag
    local n = U.itemId(item)
    if L and n and (L.TOOLS[n] or n == L.FLINT) then return true end
    return B ~= nil and B.neverSell ~= nil and ctx ~= nil and B.neverSell(ctx, item) or false
end

-- BAG-33: what is held in his bin in the bags, one line an item (it is never on the sale).
function P.binEntries(sale)
    local Hd = NS.Hold
    if not (Hd and NS.store and NS.Planner and NS.Planner.holdings) then return {} end
    local onSale = {}
    for _, e in ipairs(sale) do if e.item then onSale[e.item] = true end end
    local by, order = {}, {}
    local view, me = NS.store:view(), G.charKey()
    local ctx = NS.Rules and NS.Rules.context(view, me, me, {id = 'SELL-09b'},
        {holdingsOf = function(c) return NS.Planner.holdings(view, c) end})
    for _, h in ipairs(NS.Planner.holdings(view, me)) do
        if h.place == 'bags' and Hd.isHeld(h.item) and not onSale[h.item] and not P.keptForever(ctx, h.item) then
            local e = by[h.item]
            if not e then
                local info = infoOf(h.item) or {}
                e = {item = h.item, name = info.name, count = 0, value = 0, bin = true, sell = info.sell or 0}
                by[h.item] = e
                order[#order + 1] = e
            end
            e.count = e.count + (h.count or 1)
            e.value = e.sell * e.count
        end
    end
    table.sort(order, function(a, b)
        if a.value ~= b.value then return a.value > b.value end
        return tostring(a.item) < tostring(b.item)
    end)
    return order
end

-- The lines: a letter header for each receiver (mail), then its entries.
local function linesOf(kind, entries)
    local lines = {}
    if kind == 'mail' then
        local byTo, toOrder = {}, {}
        for _, e in ipairs(entries) do
            local to = tostring(e.to)
            if not byTo[to] then byTo[to] = {}; toOrder[#toOrder + 1] = to end
            table.insert(byTo[to], e)
        end
        for _, to in ipairs(toOrder) do
            lines[#lines + 1] = {head = true, to = to}
            for _, e in ipairs(byTo[to]) do lines[#lines + 1] = {entry = e} end
        end
    else
        -- SELL-09a: the sections in their order, each with its header; an empty section is left out
        local by = {}
        for _, e in ipairs(entries) do
            local k = e.bin and 'bin' or P.sectionOf(e)
            e.section = k
            by[k] = by[k] or {}
            table.insert(by[k], e)
        end
        for _, s in ipairs(P.SECTIONS) do
            if by[s.key] then
                lines[#lines + 1] = {head = true, section = s.key, title = s.title}
                for _, e in ipairs(by[s.key]) do lines[#lines + 1] = {entry = e} end
            end
        end
    end
    return lines
end

-- Whether a line is in his bin now (BAG-33).
local function held(e) return e.item ~= nil and NS.Hold ~= nil and NS.Hold.isHeld(e.item) end
P.held = held

-- SELL-09a: a section's header: its name, how many, what they sell for.
function P.sectionText(key, title)
    local n, worth = 0, 0
    for _, e in ipairs(S.entries) do
        if e.section == key then
            if key == 'bin' then
                if held(e) then n = n + 1 end
            elseif not isOut(e) and not held(e) then
                n = n + 1; worth = worth + (e.value or 0)
            end
        end
    end
    if key == 'bin' then return string.format('%s · %d kept', title, n), '' end
    return string.format('%s · %d', title, n), worth > 0 and U.money(worth) or ''
end

-- What a header says: who, how many stacks, the gold.
function P.headText(to)
    local n, gold = 0, 0
    for _, e in ipairs(S.entries) do
        if tostring(e.to) == to then
            if goldOf(e) then gold = gold + goldOf(e)
            elseif not isOut(e) then n = n + 1 end
        end
    end
    return 'To ' .. short(to) .. ': ' .. n .. (n == 1 and ' stack' or ' stacks') .. (gold > 0 and (' and ' .. U.money(gold)) or '')
end

function P.entryText(e)
    local g = goldOf(e)
    if g then return 'Gold', U.money(g) end
    local name = e.name
    if not name and e.item then
        local info = infoOf(e.item)
        name = info and info.name or U.itemName(e.item)
    end
    return tostring(name) .. ((e.count or 1) > 1 and (' x' .. e.count) or ''), (e.value and e.value > 0) and U.money(e.value) or ''
end

-- SELL-09a: what a sale line says it is now: kept this visit, ticked into the bin, or taken out of it.
function P.noteOf(e)
    if S.kind ~= 'sell' or not e.item then return isOut(e) and 'kept this visit' or nil end
    if e.bin then return (not held(e)) and 'out of your bin' or nil end
    if held(e) then return 'in your bin' end
    if isOut(e) then return 'kept this visit' end
    return nil
end

-- The footer: what the press will do with the rest.
function P.totalText()
    local n, worth, gold, letters = 0, 0, 0, {}
    for _, e in ipairs(S.entries) do
        if goldOf(e) then
            gold = gold + goldOf(e); letters[tostring(e.to)] = true
        elseif not isOut(e) and not e.bin and not held(e) then
            n = n + 1; worth = worth + (e.value or 0); letters[tostring(e.to)] = true
        end
    end
    if S.kind == 'mail' then
        local l = 0
        for _ in pairs(letters) do l = l + 1 end
        return string.format('%d %s, %d %s%s', l, l == 1 and 'letter' or 'letters', n, n == 1 and 'stack' or 'stacks',
            gold > 0 and (', ' .. U.money(gold)) or '')
    end
    return string.format('Sells %d %s for %s', n, n == 1 and 'stack' or 'stacks', U.money(worth))
end

---------------------------------------------------------------------------------------------------
-- The frame.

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
local function button(parent, w, h, label)
    local b = CreateFrame('Button', nil, parent)
    b:SetSize(w, h)
    local bg = b:CreateTexture(nil, 'BACKGROUND')
    bg:SetAllPoints()
    bg:SetColorTexture(0.13, 0.145, 0.175, 1)
    local t = words(b, 12, INK)
    t:SetPoint('CENTER')
    t:SetJustifyH('CENTER')
    t:SetText(label)
    return b, t, bg
end

local W = {rows = {}}           -- the widgets, kept here (Q-UI-03)
P.widgets = W

function P.build()
    if W.frame then return W.frame end
    local f = CreateFrame('Frame', 'ArthasForever2Popup', UIParent)
    f:SetSize(P.WIDTH, 60 + P.ROWS * P.ROW_H + 44)
    f:SetPoint('CENTER', UIParent, 'CENTER', 0, 120)
    f:SetFrameStrata('DIALOG')
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:SetMovable(true)
    f:RegisterForDrag('LeftButton')
    f:SetScript('OnDragStart', function(self) self:StartMoving() end)
    f:SetScript('OnDragStop', function(self) self:StopMovingOrSizing() end)
    local bg = f:CreateTexture(nil, 'BACKGROUND')
    bg:SetAllPoints()
    bg:SetColorTexture(0.055, 0.06, 0.075, 1)
    local edge = f:CreateTexture(nil, 'BORDER')
    edge:SetPoint('TOPLEFT', 0, 0)
    edge:SetPoint('TOPRIGHT', 0, 0)
    edge:SetHeight(3)
    edge:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 1)
    W.title = words(f, 14, INK)
    W.title:SetPoint('TOPLEFT', 12, -12)
    W.title:SetPoint('RIGHT', f, 'RIGHT', -12, 0)
    W.hint = words(f, 11, SOFT)
    W.hint:SetPoint('TOPLEFT', W.title, 'BOTTOMLEFT', 0, -4)
    W.hint:SetPoint('RIGHT', f, 'RIGHT', -12, 0)
    for i = 1, P.ROWS do
        local r = CreateFrame('Button', nil, f)
        r:SetSize(P.WIDTH - 24, P.ROW_H)
        r:SetPoint('TOPLEFT', 12, -50 - (i - 1) * P.ROW_H)
        local value = words(r, 12, SOFT)
        value:SetPoint('RIGHT', r, 'RIGHT', -2, 0)
        value:SetJustifyH('RIGHT')
        -- SELL-09a: the bin's box, then the item's icon
        local box = CreateFrame('Button', nil, r)
        box:SetSize(14, 14)
        box:SetPoint('LEFT', 2, 0)
        local boxBg = box:CreateTexture(nil, 'BACKGROUND')
        boxBg:SetAllPoints()
        boxBg:SetColorTexture(0.25, 0.27, 0.32, 1)
        local boxIn = box:CreateTexture(nil, 'ARTWORK')
        boxIn:SetPoint('TOPLEFT', 2, -2)
        boxIn:SetPoint('BOTTOMRIGHT', -2, 2)
        boxIn:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 1)
        boxIn:Hide()
        box:SetScript('OnClick', function() P.toggleHold(i) end)
        box:SetScript('OnEnter', function(self)
            if not GameTooltip then return end
            GameTooltip:SetOwner(self, 'ANCHOR_LEFT')
            GameTooltip:AddLine('Holding bin', GOLD[1], GOLD[2], GOLD[3])
            GameTooltip:AddLine('Ticked: kept where it is until you untick it: never sold, mailed, banked or destroyed.',
                SOFT[1], SOFT[2], SOFT[3], true)
            GameTooltip:Show()
        end)
        box:SetScript('OnLeave', function() if GameTooltip then GameTooltip:Hide() end end)
        local icon = r:CreateTexture(nil, 'ARTWORK')
        icon:SetSize(16, 16)
        icon:SetPoint('LEFT', box, 'RIGHT', 4, 0)
        local label = words(r, 12, INK)
        label:SetPoint('LEFT', 2, 0)
        label:SetPoint('RIGHT', value, 'LEFT', -8, 0)
        r:SetScript('OnClick', function() P.click(i) end)
        r:EnableMouseWheel(true)
        r:SetScript('OnMouseWheel', function(_, d) P.scroll((d or 0) > 0 and -1 or 1) end)
        r:SetScript('OnEnter', function(self) P.tip(self, i) end)
        r:SetScript('OnLeave', function() if GameTooltip then GameTooltip:Hide() end end)
        W.rows[i] = {frame = r, label = label, value = value, box = box, boxIn = boxIn, icon = icon}
    end
    W.total = words(f, 12, GOLD)
    W.total:SetPoint('BOTTOMLEFT', 12, 40)
    W.total:SetPoint('RIGHT', f, 'RIGHT', -12, 0)
    local go, goText = button(f, (P.WIDTH - 30) / 2, 26, 'Sell')
    go:SetPoint('BOTTOMLEFT', 12, 10)
    go:SetScript('OnClick', function() P.go() end)
    local close = button(f, (P.WIDTH - 30) / 2, 26, 'Close')
    close:SetPoint('BOTTOMRIGHT', -12, 10)
    close:SetScript('OnClick', function() P.hide() end)
    W.go, W.goText = go, goText
    f:Hide()
    W.frame = f
    if type(UISpecialFrames) == 'table' then table.insert(UISpecialFrames, 'ArthasForever2Popup') end   -- Q-UI-05
    return f
end

-- An item's quality colour (the game's, else ours).
local function qualityColor(item)
    local info = infoOf(item)
    local q = info and info.quality
    local c = q and type(rawget(_G, 'ITEM_QUALITY_COLORS')) == 'table' and ITEM_QUALITY_COLORS[q]
    if type(c) == 'table' and c.r then return {c.r, c.g, c.b} end
    local L = NS.Look and NS.Look.QUALITY
    return (q and L and L[q]) or INK
end
local function iconOf(item)
    local id = U.itemId(item)
    if not id then return nil end
    return G.call('C_Item.GetItemIconByID', id) or G.call('GetItemIcon', id)
end

-- The label starts after the box and the icon on a sale line; at the edge on a header or a mail line.
local function placeLabel(w, inset)
    w.label:ClearAllPoints()
    w.label:SetPoint('LEFT', w.frame, 'LEFT', inset, 0)
    w.label:SetPoint('RIGHT', w.value, 'LEFT', -8, 0)
end

function P.draw()
    if not W.frame then return end
    local sell = S.kind == 'sell'
    W.title:SetText(S.kind == 'mail' and 'Mail to send' or (S.row and 'Sell to the vendor' or 'Nothing to sell: your holding bin'))   -- SELL-09c
    W.hint:SetText(sell and 'A click keeps one this visit; the box keeps it in your holding bin.'
        or 'A click takes one out for this visit; a second click puts it back.')
    W.goText:SetText(S.kind == 'mail' and 'Send' or (S.row and 'Sell' or 'Close'))                     -- SELL-09c
    S.offset = math.max(0, math.min(S.offset, #S.lines - P.ROWS))
    for i, w in ipairs(W.rows) do
        local l = S.lines[S.offset + i]
        w.box:Hide(); w.icon:Hide()
        if not l then
            w.label:SetText(''); w.value:SetText(''); w.frame:Hide()
        elseif l.head then
            placeLabel(w, 2)
            if l.section then
                local text, worth = P.sectionText(l.section, l.title)
                w.label:SetText(text); w.value:SetText(worth)
                w.value:SetTextColor(GOLD[1], GOLD[2], GOLD[3], 1)
            else
                w.label:SetText(P.headText(l.to)); w.value:SetText('')
            end
            w.label:SetTextColor(GOLD[1], GOLD[2], GOLD[3], 1)
            w.frame:Show()
        else
            local e = l.entry
            local text, value = P.entryText(e)
            local note = P.noteOf(e)
            if sell and e.item then
                placeLabel(w, 40)
                if held(e) then w.boxIn:Show() else w.boxIn:Hide() end
                w.box:Show()
                local tex = iconOf(e.item)
                if tex then w.icon:SetTexture(tex); w.icon:Show() end
            else
                placeLabel(w, 2)
            end
            w.label:SetText((S.kind == 'mail' and '   ' or '') .. text .. (note and ('  (' .. note .. ')') or ''))
            w.value:SetText(value)
            local c = note and GREY or (sell and e.item and qualityColor(e.item)) or INK
            w.label:SetTextColor(c[1], c[2], c[3], 1)
            local vc = note and GREY or SOFT
            w.value:SetTextColor(vc[1], vc[2], vc[3], 1)
            w.frame:Show()
        end
    end
    W.total:SetText(P.totalText())
end

-- SELL-09a: a line's hover: the item's own tooltip, and why it is sold (or held).
function P.tip(owner, i)
    local l = S.lines[S.offset + i]
    local e = l and l.entry
    if not (e and e.item and GameTooltip) then return end
    GameTooltip:SetOwner(owner, 'ANCHOR_RIGHT')
    local id = U.itemId(e.item)
    local ok = id and pcall(GameTooltip.SetHyperlink, GameTooltip, 'item:' .. id)
    if ok and (GameTooltip.NumLines and GameTooltip:NumLines() or 0) > 0 then GameTooltip:AddLine(' ')
    else GameTooltip:AddLine(tostring(e.name or e.item), 1, 1, 1) end
    local why = e.bin and 'In your holding bin: kept until you untick it' or e.why
    if why then GameTooltip:AddLine(tostring(why), SOFT[1], SOFT[2], SOFT[3], true) end
    GameTooltip:Show()
end

-- SELL-09a, BAG-33: his box: into the bin or out of it; the line greys in place saying so, nothing else moves.
function P.toggleHold(i)
    local l = S.lines[S.offset + i]
    local e = l and l.entry
    if not (e and e.item and NS.Hold) then return end
    NS.Hold.set(e.item, not held(e), 'him')
    P.draw()
end

---------------------------------------------------------------------------------------------------
-- Showing, clicking, pressing.

-- kind: 'sell' or 'mail' (a row's own kind, 'vendor-sell' or 'mail-send', is read the same); row: the
-- companion row the press came from.
P.KINDS = {sell = 'sell', mail = 'mail', ['vendor-sell'] = 'sell', ['mail-send'] = 'mail'}
function P.show(kind, row)
    kind = P.KINDS[kind or '']
    if not kind then return false end
    S.kind, S.row, S.offset = kind, row, 0
    local list = {}
    if NS.Act and NS.Act.list then
        local ok, l = pcall(NS.Act.list, row)
        if ok and type(l) == 'table' then list = l end
    end
    S.entries = order(kind, list)
    if kind == 'sell' then                                                -- BAG-33: his bin first
        local bin = P.binEntries(S.entries)
        for i = #bin, 1, -1 do table.insert(S.entries, 1, bin[i]) end
    end
    S.lines = linesOf(kind, S.entries)
    P.build()
    P.draw()
    W.frame:Show()
    return true
end

function P.hide()
    if W.frame then W.frame:Hide() end
end
function P.isShown() return W.frame ~= nil and W.frame:IsShown() and true or false end

-- A click on a line: out for this visit, greyed in place; again: back in (SELL-09, MAIL-20).
function P.click(i)
    local l = S.lines[S.offset + i]
    local e = l and l.entry
    if not (e and e.item) or e.bin then return end
    local out = not isOut(e)
    if NS.Visit and NS.Visit.skip then NS.Visit.skip(P.VISIT[S.kind], e.item, out) end
    e.out = out
    P.draw()
end

function P.scroll(d)
    S.offset = math.max(0, S.offset + (d or 0))
    P.draw()
end

-- The popup's own button: the next press (SELL-09: "the next press, or Sell, sells the rest").
function P.go()
    local row = S.row
    -- the row as it stands now, when the errands moved on since it was shown
    for _, r in ipairs(NS.errands and NS.errands.rows or {}) do
        if row and r.id == row.id then row = r end
    end
    P.hide()
    if row and NS.Act and NS.Act.press then
        local ok, err = pcall(NS.Act.press, row)
        if not ok then G.say('the press failed: ' .. tostring(err)) end
    end
    if NS.Companion and NS.Companion.refresh then pcall(NS.Companion.refresh) end
end

-- SELL-09c (11-24: "i just wanted to see what i have on hold and nothing popped up"): at a vendor with nothing to sell,
-- his holding bin shows by itself; nothing in it either, a line says so.
P.BIN_WAIT = 0.8            -- seconds after the vendor opens, once the errands have looked at it (ours)
function P.binAtVendor()
    if not (NS.Act and NS.Act.up and NS.Act.up('merchant')) or P.isShown() then return false end
    for _, r in ipairs(NS.errands and NS.errands.rows or {}) do
        if r.kind == 'vendor-sell' and not r.grey then return false end             -- its first press shows the list
    end
    if #P.binEntries({}) == 0 then
        local say = NS.Companion and NS.Companion.say or G.say
        say('Nothing to sell here, and nothing in your holding bin.')
        return false
    end
    return P.show('sell', nil)
end
G.on('MERCHANT_SHOW', function()
    if C_Timer and C_Timer.After then C_Timer.After(P.BIN_WAIT, function() pcall(P.binAtVendor) end) end
end)

-- Leaving the counter closes its popup.
G.on('MERCHANT_CLOSED', function() if S.kind == 'sell' then P.hide() end end)
G.on('MAIL_CLOSED', function() if S.kind == 'mail' then P.hide() end end)

---------------------------------------------------------------------------------------------------
-- BANK-23a (11-17: "maybe once its considered dead we have a pop up window that gives us the choices? one of them
-- being just leave it alone?"): at the bank, once each time it opens, the dead weight in the bags and the bank
-- (NS.Dead.list: nothing uses it, no vendor buys it, the house cannot sell it), each line with his three choices:
-- Destroy (one stack a click, inside his click: Game/ExecItems.lua's destroy), Leave it (never asked again; Undo),
-- Later (asked at the next bank visit; Undo). A line never moves or vanishes on a click: it greys in place, saying
-- what was done (UI rows never vanish).
local D = {entries = {}, offset = 0, done = {}}
P.dead = D
NS.DeadPopup = D
D.ROWS, D.WIDTH = 10, 460
local DW = {rows = {}}
D.widgets = DW

local function dead(e) return D.done[e.item] end

function D.leave(e, on)
    local s = NS.store
    if not s then return end
    local t = U.copy(s:get('deadItems', 'account') or {})
    t[e.item] = on and (G.now and G.now() or true) or nil
    s:set('deadItems', 'account', t)
    D.done[e.item] = on and 'left' or nil
    D.draw()
end

function D.later(e, on)
    D.done[e.item] = on and 'later' or nil
    D.draw()
end

-- One stack a click; the next click takes the next. His own click: Game/ExecItems.lua's destroy (BAG-24 stays:
-- never blue or better).
function D.destroy(e)
    e.next = e.next or 1
    local st = e.stacks[e.next]
    if not st then return end
    local _, _, bag, slot = NS.Act.parse(st.id)
    local r, why = NS.Exec.press('destroy', {item = e.item, name = e.name, bag = bag, slot = slot, value = 0,
        why = 'nothing can use or sell it (your choice)'})
    if r == 'acting' or r == 'done' then
        e.next = e.next + 1
        D.done[e.item] = e.next > #e.stacks and 'destroyed' or 'destroying'
    elseif r == 'busy' then
        G.say('Busy with another action: click Destroy again in a moment.')
    elseif why then
        G.say('Could not destroy ' .. tostring(e.name) .. ' (' .. tostring(why) .. ').')
    end
    D.draw()
end

D.STATE = {destroyed = 'destroyed', destroying = 'click Destroy for the next stack',
    left = 'left alone: never asked again', later = 'asked again at your next bank visit'}

function D.build()
    if DW.frame then return DW.frame end
    local f = CreateFrame('Frame', 'ArthasForever2DeadPopup', UIParent)
    f:SetSize(D.WIDTH, 58 + D.ROWS * 22 + 44)
    f:SetPoint('CENTER', UIParent, 'CENTER', 0, 120)
    f:SetFrameStrata('DIALOG')
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:SetMovable(true)
    f:RegisterForDrag('LeftButton')
    f:SetScript('OnDragStart', function(self) self:StartMoving() end)
    f:SetScript('OnDragStop', function(self) self:StopMovingOrSizing() end)
    local bg = f:CreateTexture(nil, 'BACKGROUND')
    bg:SetAllPoints()
    bg:SetColorTexture(0.055, 0.06, 0.075, 1)
    local edge = f:CreateTexture(nil, 'BORDER')
    edge:SetPoint('TOPLEFT', 0, 0)
    edge:SetPoint('TOPRIGHT', 0, 0)
    edge:SetHeight(3)
    edge:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 1)
    DW.title = words(f, 14, INK)
    DW.title:SetPoint('TOPLEFT', 12, -12)
    DW.title:SetText('Nothing can use or sell these')
    DW.hint = words(f, 11, SOFT)
    DW.hint:SetPoint('TOPLEFT', DW.title, 'BOTTOMLEFT', 0, -4)
    DW.hint:SetPoint('RIGHT', f, 'RIGHT', -12, 0)
    DW.hint:SetText('No vendor buys them and the house cannot sell them. Your choice for each:')
    for i = 1, D.ROWS do
        local r = CreateFrame('Frame', nil, f)
        r:SetSize(D.WIDTH - 24, 20)
        r:SetPoint('TOPLEFT', 12, -52 - (i - 1) * 22)
        r:EnableMouse(true)
        r:EnableMouseWheel(true)
        r:SetScript('OnMouseWheel', function(_, d) D.scroll((d or 0) > 0 and -1 or 1) end)
        local later, laterText = button(r, 52, 18, 'Later')
        later:SetPoint('RIGHT', r, 'RIGHT', 0, 0)
        local leave, leaveText = button(r, 64, 18, 'Leave it')
        leave:SetPoint('RIGHT', later, 'LEFT', -4, 0)
        local kill, killText = button(r, 60, 18, 'Destroy')
        kill:SetPoint('RIGHT', leave, 'LEFT', -4, 0)
        local label = words(r, 12, INK)
        label:SetPoint('LEFT', 2, 0)
        label:SetPoint('RIGHT', kill, 'LEFT', -6, 0)
        local w = {frame = r, label = label, kill = kill, killText = killText, leave = leave, leaveText = leaveText,
            later = later, laterText = laterText}
        kill:SetScript('OnClick', function() if w.entry then D.destroy(w.entry) end end)
        leave:SetScript('OnClick', function() if w.entry then D.leave(w.entry, dead(w.entry) ~= 'left') end end)
        later:SetScript('OnClick', function() if w.entry then D.later(w.entry, dead(w.entry) ~= 'later') end end)
        -- 11-17 ("can you give me a tooltip when i hover over these items at the bank?"): the game's own tooltip of
        -- the item, as in the bags, and under it why it is listed
        r:SetScript('OnEnter', function(self)
            local e = w.entry
            if not (e and GameTooltip) then return end
            GameTooltip:SetOwner(self, 'ANCHOR_RIGHT')
            local id = U.itemId(e.item)
            local link = e.link or (id and ('item:' .. id))
            local ok = link and pcall(GameTooltip.SetHyperlink, GameTooltip, link)
            if ok and (GameTooltip.NumLines and GameTooltip:NumLines() or 0) > 0 then GameTooltip:AddLine(' ')
            else GameTooltip:AddLine(tostring(e.name), 1, 1, 1) end
            GameTooltip:AddLine(tostring(e.why), SOFT[1], SOFT[2], SOFT[3], true)
            GameTooltip:Show()
        end)
        r:SetScript('OnLeave', function() if GameTooltip then GameTooltip:Hide() end end)
        DW.rows[i] = w
    end
    local close = button(f, 120, 26, 'Close')
    close:SetPoint('BOTTOMRIGHT', -12, 10)
    close:SetScript('OnClick', function() D.hide() end)
    f:Hide()
    DW.frame = f
    if type(UISpecialFrames) == 'table' then table.insert(UISpecialFrames, 'ArthasForever2DeadPopup') end   -- Q-UI-05
    return f
end

-- A line's words: the item, how many, where, and what was done to it.
function D.lineText(e)
    local where = {}
    for _, st in ipairs(e.stacks) do
        local _, place = NS.Act.parse(st.id)
        where[place or ''] = true
    end
    local at = (where.bank and where.bags) and 'bags and bank' or (where.bank and 'bank' or 'bags')
    local state = dead(e)
    return string.format('%s%s (%s)%s', tostring(e.name), e.count > 1 and (' x' .. e.count) or '', at,
        state and ('  - ' .. D.STATE[state]) or '')
end

function D.draw()
    if not DW.frame then return end
    D.offset = math.max(0, math.min(D.offset, #D.entries - D.ROWS))
    for i, w in ipairs(DW.rows) do
        local e = D.entries[D.offset + i]
        w.entry = e
        if not e then
            w.frame:Hide()
        else
            local state = dead(e)
            w.label:SetText(D.lineText(e))
            local c = (state and state ~= 'destroying') and GREY or INK
            w.label:SetTextColor(c[1], c[2], c[3], 1)
            w.leaveText:SetText(state == 'left' and 'Undo' or 'Leave it')
            w.laterText:SetText(state == 'later' and 'Undo' or 'Later')
            if state == 'destroyed' or state == 'destroying' then w.leave:Hide(); w.later:Hide()
            else w.leave:Show(); w.later:Show() end
            if state == 'destroyed' or state == 'left' or state == 'later' then w.kill:Hide() else w.kill:Show() end
            w.frame:Show()
        end
    end
end

function D.scroll(d)
    D.offset = math.max(0, D.offset + (d or 0))
    D.draw()
end

-- Once each time the bank opens, after the plan has read it: the list as it stands, kept for this opening.
function D.maybeShow()
    if not (D.pending and NS.Readers and NS.Readers.bankOpen and NS.plan and NS.Dead) then return false end
    if NS.Readers.busy and NS.Readers.busy() then return false end                -- the bank read is still to come
    local ok, list = pcall(NS.Dead.list, NS.plan, NS.planView, G.charKey())
    if not ok or type(list) ~= 'table' then return false end
    D.pending = false
    if #list == 0 then return false end
    D.entries, D.offset, D.done = list, 0, {}
    D.build()
    D.draw()
    DW.frame:Show()
    return true
end

function D.hide() if DW.frame then DW.frame:Hide() end end
function D.isShown() return DW.frame ~= nil and DW.frame:IsShown() and true or false end

G.on('BANKFRAME_OPENED', function()
    D.pending = true
    if C_Timer and C_Timer.After then C_Timer.After(2, function() pcall(D.maybeShow) end) end
end)
G.on('BANKFRAME_CLOSED', function() D.pending = false; D.hide() end)
G.on('PLAYER_LOGIN', function()
    if NS.Sched and NS.Sched.onPlan then NS.Sched.onPlan(function() pcall(D.maybeShow) end) end
end)

---------------------------------------------------------------------------------------------------
-- BAG-19 (11-19: "can you look at how oneforall destroys bag items by cheapest and why there's works and ours doesnt?
-- i'd like to use ours because we consider auction prices as well. can you just mimic theirs"): the bags-full window.
-- With the general bags full and loot that will not go in (or the game saying the bags are full, a herb or a chest
-- with no loot window), it shows in the middle of the screen ("put the destory window in the middle of the screen
-- please not at the loot", 11-19).
-- BAG-19b (11-19: "make it easy to know whether to move on or destory and loot ... i'd rather you just loot quest
-- items first for me, then more valuable pieces... so we might be needing to destroy two items at once, 2 clicks";
-- "quest items, gear upgrades first"): one line says what to do ("Take it: 2 clicks" or "Move on"), then what each
-- click does, in order: quest items, gear upgrades, then the most worth (Game/ExecItems.lua I.roomLoot, I.roomPlan),
-- each with the cheapest stack nothing keeps that goes for it. His click on "Destroy & loot" destroys that stack in
-- the click and takes that piece a moment later; the next click the next. One click a piece, whatever its quality
-- (11-19: "one click"; was: anything better than grey asked a second click). "Keep instead" puts the stack in his holding bin (BAG-33), never offered again. "Move on" closes the loot.
-- BAG-19c (11-19: "or just close the window and close the loot if i shouldln't loot it and just move on"): nothing
-- left worth taking (BAG-20) and nothing else in the loot: the loot closes by itself, a chat line names what was left.
-- Once a corpse: opened again, the window offers "Move on" instead.
local BF = {}
NS.BagsFull = BF
BF.FRAME = 'ArthasForever2BagsFull'
BF.W, BF.LINES, BF.LINE_H = 440, 6, 18
BF.CLICK_GUARD = 0.35    -- a click this soon after it appears was meant for the corpse under it (ours)
BF.TRACE = 150           -- loot events kept for Send debug (11-19: "stuck in a really fast loop ... trying to loot")
local S = {left = {}, cands = {}, steps = {}, leave = {}, noLoot = false, shownAt = 0, busyUntil = 0,
    closed = {}}
BF.state = S

local function I() return NS.ExecItems end
local function look() return NS.Look end
local GREEN, MOVE = {0.35, 0.95, 0.45}, {1, 0.55, 0.35}

local function nameOf(item) return tostring(NS.Act and NS.Act.name(item) or item) end
local function qualityOf(key)
    local info = NS.Act and NS.Act.info and NS.Act.info(key)
    return info and info.quality or 1
end
local function hex(c) return string.format('|cff%02x%02x%02x', c[1] * 255, c[2] * 255, c[3] * 255) end
local function colored(name, quality)
    local q = look().QUALITY[quality or 1] or look().WHITE
    return hex(q) .. tostring(name) .. '|r'
end
local function countText(n) return (n or 1) > 1 and (' x' .. n) or '' end

-- What a piece of loot is to him, in a few words.
local function lootWhy(l)
    if l.quest then return 'for a quest' end
    if l.upgrade then return 'upgrade: ' .. tostring(l.upgrade) end
    if (l.worth or 0) > 0 then return U.money(l.worth) end
    return 'no known price'
end

function BF.build()
    if BF.frame then return BF.frame end
    local L = look()
    local f = CreateFrame('Frame', BF.FRAME, UIParent)
    f:SetSize(BF.W, 160)
    f:SetFrameStrata('FULLSCREEN_DIALOG')
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:SetMovable(true)
    f:RegisterForDrag('LeftButton')
    f:SetScript('OnDragStart', function(self) self:StartMoving() end)
    f:SetScript('OnDragStop', function(self) self:StopMovingOrSizing() end)
    L.fill(f, L.BG)
    f.title = L.words(f, 12, L.GOLD)
    f.title:SetPoint('TOPLEFT', 10, -8)
    f.title:SetText('Bags full')
    local close = L.button(f, 18, 18, 'x', 11)
    close:SetPoint('TOPRIGHT', -6, -6)
    close:SetScript('OnClick', function() BF.hide() end)
    f.verdict = L.words(f, 16, GREEN)
    f.verdict:SetPoint('TOPLEFT', 10, -26)
    f.verdict:SetPoint('RIGHT', f, 'RIGHT', -30, 0)
    f.lines = {}
    for i = 1, BF.LINES do
        local fs = L.words(f, 12, L.SOFT)
        fs:SetPoint('TOPLEFT', 12, -50 - (i - 1) * BF.LINE_H)
        fs:SetPoint('RIGHT', f, 'RIGHT', -10, 0)
        f.lines[i] = fs
    end
    f.go, f.goText = L.button(f, 210, 24, 'Destroy & loot', 12)
    f.go:SetPoint('BOTTOMLEFT', 10, 10)
    L.lit(f.go, true)
    f.go:SetScript('OnClick', function() BF.press() end)
    f.keep = L.button(f, 100, 24, 'Keep instead', 11)
    f.keep:SetPoint('LEFT', f.go, 'RIGHT', 8, 0)
    f.keep:SetScript('OnClick', function() BF.keep() end)
    f.move = L.button(f, 96, 24, 'Move on', 12)
    f.move:SetPoint('BOTTOMRIGHT', -10, 10)
    f.move:SetScript('OnClick', function() BF.moveOn() end)
    if type(UISpecialFrames) == 'table' then table.insert(UISpecialFrames, BF.FRAME) end   -- Q-UI-05: Esc closes it
    f:Hide()
    BF.frame = f
    return f
end

local function setLine(i, text, color)
    local fs = BF.frame.lines[i]
    if not fs then return end
    fs:SetText(text or '')
    look().tint(fs, color or look().SOFT)
    if text then fs:Show() else fs:Hide() end
end

function BF.paint()
    local f = BF.frame
    if not f then return end
    local L = look()
    local steps, leave = S.steps, S.leave
    local lines = {}
    local function add(text, color) lines[#lines + 1] = {text, color or L.SOFT} end
    local busy = G.clock() < S.busyUntil
    if S.noLoot then
        local c = S.cands[1]
        if c then
            f.verdict:SetText('Make room: 1 click'); L.tint(f.verdict, GREEN)
            add(string.format('Destroys %s%s (%s), then gather or loot again.', colored(nameOf(c.item), qualityOf(c.item)),
                countText(c.count), U.money(c.value or 0)), L.WHITE)
        else
            f.verdict:SetText('No room: everything in your bags is kept'); L.tint(f.verdict, MOVE)
            add('Kept: what your plans, quests, gear and tools need, and blue or better.')
        end
    else
        if #steps > 0 then
            f.verdict:SetText(string.format('Take it: %d click%s', #steps, #steps > 1 and 's' or ''))
            L.tint(f.verdict, GREEN)
        else
            local stuck = false
            for _, x in ipairs(leave) do if not x.c then stuck = true end end
            f.verdict:SetText(stuck and 'No room: everything in your bags is kept' or 'Move on: not worth taking')
            L.tint(f.verdict, MOVE)
        end
        for i, s in ipairs(steps) do
            add(string.format('%d. Take %s%s (%s): destroys %s%s (%s)', i, colored(s.l.name, s.l.quality), countText(s.l.count),
                lootWhy(s.l), colored(nameOf(s.c.item), qualityOf(s.c.item)), countText(s.c.count), U.money(s.c.value or 0)),
                i == 1 and L.WHITE or L.SOFT)
        end
        for _, x in ipairs(leave) do
            local why = x.c and string.format('worth less than %s (%s)', nameOf(x.c.item), U.money(x.c.value or 0))
                or 'nothing in your bags can go for it'
            add(string.format('Leave %s%s (%s): %s', colored(x.l.name, x.l.quality), countText(x.l.count), lootWhy(x.l), why),
                L.GREY)
        end
    end
    if #lines > BF.LINES then
        local more = #lines - (BF.LINES - 1)
        for k = #lines, BF.LINES, -1 do lines[k] = nil end
        lines[BF.LINES] = {string.format('... and %d more', more), L.GREY}
    end
    for i = 1, BF.LINES do
        local x = lines[i]
        setLine(i, x and x[1], x and x[2])
    end
    local first = S.noLoot and (S.cands[1] and {c = S.cands[1]}) or steps[1]
    if first then
        f.goText:SetText(busy and ('Taking ' .. tostring(first.l and first.l.name or '...') .. '...')
            or (S.noLoot and 'Destroy' or 'Destroy & loot'))
        L.lit(f.go, not busy)
        f.go:Show(); f.keep:Show()
    else
        f.go:Hide(); f.keep:Hide()
    end
    if S.noLoot then f.move:Hide() else f.move:Show() end
    f:SetHeight(50 + math.max(#lines, 1) * BF.LINE_H + 44)
end

-- The plan for the loot now open: the steps and what is left (Game/ExecItems.lua).
local function plan(Ix)
    local steps, leave = Ix.roomPlan(S.left, S.cands)
    S.steps, S.leave = steps, leave
end

-- BAG-19c: the loot holds nothing but what is left (no coin, no other piece), none of it for a quest or an upgrade,
-- and he is not the master looter; once a corpse.
local function lootKey()
    local ok, guid = pcall(G.call, 'GetLootSourceInfo', 1)
    if ok and type(guid) == 'string' then return guid end
    local parts = {}
    for _, l in ipairs(S.left) do parts[#parts + 1] = tostring(l.key) end
    return table.concat(parts, ',')
end
local function onlyLeft()
    if #S.steps > 0 or #S.leave == 0 then return false end
    for _, x in ipairs(S.leave) do if x.l.prio then return false end end
    local ok, method = pcall(G.call, 'GetLootMethod')
    if ok and method == 'master' then return false end
    local listed = {}
    for _, x in ipairs(S.leave) do listed[x.l.slot] = true end
    for slot = 1, (G.call('GetNumLootItems') or 0) do
        local has = G.call('LootSlotHasItem', slot)
        if has == nil then has = G.call('GetLootSlotLink', slot) ~= nil or G.call('GetLootSlotType', slot) == 2 end
        if has and not listed[slot] then return false end
    end
    return true
end

function BF.autoClose()
    local key, now = lootKey(), G.clock()
    for k, at in pairs(S.closed) do if now - at > 600 then S.closed[k] = nil end end
    if S.closed[key] then return false end
    S.closed[key] = now
    local names = {}
    for _, x in ipairs(S.leave) do
        names[#names + 1] = string.format('%s%s (%s)', tostring(x.l.name), countText(x.l.count), lootWhy(x.l))
    end
    local c = S.leave[1] and S.leave[1].c
    G.say(string.format('Bags full: left %s, %s.', table.concat(names, ', '),
        c and string.format('worth less than anything in your bags (the cheapest: %s, %s)', nameOf(c.item), U.money(c.value or 0))
            or 'nothing else in your bags can go for it'))
    BF.note('auto-close', key)
    BF.hide()
    if not G.gamepadUI() then pcall(G.call, 'CloseLoot') end                -- OTHER-14f: in gamepad style he closes it
    return true
end

-- Shown when the general bags are full and loot will not go in; fromError: the game said so (a herb, a chest or a
-- quest object with no loot window: make room, then loot again).
function BF.check(fromError)
    local Ix = I()
    if not (Ix and NS.Act) then return false end
    if NS.Act.freeCount() > 0 then                                                 -- BAG-22, BAG-25: full general bags only
        if G.clock() < S.busyUntil then return true end                            -- the room made, the loot not in yet
        BF.hide(); return false
    end
    local left = Ix.roomLoot()
    if #left == 0 then
        if not fromError and not (BF.frame and BF.frame:IsShown() and S.noLoot) then BF.hide(); return false end
        S.noLoot = true
    else
        S.noLoot = false
    end
    S.left, S.cands = left, Ix.roomCandidates()
    plan(Ix)
    if not S.noLoot and onlyLeft() and BF.autoClose() then return false end
    local f = BF.build()
    BF.paint()
    if not f:IsShown() then
        f:ClearAllPoints()
        f:SetPoint('CENTER', UIParent, 'CENTER', 0, 0)
        S.shownAt = G.clock()
        BF.note('shown', #S.steps .. ' steps, ' .. #S.leave .. ' left' .. (S.noLoot and ', no loot' or ''))
    end
    f:Show()
    return true
end

function BF.hide()
    if BF.frame and BF.frame:IsShown() then BF.note('hidden') end
    if BF.frame then BF.frame:Hide() end
end

-- His click: destroyed and the loot taken (Game/ExecItems.lua), one click a piece (BAG-19b, 11-19: "one click"); a
-- click the moment it appears was meant for the corpse under it (BF.CLICK_GUARD).
function BF.press()
    local now = G.clock()
    if now - S.shownAt < BF.CLICK_GUARD or now < S.busyUntil then return end
    local step = S.noLoot and (S.cands[1] and {c = S.cands[1]}) or S.steps[1]
    if not step then return end
    local c, l = step.c, step.l
    BF.note('press', nameOf(c.item) .. (l and (' for ' .. tostring(l.name)) or ''))
    local ok, why = I().destroyAndLoot(c, (not S.noLoot) and l or nil)
    if not ok then
        G.say('Could not destroy ' .. nameOf(c.item) .. ' (' .. tostring(why) .. ').')
        BF.check(S.noLoot)
        return
    end
    if S.noLoot then BF.hide(); return end
    -- the next piece once this one is in (LOOT_SLOT_CLEARED); looked at again in any case
    S.busyUntil = now + I().LOOT_AFTER + 1
    BF.paint()
    if C_Timer and C_Timer.After then
        C_Timer.After(I().LOOT_AFTER + 0.4, function() pcall(BF.check, false) end)
        C_Timer.After(I().LOOT_AFTER + 1.1, function() if BF.frame and BF.frame:IsShown() then pcall(BF.check, false) end end)
    end
end

-- "Keep instead": into his holding bin (BAG-33), never offered again; the next cheapest goes instead.
function BF.keep()
    local step = S.noLoot and (S.cands[1] and {c = S.cands[1]}) or S.steps[1]
    local c = step and step.c
    if not (c and NS.Hold and NS.Hold.set) then return end
    NS.Hold.set(c.item, true)
    G.say(nameOf(c.item) .. ' goes in your holding bin: never offered for room again.')
    for i = #S.cands, 1, -1 do if S.cands[i].item == c.item then table.remove(S.cands, i) end end
    plan(I())
    BF.paint()
end

-- "Move on": the loot closes, and this window with it.
function BF.moveOn()
    BF.note('move on')
    BF.hide()
    if not G.gamepadUI() then pcall(G.call, 'CloseLoot') end                -- OTHER-14f
end

---------------------------------------------------------------------------------------------------
-- The loot trace (11-19, the Deadmines boss: "stuck ns a really fast loop where it was trying to loot or something
-- and canceling really fast off and on"): the loot events, who called LootSlot and CloseLoot, and this window, for
-- Send debug (Game/Debug.lua). A repeat within 2 s counts on the same line.
BF.trace = {}
local function caller()
    local ds = rawget(_G, 'debugstack')
    if type(ds) ~= 'function' then return '?' end
    local ok, s = pcall(ds, 3, 6, 0)
    if not ok or type(s) ~= 'string' then return '?' end
    for addon, file in s:gmatch('AddOns[/\\]([^/\\]+)[/\\]([^:%]"]+)') do
        if not (addon == 'ArthasForever2' and file:find('Popups', 1, true)) then return addon .. '/' .. file end
    end
    return 'the game'
end
function BF.note(ev, detail)
    local t, now = BF.trace, G.clock()
    detail = detail ~= nil and tostring(detail) or nil
    local last = t[#t]
    if last and last.ev == ev and last.d == detail and now - last.last < 2 then
        last.n, last.last = last.n + 1, now
        return
    end
    t[#t + 1] = {at = now, last = now, ev = ev, d = detail, n = 1}
    while #t > BF.TRACE do table.remove(t, 1) end
end
function BF.debug()
    local out, now = {}, G.clock()
    for i, e in ipairs(BF.trace) do
        out[i] = {ago = math.floor((now - e.at) * 10 + 0.5) / 10, ev = e.ev, d = e.d, n = e.n,
            span = math.floor((e.last - e.at) * 10 + 0.5) / 10}
    end
    return out
end
for _, ev in ipairs({'LOOT_READY', 'LOOT_OPENED', 'LOOT_CLOSED', 'LOOT_SLOT_CLEARED', 'LOOT_SLOT_CHANGED',
    'LOOT_BIND_CONFIRM', 'START_LOOT_ROLL', 'CANCEL_LOOT_ROLL', 'OPEN_MASTER_LOOT_LIST'}) do
    G.on(ev, function(_, a) BF.note(ev, a ~= nil and tostring(a) or (ev == 'LOOT_OPENED' and tostring(G.call('GetNumLootItems'))) or nil) end)
end
G.on('PLAYER_LOGIN', function()
    for _, fn in ipairs({'LootSlot', 'CloseLoot', 'ConfirmLootSlot'}) do
        if type(rawget(_G, fn)) == 'function' and hooksecurefunc then
            hooksecurefunc(fn, function(slot) pcall(BF.note, fn, (slot and (tostring(slot) .. ' ') or '') .. 'by ' .. caller()) end)
        end
    end
end)

local function soon(fromError, delay)
    if C_Timer and C_Timer.After then
        C_Timer.After(delay or 0.15, function() pcall(BF.check, fromError) end)
    else
        pcall(BF.check, fromError)
    end
end
local function inventoryFull(msg)
    local full = rawget(_G, 'ERR_INV_FULL')
    msg = tostring(msg or '')
    return (full and msg == full) or msg:find('nventory is full', 1, true) ~= nil
end
G.on('LOOT_OPENED', function() soon(false) end)
G.on('LOOT_SLOT_CLEARED', function() if BF.frame and BF.frame:IsShown() then soon(false) end end)
G.on('LOOT_CLOSED', function()
    S.busyUntil = 0
    if BF.frame and BF.frame:IsShown() and not S.noLoot then
        if C_Timer and C_Timer.After then C_Timer.After(0.2, function() if not S.noLoot then BF.hide() end end) else BF.hide() end
    end
end)
G.on('BAG_UPDATE_DELAYED', function() if BF.frame and BF.frame:IsShown() then soon(S.noLoot, 0.05) end end)
G.on('UI_ERROR_MESSAGE', function(_, _, msg)
    if inventoryFull(msg) then BF.note('bags full error'); soon(true, 0.05) end
end)
