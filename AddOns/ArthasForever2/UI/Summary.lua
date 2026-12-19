-- Summary: his characters at a glance, at login (RULES.md UI-53; 11-25: "when i log in i'd like a pop up window summary of
-- my characters, where they are, working on, and i need to know which character i should be leveling or playing or
-- crafting. i need a rested experience summary for anyone who is capped on rested experience. how close characters are
-- to milestones like level 25, estimated time to hit level 25, professions how close they are to 150").
--   * SM.keep(): at logout, each character's first To do rows and its experience (what it was working on).
--   * SM.data(): the recommendations (crafting, leveling, with his partner), the rested-full list and one entry a
--     character: level and bar, where, rested, the way to 25 (levels, experience, about how long), professions to 150.
--   * SM.show(): the window; at the first login of a session by itself, /af chars any time.
local _, NS = ...
local G, U = NS.Game, NS.U
local SM = {}
NS.Summary = SM

SM.MILESTONE = 25          -- the 150 push's level (MONEY-02b)
SM.SKILL = 150             -- the legacy point's skill (MONEY-02a)
SM.TOP = 2                 -- To do rows kept as what it works on (ours)
SM.SHOW_AFTER = 10         -- seconds after the first login before it shows (ours)
SM.FULL_NEAR = 0.02        -- bars short of the cap still counted full (ours)
SM.WIDTH, SM.LINE_H = 660, 16

local function db()
    if type(ArthasForever2DB) ~= 'table' then return nil end
    ArthasForever2DB.summary = type(ArthasForever2DB.summary) == 'table' and ArthasForever2DB.summary or {}
    return ArthasForever2DB
end
local function short(c) return NS.Planner and NS.Planner.short and NS.Planner.short(c) or tostring(c) end

-- UI-53a: the push's and leveling mode's own lines are its part, never what it works on.
function SM.isPartLine(title)
    title = tostring(title or '')
    return title:find('^The 150 push') ~= nil or title:find('^Leveling mode') ~= nil
end
-- What this character works on now: its first To do rows that can be done.
function SM.topRows()
    local out = {}
    for _, r in ipairs(NS.errands and NS.errands.rows or {}) do
        if not r.grey and not SM.isPartLine(r.title) and #out < SM.TOP then out[#out + 1] = tostring(r.title) end
    end
    return out
end
-- QUEST-12e, UI-53a (11-25: every logout kept 0 / 0): kept while he plays; a read the game no longer answers keeps the last.
function SM.keep()
    local d = db()
    if not d then return end
    local was = d.summary[G.charKey()] or {}
    local xpMax = tonumber(G.call('UnitXPMax', 'player'))
    local level = tonumber(G.call('UnitLevel', 'player'))
    local top = SM.topRows()
    if not (xpMax and xpMax > 0 and level and level > 0) then
        if #top == 0 then return end
        local keep = {}
        for k, v in pairs(was) do keep[k] = v end
        keep.top = top
        d.summary[G.charKey()] = keep
        return
    end
    d.summary[G.charKey()] = {top = (#top > 0 or not NS.errands) and top or was.top, at = G.now(), level = level,
        xp = tonumber(G.call('UnitXP', 'player')), xpMax = xpMax}
end

-- Experience an hour for a character: its own route's hour on its map (QUEST-07g), else the account's middle.
function SM.rate(c)
    local st = NS.store
    local nx = st and st:get('questNext', c)
    local own = type(nx) == 'table' and tonumber(nx.here)
    if own and own > 0 then return own, true end
    local all = {}
    for k in pairs(st and st.db.facts.questNext or {}) do
        local v = st:get('questNext', k)
        local h = type(v) == 'table' and tonumber(v.here)
        if h and h > 0 then all[#all + 1] = h end
    end
    if #all == 0 then return nil end
    table.sort(all)
    return all[math.floor((#all + 1) / 2)], false
end

-- The way to SM.MILESTONE: {levels, xp (nil when a level's bar is not known yet), hours (nil without a rate)}.
function SM.toMilestone(c, level, xp, xpMax)
    if not level or level >= SM.MILESTONE then return nil end
    local need = 0
    for l = level, SM.MILESTONE - 1 do
        local bar = (l == level and xpMax and xpMax > 0 and xpMax) or (NS.Pace and NS.Pace.levelXp and NS.Pace.levelXp(l))
        if not bar then need = nil; break end
        need = need + bar
    end
    if need then need = math.max(0, need - (xp or 0)) end
    local rate, own = SM.rate(c)
    return {levels = SM.MILESTONE - level, xp = need, hours = (need and rate) and need / rate or nil, ownRate = own}
end

-- His professions to SM.SKILL: the crafts and gathering ones he has, {{prof, rank}}, the lowest first.
function SM.profs(c)
    local P = NS.Prof
    local sk = NS.store and NS.store:get('skills', c)
    local out = {}
    for prof, s in pairs(type(sk) == 'table' and sk or {}) do
        local rank = type(s) == 'table' and tonumber(s.rank or s[1])
        if rank and P and (P.CRAFTS[prof] or P.GATHERING[prof]) then out[#out + 1] = {prof = prof, rank = rank} end
    end
    table.sort(out, function(a, b) if a.rank ~= b.rank then return a.rank < b.rank end return a.prof < b.prof end)
    return out
end

-- Rested now, in bars: from the record kept at logout plus the measured growth since (QUEST-12b, QUEST-12d).
function SM.rested()
    local out = {}
    for _, e in ipairs(NS.Rested and NS.Rested.list() or {}) do out[e.char] = e end
    if NS.Rested and NS.Rested.read then                                       -- the one he plays: the game's own now
        local r = NS.Rested.read()
        if r and r.bar > 0 then out[G.charKey()] = {char = G.charKey(), share = r.pool / r.bar, level = r.level} end
    end
    return out
end
function SM.full(share)
    local cap = NS.Rested and NS.Rested.CAP or 1.5
    return share ~= nil and share >= cap - SM.FULL_NEAR
end

function SM.data()
    local st = NS.store
    if not st then return {chars = {}, recs = {}} end
    local d = db() or {summary = {}}
    local rested = SM.rested()
    local me = G.charKey()
    local chars = {}
    local keys = {[me] = true}                                                  -- the one he plays, read or not
    for c in pairs(st.db.facts.identity or {}) do keys[c] = true end
    for c in pairs(keys) do
        local id = st:get('identity', c) or (c == me and {level = tonumber(G.call('UnitLevel', 'player'))}) or nil
        local set = st:get('settings', c)
        if type(id) == 'table' and not (type(set) == 'table' and set.resting) then
            local sum = d.summary[c] or {}
            local level = tonumber(id.level) or tonumber(sum.level)
            local xp, xpMax = sum.xp, sum.xpMax
            if c == me then
                xp, xpMax = tonumber(G.call('UnitXP', 'player')), tonumber(G.call('UnitXPMax', 'player'))
                level = tonumber(G.call('UnitLevel', 'player')) or level
            end
            local w = st:get('where', c)
            local r = rested[c]
            local top = {}
            for _, t in ipairs(c == me and SM.topRows() or sum.top or {}) do
                if not SM.isPartLine(t) then top[#top + 1] = t end                           -- UI-53a
            end
            chars[#chars + 1] = {char = c, name = short(c), level = level, xp = xp, xpMax = xpMax, me = c == me or nil,
                class = id.class,
                where = type(w) == 'table' and (w.zone and (w.zone .. ((w.sub and w.sub ~= '' and w.sub ~= w.zone)
                    and (' · ' .. w.sub) or ''))) or nil,
                rested = r and r.share or nil, full = r and SM.full(r.share) or nil,
                top = top,
                to = SM.toMilestone(c, level, xp, xpMax), profs = SM.profs(c),
                leveling = NS.Push and NS.Push.levelingOf and NS.Push.levelingOf(st:view(), c) or nil}
        end
    end
    table.sort(chars, function(a, b)
        if (a.level or 0) ~= (b.level or 0) then return (a.level or 0) > (b.level or 0) end
        return a.name < b.name
    end)
    -- the recommendations
    local recs = {}
    local pushT = NS.plan and NS.plan.push                                      -- UI-53a: the plan's, now
    local push = pushT and pushT.char or nil
    if push then
        local crafts = {}
        for _, p in ipairs(SM.profs(push)) do
            if NS.Prof.CRAFTS[p.prof] and p.rank < SM.SKILL then crafts[#crafts + 1] = p.prof .. ' ' .. p.rank end
        end
        recs[#recs + 1] = {kind = 'craft', char = push, text = 'Crafting: ' .. short(push) .. ' · the 150 push'
            .. (#crafts > 0 and (': ' .. table.concat(crafts, ', ')) or '')}
    end
    local lead
    for _, e in ipairs(chars) do
        if e.char ~= push and (e.level or 0) < 60 then
            local better = not lead
                or ((e.full and 1 or 0) > (lead.full and 1 or 0))
                or ((e.full and 1 or 0) == (lead.full and 1 or 0) and (e.rested or -1) > (lead.rested or -1))
                or ((e.full and 1 or 0) == (lead.full and 1 or 0) and (e.rested or -1) == (lead.rested or -1)
                    and (e.to and e.to.levels or 99) < (lead.to and lead.to.levels or 99))
            if better then lead = e end
        end
    end
    if lead then
        recs[#recs + 1] = {kind = 'level', char = lead.char, text = 'Level next: ' .. lead.name
            .. (lead.full and ' · rested full' or (lead.rested and lead.rested > 0 and string.format(' · rested %.1f bar', lead.rested))
                or (lead.to and (' · ' .. lead.to.levels .. ' to level ' .. SM.MILESTONE)) or '')}
    end
    -- with his partner: the character nearest her level
    local partner, plevel
    for c in pairs(st.db.facts.partner or {}) do
        local p = st:get('partner', c)
        if type(p) == 'table' and p.name and tonumber(p.level) and (not plevel or (tonumber(p.at) or 0) > (partner.at or 0)) then
            partner, plevel = {name = p.name, at = tonumber(p.at) or 0}, tonumber(p.level)
        end
    end
    if partner then
        local best
        for _, e in ipairs(chars) do
            if e.level and (not best or math.abs(e.level - plevel) < math.abs(best.level - plevel)) then best = e end
        end
        if best then
            recs[#recs + 1] = {kind = 'partner', char = best.char, text = 'With ' .. short(partner.name) .. ' (' .. plevel .. '): '
                .. best.name .. ' (' .. best.level .. ')'}
        end
    end
    local fulls = {}
    for _, e in ipairs(chars) do if e.full then fulls[#fulls + 1] = e.name end end
    return {chars = chars, recs = recs, full = fulls, push = pushT and SM.pushData(pushT) or nil}
end

-- UI-53a: the push for the window: who, its crafts (lowest first), what it takes up front, who mails it what now.
function SM.pushData(t)
    local st = NS.store
    local id = st and st:get('identity', t.char) or {}
    local crafts = {}
    for _, c in ipairs(t.crafts or {}) do crafts[#crafts + 1] = {prof = c.prof, skill = c.skill or 0, cost = c.cost} end
    table.sort(crafts, function(a, b) return a.skill < b.skill end)
    local moves = {}
    for _, g in ipairs(NS.plan and NS.plan.gold or {}) do
        if g.to == t.char and g.from and (g.amount or 0) > 0 then moves[#moves + 1] = {from = g.from, what = U.money(g.amount)} end
    end
    local items = {}
    for _, w in ipairs(NS.plan and NS.plan.wants or {}) do
        if w.char == t.char then
            for _, s in ipairs(w.sources or {}) do
                if s.kind == 'mail' and s.from and s.from ~= t.char then
                    local k = s.from .. '|' .. tostring(s.item or w.items[1])
                    if not items[k] then
                        items[k] = {from = s.from, item = s.item or w.items[1], count = 0}
                        items[#items + 1] = items[k]
                    end
                    items[k].count = items[k].count + (s.count or 0)
                end
            end
        end
    end
    for _, it in ipairs(items) do moves[#moves + 1] = {from = it.from, what = it.count .. ' ' .. U.itemName(it.item)} end
    local costText = (t.cost or 0) > 0 and ('about ' .. U.money(t.cost) .. ' up front'
        .. ((t.gather or 0) > 0 and (', ' .. U.money(t.gather) .. ' of it can be gathered') or '')) or 'nothing to buy up front'
    local paying = 0
    for _, c in ipairs(crafts) do if (c.cost or 0) > 0 then paying = paying + 1 end end
    return {char = t.char, name = short(t.char), class = id.class, crafts = crafts, moves = moves, costText = costText,
        split = paying > 1 or nil}
end

-- The words of one character's two lines (Send debug, tests; the window draws the same in columns).
local function hours(h)
    if not h then return nil end
    if h < 1 then return 'about ' .. math.max(1, math.floor(h * 60 + 0.5)) .. ' min' end
    return string.format('about %.1f h', h)
end
SM.hours = hours
local function restedText(e)
    if not e.rested then return 'not read yet' end
    if e.full then return 'FULL' end
    return string.format('%.1f bar', e.rested)
end
function SM.lines(e)
    local bar = (e.xp and e.xpMax and e.xpMax > 0) and string.format(' (%d%%)', math.floor(e.xp / e.xpMax * 100)) or ''
    local one = e.name .. (e.me and ' (you)' or '') .. '  ' .. tostring(e.level or '?') .. bar .. '  ·  '
        .. tostring(e.where or 'not seen yet') .. '  ·  rested ' .. restedText(e)
    local parts = {}
    if e.to then
        parts[#parts + 1] = 'To ' .. SM.MILESTONE .. ': ' .. e.to.levels .. (e.to.levels == 1 and ' level' or ' levels')
            .. (hours(e.to.hours) and (', ' .. hours(e.to.hours)) or '')
    elseif e.level then
        parts[#parts + 1] = SM.MILESTONE .. ' reached'
    end
    local profs = {}
    for _, p in ipairs(e.profs or {}) do
        profs[#profs + 1] = p.prof .. ' ' .. p.rank .. (p.rank < SM.SKILL and ('/' .. SM.SKILL) or '')
    end
    if #profs > 0 then parts[#parts + 1] = table.concat(profs, ', ') end
    if e.top and e.top[1] then parts[#parts + 1] = 'Working on: ' .. table.concat(e.top, '; ') end
    return one, table.concat(parts, '  ·  ')
end

---------------------------------------------------------------------------------------------------
-- The window (UI-53a, 11-25: "this is not fun, not very readable, just a big blob of text. and honestly i don't even
-- know WHO is pushing to 150 and in WHAT profession"): the push on top in its own box, what to play next, then a table.
SM.WIDTH = 800
SM.COL = {name = 16, level = 178, where = 292, rested = 520, part = 610}
SM.BAR_W = 110            -- a craft's bar in the push box
SM.MINI_W = 54            -- a profession's bar under a character
SM.XP_W = 46              -- a level's bar
local W = {texts = {}, bars = {}}
SM.widgets = W
function SM.build()
    if W.frame then return W.frame end
    local L = NS.Look
    local f = CreateFrame('Frame', 'ArthasForever2Summary', UIParent)
    f:SetSize(SM.WIDTH, 120)
    f:SetPoint('CENTER', UIParent, 'CENTER', 0, 80)
    if f.SetFrameStrata then f:SetFrameStrata('DIALOG') end
    if f.SetClampedToScreen then f:SetClampedToScreen(true) end
    f:EnableMouse(true)
    if f.SetMovable then f:SetMovable(true); f:RegisterForDrag('LeftButton') end
    f:SetScript('OnDragStart', function(self) if self.StartMoving then self:StartMoving() end end)
    f:SetScript('OnDragStop', function(self) if self.StopMovingOrSizing then self:StopMovingOrSizing() end end)
    L.fill(f, L.BG)
    W.pushBg = f:CreateTexture(nil, 'BORDER')
    W.pushBg:SetColorTexture(L.PANEL[1], L.PANEL[2], L.PANEL[3], 1)
    W.title = L.words(f, 15, L.GOLD)
    W.title:SetPoint('TOPLEFT', 14, -12)
    W.title:SetText('Your characters')
    local close = L.button(f, 70, 20, 'Close', 11)
    close:SetPoint('TOPRIGHT', -10, -10)
    close:SetScript('OnClick', function() f:Hide() end)
    W.close = close
    W.frame = f
    f:Hide()
    if type(UISpecialFrames) == 'table' and not G.gamepadUI() then table.insert(UISpecialFrames, 'ArthasForever2Summary') end
    return f
end

-- A class's colour (the game's table), else white.
local function classColor(class)
    local t = rawget(_G, 'RAID_CLASS_COLORS')
    local c = type(t) == 'table' and t[tostring(class or ''):upper()]
    if type(c) == 'table' and type(c.r) == 'number' then return {c.r, c.g, c.b} end
    return NS.Look.WHITE
end
SM.classColor = classColor

-- Its part in the push (what the plan has it do now).
function SM.part(e, push)
    if push and e.char == push.char then return 'Pushing to 150', NS.Look.GOLD end
    if e.leveling then return 'Leveling mode: crafting waits', NS.Look.SOFT end
    if not push then return '', NS.Look.SOFT end
    local mine = {}
    for _, m in ipairs(push.moves or {}) do if m.from == e.char then mine[#mine + 1] = m.what end end
    if #mine > 0 then return 'Mails ' .. short(push.char) .. ' ' .. table.concat(mine, ', '), NS.Look.ACCENT end
    return 'Helps the push: spare gold, crafting waits', NS.Look.SOFT
end

function SM.draw()
    local L = NS.Look
    local data = SM.data()
    local f = W.frame
    local ti, bi = 0, 0
    local shown = {}
    local function text(x, y, s, color, size, width)
        ti = ti + 1
        local fs = W.texts[ti]
        if not fs then fs = L.words(f, 12, L.WHITE); W.texts[ti] = fs end
        if fs.SetFont then fs:SetFont(STANDARD_TEXT_FONT or 'Fonts\\FRIZQT__.TTF', size or 12, '') end
        fs:ClearAllPoints()
        fs:SetPoint('TOPLEFT', f, 'TOPLEFT', x, -y)
        if width and fs.SetWidth then fs:SetWidth(width) end
        fs:SetText(s)
        L.tint(fs, color or L.WHITE)
        fs:Show()
        shown[#shown + 1] = {text = s, x = x, y = y}
        return fs
    end
    local function bar(x, y, w, frac, color)
        bi = bi + 1
        local b = W.bars[bi]
        if not b then
            b = {bg = f:CreateTexture(nil, 'ARTWORK'), fg = f:CreateTexture(nil, 'OVERLAY')}
            b.bg:SetColorTexture(L.MUTED[1], L.MUTED[2], L.MUTED[3], 1)
            W.bars[bi] = b
        end
        frac = math.max(0, math.min(1, frac or 0))
        b.bg:ClearAllPoints(); b.bg:SetPoint('TOPLEFT', f, 'TOPLEFT', x, -y); b.bg:SetSize(w, 7); b.bg:Show()
        local c = color or L.GOLD
        b.fg:SetColorTexture(c[1], c[2], c[3], 1)
        b.fg:ClearAllPoints(); b.fg:SetPoint('TOPLEFT', f, 'TOPLEFT', x, -y); b.fg:SetSize(math.max(1, w * frac), 7)
        if frac > 0 then b.fg:Show() else b.fg:Hide() end
        return b
    end
    local y = 44
    -- 1. The 150 push (MONEY-02b), its own box
    local P = data.push
    local boxTop = y - 8
    if P then
        local pc = classColor(P.class)
        text(SM.COL.name, y, 'THE 150 PUSH', L.GOLD, 11)
        text(SM.COL.name + 110, y - 2, P.name, pc, 14)
        text(SM.WIDTH - 260, y, P.costText, L.SOFT, 11, 240):SetJustifyH('RIGHT')
        y = y + 22
        for _, c in ipairs(P.crafts) do
            text(SM.COL.name + 14, y, c.prof, L.WHITE, 12)
            bar(SM.COL.name + 130, y + 4, SM.BAR_W, c.skill / SM.SKILL, L.GOLD)
            text(SM.COL.name + 130 + SM.BAR_W + 10, y, c.skill .. ' / ' .. SM.SKILL, L.WHITE, 12)
            if (c.cost or 0) > 0 and P.split then                              -- each craft's share, when split
                text(SM.COL.name + 130 + SM.BAR_W + 90, y, 'about ' .. U.money(c.cost) .. ' up front', L.SOFT, 11)
            end
            y = y + 18
        end
        y = y + 2
        if #P.moves > 0 then
            text(SM.COL.name + 14, y, 'Sending to ' .. P.name .. ' now:', L.ACCENT, 11)
            y = y + 15
            for _, m in ipairs(P.moves) do
                text(SM.COL.name + 28, y, short(m.from) .. ': ' .. m.what .. ' (log into ' .. short(m.from) .. ' to mail it)', L.WHITE, 11)
                y = y + 15
            end
        else
            text(SM.COL.name + 14, y, 'Nothing to send to ' .. P.name .. ' right now.', L.SOFT, 11)
            y = y + 15
        end
        text(SM.COL.name + 14, y, 'Everyone else: spare gold goes to ' .. P.name .. ' when its buys need it, and their own '
            .. 'crafting waits.', L.SOFT, 11)
        y = y + 15
    else
        text(SM.COL.name, y, 'THE 150 PUSH', L.GOLD, 11)
        text(SM.COL.name + 110, y, 'Nobody right now: no character at 25 or more has a craft under 150 outside leveling mode.',
            L.SOFT, 11)
        y = y + 16
    end
    W.pushBg:ClearAllPoints()
    W.pushBg:SetPoint('TOPLEFT', f, 'TOPLEFT', 8, -boxTop)
    W.pushBg:SetSize(SM.WIDTH - 16, y - boxTop + 6)
    y = y + 18
    -- 2. Play next
    text(SM.COL.name, y, 'PLAY NEXT', L.GOLD, 11)
    local any = false
    for _, r in ipairs(data.recs) do
        if r.kind ~= 'craft' then
            text(SM.COL.name + 110, y, r.text, L.WHITE, 12)
            y = y + 17
            any = true
        end
    end
    if not any then y = y + 17 end
    text(SM.COL.name + 110, y, #data.full > 0 and ('Rested full: ' .. table.concat(data.full, ', ') .. ': play them so it is not wasted')
        or 'Nobody\'s rested experience is full.', #data.full > 0 and L.ACCENT or L.SOFT, 11)
    y = y + 26
    -- 3. The characters
    local hd = {{'CHARACTER', SM.COL.name}, {'LEVEL', SM.COL.level}, {'WHERE', SM.COL.where}, {'RESTED', SM.COL.rested},
        {'PART', SM.COL.part}}
    for _, h in ipairs(hd) do text(h[2], y, h[1], L.GREY, 10) end
    y = y + 16
    for _, e in ipairs(data.chars) do
        local nameColor = classColor(e.class)
        text(SM.COL.name, y, e.name .. (e.me and '  (you)' or ''), nameColor, 13)
        text(SM.COL.level, y, tostring(e.level or '?'), L.WHITE, 13)
        if e.xp and e.xpMax and e.xpMax > 0 then bar(SM.COL.level + 26, y + 5, SM.XP_W, e.xp / e.xpMax, L.ACCENT) end
        text(SM.COL.where, y + 1, tostring(e.where or 'not seen yet'), L.SOFT, 11, SM.COL.rested - SM.COL.where - 10)
        text(SM.COL.rested, y + 1, restedText(e), e.full and L.ACCENT or (e.rested and L.WHITE or L.GREY), 11)
        local part, pcol = SM.part(e, P)
        text(SM.COL.part, y + 1, part, pcol, 11, SM.WIDTH - SM.COL.part - 14)
        y = y + 18
        -- its professions, each with a bar to 150 (past it, the number alone), and the way to 25
        local x = SM.COL.name + 14
        for _, p in ipairs(e.profs or {}) do
            local t = text(x, y, p.prof, L.SOFT, 11)
            local w = (t.GetStringWidth and t:GetStringWidth()) or (#p.prof * 6)
            if type(w) ~= 'number' or w <= 0 then w = #p.prof * 6 end
            x = x + w + 6
            if p.rank < SM.SKILL then
                bar(x, y + 4, SM.MINI_W, p.rank / SM.SKILL, NS.Prof and NS.Prof.CRAFTS[p.prof] and L.GOLD or L.ACCENT)
                x = x + SM.MINI_W + 5
                text(x, y, tostring(p.rank), L.WHITE, 11)
                x = x + 30
            else
                text(x, y, tostring(p.rank), L.WHITE, 11)
                x = x + 34
            end
        end
        if e.to then
            text(math.max(x + 8, SM.COL.part), y, 'To ' .. SM.MILESTONE .. ': ' .. e.to.levels .. (e.to.levels == 1 and ' level' or ' levels')
                .. (hours(e.to.hours) and (', ' .. hours(e.to.hours)) or ''), L.SOFT, 11)
        end
        y = y + 15
        if e.top and e.top[1] then
            text(SM.COL.name + 14, y, 'When it left: ' .. table.concat(e.top, '; '), L.GREY, 10, SM.WIDTH - 44)
            y = y + 14
        end
        y = y + 8
    end
    for i = ti + 1, #W.texts do W.texts[i]:Hide() end
    for i = bi + 1, #W.bars do W.bars[i].bg:Hide(); W.bars[i].fg:Hide() end
    f:SetHeight(y + 6)
    SM.shown = shown
    return shown
end
function SM.show()
    SM.build()
    local ok, err = pcall(SM.draw)
    if not ok then G.say('the characters summary failed: ' .. tostring(err)); return false end
    W.frame:Show()
    return true
end
function SM.toggle()
    if W.frame and W.frame:IsShown() then W.frame:Hide() else SM.show() end
end

NS.commands = NS.commands or {}
NS.commands.chars = function() SM.toggle() end

-- UI-53a, QUEST-12e: what it was doing and its experience are kept while he plays (each minute), as the game no longer
-- answers at logout; a logout's read counts only when it still answers (SM.keep).
SM.KEEP_EVERY = 60
G.on('PLAYER_LOGOUT', function() pcall(SM.keep) end)
G.on('PLAYER_LEAVING_WORLD', function() pcall(SM.keep) end)
G.on('PLAYER_XP_UPDATE', function() pcall(SM.keep) end)
G.on('PLAYER_LEVEL_UP', function() pcall(SM.keep) end)
-- UI-53a: at the first login it shows once the plan is built (its push and parts are the plan's), at most a minute late
SM.WAIT_TRIES = 25
function SM.showWhenReady(n)
    n = n or 0
    if NS.plan or n >= SM.WAIT_TRIES then pcall(SM.show); return end
    if C_Timer and C_Timer.After then C_Timer.After(2, function() SM.showWhenReady(n + 1) end) end
end
G.on('PLAYER_ENTERING_WORLD', function(_, isLogin)
    if isLogin and C_Timer and C_Timer.After then C_Timer.After(SM.SHOW_AFTER, function() SM.showWhenReady(0) end) end
    if C_Timer and C_Timer.NewTicker and not SM.ticker then
        SM.ticker = C_Timer.NewTicker(SM.KEEP_EVERY, function() pcall(SM.keep) end)
    end
end)
