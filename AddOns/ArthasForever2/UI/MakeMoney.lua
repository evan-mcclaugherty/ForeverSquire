-- MakeMoney: the big window's Make Money tab (UI-28), registered through NS.WindowTabs (docs/history/BUILD-E.md). Four
-- lanes, each ranked inside itself (MONEY-15, 11-19 after the auction house analysis): farming and gathering (with the
-- materials rising this week, FARM-38), reselling vendor stock (AH-61a), crafting to sell (PROF-43a), and the house's
-- dips last (AH-58). "Go farm" is always one button (MONEY-16), beside the farm session's start/stop (FARM-04).
-- Prices line up in columns, counts are short. Our own look, like the companion's and Settings'.
-- The page is a list of lines (MM.lines, also /af money and the tests); the frame only draws them, and a
-- click never takes a line away: a skipped flip stays, greyed, with its undo (UI-06).
local _, NS = ...
local G, U = NS.Game, NS.U
local MM = {}
NS.MakeMoney = MM

MM.LINE_H = 18
MM.MAX_LINES = 28
MM.COL_W = 78
MM.COLS = 4
MM.CACHE = 5                 -- seconds the farm and craft lists are kept between two redraws (ours)
MM.NEEDS_SHOWN = 8
MM.SOURCES_SHOWN = 4

local GOLD, INK, SOFT, GREY = {1, 0.82, 0}, {1, 1, 1}, {0.80, 0.83, 0.88}, {0.50, 0.50, 0.50}
local GREEN = {0.45, 0.85, 0.45}
local LIT = {bg = {0.62, 0.46, 0.12}, text = {1, 0.96, 0.82}}
local PLAIN = {bg = {0.13, 0.145, 0.175}, text = {0.9, 0.9, 0.92}}
MM.LIT, MM.PLAIN = LIT, PLAIN

local function money(c) return U.money(c) end
local function store() return NS.store end
local function me() return G.charKey() end

-- Short counts (236k) and short gold (2g 15s, never coppers past a gold).
function MM.count(n)
    n = math.floor(n or 0)
    if n >= 1000000 then return (string.format('%.1fm', n / 1000000):gsub('%.0m$', 'm')) end
    if n >= 10000 then return math.floor(n / 1000 + 0.5) .. 'k' end
    return tostring(n)
end
function MM.gold(c)
    c = math.floor((c or 0) + 0.5)
    local neg = c < 0
    if neg then c = -c end
    local text
    if c >= 10000 then
        local g, s = math.floor(c / 10000), math.floor(c / 100) % 100
        text = g .. 'g' .. (s > 0 and (' ' .. s .. 's') or '')
    else
        text = money(c)
    end
    return (neg and '-' or '') .. text
end

---------------------------------------------------------------------------------------------------
-- State: what is open, skipped and picked on the page (never on a frame, Q-UI-03).

MM.state = {open = {}, skipped = {}, cache = {}}
local S = MM.state

local function cached(name, fn)
    local c = S.cache[name]
    local t = G.clock()
    local rev = NS.planRev or -1
    if c and c.rev == rev and t - c.at < MM.CACHE then return c.v end
    local ok, v = pcall(fn)
    if not ok then v = {error = tostring(v)} end
    S.cache[name] = {v = v, at = t, rev = rev}
    return v
end
function MM.forget() S.cache = {} end

---------------------------------------------------------------------------------------------------
-- Flips (AH-58, AH-61): this character's flip wants in the plan, with what the plan gives each.

function MM.flips()
    local plan = NS.plan
    local out = {}
    local char = me()
    for _, w in ipairs(plan and plan.wants or {}) do
        if w.char == char and w.flip then
            local src = w.sources and w.sources[1]
            local n, cost = 0, 0
            for _, s in ipairs(w.sources or {}) do
                if not s.waiting then n, cost = n + (s.count or 0), cost + (s.cost or 0) end
            end
            local profit = 0
            if n > 0 then profit = math.floor(n * (w.resale or 0) - cost) end
            out[#out + 1] = {item = w.flip, kind = w.flipKind, want = w, count = n > 0 and n or w.count, cost = cost,
                unit = n > 0 and math.floor(cost / n + 0.5) or (w.units and w.units[1] and w.units[1].price) or 0,
                usual = w.usual, profit = profit, ready = n > 0, src = src}
        end
    end
    return out
end

-- A click skips a flip for this visit (round 7, item 2), and a second click takes the skip back.
function MM.skipFlip(item)
    item = tostring(item)
    local H = NS.House
    if S.skipped[item] then
        S.skipped[item] = nil
        local v = U.copy(store():get('houseVisit', me()) or {})
        if v.passed and v.passed[item] and v.passed[item].why == MM.SKIP_WHY then
            v.passed[item] = nil
            store():set('houseVisit', me(), v)
        end
    else
        for _, f in ipairs(MM.flips()) do if f.item == item then S.skipped[item] = f end end
        if H and H.pass then H.pass('buy', item, MM.SKIP_WHY) end
    end
    MM.refresh()
end
MM.SKIP_WHY = 'skipped on the Make Money tab'

---------------------------------------------------------------------------------------------------
-- The lines.

local function name(item)
    local info = store() and store():get('iteminfo', tostring(U.itemId(item)))
    return info and info.name or U.itemName(item)
end

