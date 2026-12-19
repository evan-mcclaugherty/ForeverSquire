-- ForeverSquire UI: the vendor sale, shown first (squire/spec/items.md, SELL-09, SELL-09a, SELL-09b, BAG-33). Once his
-- first press lists the sale, this window shows it beside the vendor in sections, top to bottom: his holding bin (what
-- it holds in the bags), "Check these" (anything worth 50s or more), Gear, Crafting materials, Other, and Junk last;
-- each header with its count and worth. Each line: a box (ticked: in his holding bin, never sold), the item's icon, its
-- name in its quality's colour, the count and the worth. A click on a line keeps it this visit; a tick or an untick
-- greys the line in place, saying so. Nothing moves or leaves the list until it closes (but what was sold). On hover:
-- the item's own tooltip and why it is sold. It only shows what Vendor and Bags say, and sends his clicks back.
-- 11-29: "what happened to the old window for vendoring where we had a keep section on it?" (the rebuild had kept only
-- SELL-09's plain list).
local _, FS = ...
local P = FS.module('Vendor panel', {
    job = 'Shows the vendor sale in sections before it sells; a click keeps an item this visit, the box keeps it in your bin.',
})
local ui = FS.game.ui
P.ROWS, P.WIDTH, P.ROW_H = 16, 400, 18
P.CHECK_VALUE = 5000              -- SELL-09a: a sale of 50s or more is worth a second look (ours, adjustable)
P.SECTIONS = {
    {key = 'bin', title = 'Your holding bin'},
    {key = 'check', title = 'Check these'},
    {key = 'gear', title = 'Gear'},
    {key = 'craft', title = 'Crafting materials'},
    {key = 'other', title = 'Other'},
    {key = 'junk', title = 'Junk'},
}
P.GEAR_CLASS = {[2] = true, [4] = true}
P.CRAFT_CLASS = {[5] = true, [7] = true, [9] = true}
P.QUALITY = {[0] = {0.62, 0.62, 0.62}, [1] = {1, 1, 1}, [2] = {0.12, 1, 0}, [3] = {0, 0.44, 0.87}, [4] = {0.64, 0.21, 0.93},
             [5] = {1, 0.5, 0}}
local GOLD, GREY, SOFT = {1, 0.82, 0}, {0.45, 0.45, 0.45}, {0.80, 0.83, 0.88}
local CHECK_UP, CHECK_ON = 'Interface\\Buttons\\UI-CheckBox-Up', 'Interface\\Buttons\\UI-CheckBox-Check'

local W = {rows = {}}
-- This vendor visit's lines: entries by stack ("bag:slot"), in the order first seen; kept and binned notes on them.
local S = {entries = {}, order = {}, kept = {}, offset = 0, open = false}
P.sale = S                         -- (never P.state: that is the module's own)

local function money(c)
    c = math.floor(c or 0)
    local g, s, cc = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
    if g > 0 then return string.format('%dg %ds', g, s) end
    if s > 0 then return string.format('%ds %dc', s, cc) end
    return cc .. 'c'
end
local function info(item) return FS.ask('Item data', 'item', FS.game.itemId(item)) or {} end
local function binned(item) return FS.ask('Bags', 'binned', item) == true end

-- SELL-09a: the section a sale line goes in.
function P.sectionOf(e)
    local it = info(e.item)
    if (it.quality or 1) == 0 then return 'junk' end
    if (e.worth or 0) >= P.CHECK_VALUE then return 'check' end
    if P.GEAR_CLASS[it.classId or -1] then return 'gear' end
    if P.CRAFT_CLASS[it.classId or -1] then return 'craft' end
    return 'other'
end

-- SELL-09b: what a rule keeps for good anyway (a tool, the field kit, camp items, the rogue kit, a scroll for the mage...)
-- is not listed in the bin; it stays kept all the same. Kept for good: another claim never sells it.
local function keptForever(item)
    local lists = (FS.ask('Bags', 'lists') or {}).claims or {}
    local id = tostring(FS.game.itemId(item) or item)
    for _, list in pairs(lists) do
        for _, c in ipairs(list) do
            if not c.bin and (tostring(c.item) == tostring(item) or tostring(c.item) == id) then
                for _, n in ipairs(c.never or {}) do if n == 'sell' then return true end end
            end
        end
    end
    return false
end

-- BAG-33: what his bin holds in the bags, one line an item (never on the sale).
function P.binEntries(onSale)
    local by, out = {}, {}
    for bag, c in pairs(FS.ask('Characters', 'bags') or {}) do
        for slot, e in pairs(type(c) == 'table' and c.items or {}) do
            if e.item and binned(e.item) and not onSale[e.item] and not keptForever(e.item) then
                local x = by[e.item]
                if not x then
                    local it = info(e.item)
                    x = {key = 'bin:' .. tostring(e.item), item = e.item, bag = bag, slot = slot, name = it.name, count = 0,
                         worth = 0, unit = it.sellPrice or 0, bin = true}
                    by[e.item] = x
                    out[#out + 1] = x
                end
                x.count = x.count + (e.count or 1)
                x.worth = x.unit * x.count
            end
        end
    end
    table.sort(out, function(a, b) if a.worth ~= b.worth then return a.worth > b.worth end return tostring(a.item) < tostring(b.item) end)
    return out
end

-- Vendor's list in: new stacks join, the ones still held stay where they are (a tick or a keep never moves them), the
-- ones sold leave.
function P.take(list)
    local seen, onSale = {}, {}
    for _, j in ipairs(list or {}) do
        local k = tostring(j.bag) .. ':' .. tostring(j.slot)
        seen[k], onSale[j.item] = true, true
        local e = S.entries[k]
        if not e and S.entries['bin:' .. tostring(j.item)] then
            seen[k] = nil                                               -- taken out of the bin: its bin line says so
        else
            if not e then
                e = {key = k}
                S.entries[k] = e
                S.order[#S.order + 1] = k
            end
            for f, v in pairs(j) do e[f] = v end
        end
    end
    -- a sale line ticked into the bin stays where it is: no second line for it in the bin's section
    for _, e in pairs(S.entries) do if not e.bin and e.item then onSale[e.item] = true end end
    for _, e in ipairs(P.binEntries(onSale)) do
        if not S.entries[e.key] then S.order[#S.order + 1] = e.key end
        S.entries[e.key] = e
        seen[e.key] = true
    end
    -- what left the list: still in the bags (ticked into the bin, kept), it stays; gone from the bags (sold), it leaves
    local held = {}
    for _, c in pairs(FS.ask('Characters', 'bags') or {}) do
        for _, x in pairs(type(c) == 'table' and c.items or {}) do if x.item then held[x.item] = true end end
    end
    local keep = {}
    for _, k in ipairs(S.order) do
        local e = S.entries[k]
        if e and (seen[k] or held[e.item]) then keep[#keep + 1] = k else S.entries[k] = nil end
    end
    S.order = keep
end

-- The lines: the sections in order, each with its header; an empty section is left out. A line's section is fixed the
-- first time it is drawn (a tick never moves it).
function P.lines()
    local by = {}
    for _, k in ipairs(S.order) do
        local e = S.entries[k]
        e.section = e.section or (e.bin and 'bin' or P.sectionOf(e))
        by[e.section] = by[e.section] or {}
        table.insert(by[e.section], e)
    end
    local out = {}
    for _, s in ipairs(P.SECTIONS) do
        local list = by[s.key]
        if list then
            if s.key ~= 'bin' then
                table.sort(list, function(a, b) if (a.worth or 0) ~= (b.worth or 0) then return (a.worth or 0) > (b.worth or 0) end
                    return a.key < b.key end)
            end
            out[#out + 1] = {head = true, section = s.key, title = s.title, list = list}
            for _, e in ipairs(list) do out[#out + 1] = {entry = e} end
        end
    end
    return out
end

-- What a line says it is now: kept this visit, in his bin, or taken out of it.
function P.noteOf(e)
    if e.bin then return (not binned(e.item)) and 'out of your bin' or nil end
    if binned(e.item) then return 'in your bin' end
    if S.kept[e.item] then return 'kept this visit' end
    return nil
end
local function selling(e) return not e.bin and not binned(e.item) and not S.kept[e.item] end

function P.headText(l)
    local n, worth = 0, 0
    for _, e in ipairs(l.list) do
        if l.section == 'bin' then
            if binned(e.item) then n = n + 1 end
        elseif selling(e) then
            n, worth = n + 1, worth + (e.worth or 0)
        end
    end
    if l.section == 'bin' then return string.format('%s · %d kept', l.title, n), '' end
    return string.format('%s · %d', l.title, n), worth > 0 and money(worth) or ''
end

function P.totalText()
    if S.done then return S.done end                                             -- UI-65: the sale's own line
    if S.binOnly then return 'Nothing to sell here' end                         -- SELL-09c
    local n, worth = 0, 0
    for _, k in ipairs(S.order) do
        local e = S.entries[k]
        if selling(e) then n, worth = n + 1, worth + (e.worth or 0) end
    end
    return string.format('Sells %d %s for %s', n, n == 1 and 'stack' or 'stacks', money(worth))
end

------------------------------------------------------------------------------------------------------------ the frame
local function build()
    local f = ui.frame('ForeverSquireSale')
    f:SetSize(P.WIDTH, 64 + P.ROWS * P.ROW_H)
    f:SetPoint('TOPLEFT', ui.root(), 'TOPLEFT', 360, -120)
    local bg = ui.texture(f)
    bg:SetAllPoints()
    bg:SetColorTexture(0.05, 0.07, 0.1, 0.94)
    W.title = ui.text(f, 'normal', P.WIDTH - 16, 1)
    W.title:SetPoint('TOPLEFT', f, 'TOPLEFT', 8, -6)
    W.title:SetText('Sell to the vendor')
    W.hint = ui.text(f, 'small', P.WIDTH - 16, 1)
    W.hint:SetPoint('TOPLEFT', f, 'TOPLEFT', 8, -22)
    W.hint:SetText('A click keeps one this visit; the box keeps it in your holding bin.')
    W.hint:SetTextColor(SOFT[1], SOFT[2], SOFT[3])
    for i = 1, P.ROWS do
        local r = ui.button(f)
        r:SetSize(P.WIDTH - 16, P.ROW_H)
        r:SetPoint('TOPLEFT', f, 'TOPLEFT', 8, -40 - (i - 1) * P.ROW_H)
        r.box = ui.button(r)
        r.box:SetSize(16, 16)
        r.box:SetPoint('LEFT', r, 'LEFT', 0, 0)
        r.box.up = ui.texture(r.box, 'ARTWORK')
        r.box.up:SetAllPoints()
        r.box.up:SetTexture(CHECK_UP)
        r.box.on = ui.texture(r.box, 'OVERLAY')
        r.box.on:SetAllPoints()
        r.box.on:SetTexture(CHECK_ON)
        r.box:SetScript('OnClick', function(self) if self.item then P:announce('bin', self.item) end end)
        r.icon = ui.texture(r, 'ARTWORK')
        r.icon:SetSize(16, 16)
        r.icon:SetPoint('LEFT', r, 'LEFT', 20, 0)
        r.text = ui.text(r, 'small', P.WIDTH - 140, 1)
        r.text:SetPoint('LEFT', r, 'LEFT', 40, 0)
        r.right = ui.text(r, 'small', 90, 1)
        r.right:SetPoint('RIGHT', r, 'RIGHT', -4, 0)
        r:SetScript('OnClick', function(self) if self.entry and not self.entry.bin then P:announce('keep', self.entry.item) end end)
        r:SetScript('OnEnter', function(self)
            local e = self.entry
            if not e then return end
            local lines = {}
            local note = P.noteOf(e)
            if note then lines[#lines + 1] = note end
            if e.bin then lines[#lines + 1] = 'In your holding bin: kept until you untick it (BAG-33)'
            elseif e.why then lines[#lines + 1] = 'Sold because: ' .. tostring(e.why) end
            ui.bagItemTooltip(self, e.bag, e.slot, e.item, lines)
        end)
        r:SetScript('OnLeave', function() ui.hideTooltip() end)
        r:Hide()
        W.rows[i] = r
    end
    W.total = ui.text(f, 'normal', P.WIDTH - 16, 1)
    W.total:SetPoint('BOTTOMLEFT', f, 'BOTTOMLEFT', 8, 6)
    -- SELL-09c: with nothing to sell the window is his holding bin's, closed here (the sale's is closed by the sale)
    W.close = ui.button(f)
    W.close:SetSize(40, 16)
    W.close:SetPoint('TOPRIGHT', f, 'TOPRIGHT', -6, -4)
    W.close.text = ui.text(W.close, 'small')
    W.close.text:SetPoint('RIGHT', W.close, 'RIGHT', 0, 0)
    W.close.text:SetText('Close')
    W.close:SetScript('OnClick', function() S.open = false; f:Hide() end)
    W.close:Hide()
    f:EnableMouseWheel(true)
    f:SetScript('OnMouseWheel', function(_, delta)
        local n = #P.lines()
        S.offset = math.max(0, math.min(math.max(0, n - P.ROWS), S.offset - (delta or 0)))
        P.draw()
    end)
    f:Hide()
    W.frame = f
end

function P.draw()
    if not W.frame then return end
    if not S.open or #S.order == 0 then W.frame:Hide(); return end
    local lines = P.lines()
    S.offset = math.max(0, math.min(S.offset, math.max(0, #lines - P.ROWS)))
    for i, r in ipairs(W.rows) do
        local l = lines[i + S.offset]
        r.entry, r.box.item = nil, nil
        if not l then
            r:Hide()
        elseif l.head then
            local left, right = P.headText(l)
            r.box:Hide()
            r.icon:Hide()
            r.text:SetText(left)
            r.text:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
            r.right:SetText(right)
            r.right:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
            r:Show()
        else
            local e = l.entry
            local it = info(e.item)
            r.entry, r.box.item = e, e.item
            r.box:Show()
            if binned(e.item) then r.box.on:Show() else r.box.on:Hide() end
            local icon = FS.game.itemIcon(FS.game.itemId(e.item))
            if icon then r.icon:SetTexture(icon); r.icon:Show() else r.icon:Hide() end
            local note = e.sold and 'sold' or P.noteOf(e)                                  -- UI-65
            local name = tostring(e.name or it.name or e.item) .. ((e.count or 1) > 1 and (' x' .. e.count) or '')
            r.text:SetText(note and (name .. '  (' .. note .. ')') or name)
            local c = (note and not (e.bin and binned(e.item))) and GREY or P.QUALITY[it.quality or 1] or P.QUALITY[1]
            if note == 'in your bin' then c = GREY end
            if e.sold then c = P.SOLD end
            r.text:SetTextColor(c[1], c[2], c[3])
            r.right:SetText((e.worth or 0) > 0 and money(e.worth) or '')
            r.right:SetTextColor((note and GREY or SOFT)[1], (note and GREY or SOFT)[2], (note and GREY or SOFT)[3])
            r:Show()
        end
    end
    W.total:SetText(P.totalText())
    W.title:SetText(S.binOnly and 'Nothing to sell: your holding bin' or 'Sell to the vendor')        -- SELL-09c
    W.hint:SetText(S.binOnly and 'Untick the box to take it out of your holding bin.'
        or 'A click keeps one this visit; the box keeps it in your holding bin.')
    if S.binOnly then W.close:Show() else W.close:Hide() end
    W.frame:Show()
end

P:listen('Core.ready', build)
-- Vendor's list (and whether his first press has shown it): the window opens on it and follows it
P:listen('Vendor.junk', function(list, listed)
    if not listed or S.done then return end                       -- UI-65: the closing window is not opened again
    S.open, S.binOnly = true, nil
    P.take(list)
    P.draw()
end)
P:listen('Vendor panel.keep', function(item) if S.kept[item] then S.kept[item] = nil else S.kept[item] = true end; P.draw() end)
P:listen('Bags.bin', function() P.draw() end)
-- SELL-09c (11-24: "i just wanted to see what i have on hold and nothing popped up"; rebuilt 12-09: "when i have nothing
-- to sell the list doesn't pop up, i'm trying to remove an item that is checked as saved": ForeverSquire's window opened
-- only on the sale's first press, and with nothing to sell there is no sale): at a vendor with nothing to sell, his
-- holding bin shows by itself, its box still taking an item out; nothing in it either, a line says so.
P.BIN_WAIT = 0.8            -- seconds after the vendor opens, once Vendor has read it (its READ_AFTER; ours)
function P.binAtVendor()
    if S.open or not FS.game.merchantShown() then return false end
    if #(FS.ask('Vendor', 'saleList') or {}) > 0 then return false end           -- its first press shows the list
    if #P.binEntries({}) == 0 then
        FS.game.say('Nothing to sell here, and nothing in your holding bin.')
        return false
    end
    S.open, S.binOnly = true, true
    P.take({})
    P.draw()
    return true
end
P:listen('MERCHANT_SHOW', function() P:after(P.BIN_WAIT, P.binAtVendor, 'bin at vendor') end)
P:listen('MERCHANT_CLOSED', function()
    S.entries, S.order, S.kept, S.offset, S.open, S.done, S.binOnly = {}, {}, {}, 0, false, nil, nil
    if W.frame then W.frame:Hide() end
end)
-- UI-65 (11-30 later: "junk used to disappear as you sold it and then the window would close ... its just so bad and slow
-- and boring"): each stack sold turns green, "sold", and leaves the list P.SOLD_FADE seconds later; once the sale is
-- done the window says what it sold and for how much, and closes P.DONE_CLOSE seconds later.
P.SOLD = {0.25, 0.82, 0.42}
P.SOLD_FADE, P.DONE_CLOSE = 0.6, 1.8
P:listen('Vendor.sold', function(key)
    local e = S.entries[key]
    if not e then return end
    e.sold = true
    P.draw()
    P:after(P.SOLD_FADE, function()
        if S.entries[key] == e then
            S.entries[key] = nil
            for i, k in ipairs(S.order) do if k == key then table.remove(S.order, i) break end end
            if S.open and #S.order > 0 then P.draw() end
        end
    end, 'sold line')
end)
P:listen('Vendor.saleDone', function(n, worth)
    if not (S.open and W.frame) then return end
    S.done = n > 0 and string.format('Sold %d %s for %s', n, n == 1 and 'stack' or 'stacks', money(worth)) or 'Nothing sold'
    if W.total then W.total:SetText(S.done); W.total:SetTextColor(P.SOLD[1], P.SOLD[2], P.SOLD[3]) end
    W.frame:Show()
    P:after(P.DONE_CLOSE, function()
        S.open, S.done = false, nil
        if W.total then W.total:SetTextColor(1, 1, 1) end
        if W.frame then W.frame:Hide() end
    end, 'sale closed')
end)
P:answer('lines', function()
    local out = {}
    for _, l in ipairs(P.lines()) do
        if l.head then out[#out + 1] = {head = true, text = (P.headText(l))}
        else out[#out + 1] = {item = l.entry.item, section = l.entry.section, note = P.noteOf(l.entry), bin = l.entry.bin} end
    end
    return out
end)

------------------------------------------------------------------------------------------------------ the mail list
-- MAIL-20, MAIL-20a (11-29: "what happened to the mail send window for each mail we mail out to different
-- characters?"): the first send of a mailbox visit shows every letter: who, each stack (icon, name in its quality's
-- colour, count, worth) and the gold. A click takes a stack out for the town visit, greyed in place; a second click puts
-- it back. The next press sends. Nothing moves until the mailbox closes (but what was sent).
local Q = FS.module('Mail panel', {
    job = 'Shows the letters before they go; a click takes a stack out for this town visit.',
})
local MW = {rows = {}}
local MS = {entries = {}, order = {}, open = false, offset = 0}
Q.mail = MS                              -- (never Q.state: that is the module's own)

local function worthOf(item, n)
    local w = FS.ask('House prices', 'worth', tostring(item)) or (info(item).sellPrice or 0)
    return math.floor((tonumber(w) or 0) * (n or 1))
end
local function skipped(item) return FS.ask('Mail', 'isSkipped', item) == true end

-- Mail's letters in: new stacks join under their receiver, the ones taken out stay (greyed), the ones sent leave.
function Q.take(letters)
    local seen = {}
    for _, L in ipairs(letters or {}) do
        for _, p in ipairs(L.parts or {}) do
            local k = tostring(p.bag) .. ':' .. tostring(p.slot)
            seen[k] = true
            if not MS.entries[k] then MS.order[#MS.order + 1] = k end
            MS.entries[k] = {key = k, to = L.name, item = p.item, bag = p.bag, slot = p.slot, count = p.count, why = p.why,
                             worth = worthOf(p.item, p.count)}
        end
        if L.money and L.money > 0 then
            local k = 'gold:' .. tostring(L.name)
            seen[k] = true
            if not MS.entries[k] then MS.order[#MS.order + 1] = k end
            MS.entries[k] = {key = k, to = L.name, gold = L.money}
        end
    end
    local held = {}
    for bag, c in pairs(FS.ask('Characters', 'bags') or {}) do
        for slot in pairs(type(c) == 'table' and c.items or {}) do held[tostring(bag) .. ':' .. tostring(slot)] = true end
    end
    local keep = {}
    for _, k in ipairs(MS.order) do
        local e = MS.entries[k]
        -- taken out (still in the bags) it stays; sent (gone from its slot), it leaves
        if e and (seen[k] or (e.item and held[k] and skipped(e.item))) then keep[#keep + 1] = k else MS.entries[k] = nil end
    end
    MS.order = keep
end

function Q.lines()
    local by, tos = {}, {}
    for _, k in ipairs(MS.order) do
        local e = MS.entries[k]
        if not by[e.to] then by[e.to] = {}; tos[#tos + 1] = e.to end
        table.insert(by[e.to], e)
    end
    local out = {}
    for _, to in ipairs(tos) do
        local list = by[to]
        table.sort(list, function(a, b)
            if (a.gold ~= nil) ~= (b.gold ~= nil) then return a.gold ~= nil end
            if (a.worth or 0) ~= (b.worth or 0) then return (a.worth or 0) > (b.worth or 0) end
            return a.key < b.key
        end)
        out[#out + 1] = {head = true, to = to, list = list}
        for _, e in ipairs(list) do out[#out + 1] = {entry = e} end
    end
    return out
end

function Q.headText(l)
    local n, gold = 0, 0
    for _, e in ipairs(l.list) do
        if e.gold then gold = gold + e.gold elseif not skipped(e.item) then n = n + 1 end
    end
    return string.format('To %s: %d %s%s', tostring(l.to), n, n == 1 and 'stack' or 'stacks', gold > 0 and (' and ' .. money(gold)) or ''),
        n > 0 and (money(n * FS.game.STAMP) .. ' postage') or ''
end

function Q.totalText()
    local letters, n, gold = {}, 0, 0
    for _, k in ipairs(MS.order) do
        local e = MS.entries[k]
        if e.gold then gold = gold + e.gold; letters[e.to] = true
        elseif not skipped(e.item) then n = n + 1; letters[e.to] = true end
    end
    local l = 0
    for _ in pairs(letters) do l = l + 1 end
    return string.format('%d %s, %d %s%s; postage %s', l, l == 1 and 'letter' or 'letters', n, n == 1 and 'stack' or 'stacks',
        gold > 0 and (', ' .. money(gold)) or '', money(n * FS.game.STAMP))
end

local function buildMail()
    local f = ui.frame('ForeverSquireMailList')
    f:SetSize(P.WIDTH, 64 + P.ROWS * P.ROW_H)
    f:SetPoint('TOPLEFT', ui.root(), 'TOPLEFT', 360, -120)
    local bg = ui.texture(f)
    bg:SetAllPoints()
    bg:SetColorTexture(0.05, 0.07, 0.1, 0.94)
    MW.title = ui.text(f, 'normal', P.WIDTH - 16, 1)
    MW.title:SetPoint('TOPLEFT', f, 'TOPLEFT', 8, -6)
    MW.title:SetText('Mail to send')
    MW.hint = ui.text(f, 'small', P.WIDTH - 16, 1)
    MW.hint:SetPoint('TOPLEFT', f, 'TOPLEFT', 8, -22)
    MW.hint:SetText('A click keeps a stack back for this town visit; a second click puts it back.')
    MW.hint:SetTextColor(SOFT[1], SOFT[2], SOFT[3])
    for i = 1, P.ROWS do
        local r = ui.button(f)
        r:SetSize(P.WIDTH - 16, P.ROW_H)
        r:SetPoint('TOPLEFT', f, 'TOPLEFT', 8, -40 - (i - 1) * P.ROW_H)
        r.icon = ui.texture(r, 'ARTWORK')
        r.icon:SetSize(16, 16)
        r.icon:SetPoint('LEFT', r, 'LEFT', 12, 0)
        r.text = ui.text(r, 'small', P.WIDTH - 140, 1)
        r.text:SetPoint('LEFT', r, 'LEFT', 32, 0)
        r.right = ui.text(r, 'small', 100, 1)
        r.right:SetPoint('RIGHT', r, 'RIGHT', -4, 0)
        r:SetScript('OnClick', function(self) if self.entry and self.entry.item then Q:announce('skip', self.entry.item) end end)
        r:SetScript('OnEnter', function(self)
            local e = self.entry
            if not (e and e.item) then return end
            local lines = {}
            if skipped(e.item) then lines[#lines + 1] = 'kept back this town visit' end
            if e.why then lines[#lines + 1] = 'Why: ' .. tostring(e.why) end
            ui.bagItemTooltip(self, e.bag, e.slot, e.item, lines)
        end)
        r:SetScript('OnLeave', function() ui.hideTooltip() end)
        r:Hide()
        MW.rows[i] = r
    end
    MW.total = ui.text(f, 'normal', P.WIDTH - 16, 1)
    MW.total:SetPoint('BOTTOMLEFT', f, 'BOTTOMLEFT', 8, 6)
    f:EnableMouseWheel(true)
    f:SetScript('OnMouseWheel', function(_, delta)
        MS.offset = math.max(0, math.min(math.max(0, #Q.lines() - P.ROWS), MS.offset - (delta or 0)))
        Q.draw()
    end)
    f:Hide()
    MW.frame = f
end

function Q.draw()
    if not MW.frame then return end
    if not MS.open or #MS.order == 0 then MW.frame:Hide(); return end
    local lines = Q.lines()
    MS.offset = math.max(0, math.min(MS.offset, math.max(0, #lines - P.ROWS)))
    for i, r in ipairs(MW.rows) do
        local l = lines[i + MS.offset]
        r.entry = nil
        if not l then
            r:Hide()
        elseif l.head then
            local left, right = Q.headText(l)
            r.icon:Hide()
            r.text:SetText(left)
            r.text:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
            r.right:SetText(right)
            r.right:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
            r:Show()
        else
            local e = l.entry
            r.entry = e
            if e.gold then
                r.icon:Hide()
                r.text:SetText('Gold')
                r.text:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
                r.right:SetText(money(e.gold))
                r.right:SetTextColor(SOFT[1], SOFT[2], SOFT[3])
            else
                local it = info(e.item)
                local icon = FS.game.itemIcon(FS.game.itemId(e.item))
                if icon then r.icon:SetTexture(icon); r.icon:Show() else r.icon:Hide() end
                local out = skipped(e.item)
                local name = tostring(it.name or e.item) .. ((e.count or 1) > 1 and (' x' .. e.count) or '')
                r.text:SetText(e.sent and (name .. '  (sent)') or out and (name .. '  (kept back)') or name)   -- UI-65
                local c = e.sent and P.SOLD or out and GREY or P.QUALITY[it.quality or 1] or P.QUALITY[1]
                r.text:SetTextColor(c[1], c[2], c[3])
                r.right:SetText((e.worth or 0) > 0 and money(e.worth) or '')
                local rc = out and GREY or SOFT
                r.right:SetTextColor(rc[1], rc[2], rc[3])
            end
            r:Show()
        end
    end
    MW.total:SetText(MS.done or Q.totalText())
    MW.frame:Show()
end

Q:listen('Core.ready', buildMail)
Q:listen('Mail.shown', function(letters)
    if MS.done then return end                                    -- UI-65: the closing window is not opened again
    MS.open = true; Q.take(letters); Q.draw()
end)
Q:listen('Mail.skip', function() Q.draw() end)
Q:listen('Mail.closed', function()
    MS.entries, MS.order, MS.open, MS.offset, MS.done = {}, {}, false, 0, nil
    if MW.frame then MW.frame:Hide() end
end)
-- UI-65 (11-30 later: "mail would give a description window of what it would send to each player ... its just so bad and
-- slow and boring"): each letter sent turns its lines green, "sent", and they leave a moment later; once every letter is
-- out the window says how many went, and closes.
local function removeEntry(k)
    MS.entries[k] = nil
    for i, x in ipairs(MS.order) do if x == k then table.remove(MS.order, i) break end end
end
Q:listen('Mail.sent', function(letter)
    if not MS.open then return end
    local keys = {}
    for _, p in ipairs(letter and letter.parts or {}) do keys[#keys + 1] = tostring(p.bag) .. ':' .. tostring(p.slot) end
    if letter and letter.money then keys[#keys + 1] = 'gold:' .. tostring(letter.name) end
    for _, k in ipairs(keys) do if MS.entries[k] then MS.entries[k].sent = true end end
    Q.draw()
    Q:after(P.SOLD_FADE, function()
        for _, k in ipairs(keys) do if MS.entries[k] and MS.entries[k].sent then removeEntry(k) end end
        if MS.open and #MS.order > 0 then Q.draw() end
    end, 'sent lines')
end)
Q:listen('Mail.allSent', function(n)
    if not (MS.open and MW.frame) then return end
    MS.done = string.format('Sent %d %s', n, n == 1 and 'letter' or 'letters')
    MW.total:SetText(MS.done)
    MW.total:SetTextColor(P.SOLD[1], P.SOLD[2], P.SOLD[3])
    MW.frame:Show()
    Q:after(P.DONE_CLOSE, function()
        MS.open, MS.done = false, nil
        MW.total:SetTextColor(1, 1, 1)
        MW.frame:Hide()
    end, 'mail closed')
end)
Q:answer('lines', function()
    local out = {}
    for _, l in ipairs(Q.lines()) do
        if l.head then out[#out + 1] = {head = true, text = (Q.headText(l))}
        else out[#out + 1] = {item = l.entry.item, gold = l.entry.gold, out = l.entry.item and skipped(l.entry.item) or nil} end
    end
    return out
end)
