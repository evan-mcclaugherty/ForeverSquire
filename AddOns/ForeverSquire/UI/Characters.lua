-- ForeverSquire UI: "Your characters" (UI-53, UI-53a, QUEST-12b; ArthasForever2's UI/Summary.lua).
-- 11-25: "when i log in i'd like a pop up window summary of my characters, where they are, working on, and i need to know
-- which character i should be leveling or playing or crafting. i need a rested experience summary for anyone who is
-- capped on rested experience. how close characters are to milestones like level 25, estimated time to hit level 25,
-- professions how close they are to 150"; UI-53a: "i don't even know WHO is pushing to 150 and in WHAT profession".
-- Three parts, each from what the modules answer now (never from what was kept at a logout; at login it waits for the
-- routes): the 150 push in its own box (Crafting Mode's, else Craft routes' next); what to play next (rested full first,
-- then the most rested, then the nearest to 25; the one nearest his partner's level; whose rested is full); then a table,
-- a character a row: name in its class colour, level and its bar, where, rested, its part, its professions to 150, the
-- way to 25, and, dimmed, what it was doing when it left (the Director's kept first rows). It shows at the first login of
-- a session (not a /reload) 10 s in, from the Companion's menu ("Your characters") and with /fs chars. It only shows.
local _, FS = ...
local CW = FS.module('Characters window', {
    job = 'The "Your characters" window: the 150 push, who to play next, and each character at a glance.',
})
FS.charactersWindow = CW

CW.MILESTONE = 25            -- the 150 push's level (MONEY-02b)
CW.SKILL = 150               -- the legacy point's skill (MONEY-02a)
CW.SHOW_AFTER = 10           -- seconds after the first login before it shows (ours)
CW.WAIT_TRIES, CW.WAIT_EVERY = 25, 2   -- UI-53a: at login it waits for the routes, at most a minute late
CW.CAP = 1.5                 -- QUEST-12d: rested stops at 1.5 bars (Classic's cap, his own growth measured)
CW.FULL_NEAR = 0.02          -- bars short of the cap still counted full (ArthasForever2's)
CW.WIDTH, CW.LINE = 800, 16
CW.COL = {name = 16, level = 178, where = 292, rested = 520, part = 610}
CW.BAR_W, CW.MINI_W, CW.XP_W = 110, 54, 46
-- The professions shown against 150: the six legacy crafts and the gathering ones (Craft routes' lists).
CW.CRAFTS = {Alchemy = true, Blacksmithing = true, Engineering = true, Enchanting = true, Leatherworking = true,
             Tailoring = true}
CW.GATHERING = {Herbalism = true, Mining = true, Skinning = true}

local ui = FS.game.ui
local W = {texts = {}, bars = {}}
local GOLD, SOFT, WHITE, GREY = {1, 0.82, 0}, {0.80, 0.83, 0.88}, {1, 1, 1}, {0.55, 0.55, 0.55}
local ACCENT, MUTED = {0.36, 0.70, 1.0}, {0.22, 0.25, 0.30}

local function short(key) return tostring(key or '?'):match('^([^%-]+)') or tostring(key) end
local function money(c)
    c = math.floor((tonumber(c) or 0) + 0.5)
    local g, s, cc = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
    if g > 0 then return string.format('%dg %ds', g, s) end
    if s > 0 then return string.format('%ds %dc', s, cc) end
    return cc .. 'c'
end
local function hours(h)
    if not h then return nil end
    if h < 1 then return 'about ' .. math.max(1, math.floor(h * 60 + 0.5)) .. ' min' end
    return string.format('about %.1f h', h)
end
CW.hours = hours

------------------------------------------------------------------------------------------------------- the data
-- QUEST-12b, 12d, 12f: rested now in bars: Characters' own estimate (`restedNow`: the measured growth since, Well Rested's
-- faster growth and higher cap), else the pool as Characters last read it.
function CW.rested(key, c)
    local r = FS.ask('Characters', 'restedNow', key)
    if type(r) == 'table' and tonumber(r.share) then
        local cap = tonumber(r.cap) or CW.CAP
        return math.min(tonumber(r.share), cap), r.measured, r
    end
    if c and tonumber(c.rested) and tonumber(c.xpMax) and c.xpMax > 0 then return c.rested / c.xpMax, false, nil end
    return nil
end
function CW.full(share, cap) return share ~= nil and share >= (cap or CW.CAP) - CW.FULL_NEAR end
-- QUEST-12f: hours to a full pool, short ("9 h", "3.5 d") for the table, long ("about 9 h") for a line
function CW.fillShort(h)
    if not h then return nil end
    if h < 1 then return '<1 h' end
    if h < 48 then return math.floor(h + 0.5) .. ' h' end
    return string.format('%.1f d', h / 24)
end
function CW.fillLong(h)
    if not h then return nil end
    if h < 1 then return 'within the hour' end
    if h < 48 then return 'in about ' .. math.floor(h + 0.5) .. ' h' end
    return string.format('in about %.1f days', h / 24)
end

-- The way to level 25: {levels, xp (nil while a level's bar is not known), hours (nil without a rate)}; the rate is its
-- own experience an hour (Pace), else the account's middle.
function CW.toMilestone(key, level, xp, xpMax, rates)
    if not level or level >= CW.MILESTONE then return nil end
    local need = 0
    for l = level, CW.MILESTONE - 1 do
        local bar = (l == level and xpMax and xpMax > 0 and xpMax) or FS.ask('Pace', 'levelXp', l)
        if not bar then need = nil; break end
        need = need + bar
    end
    if need then need = math.max(0, need - (xp or 0)) end
    local rate = rates[key] or rates.middle
    return {levels = CW.MILESTONE - level, xp = need, hours = (need and rate and rate > 0) and need / rate or nil,
            ownRate = rates[key] ~= nil}
end

function CW.profs(key)
    local out = {}
    for prof, s in pairs(FS.ask('Characters', 'skills', key) or {}) do
        local rank = type(s) == 'table' and tonumber(s.rank or s[1])
        if rank and (CW.CRAFTS[prof] or CW.GATHERING[prof]) then out[#out + 1] = {prof = prof, rank = rank} end
    end
    table.sort(out, function(a, b) if a.rank ~= b.rank then return a.rank < b.rank end return a.prof < b.prof end)
    return out
end

-- UI-53a: the push for the window: who, its crafts (lowest first) with what each takes up front, who sends it what now.
function CW.push()
    local crafter = FS.ask('Crafting', 'crafter')
    local p = crafter and FS.ask('Craft routes', 'push', crafter) or FS.ask('Craft routes', 'candidate')
    if type(p) ~= 'table' or not p.char then return nil end
    local c = FS.ask('Characters', 'char', p.char) or {}
    local crafts = {}
    for _, e in ipairs(p.crafts or {}) do crafts[#crafts + 1] = {prof = e.prof, skill = e.skill or 0, cost = e.cost} end
    table.sort(crafts, function(a, b) return a.skill < b.skill end)
    -- what the character played sends it, as the mail last planned it (never asked to plan here)
    local moves, me = {}, FS.game.me()
    if p.char ~= me then
        local stacks = 0
        for _, L in ipairs(FS.ask('Mail', 'planned') or {}) do
            if L.to == p.char then stacks = stacks + #(L.parts or {}) end
        end
        if stacks > 0 then moves[#moves + 1] = {from = me, what = stacks .. (stacks == 1 and ' stack' or ' stacks')} end
    end
    local paying = 0
    for _, e in ipairs(crafts) do if (e.cost or 0) > 0 then paying = paying + 1 end end
    return {char = p.char, name = short(p.char), class = c.class, mark = p.mark or CW.SKILL, crafts = crafts, moves = moves,
            on = crafter ~= nil, split = paying > 1 or nil,
            costText = (p.cost or 0) > 0 and ('about ' .. money(p.cost) .. ' up front'
                .. ((p.gather or 0) > 0 and (', ' .. money(p.gather) .. ' of it can be gathered') or ''))
                or 'nothing to buy up front'}
end

function CW.data()
    local me = FS.game.me()
    local all = FS.ask('Characters', 'all') or {}
    local rates, list = {}, {}
    for key in pairs(all) do
        local r = tonumber(FS.ask('Pace', 'rate', key))
        if r and r > 0 then rates[key] = r; list[#list + 1] = r end
    end
    table.sort(list)
    rates.middle = list[math.floor((#list + 1) / 2)]
    local chars = {}
    for key, a in pairs(all) do
        if not a.resting then
            local c = FS.ask('Characters', 'char', key) or {}
            local share, measured, r = CW.rested(key, c)
            local left = FS.ask('Director', 'left', key)
            local where = c.zone and (c.zone .. ((c.sub and c.sub ~= '' and c.sub ~= c.zone) and (' \194\183 ' .. c.sub) or ''))
            chars[#chars + 1] = {key = key, name = a.name or short(key), me = key == me or nil, class = a.class or c.class,
                level = tonumber(c.level or a.level), xp = tonumber(c.xp), xpMax = tonumber(c.xpMax), where = where,
                rested = share, measured = measured, full = CW.full(share, r and r.cap) or nil, at = c.at,
                cap = r and r.cap, fullIn = (key ~= me) and r and r.fullIn or nil, perk = r and r.perk,
                to = CW.toMilestone(key, tonumber(c.level or a.level), tonumber(c.xp), tonumber(c.xpMax), rates),
                profs = CW.profs(key), left = type(left) == 'table' and left or {}}
        end
    end
    table.sort(chars, function(a, b)
        if (a.level or 0) ~= (b.level or 0) then return (a.level or 0) > (b.level or 0) end
        return a.name < b.name
    end)
    local push = CW.push()
    local recs = {}
    -- Level next: rested full first, then the one whose rested fills soonest (QUEST-12f: "who to play next so no character
    -- is kept at max rested"), then the most rested, then the nearest to 25 (never the one pushing)
    local lead
    for _, e in ipairs(chars) do
        if (not push or e.key ~= push.char) and (e.level or 0) < 60 then
            local ef, lf = e.full and 1 or 0, lead and lead.full and 1 or 0
            local better = not lead or ef > lf
            if not better and ef == lf and e.fullIn and lead.fullIn and e.fullIn ~= lead.fullIn then
                better = e.fullIn < lead.fullIn
            elseif not better and ef == lf then
                better = (e.rested or -1) > (lead.rested or -1)
                    or ((e.rested or -1) == (lead.rested or -1) and (e.to and e.to.levels or 99) < (lead.to and lead.to.levels or 99))
            end
            if better then lead = e end
        end
    end
    if lead then
        recs[#recs + 1] = {kind = 'level', key = lead.key, text = 'Level next: ' .. lead.name
            .. ((lead.full and ' \194\183 rested full') or (lead.rested and lead.rested > 0 and string.format(' \194\183 rested %.1f bar', lead.rested)
                    .. (lead.fullIn and (', full ' .. CW.fillLong(lead.fullIn)) or ''))
                or (lead.to and (' \194\183 ' .. lead.to.levels .. ' to level ' .. CW.MILESTONE)) or '')}
    end
    -- With his partner: the character nearest his partner's level (Party link's last word of them)
    local p = FS.ask('Party link', 'known')
    local plevel = type(p) == 'table' and tonumber(p.level)
    if plevel then
        local best
        for _, e in ipairs(chars) do
            if e.level and (not best or math.abs(e.level - plevel) < math.abs(best.level - plevel)) then best = e end
        end
        if best then
            recs[#recs + 1] = {kind = 'partner', key = best.key, text = 'With ' .. short(p.name) .. ' (' .. plevel .. '): '
                .. best.name .. ' (' .. tostring(best.level) .. ')'}
        end
    end
    local fulls, nextFull = {}, nil
    local caps = FS.ask('Characters', 'restCaps')
    for _, e in ipairs(chars) do
        if e.full then fulls[#fulls + 1] = e.name end
        if e.fullIn and not e.full and (not nextFull or e.fullIn < nextFull.fullIn) then nextFull = e end
        -- QUEST-12f: one left before Well Rested stops at Classic's cap away
        if type(caps) == 'table' and not e.me and e.cap and e.cap < caps.logged - 0.001 then caps.old = true end
    end
    return {chars = chars, recs = recs, full = fulls, push = push,
            nextFull = nextFull and {name = nextFull.name, fullIn = nextFull.fullIn} or nil,
            perkCap = type(caps) == 'table' and caps or nil}
end

-- Its part in the push.
function CW.part(e, push)
    if push and e.key == push.char then return push.on and 'Pushing to ' .. push.mark .. ' (Crafting Mode)' or 'Next to push to ' .. push.mark, GOLD end
    if not push then return '', SOFT end
    for _, m in ipairs(push.moves or {}) do
        if m.from == e.key then return 'Mails ' .. push.name .. ' ' .. m.what, ACCENT end
    end
    return 'Helps the push: spare gold, crafting waits', SOFT
end

local function restedText(e)
    if not e.rested then return 'not read yet' end
    if e.full then return 'FULL' end
    if e.fullIn then return string.format('%.1f bar \194\183 %s', e.rested, CW.fillShort(e.fullIn)) end   -- QUEST-12f
    return string.format('%.1f bar', e.rested) .. ((e.measured == false and not e.me) and ' (as kept)' or '')
end
CW.restedText = restedText

------------------------------------------------------------------------------------------------------ the window
local function classColor(class) return (FS.game.classColor and FS.game.classColor(class)) or WHITE end

local function build()
    if W.frame then return W.frame end
    local f = ui.frame('ForeverSquireCharacters')
    -- a window over the world's frames; Escape closes it, but never in the gamepad style (ArthasForever2's: her bar)
    if FS.game.gamepad() then f:SetFrameStrata('HIGH') else ui.window(f) end
    f:SetSize(CW.WIDTH, 120)
    f:SetPoint('CENTER', ui.root(), 'CENTER', 0, 80)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:SetMovable(true)
    f:RegisterForDrag('LeftButton')
    f:SetScript('OnDragStart', function(self) self:StartMoving() end)
    f:SetScript('OnDragStop', function(self) self:StopMovingOrSizing() end)
    local bg = ui.texture(f)
    bg:SetAllPoints()
    bg:SetColorTexture(0.05, 0.07, 0.1, 0.97)
    W.pushBg = ui.texture(f, 'BORDER')
    W.pushBg:SetColorTexture(0.10, 0.13, 0.18, 1)
    W.title = ui.text(f, 'title', 300, 1)
    W.title:SetPoint('TOPLEFT', f, 'TOPLEFT', 14, -12)
    W.title:SetText('Your characters')
    W.title:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
    local close = ui.button(f)
    close:SetSize(70, 20)
    close:SetPoint('TOPRIGHT', f, 'TOPRIGHT', -10, -10)
    local cbg = ui.texture(close)
    cbg:SetAllPoints()
    cbg:SetColorTexture(0.16, 0.2, 0.26, 0.95)
    close.text = ui.text(close, 'small', 66, 1)
    close.text:SetPoint('CENTER', close, 'CENTER', 0, 0)
    if close.text.SetJustifyH then close.text:SetJustifyH('CENTER') end
    close.text:SetText('Close')
    close:SetScript('OnClick', function() f:Hide() end)
    W.close = close
    W.frame = f
    f:Hide()
    return f
end

function CW.draw()
    local data = CW.data()
    local f = W.frame
    local ti, bi = 0, 0
    local shown = {}
    local function text(x, y, s, color, font, width)
        ti = ti + 1
        local fs = W.texts[ti]
        if not fs then fs = ui.text(f, 'small', 100, 1); W.texts[ti] = fs end
        width = math.max(10, math.min(width or (CW.WIDTH - x - 14), CW.WIDTH - x - 10))
        ui.fit(fs, width, 1)
        fs:ClearAllPoints()
        fs:SetPoint('TOPLEFT', f, 'TOPLEFT', x, -y)
        fs:SetText(s)
        local c = color or WHITE
        fs:SetTextColor(c[1], c[2], c[3])
        fs:Show()
        shown[#shown + 1] = {text = s, x = x, y = y}
        return fs
    end
    local function bar(x, y, w, frac, color)
        bi = bi + 1
        local b = W.bars[bi]
        if not b then
            b = {bg = ui.texture(f, 'ARTWORK'), fg = ui.texture(f, 'OVERLAY')}
            b.bg:SetColorTexture(MUTED[1], MUTED[2], MUTED[3], 1)
            W.bars[bi] = b
        end
        frac = math.max(0, math.min(1, frac or 0))
        b.bg:ClearAllPoints(); b.bg:SetPoint('TOPLEFT', f, 'TOPLEFT', x, -y); b.bg:SetSize(w, 7); b.bg:Show()
        local c = color or GOLD
        b.fg:SetColorTexture(c[1], c[2], c[3], 1)
        b.fg:ClearAllPoints(); b.fg:SetPoint('TOPLEFT', f, 'TOPLEFT', x, -y); b.fg:SetSize(math.max(1, w * frac), 7)
        if frac > 0 then b.fg:Show() else b.fg:Hide() end
    end
    local col = CW.COL
    local y = 44
    -- 1. The 150 push (MONEY-02b), its own box
    local P = data.push
    local boxTop = y - 8
    if P then
        text(col.name, y, 'THE ' .. P.mark .. ' PUSH', GOLD, nil, 100)
        text(col.name + 110, y, P.name .. (P.on and '' or '  (next, when Crafting Mode starts)'), classColor(P.class), nil, 330)
        text(CW.WIDTH - 300, y, P.costText, SOFT, nil, 286)
        y = y + 20
        for _, c in ipairs(P.crafts) do
            text(col.name + 14, y, c.prof, WHITE, nil, 112)
            bar(col.name + 130, y + 4, CW.BAR_W, c.skill / P.mark, GOLD)
            text(col.name + 130 + CW.BAR_W + 10, y, c.skill .. ' / ' .. P.mark, WHITE, nil, 74)
            if (c.cost or 0) > 0 and P.split then                              -- each craft's share, when split
                text(col.name + 130 + CW.BAR_W + 90, y, 'about ' .. money(c.cost) .. ' up front', SOFT, nil, 200)
            end
            y = y + 18
        end
        if #P.moves > 0 then
            text(col.name + 14, y, 'Sending to ' .. P.name .. ' now:', ACCENT, nil, 300)
            y = y + 15
            for _, m in ipairs(P.moves) do
                text(col.name + 28, y, short(m.from) .. ': ' .. m.what .. ' (at a mailbox)', WHITE, nil, 500)
                y = y + 15
            end
        else
            text(col.name + 14, y, 'Nothing to send to ' .. P.name .. ' right now.', SOFT, nil, 500)
            y = y + 15
        end
        text(col.name + 14, y, 'Everyone else: spare gold goes to ' .. P.name .. ' when its buys need it, and their own '
            .. 'crafting waits.', SOFT)
        y = y + 15
    else
        text(col.name, y, 'THE 150 PUSH', GOLD, nil, 100)
        text(col.name + 110, y, 'Nobody right now: no character has a legacy craft under its mark that its level can train.', SOFT)
        y = y + 16
    end
    W.pushBg:ClearAllPoints()
    W.pushBg:SetPoint('TOPLEFT', f, 'TOPLEFT', 8, -boxTop)
    W.pushBg:SetSize(CW.WIDTH - 16, y - boxTop + 6)
    y = y + 18
    -- 2. Play next (QUEST-12b: the most rested named)
    text(col.name, y, 'PLAY NEXT', GOLD, nil, 100)
    local any = false
    for _, r in ipairs(data.recs) do
        text(col.name + 110, y, r.text, WHITE)
        y = y + 17
        any = true
    end
    if not any then y = y + 17 end
    text(col.name + 110, y, #data.full > 0 and ('Rested full: ' .. table.concat(data.full, ', ') .. ': play them so it is not wasted')
        or 'Nobody\'s rested experience is full.', #data.full > 0 and ACCENT or SOFT)
    -- QUEST-12f: who fills next, and the cap with Well Rested (away, Classic's until a pool is seen coming back past it)
    if data.nextFull then
        y = y + 15
        text(col.name + 110, y, 'Fills next: ' .. data.nextFull.name .. ' ' .. CW.fillLong(data.nextFull.fullIn), SOFT, nil,
            CW.WIDTH - col.name - 130)
    end
    local caps = data.perkCap
    if caps then
        y = y + 15
        text(col.name + 110, y, (caps.away < caps.logged - 0.001)
                and string.format('Rested cap %.1f bars away, %.1f logged in (Well Rested)', caps.away, caps.logged)
            or caps.old and string.format('Rested cap %.1f bars (Well Rested; %.1f for whoever was last played before it)',
                caps.logged, CW.CAP)
            or string.format('Rested cap %.1f bars (Well Rested)', caps.logged), SOFT, nil, CW.WIDTH - col.name - 130)
    end
    y = y + 26
    -- 3. The characters
    for _, h in ipairs({{'CHARACTER', col.name}, {'LEVEL', col.level}, {'WHERE', col.where}, {'RESTED', col.rested},
                        {'PART', col.part}}) do
        text(h[2], y, h[1], GREY, nil, 100)
    end
    y = y + 16
    for _, e in ipairs(data.chars) do
        text(col.name, y, e.name .. (e.me and '  (you)' or ''), classColor(e.class), nil, col.level - col.name - 8)
        text(col.level, y, tostring(e.level or '?'), WHITE, nil, 24)
        if e.xp and e.xpMax and e.xpMax > 0 then bar(col.level + 26, y + 5, CW.XP_W, e.xp / e.xpMax, ACCENT) end
        text(col.where, y + 1, tostring(e.where or 'not seen yet'), SOFT, nil, col.rested - col.where - 10)
        text(col.rested, y + 1, restedText(e), e.full and ACCENT or (e.rested and WHITE or GREY), nil, col.part - col.rested - 6)
        local part, pc = CW.part(e, P)
        text(col.part, y + 1, part, pc, nil, CW.WIDTH - col.part - 14)
        y = y + 18
        -- its professions, each with a bar to 150 (past it, the number alone), and the way to 25
        local x = col.name + 14
        for _, p in ipairs(e.profs or {}) do
            local w = #p.prof * 6 + 4
            text(x, y, p.prof, SOFT, nil, w)
            x = x + w + 2
            if p.rank < CW.SKILL then
                bar(x, y + 4, CW.MINI_W, p.rank / CW.SKILL, CW.CRAFTS[p.prof] and GOLD or ACCENT)
                x = x + CW.MINI_W + 5
                text(x, y, tostring(p.rank), WHITE, nil, 26)
                x = x + 30
            else
                text(x, y, tostring(p.rank), WHITE, nil, 30)
                x = x + 34
            end
        end
        if e.to then
            text(math.max(x + 8, col.part), y, 'To ' .. CW.MILESTONE .. ': ' .. e.to.levels .. (e.to.levels == 1 and ' level' or ' levels')
                .. (hours(e.to.hours) and (', ' .. hours(e.to.hours)) or ''), SOFT)
        end
        y = y + 15
        if e.left and e.left[1] and not e.me then
            text(col.name + 14, y, 'When it left: ' .. table.concat(e.left, '; '), GREY, nil, CW.WIDTH - 44)
            y = y + 14
        end
        y = y + 8
    end
    for i = ti + 1, #W.texts do W.texts[i]:Hide() end
    for i = bi + 1, #W.bars do W.bars[i].bg:Hide(); W.bars[i].fg:Hide() end
    f:SetHeight(y + 6)
    CW.shown = shown
    return shown
end

function CW.show()
    build()
    CW.draw()
    W.frame:Show()
    return true
end
function CW.toggle()
    if W.frame and W.frame:IsShown() then W.frame:Hide() else CW.show() end
end

-- QUEST-12b: a login line names the most rested of his other characters.
function CW.loginLine(data)
    -- 12-05: "how do we keep track of rested? i don't see numbers or anything that tell me how much i have of rested
    -- experience": his own pool in chat at each login, the window holding everyone's
    for _, e in ipairs(data.chars) do
        if e.me and e.rested and e.xpMax then
            local n = tostring(math.floor(e.rested * e.xpMax + 0.5)):reverse():gsub('(%d%d%d)', '%1,'):reverse():gsub('^,', '')
            FS.game.say(string.format('Rested: %s experience, %.1f of %.1f bars%s. Everyone\'s: Menu > Your characters.',
                n, e.rested, e.cap or CW.CAP, e.full and ' (full: play it)' or ''))
        end
    end
    local best
    for _, e in ipairs(data.chars) do
        if not e.me and e.rested and e.rested > 0 and (not best or e.rested > best.rested) then best = e end
    end
    if best then
        FS.game.say(string.format('Most rested of your other characters: %s (about %.1f of a bar%s).', best.name,
            best.rested, best.full and ', full' or (best.fullIn and (', full ' .. CW.fillLong(best.fullIn)))
                or (best.measured and ', with the growth since' or ', as at logout')))
    end
end

-- UI-53a: at the first login it shows once the routes are worked out (its push and parts are theirs), at most a minute late.
function CW.whenReady(n)
    n = n or 0
    if FS.ask('Craft routes', 'built') or n >= CW.WAIT_TRIES then
        CW.show()
        CW.loginLine(CW.data())
        return
    end
    CW:after(CW.WAIT_EVERY, function() CW.whenReady(n + 1) end, 'characters wait')
end

CW:listen('PLAYER_ENTERING_WORLD', function(isLogin, isReload)
    if isLogin and not isReload then CW:after(CW.SHOW_AFTER, function() CW.whenReady(0) end, 'characters at login') end
end)
CW:listen('Companion.chars', CW.toggle)
CW:listen('Debug.chars', CW.toggle)                     -- /fs chars
CW:answer('data', CW.data)
CW:answer('debug', function()
    return {shown = W.frame ~= nil and W.frame:IsShown() or false, lines = CW.shown and #CW.shown or 0}
end)