local function head(out, text, cols) out[#out + 1] = {kind = 'head', text = text, cols = cols} end
local function note(out, text) out[#out + 1] = {kind = 'note', text = text} end

-- AH-61a: vendor stock to resell, each with its vendor and where.
function MM.vendorLines(out)
    head(out, 'Resell vendor stock', {'Each', 'House', 'Profit'})
    local n = 0
    for _, f in ipairs(MM.flips()) do
        if f.kind == 'vendor' then
            n = n + 1
            local w = f.want or {}
            local at = w.vendorName and (' at ' .. tostring(w.vendorName) .. (w.flipWhere and (', ' .. tostring(w.flipWhere)) or '')) or ''
            out[#out + 1] = {kind = 'row', item = f.item,
                text = string.format('%s %s%s%s', MM.count(f.count), name(f.item), at, w.limited and ' (limited)' or ''),
                cols = {MM.gold(f.unit), MM.gold(f.usual or 0), f.ready and ('+' .. MM.gold(f.profit)) or 'waits'},
                grey = not f.ready, click = function() MM.skipFlip(f.item) end, tip = w.why}
        end
    end
    if n == 0 then note(out, 'No vendor stock pays to resell on the prices we have.') end
end

-- FARM-38: the materials his gatherers can gather that rose this week.
function MM.rising()
    return cached('rising', function()
        local ctx = NS.Farming and NS.Farming.ctx() or nil
        if not (ctx and NS.Farm and NS.Farm.rising) then return {} end
        return NS.Farm.rising(ctx, me())
    end)
end

function MM.flipLines(out)
    head(out, 'Flip at the house (dips)', {'Each', 'Usually', 'Profit'})
    local list = {}
    for _, f in ipairs(MM.flips()) do if f.kind ~= 'vendor' then list[#list + 1] = f end end
    local shown = {}
    for _, f in ipairs(list) do
        shown[f.item] = true
        out[#out + 1] = {kind = 'row', item = f.item,
            text = string.format('%s %s%s', MM.count(f.count), name(f.item), f.kind == 'vendor' and ' (vendor)' or ''),
            cols = {MM.gold(f.unit), MM.gold(f.usual or 0), f.ready and ('+' .. MM.gold(f.profit)) or 'waits'},
            grey = not f.ready, click = function() MM.skipFlip(f.item) end,
            tip = f.want and f.want.why}
    end
    for _, item in ipairs(U.keys(S.skipped)) do
        local f = S.skipped[item]
        if not shown[item] then
            out[#out + 1] = {kind = 'row', item = item, grey = true,
                text = string.format('%s %s: skipped this visit (click to undo)', MM.count(f.count), name(item)),
                cols = {MM.gold(f.unit), MM.gold(f.usual or 0), ''}, click = function() MM.skipFlip(item) end}
        end
    end
    if #list == 0 and not next(S.skipped) then
        local open = NS.House and NS.House.open
        note(out, open and 'No flips here now: nothing sells fast at a dip.' or 'Flips show at the auction house, on its own prices.')
    end
end

-- Craft to sell (PROF-41): the account's ten best and five not learned, each level a column.
function MM.board()
    return cached('board', function()
        local ctx = NS.Farming and NS.Farming.ctx() or nil
        if not (ctx and NS.Earn) then return {rows = {}, learn = {}} end
        local ball = NS.Earn.ballOf(NS.plan, me()) or NS.Earn.spare(ctx)
        return NS.Earn.board(ctx, ball)
    end)
end

local function short(c) return NS.Planner.short(c) end

function MM.pickedCraft(char)
    local p = store() and store():get('moneyPick', char)
    return type(p) == 'table' and p or nil
end

function MM.craftLines(out)
    head(out, 'Craft to sell', {'Buy all', 'Make parts', 'Also gather', 'Today'})
    local b = MM.board()
    if b.error then note(out, 'The craft list failed: ' .. b.error); return end
    local function row(r, learn)
        local pick = MM.pickedCraft(r.char)
        local picked = pick and pick.item == r.item and pick.spell == r.spell
        local cols, clicks, lit = {}, {}, {}
        for i = 1, 3 do
            local lv = r.levels[i]
            cols[i] = lv and (MM.gold(lv.profit)) or '-'
            clicks[i] = lv and not learn and function()
                if picked and pick.level == i then NS.Farming.unpickCraft(r.char) else NS.Farming.pickCraft(r, i) end
                MM.forget(); MM.refresh()
            end or nil
            lit[i] = picked and pick.level == i or nil
        end
        cols[4] = MM.gold(r.today)
        local text = string.format('%s (%s, %s)', tostring(r.name), short(r.char), tostring(r.prof))
        if learn and r.learn then
            text = text .. ': learn for ' .. MM.gold(r.learn.cost or 0)
        end
        out[#out + 1] = {kind = 'row', item = r.item, text = text, cols = cols, colClick = clicks, lit = lit,
            tip = string.format('%d a batch; %s gold in at the best level; your gold covers %d now (PROF-43b)', r.batch or 1,
                MM.gold(r.levels[r.best or 1] and r.levels[r.best or 1].gold or 0),
                r.levels[r.best or 1] and r.levels[r.best or 1].afford or 0)}
    end
    for _, r in ipairs(b.rows or {}) do row(r, false) end
    if #(b.rows or {}) == 0 then note(out, 'No recipe you know makes at least 1s a craft at today\'s prices.') end
    if #(b.learn or {}) > 0 then
        note(out, 'Not learned yet:')
        for _, r in ipairs(b.learn) do row(r, true) end
    end
end

-- Farming: "Go farm" and the session, what we need to farm (FARM-01), spots for gold (FARM-07).
function MM.spots()
    return cached('spots', function()
        if not NS.Farming then return {} end
        local list = NS.Farming.spots()
        return list
    end)
end
function MM.needs()
    return cached('needs', function()
        if not (NS.Farming and NS.plan) then return {} end
        return NS.Farm.needs(NS.plan, me(), NS.Farming.ctx(), NS.Farming.records())
    end)
end

function MM.farmLines(out)
    local FG = NS.Farming
    head(out, 'Farm')
    local session = FG and FG.session()
    local buttons = {{label = 'Go farm', click = function() if FG then FG.goFarm(); MM.refresh() end end}}  -- MONEY-16
    if NS.RunPlanner then buttons[#buttons + 1] = {label = 'Plan a run', click = function() NS.RunPlanner.show() end} end  -- FARM-31
    if session then
        local s = FG.sofar()
        buttons[#buttons + 1] = {label = 'Stop session', lit = true, click = function() FG.stop('stopped'); MM.refresh() end}
        out[#out + 1] = {kind = 'buttons', buttons = buttons,
            text = string.format('Farming %d min: loot worth about %s, %s in coin', s.minutes, money(s.worth), money(s.coin))}
    else
        buttons[#buttons + 1] = {label = 'Start session', click = function() if FG then FG.start(); MM.refresh() end end}
        local last = store() and store().db.farmLast
        out[#out + 1] = {kind = 'buttons', buttons = buttons,
            text = (type(last) == 'table' and last.char == me()) and ('Last: ' .. tostring(last.minutes) .. ' min, ' .. money((last.worth or 0) + (last.coin or 0)))
                or 'No farm session running'}
    end
    local pick = FG and FG.picked()
    if pick then
        out[#out + 1] = {kind = 'row', lit = {true}, text = 'Picked: ' .. tostring(pick.label), cols = {'', '', '', 'unpick'},
            colClick = {nil, nil, nil, function() FG.unpick(); MM.refresh() end}}
    end
    -- FARM-38: what is rising this week that he gathers
    local rising = MM.rising()
    if not rising.error and #rising > 0 then
        head(out, 'Rising this week: worth gathering', {'Now', 'Week ago', 'A day'})
        for i, r in ipairs(rising) do
            if i > 5 then break end
            out[#out + 1] = {kind = 'row', item = r.item, text = string.format('%s (%s in %s)', name(r.item), tostring(r.place.name), tostring(r.place.zone)),
                cols = {MM.gold(r.now), MM.gold(r.before), MM.count(r.perDay)}}
        end
    end
    -- FARM-01: what the plans need farmed, apart from farming for gold
    local needs = MM.needs()
    head(out, 'What we need to farm', {'', '', 'Minutes'})
    if needs.error then note(out, 'The list failed: ' .. needs.error)
    elseif #needs == 0 then note(out, 'Nothing: your plans buy or make what they need.') end
    for i, e in ipairs(needs.error and {} or needs) do
        if i > MM.NEEDS_SHOWN then note(out, (#needs - MM.NEEDS_SHOWN) .. ' more'); break end
        local open = S.open[e.item]
        local who = #e.forChars > 0 and (' for ' .. short(e.forChars[1])) or ''
        local srcs = open and FG and FG.where(e.item, e.count) or nil
        out[#out + 1] = {kind = 'row', item = e.item, text = (open and '- ' or '+ ') .. MM.count(e.count) .. ' ' .. name(e.item) .. who,
            cols = {'', '', ''}, tip = e.why,
            click = function() S.open[e.item] = not S.open[e.item] or nil; MM.refresh() end}
        -- FARM-14: where it comes from, as rows under it; a click picks it (FARM-13)
        for j, src in ipairs(srcs or {}) do
            if j > MM.SOURCES_SHOWN then break end
            local p = pick and pick.kind == 'item' and pick.item == e.item and pick.label == src.text
            out[#out + 1] = {kind = 'sub', text = src.text .. (src.recent and ' (you, just now)' or (src.measured and ' (your loot)' or '')),
                cols = {'', '', src.minutes and tostring(math.floor(src.minutes + 0.5)) or ''}, lit = p and {true} or nil,
                grey = src.far or src.hint or nil,
                click = (not src.hint) and function()
                    if p then FG.unpick() else FG.pickNeed(e, src) end
                    MM.refresh()
                end or nil}
        end
    end
    -- FARM-07..12: spots for gold, silver an hour with the trip counted; guesses and measured told apart (FARM-10)
    head(out, 'Farm for gold', {'An hour', 'Trip', ''})
    local spots = MM.spots()
    if spots.error then note(out, 'The list failed: ' .. spots.error)
    elseif #spots == 0 then note(out, 'Nothing in your range sells well enough, by the guide or your own loot.') end
    for i, r in ipairs(spots.error and {} or spots) do
        if i > NS.Farm.TOP then break end
        local p = pick and pick.kind == 'spot' and pick.key == r.key
        local mark = r.estimate and ' (guide)' or ''
        if r.underGuide then mark = mark .. ' (drops ' .. name(r.underGuide) .. ' less than the guide)' end
        out[#out + 1] = {kind = 'row', text = r.label .. mark, lit = p and {true} or nil, grey = nil,
            cols = {(r.estimate and '~' or '') .. MM.gold(r.perHour), r.trip and (r.trip < 1 and 'here' or (math.floor(r.trip + 0.5) .. ' min')) or '', ''},
            click = function() if p then FG.unpick() else FG.pickSpot(r, true) end; MM.refresh() end}   -- ROUTE-12c
    end
    -- PROF-04b, FARM-26: the fisherman behind the pace fishes; the best water for its skill
    local ctx = FG and FG.ctx()
    local fish = ctx and NS.Gather and NS.Gather.fishing and NS.Gather.fishing(ctx)
    if fish and fish.gap and fish.gap > 0 then
        note(out, string.format('Go fish: Fishing %d, the pace %d%s', fish.rank, fish.target,
            fish.zone and (': the water in ' .. fish.zone .. ' suits your skill') or ''))
    end
end

-- MONEY-29 (11-24: "i just need to get excited about opportunities to MAKE MONEY!"; "Make money A"): the board's facts.
-- {easiest, quickest, most = {gold, what, where, kind, act}, house = {posts, postValue, flips, buys, top = {flips}},
--  crafts = {{prof, best = row or nil}}, farms = {spots}, ball}
MM.FARM_BARS, MM.HOUSE_TOP = 4, 3
MM.CRAFT_LINES, MM.CRAFT_LINE_H = 6, 18      -- MONEY-29b (11-25 audit): a line for each of the six crafts (was: 4)
function MM.summary()
    local out = {house = {posts = 0, postValue = 0, flips = 0, top = {}}, crafts = {}, farms = {}}
    local plan = NS.plan
    out.ball = plan and NS.Earn and NS.Earn.ballOf(plan, me()) or nil
    local spots = MM.spots()
    if spots.error then spots = {} end
    local best, easy
    for _, r in ipairs(spots) do
        if (r.perHour or 0) > 0 then
            if not best or r.perHour > best.perHour then best = r end
            if (r.kind == 'herb' or r.kind == 'mine') and (not easy or r.perHour > easy.perHour) then easy = r end
        end
    end
    local function spotCard(r)
        if not r then return nil end
        local trip = r.trip and (r.trip < 1 and 'here' or (math.floor(r.trip + 0.5) .. ' min away')) or nil
        return {gold = MM.gold(r.perHour), per = 'an hour', what = r.label, where = trip, kind = 'spot', spot = r,
            guess = r.estimate or nil}
    end
    out.easiest, out.most = spotCard(easy), spotCard(best)
    -- the house: flips ready, the next visit's posts
    local flips = {}
    for _, f in ipairs(MM.flips()) do
        out.house.flips = out.house.flips + 1
        if f.ready and (f.profit or 0) > 0 then flips[#flips + 1] = f end
    end
    table.sort(flips, function(a, b) return (a.profit or 0) > (b.profit or 0) end)
    for i = 1, math.min(MM.HOUSE_TOP, #flips) do out.house.top[i] = flips[i] end
    for _, st in pairs(plan and plan.stacks or {}) do
        local h = st.stack
        if h and h.char == me() then
            for _, part in ipairs(st.parts or {}) do
                if part.fate == 'sell' and not part.waiting then
                    out.house.posts = out.house.posts + 1
                    out.house.postValue = out.house.postValue + (tonumber(part.value) or 0)
                end
            end
        end
    end
    if flips[1] then
        local f = flips[1]
        out.quickest = {gold = '+' .. MM.gold(f.profit), per = 'now', what = 'Flip ' .. MM.count(f.count) .. ' ' .. name(f.item),
            where = 'At the house', kind = 'flip'}
    elseif out.house.posts > 0 and out.house.postValue > 0 then
        out.quickest = {gold = MM.gold(out.house.postValue), per = 'to post', what = 'Post ' .. out.house.posts .. ' stacks',
            where = 'Your next house visit', kind = 'post'}
    end
    -- crafting: each profession one line
    local b = MM.board()
    local byProf = {}
    for _, r in ipairs(not b.error and b.rows or {}) do
        local lv = r.levels and r.levels[r.best or 1]
        local profit = lv and lv.profit or 0
        if not byProf[r.prof] or profit > byProf[r.prof].profit then byProf[r.prof] = {row = r, profit = profit} end
    end
    local profs = {}
    for _, key in ipairs(NS.store and NS.U.keys(NS.store.db.facts.skills or {}) or {}) do
        for prof in pairs(NS.store:get('skills', key) or {}) do
            if NS.Prof and NS.Prof.CRAFTS and NS.Prof.CRAFTS[prof] then profs[prof] = true end
        end
    end
    for prof in pairs(byProf) do profs[prof] = true end
    for _, prof in ipairs(NS.U.keys(profs)) do out.crafts[#out.crafts + 1] = {prof = prof, best = byProf[prof]} end
    table.sort(out.crafts, function(a, b2)
        if (a.best ~= nil) ~= (b2.best ~= nil) then return a.best ~= nil end
        return a.prof < b2.prof
    end)
    -- farming: the best spots as bars
    local sorted = {}
    for _, r in ipairs(spots) do if (r.perHour or 0) > 0 then sorted[#sorted + 1] = r end end
    table.sort(sorted, function(a, b2) return a.perHour > b2.perHour end)
    for i = 1, math.min(MM.FARM_BARS, #sorted) do out.farms[i] = sorted[i] end
    return out
end

function MM.lines()
    local out = {}
    local plan = NS.plan
    local ball = plan and NS.Earn and NS.Earn.ballOf(plan, me())
    out[#out + 1] = {kind = 'note', text = ball and ('Gold to work with: ' .. MM.gold(ball)) or 'Getting your plan ready'}
    MM.farmLines(out)
    MM.vendorLines(out)
    MM.craftLines(out)
    MM.flipLines(out)
    return out
end

-- The page as text: each line and its columns (the tests, /af money).
function MM.text()
    local t = {}
    for _, l in ipairs(MM.lines()) do
        local s = l.text or ''
        if l.buttons then
            local b = {}
            for _, x in ipairs(l.buttons) do b[#b + 1] = '[' .. x.label .. ']' end
            s = table.concat(b, ' ') .. ' ' .. s
        end
        if l.cols then
            local c = {}
            for _, x in ipairs(l.cols) do if x ~= '' then c[#c + 1] = x end end
            if #c > 0 then s = s .. ' | ' .. table.concat(c, ' | ') end
        end
        if l.grey then s = s .. ' (grey)' end
        t[#t + 1] = s
    end
    return table.concat(t, '\n')
end

---------------------------------------------------------------------------------------------------
-- The frame: a plain dark page, a line a fact; prices in fixed columns on the right; the wheel scrolls.

local W = {lines = {}}
MM.widgets = W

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

MM.HEAD_H = 34
MM.BLUE, MM.CARD_GREEN, MM.CARD_BLUE, MM.CARD_GOLD = {0.46, 0.72, 0.88}, {0.24, 0.35, 0.21}, {0.21, 0.33, 0.40}, {0.54, 0.45, 0.19}
local function box(parent, edge)
    local f = CreateFrame('Frame', nil, parent)
    local bg = f:CreateTexture(nil, 'BACKGROUND')
    bg:SetAllPoints()
    bg:SetColorTexture(0.085, 0.095, 0.08, 1)
    f.edges = {}
    for _, side in ipairs({'TOP', 'BOTTOM', 'LEFT', 'RIGHT'}) do
        local t = f:CreateTexture(nil, 'BORDER')
        t:SetColorTexture(edge[1], edge[2], edge[3], 1)
        if side == 'TOP' or side == 'BOTTOM' then
            t:SetPoint(side .. 'LEFT'); t:SetPoint(side .. 'RIGHT'); t:SetHeight(1)
        else
            t:SetPoint('TOP' .. side); t:SetPoint('BOTTOM' .. side); t:SetWidth(1)
        end
        f.edges[#f.edges + 1] = t
    end
    return f
end
local function button(parent, label, lit)
    local b = CreateFrame('Button', nil, parent)
    b:SetHeight(26)
    local bg = b:CreateTexture(nil, 'BACKGROUND')
    bg:SetAllPoints()
    local look = lit and LIT or PLAIN
    bg:SetColorTexture(look.bg[1], look.bg[2], look.bg[3], 1)
    local t = words(b, 12, look.text)
    t:SetPoint('CENTER')
    t:SetJustifyH('CENTER')
    t:SetText(label)
    b.t, b.bg = t, bg
    return b
end
MM.button = button
-- MONEY-29: a card: its label, its gold big, what and where, one button.
local function card(parent, labelText, labelColor, edge)
    local c = box(parent, edge)
    c.label = words(c, 12, labelColor); c.label:SetPoint('TOPLEFT', 12, -10); c.label:SetText(labelText)
    c.gold = words(c, 22, GOLD); c.gold:SetPoint('TOPLEFT', 12, -30)
    c.per = words(c, 12, SOFT); c.per:SetPoint('LEFT', c.gold, 'RIGHT', 6, -2)
    c.what = words(c, 13, INK); c.what:SetPoint('TOPLEFT', 12, -60); c.what:SetPoint('RIGHT', c, 'RIGHT', -10, 0)
    c.where = words(c, 11, SOFT); c.where:SetPoint('TOPLEFT', 12, -78); c.where:SetPoint('RIGHT', c, 'RIGHT', -10, 0)
    c.btn = button(c, '', false)
    c.btn:SetPoint('BOTTOMLEFT', 10, 10); c.btn:SetPoint('BOTTOMRIGHT', -10, 10)
    return c
end
function MM.buildBoard(f)
    local B = {}
    B.frame = CreateFrame('Frame', nil, f)
    B.frame:SetPoint('TOPLEFT', f, 'TOPLEFT', 10, -MM.HEAD_H)
    B.frame:SetPoint('BOTTOMRIGHT', f, 'BOTTOMRIGHT', -10, 10)
    B.cards = {
        easiest = card(B.frame, 'EASIEST MONEY', GREEN, MM.CARD_GREEN),
        quickest = card(B.frame, 'QUICKEST MONEY', MM.BLUE, MM.CARD_BLUE),
        most = card(B.frame, 'MOST MONEY', GOLD, MM.CARD_GOLD),
    }
    B.house = box(B.frame, {0.2, 0.2, 0.17})
    B.house.title = words(B.house, 14, MM.BLUE); B.house.title:SetPoint('TOPLEFT', 12, -10); B.house.title:SetText('At the auction house')
    B.house.plan = words(B.house, 12, INK); B.house.plan:SetPoint('TOPLEFT', 12, -32); B.house.plan:SetPoint('RIGHT', B.house, 'RIGHT', -10, 0)
    B.house.lines = {}
    for i = 1, MM.HOUSE_TOP do
        local l = words(B.house, 12, INK); l:SetPoint('TOPLEFT', 12, -56 - (i - 1) * 20)
        local r = words(B.house, 12, GREEN); r:SetPoint('TOPRIGHT', -12, -56 - (i - 1) * 20); r:SetJustifyH('RIGHT')
        B.house.lines[i] = {l = l, r = r}
    end
    B.craft = box(B.frame, {0.2, 0.2, 0.17})
    B.craft.title = words(B.craft, 14, GOLD); B.craft.title:SetPoint('TOPLEFT', 12, -10); B.craft.title:SetText('Crafting')
    B.craft.lines = {}
    for i = 1, MM.CRAFT_LINES do                                                -- MONEY-29b: every craft
        local l = words(B.craft, 12, INK); l:SetPoint('TOPLEFT', 12, -32 - (i - 1) * MM.CRAFT_LINE_H)
        local r = words(B.craft, 12, GREEN); r:SetPoint('TOPRIGHT', -12, -32 - (i - 1) * MM.CRAFT_LINE_H); r:SetJustifyH('RIGHT')
        B.craft.lines[i] = {l = l, r = r}
    end
    B.craft.farmTitle = words(B.craft, 14, GREEN); B.craft.farmTitle:SetText('Farming')
    B.craft.bars = {}
    for i = 1, MM.FARM_BARS do
        local l = words(B.craft, 12, INK)
        local bg = B.craft:CreateTexture(nil, 'ARTWORK'); bg:SetColorTexture(0.16, 0.17, 0.14, 1); bg:SetHeight(8)
        local fill = B.craft:CreateTexture(nil, 'OVERLAY'); fill:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 1); fill:SetHeight(8)
        local r = words(B.craft, 12, INK); r:SetJustifyH('RIGHT')
        B.craft.bars[i] = {l = l, bg = bg, fill = fill, r = r}
    end
    W.board = B
    return B
end

function MM.build(parent)
    if W.frame then return W.frame end
    local f = CreateFrame('Frame', nil, parent)
    f:SetAllPoints(parent)
    local bg = f:CreateTexture(nil, 'BACKGROUND')
    bg:SetAllPoints()
    bg:SetColorTexture(0.055, 0.06, 0.075, 1)
    f:EnableMouseWheel(true)
    f:SetScript('OnMouseWheel', function(_, d) MM.scroll(-(d or 0) * 3) end)
    -- MONEY-29: the header: the title, the gold to work with, Details / Board
    W.title = words(f, 18, GOLD); W.title:SetPoint('TOPLEFT', 10, -8); W.title:SetText('Make Money')
    W.ball = words(f, 12, SOFT); W.ball:SetPoint('LEFT', W.title, 'RIGHT', 14, -1)
    W.toggle = button(f, 'Details', false)
    W.toggle:SetWidth(90)
    W.toggle:SetPoint('TOPRIGHT', f, 'TOPRIGHT', -10, -6)
    W.toggle:SetScript('OnClick', function() MM.setDetails(not S.details) end)
    MM.buildBoard(f)
    for i = 1, MM.MAX_LINES do
        local row = CreateFrame('Button', nil, f)
        row:SetHeight(MM.LINE_H)
        row:SetPoint('TOPLEFT', f, 'TOPLEFT', 10, -MM.HEAD_H - (i - 1) * MM.LINE_H)
        row:SetPoint('TOPRIGHT', f, 'TOPRIGHT', -10, -MM.HEAD_H - (i - 1) * MM.LINE_H)
        local hl = row:CreateTexture(nil, 'BACKGROUND')
        hl:SetAllPoints()
        hl:SetColorTexture(LIT.bg[1], LIT.bg[2], LIT.bg[3], 0.35)
        hl:Hide()
        local label = words(row, 12, INK)
        label:SetPoint('LEFT', row, 'LEFT', 0, 0)
        label:SetPoint('RIGHT', row, 'RIGHT', -(MM.COLS * MM.COL_W), 0)
        local cols = {}
        for j = 1, MM.COLS do
            local b = CreateFrame('Button', nil, row)
            b:SetSize(MM.COL_W - 4, MM.LINE_H - 2)
            b:SetPoint('RIGHT', row, 'RIGHT', -(MM.COLS - j) * MM.COL_W, 0)
            local cbg = b:CreateTexture(nil, 'BACKGROUND')
            cbg:SetAllPoints()
            cbg:SetColorTexture(PLAIN.bg[1], PLAIN.bg[2], PLAIN.bg[3], 0)
            local t = words(b, 11, INK)
            t:SetPoint('RIGHT', b, 'RIGHT', -4, 0)
            t:SetJustifyH('RIGHT')                           -- prices line up on the right
            b:SetScript('OnClick', function() MM.clickCol(i, j) end)
            cols[j] = {b = b, t = t, bg = cbg}
        end
        row:SetScript('OnClick', function() MM.click(i) end)
        row:SetScript('OnEnter', function() MM.enter(i, row) end)
        row:SetScript('OnLeave', function() if GameTooltip then GameTooltip:Hide() end end)
        W.lines[i] = {row = row, label = label, cols = cols, hl = hl}
        row:Hide()
    end
    W.frame = f
    W.offset = 0
    f:SetScript('OnShow', function() MM.refresh() end)
    return f
end

W.shown = {}
function MM.click(i)
    local l = W.shown[i]
    if l and l.click then l.click() end
    if l and l.buttons and l.buttons[1] and not l.click then l.buttons[1].click() end
end
function MM.clickCol(i, j)
    local l = W.shown[i]
    if not l then return end
    if l.buttons then
        local b = l.buttons[j - (MM.COLS - #l.buttons)]
        if b and b.click then b.click() end
        return
    end
    if l.colClick and l.colClick[j] then l.colClick[j]() elseif l.click then l.click() end
end
function MM.enter(i, owner)
    local l = W.shown[i]
    if not (l and l.tip and GameTooltip) then return end
    GameTooltip:SetOwner(owner, 'ANCHOR_RIGHT')
    GameTooltip:SetText(tostring(l.text or ''))
    GameTooltip:AddLine(tostring(l.tip), 1, 1, 1, true)
    GameTooltip:Show()
end
function MM.scroll(d)
    W.offset = math.max(0, (W.offset or 0) + (d or 0))
    MM.refresh()
end

-- Drawn only while it can be seen: the window hides its page frame, not this one (IsVisible follows the
-- parents; the mock client has only IsShown).
local function visible(f)
    if not f then return false end
    if f.IsVisible then
        local v = f:IsVisible()
        if v ~= nil then return v and true or false end
    end
    return f:IsShown() and true or false
end
MM.visible = function() return visible(W.frame) end

-- MONEY-29: Details shows the full list, Board the board (the board first).
function MM.setDetails(on)
    S.details = on and true or false
    W.offset = 0
    MM.refresh()
end
local function setCard(c, d, button, onClick)
    if not d then
        c.gold:SetText('-'); c.per:SetText(''); c.what:SetText('Nothing yet'); c.where:SetText('')
        c.btn:Hide()
        return
    end
    c.gold:SetText((d.guess and '~' or '') .. tostring(d.gold)); c.per:SetText(d.per or '')
    c.what:SetText(tostring(d.what or '')); c.where:SetText(tostring(d.where or ''))
    c.btn.t:SetText(button)
    c.btn:SetScript('OnClick', onClick)
    c.btn:Show()
end
function MM.drawBoard()
    local B = W.board
    local d = MM.summary()
    W.ball:SetText(d.ball and ('Gold to work with: ' .. MM.gold(d.ball)) or '')
    local width = tonumber(B.frame.GetWidth and B.frame:GetWidth())
    if not width or width < 300 then width = 860 end      -- not laid out yet: the window's usual width
    local cw = math.floor((width - 2 * 12) / 3)
    local order = {'easiest', 'quickest', 'most'}
    for i, key in ipairs(order) do
        local c = B.cards[key]
        c:ClearAllPoints()
        c:SetPoint('TOPLEFT', B.frame, 'TOPLEFT', (i - 1) * (cw + 12), 0)
        c:SetSize(cw, 140)
    end
    local FG = NS.Farming
    local function farmIt(card) return function() if FG and card and card.spot then FG.pickSpot(card.spot, true); MM.refresh() end end end
    setCard(B.cards.easiest, d.easiest, 'Start farming', farmIt(d.easiest))
    setCard(B.cards.most, d.most, 'Start farming', farmIt(d.most))
    setCard(B.cards.quickest, d.quickest, 'At your next house visit', function() end)
    local half = math.floor((width - 12) / 2)
    B.house:ClearAllPoints(); B.house:SetPoint('TOPLEFT', B.frame, 'TOPLEFT', 0, -152); B.house:SetSize(half, 140)
    B.craft:ClearAllPoints(); B.craft:SetPoint('TOPLEFT', B.frame, 'TOPLEFT', half + 12, -152); B.craft:SetSize(half, 296)
    local h = d.house
    local plan = {}
    if h.posts > 0 then plan[#plan + 1] = 'post ' .. h.posts .. (h.posts == 1 and ' stack' or ' stacks') end
    if h.flips > 0 then plan[#plan + 1] = 'watch ' .. h.flips .. (h.flips == 1 and ' flip' or ' flips') end
    B.house.plan:SetText(#plan > 0 and ('Next visit: scan, ' .. table.concat(plan, ', ')) or 'Next visit: scan the prices')
    for i, l in ipairs(B.house.lines) do
        local f = h.top[i]
        l.l:SetText(f and (MM.count(f.count) .. ' ' .. name(f.item)) or '')
        l.r:SetText(f and ('+' .. MM.gold(f.profit)) or '')
    end
    for i, l in ipairs(B.craft.lines) do
        local c = d.crafts[i]
        l.l:SetText(c and c.prof or '')
        if c and c.best then
            l.r:SetText('+' .. MM.gold(c.best.profit) .. ' a ' .. tostring(c.best.row.name)); tint(l.r, GREEN)
        elseif c then
            l.r:SetText('Not making money right now'); tint(l.r, GREY)
        else
            l.r:SetText('')
        end
    end
    local y = -32 - math.max(1, math.min(MM.CRAFT_LINES, #d.crafts)) * MM.CRAFT_LINE_H - 14
    B.craft.farmTitle:ClearAllPoints(); B.craft.farmTitle:SetPoint('TOPLEFT', B.craft, 'TOPLEFT', 12, y)
    local top = d.farms[1] and d.farms[1].perHour or 1
    for i, bar in ipairs(B.craft.bars) do
        local r = d.farms[i]
        local yy = y - 24 - (i - 1) * 22
        bar.l:ClearAllPoints(); bar.l:SetPoint('TOPLEFT', B.craft, 'TOPLEFT', 12, yy); bar.l:SetWidth(150)
        bar.bg:ClearAllPoints(); bar.bg:SetPoint('TOPLEFT', B.craft, 'TOPLEFT', 170, yy - 4); bar.bg:SetPoint('RIGHT', B.craft, 'RIGHT', -90, 0)
        bar.r:ClearAllPoints(); bar.r:SetPoint('TOPRIGHT', B.craft, 'TOPRIGHT', -12, yy); bar.r:SetWidth(76)
        if r then
            bar.l:SetText(tostring(r.label)); bar.r:SetText(MM.gold(r.perHour) .. '/h')
            local bw = math.max(1, (half - 170 - 90) * (r.perHour / top))
            bar.fill:ClearAllPoints(); bar.fill:SetPoint('TOPLEFT', bar.bg, 'TOPLEFT', 0, 0); bar.fill:SetWidth(bw)
            for _, x in ipairs({bar.l, bar.bg, bar.fill, bar.r}) do x:Show() end
        else
            for _, x in ipairs({bar.l, bar.bg, bar.fill, bar.r}) do x:Hide() end
        end
    end
end

function MM.refresh()
    if not visible(W.frame) then return end
    -- MONEY-29: the board first; the full list behind "Details"
    if W.toggle then W.toggle.t:SetText(S.details and 'Board' or 'Details') end
    if not S.details then
        if W.board then
            W.board.frame:Show()
            local ok, err = pcall(MM.drawBoard)
            if not ok then W.ball:SetText('The board failed: ' .. tostring(err)) end
        end
        for _, w in ipairs(W.lines) do w.row:Hide() end
        return
    end
    if W.board then W.board.frame:Hide() end
    local all = MM.lines()
    W.offset = math.min(W.offset or 0, math.max(0, #all - MM.MAX_LINES))
    local lines = {}
    for i = 1, MM.MAX_LINES do lines[i] = all[i + (W.offset or 0)] end
    W.shown = lines
    for i, w in ipairs(W.lines) do
        local l = lines[i]
        if l then
            local indent = l.kind == 'sub' and 16 or 0
            w.label:ClearAllPoints()
            w.label:SetPoint('LEFT', w.row, 'LEFT', indent, 0)
            w.label:SetPoint('RIGHT', w.row, 'RIGHT', -(MM.COLS * MM.COL_W), 0)
            w.label:SetText(l.text or '')
            local c = l.kind == 'head' and GOLD or ((l.kind == 'note' or l.grey) and (l.grey and GREY or SOFT) or INK)
            tint(w.label, c)
            -- a picked line is lit whole; a picked level of a craft only in its own column
            if l.lit and l.lit[1] and not l.colClick then w.hl:Show() else w.hl:Hide() end
            for j, col in ipairs(w.cols) do
                local text, look, shown = nil, PLAIN, false
                if l.buttons then
                    local b = l.buttons[j - (MM.COLS - #l.buttons)]
                    if b then text, look, shown = b.label, b.lit and LIT or PLAIN, true end
                elseif l.cols and l.cols[j] then
                    text, shown = l.cols[j], true
                    if l.colClick and l.lit and l.lit[j] then look = LIT end
                end
                if shown and text and text ~= '' then
                    col.t:SetText(text)
                    local boxed = l.buttons or (l.colClick and l.colClick[j])
                    col.bg:SetColorTexture(look.bg[1], look.bg[2], look.bg[3], boxed and 1 or 0)
                    local tc = l.kind == 'head' and GOLD or (l.grey and GREY or (look == LIT and look.text or INK))
                    if not boxed and l.kind == 'row' and j == 3 and tostring(text):sub(1, 1) == '+' then tc = GREEN end
                    tint(col.t, tc)
                    col.b:Show()
                else
                    col.b:Hide()
                end
            end
            w.row:Show()
        else
            w.row:Hide()
        end
    end
end

---------------------------------------------------------------------------------------------------
-- The tab (docs/history/BUILD-E.md's contract): the window builder reads NS.WindowTabs when the window first shows.

NS.WindowTabs = NS.WindowTabs or {}
table.insert(NS.WindowTabs, {key = 'money', title = 'Make Money', order = 2,
    build = function(parent) return MM.build(parent) end,
    refresh = function() MM.refresh() end,        -- the lists are kept a few seconds (MM.CACHE): walking redraws often
    -- the window's ticker: the session's minutes and loot move while it runs
    tick = function() if NS.Farming and NS.Farming.session() then MM.refresh() end end})
