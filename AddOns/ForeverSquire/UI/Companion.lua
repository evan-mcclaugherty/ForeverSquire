-- ForeverSquire UI: the Companion (squire/spec/director.md; the blueprint's "The UI only shows").
-- The To do list, the To do and Quick buttons, the missing buffs' buttons, the mode menu, the trip's strip and the lines
-- under the rows. It reads only what the Director (and the modules' asks) say and sends only picks, presses, Stop, a
-- mode and its menus' choices, so it can be rewritten without touching a module. It keeps only its own looks (where it
-- sits, locked or not, folded or not). Built from the game adapter's UI kit; it touches nothing else of the game.
-- Q-SEC-13: the panel holds the secure buttons, so in a fight it never moves, resizes, shows or hides; nor does the
-- buff bar. The rows live in their own frame under it and may change at any time.
--   * UI-03: a row's tooltip explains, it never repeats the row's words;
--   * UI-07: a click on the picked row does it; UI-18: the wheel scrolls the rows and, over To do, moves the pick;
--   * UI-19: lock and fold; UI-43: the missing buffs; DUNGEON-08: the Dungeon button; UI-55b: "Your characters";
--   * UI-58: the trip's strip of legs (Trips' `strip`); FIGHT-18a, FIELD-05: the To do's red edge, the Quick's pulse;
--   * QUEST-22b, JOURNEY-15: one right-click menu on a row, every module's entries (the plan's are the Director's).
local _, FS = ...
local C = FS.module('Companion', {
    job = 'The To do list, the To do and Quick buttons, and the mode switch: what you see and press.',
    saved = {version = 1, limit = 20000},
})
FS.companion = C

C.ROWS = 8                       -- the Journey window's rows, then its scroll (UI-18)
C.ERRAND_ROWS = 6                -- UI-67a: the Errands window's rows, then its own scroll
C.WAY_ROWS = 6                   -- UI-67b: the On your way window's rows (its head counts them all)
C.GAP = 6                        -- UI-67a: between the two windows, in pixels
C.WIDTH = 352                    -- DUNGEON-08: room for the Dungeon button on the switch's strip (was 300)
local ROW_H = 18
-- 11-28, his first session: the title ran under the menu and the lines past the window. Each text has its width now:
-- the title ends before the menu (just the mode), To do and the rows wrap to two lines (a row grows for them), the rest
-- is cut short with "..." and its full words are on the hover.
C.MENU_LEFT = 218                -- the header's buttons take the last 218 px (Go now beside Find, UI-40; Menu 40 wide, MODE-04)
C.TODO_H, C.QUICK_H = 36, 22
C.ICON = 14                      -- a row's task icon, in pixels (ours)
C.FOLD_W = 16                    -- UI-19: the fold's "-" / "+" at the bottom right of the list
C.EDGE = 2                       -- FIGHT-18a, FIELD-05: a button's coloured edge, in pixels
C.BUFF_SIZE, C.BUFF_GAP = 26, 3  -- UI-43 (11-17: "make them slightly smaller"), ArthasForever2's
C.DUNGEONS_SHOWN = 40            -- UI-55b, DUNGEON-07: every dungeon of his side in the companion's own list, then "All in Find"
C.GRAY_BELOW = 10                -- DUNGEON-07: its lowest boss this many levels or more under him: greyed
C.MODE_MENU_ITEMS = 20           -- UI-55c: the menu's lines (was C.MENU_ITEMS, which the row menu set to 8 after it;
                                 -- 16 until 12-16: TRAIN-19q's talent build line and JOURNEY-33b's "Ready now" lines)
C.HEAD_H = 24                    -- the header: the title and its buttons
C.SWITCH_H = 20                  -- MODE-01: the switch's strip under the header
C.TRACK_W, C.TRACK_H, C.KNOB = 26, 10, 12
C.CHIP_W = {Farming = 48, ['No Mode'] = 54, Dungeon = 52, Party = 38}   -- right of the switch (it ends near 142 px)
C.MODE_WORDS = {['No Mode'] = 'Free play'}      -- MODE-04: what the title and the chips call a mode
local KIND_COLOR = {now = {1, 0.47, 0.38}, step = {1, 0.82, 0.2}, soon = {0.55, 0.8, 1}, way = {0.6, 0.9, 0.6},
                    someday = {0.75, 0.75, 0.75}}
-- QUEST-06s (11-30: "put it on the 2nd todo button as a quest item? give it a quest border for something special"): a quest
-- item's gold, as the game's quest item buttons
local EDGE_COLOR = {red = {1, 0.15, 0.1}, pulse = {1, 0.55, 0.05}, quest = {1, 0.82, 0}}
local GOLD = '|cffffd100'
local function moneyWords(c) return FS.ask('House prices', 'money', math.floor(c or 0)) or (tostring(c) .. 'c') end
local FIT = {fits = {0.25, 0.82, 0.42}, soon = {1, 0.82, 0}, higher = {1, 0.35, 0.29}, outgrown = {0.55, 0.55, 0.55}}

local ui = FS.game.ui
local W = {}                     -- the widgets
local shown = {rows = {}, waiting = {}, buffs = {}}
local dragging = false
local offset = 0                 -- UI-18: rows scrolled past the top
local eoffset = 0                -- UI-67a: the Errands window's rows scrolled past its top
local lastTop                    -- UI-18: the To do's row last drawn, kept in view when it moves

local function say(fs, text, color)
    fs:SetText(text or '')
    local c = color or {1, 1, 1}
    fs:SetTextColor(c[1], c[2], c[3])
end
local function own() return C:saved() or {} end

local function place()
    local s = C:saved()
    local p = s and s.point
    W.panel:ClearAllPoints()
    if p then W.panel:SetPoint(p[1], ui.root(), p[2], p[3], p[4]) else W.panel:SetPoint('RIGHT', ui.root(), 'RIGHT', -80, 120) end
end

local function rememberPlace()
    local point, _, rel, x, y = W.panel:GetPoint()
    if point then C:saved().point = {point, rel or point, x or 0, y or 0} end
end

------------------------------------------------------------------------------------------------- the row's menu
-- QUEST-22b, 22d, JOURNEY-15: one menu on a row, from every module that answers `rowMenu (row)` ({title = {lines},
-- items = {{words, id}}}): Quests' "Not here" first, the plan's choices (the Director's) after. A choice announces
-- 'Companion.rowMenuPick' (module, the row's owner and key, choice).
function C.menuFor(row)
    local title, items = {}, {}
    if not row then return title, items end
    local names = FS.answering('rowMenu')
    table.sort(names, function(a, b)
        if (a == 'Director') ~= (b == 'Director') then return b == 'Director' end
        return a < b
    end)
    for _, name in ipairs(names) do
        local got = FS.ask(name, 'rowMenu', row)
        for _, l in ipairs(type(got) == 'table' and got.title or {}) do if #title < 2 then title[#title + 1] = l end end
        for _, it in ipairs(type(got) == 'table' and got.items or {}) do
            local sub                                                    -- JOURNEY-30: a choice of its own choices
            if type(it.sub) == 'table' then
                sub = {}
                for _, x in ipairs(it.sub) do sub[#sub + 1] = {words = x.words, pick = {name, row.owner, row.key, x.id}} end
            end
            items[#items + 1] = {words = it.words, pick = (not sub) and {name, row.owner, row.key, it.id} or nil, sub = sub,
                                 subTitle = it.subTitle}
        end
    end
    return title, items
end

-- A right-click on a row opens its menu as wide as its longest line (at most 360 px); a second right-click, Escape or a
-- click outside closes it. In the gamepad style (her right-click is not there, QUEST-22a) the mode menu offers it for
-- the picked row.
C.MENU_MAX = 360
C.MENU_ITEMS = 8
local drawMenu
local function rowMenuFrame()
    local m = W.rowMenu
    if not m then
        m = ui.menu(ui.frame('ForeverSquireRowMenu'))
        m:EnableMouse(true)
        local bg = ui.texture(m)
        bg:SetAllPoints()
        bg:SetColorTexture(0.08, 0.1, 0.14, 0.95)
        m.lines, m.items = {ui.text(m, 'normal'), ui.text(m, 'small')}, {}
        for i = 1, C.MENU_ITEMS do
            local b = ui.button(m)
            b.text = ui.text(b, 'small')
            b.text:SetPoint('LEFT', b, 'LEFT', 2, 0)
            b:SetScript('OnClick', function(self)
                if self.sub then                                         -- JOURNEY-30: its own choices, in its place
                    drawMenu(m, {self.subTitle or self.words}, self.sub, m.anchor)
                    return
                end
                local fn = self.fn                                       -- JOURNEY-33b: the zone's levels
                if self.pick then C:announce('rowMenuPick', unpack(self.pick)) end
                m:Hide()
                if fn then fn() end
            end)
            m.items[i] = b
        end
        m:SetScript('OnHide', function(self) self.closedAt = FS.game.now() end)
        W.rowMenu = m
    end
    return m
end
function C.rowMenu(btn)
    local m = rowMenuFrame()
    local same = m.rowId == btn.rowId
    if same and (m:IsShown() or (m.closedAt and FS.game.now() - m.closedAt < 0.3)) then m:Hide(); return end
    m:Hide()
    local title, items = C.menuFor(btn.row)
    m.rowId = btn.rowId
    if #items == 0 then return end
    drawMenu(m, title, items, btn)
end
drawMenu = function(m, title, items, btn)
    m.anchor = btn
    while #items > #m.items do table.remove(items) end
    local y, widest = 4, 120
    for i, fs in ipairs(m.lines) do
        say(fs, title[i] or '', i == 1 and {1, 0.82, 0.2} or {0.8, 0.8, 0.8})
        fs:ClearAllPoints()
        fs:SetPoint('TOPLEFT', m, 'TOPLEFT', 6, -y)
        if title[i] then y, widest = y + ROW_H, math.max(widest, math.ceil(fs:GetStringWidth()) + 14) end
    end
    for i, b in ipairs(m.items) do
        local it = items[i]
        b.pick, b.fn = it and it.pick, it and it.fn
        b.sub, b.subTitle, b.words = it and it.sub, it and it.subTitle, it and it.words
        if it then
            say(b.text, it.words, {0.7, 0.85, 1})
            b:ClearAllPoints()
            b:SetPoint('TOPLEFT', m, 'TOPLEFT', 4, -y)
            y, widest = y + ROW_H, math.max(widest, math.ceil(b.text:GetStringWidth()) + 16)
            b:Show()
        else
            b:Hide()
        end
    end
    widest = math.min(widest, C.MENU_MAX)
    for _, fs in ipairs(m.lines) do if fs.SetWidth then fs:SetWidth(widest - 12) end end
    for _, b in ipairs(m.items) do b:SetSize(widest - 8, ROW_H) end
    m:SetSize(widest, y + 4)
    m:ClearAllPoints()
    m:SetPoint('TOPLEFT', btn, 'BOTTOMLEFT', 0, -2)
    m:Show()
end

-- JOURNEY-33b (12-16: "change 'skip this zone' for 'come back to this zone, too hard' and ask when i want to come back"):
-- the Menu's zone entry opens the levels to come back at (Leveling's zoneLevels) under the menu button; a pick puts the
-- zone off till that level and asks a new plan from where he stands.
function C.zoneMenu(map, zone, planner)
    local got = FS.ask('Leveling', 'zoneLevels', map, zone)
    if type(got) ~= 'table' then return end
    local items = {}
    for _, e in ipairs(got.levels or {}) do
        local n = e.level
        items[#items + 1] = {words = e.words, fn = function()
            FS.ask('Leveling', 'setSkip', map, zone, true, n)
            FS.ask(planner or 'Leveling', 'newPath')
        end}
    end
    local m = rowMenuFrame()
    m:Hide()
    m.rowId = nil
    drawMenu(m, got.title or {}, items, W.modeBtn)
    m:ClearAllPoints()
    m:SetPoint('TOPRIGHT', W.modeBtn, 'BOTTOMRIGHT', 0, -2)
end
-- TRAIN-19q (12-16, Brightwell to Discipline): the Menu's "Talent build" opens his class's builds under the menu button
-- (the one followed marked); a pick is kept for the character and the talent line follows it
function C.buildMenu()
    local got = FS.ask('Training', 'builds')
    if type(got) ~= 'table' then return end
    local items = {}
    for _, b in ipairs(got.items or {}) do
        local n = b.n
        items[#items + 1] = {words = b.words, fn = function() FS.ask('Training', 'pickBuild', n) end}
    end
    local m = rowMenuFrame()
    m:Hide()
    m.rowId = nil
    drawMenu(m, {'Talent build'}, items, W.modeBtn)
    m:ClearAllPoints()
    m:SetPoint('TOPRIGHT', W.modeBtn, 'BOTTOMRIGHT', 0, -2)
end

------------------------------------------------------------------------------------------ the dungeons' list
-- UI-55b (11-25: "Go to a dungeon..."; DUNGEON-01b: "why not just put all the dungeons on the list? organiszed by level"):
-- the dungeons and raids of his side with an entrance (Find's own list, Dungeons' answer), by level; a click leads to
-- its entrance (the Director's pin, UI-25). The last line opens Find for all of them.
-- DUNGEON-07 (12-17: "show dungeon names as green as soon as i'm high enough level to do ALL the quests, and i want you
-- to put the level of the highest level quest i need to be for it on the end. like "City of Dalaran - 30" ... dungeons
-- whose lowest mob is 10 or more levels below me gray the name out"): every one listed (the outgrown greyed, not left
-- out), "City of Dalaran - 30" (the level its quests left for him need, Dungeons' needs), "- done", "- no quests";
-- green once he is that level, yellow 3 levels or fewer under it, red further; grey when its lowest boss (the journal's
-- levels: it lists no trash's) is 10 levels or more under him, whatever else.
C.DUNGEON_GREEN, C.DUNGEON_PLAIN = {0.25, 0.82, 0.42}, {0.85, 0.85, 0.85}
function C.dungeonList()
    local out = {}
    local who = FS.ask('Dungeons', 'me') or {}
    local level = tonumber(who.level) or 1
    local pick, names = {}, {}
    for _, r in ipairs(FS.ask('Find', 'lookup', 'dungeons', true) or {}) do             -- one line a dungeon, the journal's first
        if r.place and r.name and (not pick[r.name] or (r.from == 'journal' and pick[r.name].from ~= 'journal')) then
            if not pick[r.name] then names[#names + 1] = r.name end
            pick[r.name] = r
        end
    end
    for _, name in ipairs(names) do
        local r = pick[name]
        do
            local n = FS.ask('Dungeons', 'needs', r.name, who) or {}
            r.need, r.left, r.mine, r.top = n.need or 0, n.left or 0, n.mine or 0, n.top
            r.gray = (r.blo and level - r.blo >= C.GRAY_BELOW) or nil
            if r.left > 0 then
                r.label = r.need > 0 and (r.name .. ' - ' .. r.need) or r.name
                r.color = (r.need <= level and C.DUNGEON_GREEN) or (r.need - level <= 3 and FIT.soon) or FIT.higher
            else
                r.label = r.name .. (r.mine > 0 and ' - done' or ' - no quests')
                r.color = C.DUNGEON_PLAIN
            end
            if r.gray then r.color = FIT.outgrown end
            local lines = {}
            if r.left > 0 then
                lines[#lines + 1] = (r.need <= level and 'Every quest of it is open to you: ' or 'All its quests from level ' .. r.need .. ': ')
                    .. r.left .. ' left' .. (r.top and (r.need > level and (', the highest ' .. r.top) or '') or '')
            elseif r.mine > 0 then lines[#lines + 1] = 'Every quest of it done'
            else lines[#lines + 1] = 'No quests of it for you' end
            if r.blo then
                lines[#lines + 1] = 'Its lowest boss: level ' .. r.blo .. (r.gray and (', ' .. C.GRAY_BELOW .. ' or more under you') or '')
            end
            if r.why and r.why ~= '' then lines[#lines + 1] = 'How to get in: ' .. r.why end
            r.tip = lines
            out[#out + 1] = r
        end
    end
    table.sort(out, function(a, b)
        if (a.lo or 0) ~= (b.lo or 0) then return (a.lo or 0) < (b.lo or 0) end
        return tostring(a.name) < tostring(b.name)
    end)
    return out
end
-- DUNGEON-08 (12-17: "we almost just need a Dungeon mode button on the companion like the farming/free play ... maybe
-- when we hit the dungeon mode button it asks us which dungeon just lik ethe menu. then we can remove it from the menu?"):
-- the list opens under the Dungeon button; while a dungeon is picked its first line stops it, a pick of another switches
function C.dungeonMenu()
    local m = W.dungeons
    local anchor = (W.chips and W.chips.Dungeon) or W.modeBtn
    if not m then
        m = ui.menu(ui.frame('ForeverSquireDungeonMenu'), anchor)
        m:EnableMouse(true)
        local bg = ui.texture(m)
        bg:SetAllPoints()
        bg:SetColorTexture(0.08, 0.1, 0.14, 0.95)
        m.items = {}
        for i = 1, C.DUNGEONS_SHOWN + 2 do
            local b = ui.button(m)
            b.text = ui.text(b, 'small', C.MENU_MAX - 16, 1)
            b.text:SetPoint('LEFT', b, 'LEFT', 2, 0)
            b:SetScript('OnClick', function(self)
                if self.stop then C:announce('dungeon', false)
                elseif self.dungeon then C:announce('dungeon', self.dungeon) elseif self.all then C:announce('find') end
                m:Hide()
            end)
            b:SetScript('OnEnter', function(self)
                if self.dungeon then ui.tooltip(self, GOLD .. tostring(self.dungeon.name) .. '|r', self.dungeon.tip or {self.dungeon.why}) end
            end)
            b:SetScript('OnLeave', function() ui.hideTooltip() end)
            m.items[i] = b
        end
        if m.SetClampedToScreen then m:SetClampedToScreen(true) end                     -- DUNGEON-07: the whole list
        m:Hide()
        W.dungeons = m
    end
    if m:IsShown() then m:Hide(); return end
    local list = C.dungeonList()
    local picked = FS.ask('Director', 'dungeon')
    local lines = {}
    if type(picked) == 'table' then
        lines[1] = {stop = true, words = 'Stop going to ' .. tostring(picked.name) .. (picked.both and ' (for you both)' or '')}
    end
    for i = 1, math.min(#list, C.DUNGEONS_SHOWN) do lines[#lines + 1] = {dungeon = list[i]} end
    lines[#lines + 1] = {all = true}
    local y, widest = 4, 160
    for i, b in ipairs(m.items) do
        local l = lines[i]
        local r = l and l.dungeon
        b.dungeon, b.all, b.stop = r, (l and l.all) or nil, (l and l.stop) or nil
        if l then
            if l.stop then say(b.text, l.words, {1, 0.82, 0.2})
            elseif r then say(b.text, r.label or r.words or r.name, r.color or FIT[r.fit or ''] or {0.85, 0.85, 0.85})
            else say(b.text, (#list == 0 and 'No entrance known yet: ' or '') .. 'All dungeons and raids in Find \226\128\186', {0.7, 0.85, 1}) end
            b:ClearAllPoints()
            b:SetPoint('TOPLEFT', m, 'TOPLEFT', 4, -y)
            y, widest = y + ROW_H, math.max(widest, math.min(C.MENU_MAX, math.ceil(b.text:GetStringWidth()) + 16))
            b:Show()
        else
            b:Hide()
        end
    end
    for _, b in ipairs(m.items) do b:SetSize(widest - 8, ROW_H) end
    m:SetSize(widest, y + 4)
    m:ClearAllPoints()
    m:SetPoint('TOPLEFT', anchor, 'BOTTOMLEFT', 0, -2)
    m:Show()
end

------------------------------------------------------------------------------------------------- the mode menu
-- The modes, then what the companion does (UI-55b: a few words a line, each saying its state): the HUD and the Make
-- Money board (step 12's), the big window (UI-17), "Your characters" (UI-53; a dungeon is the Dungeon button's, DUNGEON-08),
-- the picked row's options (QUEST-22a: the gamepad style has no right-click), and lock (UI-19).
local function pickedRow()
    for i, r in ipairs(shown.rows) do if r.picked then return r, i end end
    return nil
end
function C.menuEntries()
    local items = {}                        -- MODE-04: the modes are on the switch's strip, not here
    -- QUEST-40a: Level a friend, first while a partner's copy is in his party (no room for a fourth chip)
    local partner = FS.ask('Party link', 'partner')
    if partner then
        local role = FS.ask('Party', 'friend')
        local them = tostring(partner.name or 'your partner'):match('^(%S+)')
        items[#items + 1] = {words = role == 'lead' and ('End Level a friend (' .. them .. ' follows you)')
                                 or role == 'follow' and ('End Level a friend (you follow ' .. them .. ')')
                                 or ('Level a friend: you lead, ' .. them .. ' follows'),
                             fn = function() C:announce('friend') end}
    end
    items[#items + 1] = {action = 'hud', words = 'HUD on / off'}
    -- FARM-47c (11-29: "i can't find the old HUD settings for money nodes, farm nodes, skill up nodes"): its menu
    items[#items + 1] = {words = 'HUD settings: nodes and spots', fn = function() C:announce('hudMenu') end}
    items[#items + 1] = {action = 'money', words = 'Make Money board'}
    items[#items + 1] = {action = 'window', words = 'Big window'}          -- UI/BigWindow.lua (UI-17: opened by hand)
    -- DUNGEON-08: "Go to a dungeon..." and "Stop going to X" are the Dungeon button's now (was: here, UI-55b)
    items[#items + 1] = {action = 'chars', words = 'Your characters'}         -- UI-53 (UI/Characters.lua)
    local mode = FS.ask('Director', 'mode')
    if mode == 'Leveling' then                                               -- JOURNEY-18a: his level and place now
        items[#items + 1] = {words = 'New leveling path from here', fn = function() FS.ask('Leveling', 'newPath') end}
    elseif mode == 'Party' then                                              -- JOURNEY-10d: the two's, from here
        items[#items + 1] = {words = 'New path for the two of you from here', fn = function() FS.ask('Party', 'newPath') end}
    end
    if mode == 'Leveling' or mode == 'Party' then                            -- JOURNEY-33: a zone to finish
        -- JOURNEY-33c (12-16, Brightwell in Stormwind offered "Finish this zone: Stormwind City" and "Come back to this
        -- zone, too hard: Stormwind City...": "Stormwind isn't a zone"): a capital (Game.CAPITALS) is no zone to finish
        -- or put off; the zones already marked can still be taken back from there
        local inCity = FS.inCapital and FS.inCapital() == true
        local f = FS.ask('Leveling', 'focus')
        if f then
            items[#items + 1] = {words = 'Stop finishing ' .. tostring(f.zone or 'the zone'),
                                 fn = function() FS.ask('Leveling', 'setFocus', nil) end}
        else
            local here = FS.ask('Travel', 'here') or {}
            local names = FS.ask('Quest data', 'mapNames') or {}
            local zone = here.map and (names[here.map] or here.zone)
            if zone and not here.instance and not inCity then
                items[#items + 1] = {words = 'Finish this zone: ' .. tostring(zone), fn = function()
                    FS.ask('Leveling', 'setFocus', here.map, zone)
                    FS.ask(mode == 'Party' and 'Party' or 'Leveling', 'newPath')
                end}
            end
        end
        -- JOURNEY-33a, 33b: the zone he stands in put off as too hard till a level he picks; each one can be taken back
        local here = FS.ask('Travel', 'here') or {}
        local names = FS.ask('Quest data', 'mapNames') or {}
        local skips = FS.ask('Leveling', 'skips') or {}
        local zone = here.map and (names[here.map] or here.zone)
        local planner = mode == 'Party' and 'Party' or 'Leveling'
        if zone and not here.instance and not inCity and not skips[here.map] then
            local map = here.map
            items[#items + 1] = {words = 'Come back to this zone, too hard: ' .. tostring(zone) .. '...',
                                 fn = function() C.zoneMenu(map, zone, planner) end}
        end
        local skipped = {}
        for map, v in pairs(skips) do
            local til = type(v) == 'table' and tonumber(v.til) or nil
            skipped[#skipped + 1] = {map = map, name = type(v) == 'table' and tostring(v.zone or '?') or tostring(v), til = til}
        end
        table.sort(skipped, function(a, b) return a.name < b.name end)
        for _, z in ipairs(skipped) do
            items[#items + 1] = {words = 'Ready now: ' .. z.name .. (z.til and (' (put off to level ' .. z.til .. ')') or ''),
                fn = function()
                    FS.ask('Leveling', 'setSkip', z.map, z.name, false)
                    FS.ask(planner, 'newPath')
                end}
        end
    end
    local r, i = pickedRow()
    if r then
        local _, its = C.menuFor(r)
        if #its > 0 then
            items[#items + 1] = {words = 'Options: ' .. tostring(r.words), fn = function()
                for _, btn in ipairs(W.rows) do                     -- UI-67: its widget, heads between the rows
                    if btn.rowId == r.id and btn:IsShown() then C.rowMenu(btn); break end
                end
            end}
        end
    end
    -- TRAIN-19q: the talent build followed, its list to change it (a class with two or more builds)
    local tb = FS.ask('Training', 'builds')
    if type(tb) == 'table' then
        items[#items + 1] = {words = 'Talent build: ' .. tostring(tb.following or 'not picked') .. '...',
                             fn = function() C.buildMenu() end}
    end
    -- CRATE-25: the Favor push, this character's own: says what it saves for, and turns it
    local fp = FS.ask("Merchant's Favor", 'push') or {}
    items[#items + 1] = {words = fp.on and ('Favor push: on' .. (fp.name and (' (' .. tostring(fp.name) .. ', ' .. tostring(fp.favor) .. ' Favor)')
            or ' (nothing to save for here)')) or 'Favor push: off',                -- CRATE-25a
        fn = function() FS.ask("Merchant's Favor", 'setPush', not fp.on) end}
    -- UI-55c (12-04: "where is the turn off auto flight path, settings are hard to find"; "5 better menus"): the flights
    -- switch (ROUTE-17, Trips' own setting) says its state and turns it, and the Settings page opens from here too
    local flights = FS.setting('Trips', 'flights') ~= false
    items[#items + 1] = {words = flights and 'Auto flights: on' or 'Auto flights: off', fn = function()
        local on = FS.setting('Trips', 'flights') == false
        FS.setSetting('Trips', 'flights', on)
        FS.game.say(on and 'Auto flights on: at the flight master the flight your trip takes is taken by itself (Shift held: you pick).'
            or 'Auto flights off: at the flight master you pick the flight.')
    end}
    items[#items + 1] = {words = 'Settings...', fn = function() C.open('settings') end}
    items[#items + 1] = {words = own().locked and 'Unlock: drag by the header' or 'Lock in place', fn = function()
        C:saved().locked = (not own().locked) or nil
        FS.game.say(own().locked and 'The companion is locked in place.' or 'The companion drags by its header.')
    end}
    return items
end

local function menuToggle()
    local m = W.menu
    if m:IsShown() then m:Hide() return end
    local items = C.menuEntries()
    for i, b in ipairs(W.menuItems) do
        local it = items[i]
        b.mode, b.action, b.fn = it and it.mode, it and it.action, it and it.fn
        if it and it.mode then
            say(b.text, it.mode, it.mode == FS.ask('Director', 'mode') and {1, 0.82, 0.2} or nil)
            b:Show()
        elseif it then
            say(b.text, it.words, {0.7, 0.85, 1})
            b:Show()
        else
            b:Hide()
        end
    end
    -- as wide as its longest item
    local widest = 120
    for _, b in ipairs(W.menuItems) do
        if b:IsShown() and b.text.GetStringWidth then widest = math.max(widest, math.min(C.MENU_MAX, math.ceil(b.text:GetStringWidth()) + 16)) end
    end
    for _, b in ipairs(W.menuItems) do b:SetWidth(widest - 8) end
    m:SetWidth(widest)
    m:SetHeight(math.min(#items, #W.menuItems) * ROW_H + 8)
    m:Show()
end

----------------------------------------------------------------------------------------------- the row's tooltip
-- UI-03, 03a (11-16: "i don't need the 'what' because that is already on the line in the companion. i just need a clean
-- deeper understand of why we are doing what we are doing"): why it is done, why not now, and what else is worth
-- knowing, each under its gold word; never the row's own words, nor how or where.
-- UI-64 (11-30 later: "make it easier to read with colors ... maybe nice dividers or paragraph style indention"; his
-- pick: "Sections with dividers"): each section under its gold word, its text indented, a thin divider between them;
-- the rule codes stay in Send debug, never in the tooltip ("(PROF-64, 64c)" goes, "(MONEY-24: a whole craft)" keeps its
-- words). UI-03a still holds: the title never repeats the row's words.
C.DIVIDER = '|cff3c4450' .. string.rep('-', 34) .. '|r'
C.INDENT = '   '
function C.plain(text)
    local t = tostring(text or '')
    t = t:gsub('%(Q%-%u+%-%d+%w*:%s*', '('):gsub('%((%u%u+%-%d+%w*[^:)]*):%s*', '(')
    t = t:gsub('%s*%(Q%-%u+%-[%w%.%-,%s]*%)', ''):gsub('%s*%(%u%u+%-%d[%w%.%-,%s]*%)', '')
    return t
end
function C.tipOf(row)
    local parts = {}
    if row.goal then parts[#parts + 1] = {'The quest', tostring(row.goal)} end          -- QUEST-06w: its own words
    -- QUEST-06x (12-03: "or maybe i can just get the quest text if that's not possible when i hover over something?"):
    -- the quest's own story from his log, read now, where it says who and where ("You can find Muren at the Hall of Arms")
    local story = row.storyOf and FS.ask('Quests', 'story', row.storyOf)
    if story and story ~= row.goal then parts[#parts + 1] = {'Quest text', tostring(story)} end
    if row.why then parts[#parts + 1] = {'Why', C.plain(row.why)} end
    if row.partOf then parts[#parts + 1] = {'Part of', C.plain(row.partOf)} end
    if row.wait then parts[#parts + 1] = {'Not now', C.plain(row.wait)} end
    if #parts == 0 then parts[1] = {'Why', 'No reason given.'} end
    local lines = {}
    for i, part in ipairs(parts) do
        if i > 1 then
            lines[#lines + 1] = C.DIVIDER
            lines[#lines + 1] = GOLD .. part[1] .. '|r'
        end
        for para in tostring(part[2]):gmatch('[^\n]+') do lines[#lines + 1] = C.INDENT .. para end
    end
    if row.minutes then
        lines[#lines + 1] = C.DIVIDER
        lines[#lines + 1] = string.format('|cff9aa1a8About %d min|r', math.ceil(row.minutes))
    end
    return GOLD .. parts[1][1] .. '|r', lines
end
local function showTip(owner, row)
    if not row then return end
    local title, lines = C.tipOf(row)
    ui.tooltip(owner, title, lines)
end

------------------------------------------------------------------------------------------------------ building
-- A button's coloured edge (FIGHT-18a's red, FIELD-05's orange pulse): four thin textures, shown or hidden in a fight
-- too (textures, never the button).
-- UI-62 (11-29: "can you make these look just a little bit more like buttons please the 2 todo buttons"): a raised
-- face: a dark one-pixel rim, a light line along the top and a shade along the bottom, its upper half a touch lighter, a
-- faint warm glow under the mouse, and the label a pixel down while it is pressed. The alert edges draw over it.
local function buttonLook(b, strong, h)
    local a = strong and 0.95 or 0.8
    local function tex(layer, r, g, bl, al)
        local t = ui.texture(b, layer)
        t:SetColorTexture(r, g, bl, al)
        return t
    end
    local face = tex('BACKGROUND', 0.17, 0.22, 0.29, a)
    face:SetAllPoints()
    local sheen = tex('BORDER', 1, 1, 1, 0.05)
    sheen:SetPoint('TOPLEFT', b, 'TOPLEFT', 1, -1)
    sheen:SetPoint('TOPRIGHT', b, 'TOPRIGHT', -1, -1)
    sheen:SetHeight(math.floor(h / 2))
    for _, s in ipairs({{'TOPLEFT', 'TOPRIGHT', nil, 1}, {'BOTTOMLEFT', 'BOTTOMRIGHT', nil, 1},
                        {'TOPLEFT', 'BOTTOMLEFT', 1, nil}, {'TOPRIGHT', 'BOTTOMRIGHT', 1, nil}}) do
        local rim = tex('BORDER', 0, 0, 0, 0.75)
        rim:SetPoint(s[1], b, s[1], 0, 0)
        rim:SetPoint(s[2], b, s[2], 0, 0)
        if s[3] then rim:SetWidth(s[3]) else rim:SetHeight(s[4]) end
    end
    local light = tex('BORDER', 1, 1, 1, 0.2)
    light:SetPoint('TOPLEFT', b, 'TOPLEFT', 1, -1)
    light:SetPoint('TOPRIGHT', b, 'TOPRIGHT', -1, -1)
    light:SetHeight(1)
    local shade = tex('BORDER', 0, 0, 0, 0.35)
    shade:SetPoint('BOTTOMLEFT', b, 'BOTTOMLEFT', 1, 1)
    shade:SetPoint('BOTTOMRIGHT', b, 'BOTTOMRIGHT', -1, 1)
    shade:SetHeight(2)
    -- UI-62a (11-30: "its making the top todo button sort of flash with a border highlight like its being pressed ...
    -- why doesn't it highlight the button i'm actually pushing, or the one the keybind is hitting?"): the warm glow only
    -- while the mouse is over it (the game lights its highlight layer for the button a key clicks), and the pressed look
    -- on the button whose action ran (C.flash)
    local glow = tex('ARTWORK', 1, 0.85, 0.45, 0.08)
    glow:SetPoint('TOPLEFT', b, 'TOPLEFT', 1, -1)
    glow:SetPoint('BOTTOMRIGHT', b, 'BOTTOMRIGHT', -1, 1)
    glow:Hide()
    -- UI-65 (11-30 later: "the todo buttons are boring and gray. i dunno make it more fun"): the button wears its task's
    -- colour (the same light the row, the compass and the discs show, ROUTE-14d): a stripe down its left edge, its face
    -- tinted with it; a new task lights the whole face a moment
    local stripe = tex('ARTWORK', 1, 0.82, 0.2, 0.95)
    stripe:SetPoint('TOPLEFT', b, 'TOPLEFT', 1, -1)
    stripe:SetPoint('BOTTOMLEFT', b, 'BOTTOMLEFT', 1, 1)
    stripe:SetWidth(4)
    stripe:Hide()
    local pulse = tex('ARTWORK', 1, 1, 1, 0.12)
    pulse:SetPoint('TOPLEFT', b, 'TOPLEFT', 1, -1)
    pulse:SetPoint('BOTTOMRIGHT', b, 'BOTTOMRIGHT', -1, 1)
    pulse:Hide()
    local base = {0.17, 0.22, 0.29}
    local DEFAULT = {0.17, 0.22, 0.29}
    local function pressed(self, on)
        local k = on and 0.72 or 1
        face:SetColorTexture(base[1] * k, base[2] * k, base[3] * k, a)
        if self.label then
            self.label:ClearAllPoints()
            self.label:SetPoint('CENTER', self, 'CENTER', (self.labelX or 0) + (on and 1 or 0), on and -1 or 0)
        end
    end
    b.pressedLook = pressed
    function b.theme(self, light)
        if light then
            base = {DEFAULT[1] * 0.7 + light[1] * 0.16, DEFAULT[2] * 0.7 + light[2] * 0.16, DEFAULT[3] * 0.7 + light[3] * 0.16}
            stripe:SetColorTexture(light[1], light[2], light[3], 0.95)
            stripe:Show()
        else
            base = DEFAULT
            stripe:Hide()
        end
        pressed(self, false)
    end
    function b.pulse(self)
        pulse:Show()
        C:after(C.PULSE, function() pulse:Hide() end, 'button pulse')
    end
    -- UI-28b (12-06, at the house: "i dont need to see "Every check of the visit runs..." everywhere a thousand times...  And the todo button being grayed out would be nice to see a waiting action on the button instead of just grayed out words."): the To do while the house works for
    -- him (the checks, a scan, an answer): a fill across the face as far as the checks went, and a soft light sliding
    -- slowly across it, starting over; nothing flashes (AH-28). Textures only, so a fight never blocks them.
    if strong then
        local bw = C.WIDTH - 16
        local fill = tex('BORDER', 0.36, 0.62, 0.95, 0.28)
        fill:SetPoint('TOPLEFT', b, 'TOPLEFT', 1, -1)
        fill:SetPoint('BOTTOMLEFT', b, 'BOTTOMLEFT', 1, 1)
        fill:SetWidth(1)
        fill:Hide()
        local half = C.WORK_GLINT / 2
        local glints = {}
        for i, al in ipairs({{0, 0.16}, {0.16, 0}}) do
            local t = ui.texture(b, 'ARTWORK')
            if ui.fade then ui.fade(t, {0.75, 0.88, 1}, al[1], al[2]) else t:SetColorTexture(0.75, 0.88, 1, 0.08) end
            t:SetPoint('TOPLEFT', b, 'TOPLEFT', 1 + (i - 1) * half, -1)
            t:SetPoint('BOTTOMLEFT', b, 'BOTTOMLEFT', 1 + (i - 1) * half, 1)
            t:SetWidth(half)
            t:Hide()
            t.slide = ui.slide and ui.slide(t, bw - C.WORK_GLINT - 2, C.WORK_SWEEP) or nil
            glints[i] = t
        end
        b.workFill = fill
        function b.working(self, on, frac)
            self.isWorking = on and true or nil
            self.workFrac = (on and frac) and math.min(1, math.max(0, frac)) or nil
            if self.workFrac then
                fill:SetWidth(math.max(1, math.floor((bw - 2) * self.workFrac)))
                fill:Show()
            else
                fill:Hide()
            end
            for _, t in ipairs(glints) do
                if on then
                    t:Show()
                    if t.slide and not (t.slide.IsPlaying and t.slide:IsPlaying()) then t.slide:Play() end
                else
                    if t.slide and t.slide.Stop then t.slide:Stop() end
                    t:Hide()
                end
            end
        end
    end
    if b.HookScript then
        b:HookScript('OnEnter', function() glow:Show() end)
        b:HookScript('OnLeave', function() glow:Hide() end)
        b:HookScript('OnMouseDown', function(self) pressed(self, true) end)
        b:HookScript('OnMouseUp', function(self) pressed(self, false) end)
    end
    b.face = face
end
local function edges(b)
    local e = {}
    for i, spec in ipairs({{'TOPLEFT', 'TOPRIGHT', nil, C.EDGE}, {'BOTTOMLEFT', 'BOTTOMRIGHT', nil, C.EDGE},
                           {'TOPLEFT', 'BOTTOMLEFT', C.EDGE, nil}, {'TOPRIGHT', 'BOTTOMRIGHT', C.EDGE, nil}}) do
        local t = ui.texture(b, 'OVERLAY')
        t:SetPoint(spec[1], b, spec[1], 0, 0)
        t:SetPoint(spec[2], b, spec[2], 0, 0)
        if spec[3] then t:SetWidth(spec[3]) else t:SetHeight(spec[4]) end
        t:Hide()
        t.pulse = ui.pulse and ui.pulse(t, 0.25, 1, 0.5) or nil
        e[i] = t
    end
    return e
end
local function setEdge(e, alert)
    local c = alert and EDGE_COLOR[alert]
    for _, t in ipairs(e) do
        if c then
            t:SetColorTexture(c[1], c[2], c[3], 1)
            t:Show()
            if t.pulse then
                if alert == 'pulse' then
                    if t.pulse.Play and not (t.pulse.IsPlaying and t.pulse:IsPlaying()) then t.pulse:Play() end
                elseif t.pulse.Stop then
                    t.pulse:Stop()
                end
            end
        else
            if t.pulse and t.pulse.Stop then t.pulse:Stop() end
            t:Hide()
        end
    end
end

local function buildStrip(box)
    local s = ui.frame(nil, box)
    s:SetSize(C.WIDTH - 12, 40)
    s.head = ui.text(s, 'small', C.WIDTH - 20, 1)
    s.head:SetPoint('TOPLEFT', s, 'TOPLEFT', 2, 0)
    s.what = ui.text(s, 'small', C.WIDTH - 20, 2)                                -- UI-58b: what waits there
    s.what:SetPoint('TOPLEFT', s, 'TOPLEFT', 2, -C.TRIP_HEAD_H)
    s.what:Hide()
    s.measure = ui.text(s, 'small')
    s.measure:Hide()
    s.chips = {}
    for i = 1, C.TRIP_CHIPS + 1 do
        local ch = {bg = ui.texture(s, 'ARTWORK'), text = ui.text(s, 'small', 60, 1), strike = ui.texture(s, 'OVERLAY')}
        ch.bg:SetHeight(C.TRIP_CHIP_H)
        ch.strike:SetHeight(1)
        ch.strike:SetColorTexture(0.7, 0.72, 0.76, 0.9)
        ch.bg:Hide(); ch.text:Hide(); ch.strike:Hide()
        s.chips[i] = ch
    end
    s.barBg = ui.texture(s, 'ARTWORK')
    s.barBg:SetHeight(C.TRIP_BAR_H)
    s.barBg:SetColorTexture(1, 1, 1, 0.08)
    s.bar = ui.texture(s, 'OVERLAY')
    s.bar:SetHeight(C.TRIP_BAR_H)
    s.bar:SetColorTexture(0.31, 0.64, 1, 0.9)
    s:Hide()
    return s
end

local function buildBuffs()
    local bar = ui.frame('ForeverSquireBuffBar')
    bar:SetSize(C.BUFF_SIZE, C.BUFF_SIZE)
    bar:ClearAllPoints()
    -- outside the companion's bottom-left corner, growing upward (11-17: "expand upward from the bottom left corner up on
    -- the outside of the todo"); anchored to the panel, which never moves in a fight
    bar:SetPoint('BOTTOMRIGHT', W.panel, 'BOTTOMLEFT', -4, 0)
    W.buffBar, W.buffs = bar, {}
    for i = 1, FS.director and FS.director.BUFFS_MAX or 6 do
        local b = ui.secure('Buff ' .. i)
        b:SetParent(bar)
        b:SetSize(C.BUFF_SIZE, C.BUFF_SIZE)
        b:ClearAllPoints()
        b:SetPoint('BOTTOMLEFT', bar, 'BOTTOMLEFT', 0, (i - 1) * (C.BUFF_SIZE + C.BUFF_GAP))   -- stacked upward
        local edge = ui.texture(b, 'BACKGROUND')
        edge:SetPoint('TOPLEFT', b, 'TOPLEFT', -1, 1)
        edge:SetPoint('BOTTOMRIGHT', b, 'BOTTOMRIGHT', 1, -1)
        edge:SetColorTexture(0.36, 0.70, 1.0, 0.8)
        b.icon = ui.texture(b, 'ARTWORK')
        b.icon:SetAllPoints()
        b.count = ui.text(b, 'small', C.BUFF_SIZE - 2, 1)
        b.count:SetPoint('BOTTOMRIGHT', b, 'BOTTOMRIGHT', -2, 2)
        if b.count.SetJustifyH then b.count:SetJustifyH('RIGHT') end
        b:SetScript('OnEnter', function(self)
            local r = self.row
            if not r then return end
            local lines = {}
            if r.why then lines[#lines + 1] = r.why end
            lines[#lines + 1] = GOLD .. 'A click|r'
            lines[#lines + 1] = r.how or 'Uses it.'
            ui.tooltip(self, GOLD .. tostring(r.buff) .. ' is missing|r', lines)
        end)
        b:SetScript('OnLeave', function() ui.hideTooltip() end)
        b:Hide()
        W.buffs[i] = b
    end
    bar:Hide()
end

-- A row of the list (either window's): its task icon, its words, its section's stripe; a click picks, a click on the
-- picked row does it, a right-click opens its menu.
local function newRow(box)
    local r = ui.button(box)
    r:SetSize(C.WIDTH - 12, ROW_H)
    -- ROUTE-14d's line icon of its task in its colour (the same the compass, the beacon and the discs show)
    r.icon = ui.texture(r, 'ARTWORK')
    r.icon:SetSize(C.ICON, C.ICON)
    r.icon:SetPoint('LEFT', r, 'LEFT', 2, 0)
    r.text = ui.text(r, 'small', C.WIDTH - 20 - C.ICON - 4 - C.FOLD_W + 6, 2)
    r.text:SetPoint('LEFT', r, 'LEFT', C.ICON + 6, 0)
    r.stripe = ui.texture(r, 'ARTWORK')                                     -- UI-67: its section's colour
    r.stripe:SetWidth(2)
    r.stripe:SetPoint('TOPLEFT', r, 'TOPLEFT', -4, -1)
    r.stripe:SetPoint('BOTTOMLEFT', r, 'BOTTOMLEFT', -4, 1)
    r.stripe:Hide()
    if r.RegisterForClicks then r:RegisterForClicks('LeftButtonUp', 'RightButtonUp') end
    r:SetScript('OnClick', function(self, mouse)
        if mouse == 'RightButton' then C.rowMenu(self) return end               -- QUEST-22b: its menu
        if not self.rowId then return end
        -- UI-07: a click picks; a click on the picked row does it
        if self.row and self.row.picked then C:announce('press', self.rowId) else C:announce('pick', self.rowId) end
    end)
    r:SetScript('OnEnter', function(self) showTip(self, self.row) end)
    r:SetScript('OnLeave', function() ui.hideTooltip() end)
    r:Hide()
    return r
end

local function build()
    local p = ui.frame('ForeverSquireCompanion')
    W.panel = p
    p:SetSize(C.WIDTH, C.HEAD_H + C.SWITCH_H + C.TODO_H + 4 + C.QUICK_H + 6)
    p:SetMovable(true)
    p:EnableMouse(true)
    p:RegisterForDrag('LeftButton')
    p:SetClampedToScreen(true)
    p:SetScript('OnDragStart', function(self)
        -- UI-19: never in a fight, never while he locked it
        if not FS.game.inCombat() and not own().locked then dragging = true; self:StartMoving() end
    end)
    p:SetScript('OnDragStop', function(self)
        if dragging and not FS.game.inCombat() then
            dragging = false
            self:StopMovingOrSizing()
            rememberPlace()
        end
    end)
    local bg = ui.texture(p)
    bg:SetAllPoints()
    bg:SetColorTexture(0.05, 0.07, 0.1, 0.85)

    W.title = ui.text(p, 'normal', C.WIDTH - C.MENU_LEFT - 14, 1)
    W.title:SetPoint('TOPLEFT', p, 'TOPLEFT', 8, -6)

    for _, spec in ipairs({{'findBtn', 'Find', -80, 'find'}, {'setBtn', 'Set', -44, 'settings'}}) do
        local b = ui.button(p)
        b:SetSize(34, 16)
        b:SetPoint('TOPRIGHT', p, 'TOPRIGHT', spec[3], -4)
        b.text = ui.text(b, 'small')
        b.text:SetPoint('RIGHT', b, 'RIGHT', 0, 0)
        say(b.text, spec[2])
        local what = spec[4]
        b:SetScript('OnClick', function() C.open(what) end)
        W[spec[1]] = b
    end

    -- UI-40: "Go now" in the header, beside Find (Errands keeps it with the town visit); "Full list" while on
    W.goBtn = ui.button(p)
    W.goBtn:SetSize(56, 16)
    W.goBtn:SetPoint('TOPRIGHT', p, 'TOPRIGHT', -118, -4)
    W.goBtn.text = ui.text(W.goBtn, 'small')
    W.goBtn.text:SetPoint('RIGHT', W.goBtn, 'RIGHT', 0, 0)
    say(W.goBtn.text, 'Go now')
    W.goBtn:SetScript('OnClick', function() C:announce('goNow') end)

    W.modeBtn = ui.button(p)
    W.modeBtn:SetSize(40, 16)
    W.modeBtn:SetPoint('TOPRIGHT', p, 'TOPRIGHT', -178, -4)
    W.modeBtn.text = ui.text(W.modeBtn, 'small')
    W.modeBtn.text:SetPoint('RIGHT', W.modeBtn, 'RIGHT', 0, 0)
    say(W.modeBtn.text, 'Menu')
    W.modeBtn:SetScript('OnClick', menuToggle)

    W.stopBtn = ui.button(p)
    W.stopBtn:SetSize(36, 16)
    W.stopBtn:SetPoint('TOPRIGHT', p, 'TOPRIGHT', -6, -4)
    W.stopBtn.text = ui.text(W.stopBtn, 'small')
    W.stopBtn.text:SetPoint('RIGHT', W.stopBtn, 'RIGHT', 0, 0)
    say(W.stopBtn.text, 'Stop')
    W.stopBtn:SetScript('OnClick', function() C:announce('stop') end)

    C.buildSwitch(p)
    for i, name in ipairs({'To do', 'Quick'}) do
        local b = ui.secure(name)
        b:SetParent(p)
        b:SetSize(C.WIDTH - 16, i == 1 and C.TODO_H or C.QUICK_H)
        b:ClearAllPoints()
        local top = C.HEAD_H + C.SWITCH_H
        b:SetPoint('TOPLEFT', p, 'TOPLEFT', 8, i == 1 and -top or -(top + C.TODO_H + 4))
        b.label = ui.text(b, i == 1 and 'normal' or 'small', C.WIDTH - 60, i == 1 and 2 or 1)
        buttonLook(b, i == 1, i == 1 and C.TODO_H or C.QUICK_H)                    -- UI-62
        b.labelX = 8                                                               -- UI-65: room for the task's icon
        b.label:SetPoint('CENTER', b, 'CENTER', b.labelX, 0)
        if i == 1 then                                                             -- UI-65: the task's icon at its left
            b.taskIcon = ui.texture(b, 'OVERLAY')
            b.taskIcon:SetSize(18, 18)
            b.taskIcon:SetPoint('LEFT', b, 'LEFT', 10, 0)
            b.taskIcon:Hide()
        end
        if b.label.SetJustifyH then b.label:SetJustifyH('CENTER') end
        b.edges = edges(b)
        if i == 2 then                                         -- QUEST-06s: the row's item, at the button's left
            b.icon = ui.texture(b, 'ARTWORK')
            b.icon:SetSize(C.QUICK_H - 4, C.QUICK_H - 4)
            b.icon:SetPoint('LEFT', b, 'LEFT', 3, 0)
            b.icon:Hide()
        end
        b:SetScript('OnEnter', function(self)
            local r = i == 1 and shown.top or shown.quick
            showTip(self, r)
        end)
        b:SetScript('OnLeave', function() ui.hideTooltip() end)
        W[name] = b
    end
    -- UI-18: the wheel over To do moves the pick (up: the row before)
    W['To do']:EnableMouseWheel(true)
    W['To do']:SetScript('OnMouseWheel', function(_, delta) C:announce('step', (delta or 0) > 0 and -1 or 1) end)

    -- the rows: their own frame, so they change in a fight too
    local box = ui.frame('ForeverSquireCompanionRows')
    box:SetPoint('TOPLEFT', p, 'BOTTOMLEFT', 0, 0)
    box:SetSize(C.WIDTH, ROW_H)
    W.box = box
    -- UI-67a: the two windows' grounds, the Journey's on top and the Errands' under it, a gap between
    local boxBg = ui.texture(box)
    boxBg:SetPoint('TOPLEFT', box, 'TOPLEFT', 0, 0)
    boxBg:SetSize(C.WIDTH, ROW_H)
    boxBg:SetColorTexture(0.05, 0.07, 0.1, 0.7)
    W.bgJ = boxBg
    W.bgE = ui.texture(box)
    W.bgE:SetSize(C.WIDTH, ROW_H)
    W.bgE:SetColorTexture(0.05, 0.07, 0.1, 0.7)
    W.bgE:Hide()
    W.bgW = ui.texture(box)                                                -- UI-67b: On your way's ground
    W.bgW:SetSize(C.WIDTH, ROW_H)
    W.bgW:SetColorTexture(0.05, 0.07, 0.1, 0.7)
    W.bgW:Hide()
    -- UI-18: the wheel over the rows scrolls them (the Journey's; the Errands' window has its own, below)
    box:EnableMouseWheel(true)
    box:SetScript('OnMouseWheel', function(_, delta) C.scroll((delta or 0) > 0 and -1 or 1) end)
    W.rows = {}
    for i = 1, C.ROWS do W.rows[i] = newRow(box) end
    W.strip = buildStrip(box)                                              -- UI-58
    C.buildPush(box)                                                       -- UI-64
    W.waitLine = ui.button(box)
    W.waitLine:SetSize(C.WIDTH - 12 - C.FOLD_W, ROW_H)
    W.waitLine.text = ui.text(W.waitLine, 'grey', C.WIDTH - 20 - C.FOLD_W, 1)
    W.waitLine.text:SetPoint('LEFT', W.waitLine, 'LEFT', 2, 0)
    W.waitLine:SetScript('OnEnter', function(self)
        local w = shown.waiting or {}
        ui.tooltip(self, GOLD .. 'Waiting|r', {string.format('Now %d, soon %d, on the way %d, someday %d',
            w.now or 0, w.soon or 0, w.way or 0, w.someday or 0)})
    end)
    W.waitLine:SetScript('OnLeave', function() ui.hideTooltip() end)
    -- Errands' town lines (squire/spec/errands.md): "Ready to leave" (CITY-03) and "Next city: N things waiting"
    -- (CITY-17); the details on hover, a click says them in chat
    W.townLines = {}
    for i = 1, 2 do
        local b = ui.button(box)
        b:SetSize(C.WIDTH - 12 - C.FOLD_W, ROW_H)
        b.text = ui.text(b, 'small', C.WIDTH - 20 - C.FOLD_W, 1)
        b.text:SetPoint('LEFT', b, 'LEFT', 2, 0)
        b:SetScript('OnEnter', function(self) if self.line then ui.tooltip(self, self.line.text, self.line.tip or {}) end end)
        b:SetScript('OnLeave', function() ui.hideTooltip() end)
        b:SetScript('OnClick', function(self)
            for _, l in ipairs(self.line and self.line.tip or {}) do FS.game.say(l) end
        end)
        b:Hide()
        W.townLines[i] = b
    end
    W.erows = {}                                                           -- UI-67a: the Errands window's rows
    for i = 1, C.ERRAND_ROWS do W.erows[i] = newRow(box) end
    W.wrows = {}                                                           -- UI-67b: On your way's rows
    for i = 1, C.WAY_ROWS do W.wrows[i] = newRow(box) end
    -- UI-67: the two sections' heads, Journey (gold) and Errands (blue, a click opens or folds it)
    W.heads = {}
    for _, key in ipairs({'journey', 'errands', 'way'}) do
        local h = ui.button(box)
        h:SetSize(C.WIDTH - 12 - C.FOLD_W, ROW_H)
        h.words = ui.text(h, 'small', C.WIDTH - 60, 1)
        h.words:SetPoint('LEFT', h, 'LEFT', 2, 0)
        h.count = ui.text(h, 'small', 60, 1)
        h.count:SetPoint('RIGHT', h, 'RIGHT', -2, 0)
        h.line = ui.texture(h, 'ARTWORK')
        h.line:SetHeight(1)
        h.line:SetPoint('BOTTOMLEFT', h, 'BOTTOMLEFT', 0, 1)
        h.line:SetPoint('BOTTOMRIGHT', h, 'BOTTOMRIGHT', 0, 1)
        h.key = key
        h:SetScript('OnEnter', function(self)
            local tip = C.HEAD_TIPS[self.key]
            local lines = tip[2]
            if self.where and self.where.lines then                                       -- JOURNEY-35: every zone ahead
                lines = {}
                for _, l in ipairs(self.where.lines) do lines[#lines + 1] = l end
                lines[#lines + 1] = ' '
                for _, l in ipairs(tip[2]) do lines[#lines + 1] = l end
            end
            ui.tooltip(self, tip[1], lines)
        end)
        h:SetScript('OnLeave', function() ui.hideTooltip() end)
        if key == 'errands' then h:SetScript('OnClick', function() C.toggleErrands() end) end
        h:Hide()
        W.heads[key] = h
    end
    -- UI-18: how many rows are out of view
    W.more = ui.frame(nil, box)
    W.more:SetSize(C.WIDTH - 12 - C.FOLD_W, ROW_H)
    W.more.text = ui.text(W.more, 'grey', C.WIDTH - 20 - C.FOLD_W, 1)
    W.more.text:SetPoint('LEFT', W.more, 'LEFT', 2, 0)
    W.more:Hide()
    W.emore = ui.frame(nil, box)                                           -- UI-67a: the Errands window's own
    W.emore:SetSize(C.WIDTH - 12 - C.FOLD_W, ROW_H)
    W.emore.text = ui.text(W.emore, 'grey', C.WIDTH - 20 - C.FOLD_W, 1)
    W.emore.text:SetPoint('LEFT', W.emore, 'LEFT', 2, 0)
    W.emore:Hide()
    -- UI-67a: the wheel over the Errands window scrolls its rows (a wheel only: clicks go through to the rows)
    W.errWheel = ui.frame(nil, box)
    W.errWheel:EnableMouseWheel(true)
    W.errWheel:SetScript('OnMouseWheel', function(_, delta) C.scroll((delta or 0) > 0 and -1 or 1, 'errands') end)
    W.errWheel:Hide()
    -- UI-19 (11-18: "hide should just hide the list i think"): the fold, "-" or "+", the list's last child
    W.fold = ui.button(box)
    W.fold:SetSize(C.FOLD_W, ROW_H - 2)
    W.fold:SetPoint('BOTTOMRIGHT', box, 'BOTTOMRIGHT', -2, 1)
    W.fold.text = ui.text(W.fold, 'normal')
    W.fold.text:SetPoint('CENTER', W.fold, 'CENTER', 0, 0)
    W.fold:SetScript('OnClick', function() C.fold() end)
    W.fold:SetScript('OnEnter', function(self)
        ui.tooltip(self, GOLD .. (own().folded and 'Show the list' or 'Fold the list') .. '|r',
                   {'The button, the trip and the town lines stay.'})
    end)
    W.fold:SetScript('OnLeave', function() ui.hideTooltip() end)

    -- the mode menu: our own frame (no game menu: Q-SEC-22, gamepad style)
    local m = ui.menu(ui.frame('ForeverSquireModeMenu'), W.modeBtn)
    m:SetPoint('TOPRIGHT', W.modeBtn, 'BOTTOMRIGHT', 0, -2)
    m:SetSize(140, ROW_H)
    m:EnableMouse(true)
    local mbg = ui.texture(m)
    mbg:SetAllPoints()
    mbg:SetColorTexture(0.08, 0.1, 0.14, 0.95)
    W.menu, W.menuItems = m, {}
    for i = 1, C.MODE_MENU_ITEMS do
        local b = ui.button(m)
        b:SetSize(132, ROW_H)
        b:SetPoint('TOPLEFT', m, 'TOPLEFT', 4, -4 - (i - 1) * ROW_H)
        b.text = ui.text(b, 'small', C.MENU_MAX - 16, 1)
        b.text:SetPoint('LEFT', b, 'LEFT', 2, 0)
        b:SetScript('OnClick', function(self)
            local fn = self.fn
            if self.mode then C:announce('mode', self.mode)
            elseif self.action then C:announce(self.action) end
            m:Hide()
            if fn then fn() end
        end)
        b:Hide()
        W.menuItems[i] = b
    end
    m:Hide()
    place()
    buildBuffs()
end

---------------------------------------------------------------------------------------------- the trip's strip
-- UI-58 (11-25, E1): under "To <goal> · N min left" a chip a leg, the last two done struck through, the one under way
-- lit, the next ones grey, the stop's name last; a boat, zeppelin, tram or lift under way with its time as a clock; what
-- does not fit is "+N"; under it a bar of how far into the trip he is. Trips' `strip` gives the legs.
C.TRIP_HEAD_H, C.TRIP_CHIP_H, C.TRIP_BAR_H = 16, 18, 3
C.TRIP_WHAT_H = 28               -- UI-58b: two lines of what waits at the trip's end
C.TRIP_CHIPS = 7                 -- chips on the strip at most, then "+N" (ArthasForever2's)
C.TRIP_GAP = 4
C.MODE_WORD = {walk = 'Walk', flight = 'Fly', boat = 'Boat', zeppelin = 'Zeppelin', lift = 'Lift', tram = 'Tram',
    portal = 'Portal', passage = 'Go through', teleport = 'Teleport'}
C.TIMED = {boat = true, zeppelin = true, tram = true, lift = true}   -- its wait for the departure is in its time
C.CHIP_LOOK = {done = {bg = {1, 1, 1, 0.05}, fg = {0.49, 0.53, 0.57}}, now = {bg = {0.31, 0.64, 1, 0.26}, fg = {1, 1, 1}},
    next = {bg = {1, 1, 1, 0.06}, fg = {0.66, 0.69, 0.74}}, stop = {bg = {0.31, 0.64, 1, 0.16}, fg = {0.62, 0.82, 1}},
    more = {bg = {1, 1, 1, 0}, fg = {0.55, 0.58, 0.62}}}
function C.tripClock(sec)
    sec = math.max(0, math.floor((tonumber(sec) or 0) + 0.5))
    return string.format('%d:%02d', math.floor(sec / 60), sec % 60)
end
function C.tripTime(sec)
    sec = math.max(0, math.floor((tonumber(sec) or 0) + 0.5))
    if sec < 60 then return sec .. ' s' end
    return math.ceil(sec / 60) .. ' min'
end
function C.chipWords(leg, now)
    local word = C.MODE_WORD[leg.mode or ''] or ((leg.text or '') ~= '' and leg.text) or 'Go'
    if now and C.TIMED[leg.mode or ''] then return word .. ' ' .. C.tripClock(leg.seconds) end
    return word .. ' ' .. C.tripTime(leg.seconds)
end
function C.stopWord(goal)
    goal = tostring(goal or '')
    if #goal <= 14 then return goal end
    local first = goal:match('^(%S+)')
    if first and #first >= 4 and #first <= 14 then return first end
    return goal:sub(1, 12) .. '...'
end
function C.tripChips(t)
    local out = {}
    for _, l in ipairs(t.done or {}) do out[#out + 1] = {text = C.chipWords(l), state = 'done'} end
    for i, l in ipairs(t.legs or {}) do out[#out + 1] = {text = C.chipWords(l, i == 1), state = i == 1 and 'now' or 'next'} end
    out[#out + 1] = {text = C.stopWord(t.goal), state = 'stop'}
    return out
end
-- UI-58b: what waits at the trip's end, under the head that names its place: the row's words, its "CLASS QUEST" label
-- and the line under it (what it gives)
function C.tripWhat(t)
    if not (t and t.where and t.goal) or tostring(t.goal) == tostring(t.where) then return nil end
    local row
    for _, r in ipairs(shown.rows or {}) do if r.id == t.id then row = r; break end end
    local w = tostring(t.goal)
    if row and row.tag then w = '|cffffd100' .. tostring(row.tag) .. ':|r ' .. w end
    if row and row.sub then w = w .. '  ' .. tostring(row.sub) end
    return w
end
-- Draws the strip from Trips' answer at y; its height (0 with no trip of ours under way).
-- UI-58c (12-08, "why is there a big blank gap in the companion?": the strip kept its room under the buttons but was
-- never placed, so nothing of it showed): it stands at y in the rows' box, as the push does (UI-64)
function C.drawStrip(t, y)
    local s = W.strip
    local legs = t and t.legs or {}
    if not (t and (#legs > 0 or t.where)) then s:Hide(); s.chipsShown = nil; return 0 end
    s:ClearAllPoints()
    s:SetPoint('TOPLEFT', W.box, 'TOPLEFT', 6, -(y or 2))
    local secs = tonumber(t.left)
    say(s.head, 'To ' .. tostring(t.where or t.goal) .. (secs and (' \194\183 ' .. C.tripTime(secs) .. ' left') or ''),
        {0.62, 0.82, 1})
    local what = C.tripWhat(t)                                                     -- UI-58b
    local whatH = 0
    if what then say(s.what, what, {0.86, 0.86, 0.86}); s.what:Show(); whatH = C.TRIP_WHAT_H
    else s.what:SetText(''); s.what:Hide() end
    s.whatShown = what
    if #legs == 0 then                                                             -- its legs not known yet
        for _, w in ipairs(s.chips) do w.bg:Hide(); w.text:Hide(); w.strike:Hide() end
        s.barBg:Hide(); s.bar:Hide()
        s.chipsShown = {}
        local h0 = C.TRIP_HEAD_H + whatH + 4
        s:SetHeight(h0)
        s:Show()
        return h0
    end
    local avail = C.WIDTH - 16
    local function wide(text)
        s.measure:SetText(text)
        return math.ceil(tonumber((s.measure:GetStringWidth())) or (#text * 6)) + 12
    end
    local chips = C.tripChips(t)
    local total = -C.TRIP_GAP
    for _, ch in ipairs(chips) do ch.w = wide(ch.text); total = total + ch.w + C.TRIP_GAP end
    while total > avail and chips[1] and chips[1].state == 'done' do                -- the done ones give way first
        total = total - chips[1].w - C.TRIP_GAP
        table.remove(chips, 1)
    end
    local moreW = wide('+9')
    local x, n = 2, 0
    local top = -(C.TRIP_HEAD_H + whatH)
    local function paint(w, ch, at)
        local look = C.CHIP_LOOK[ch.state] or C.CHIP_LOOK.next
        w.bg:ClearAllPoints()
        w.bg:SetPoint('TOPLEFT', s, 'TOPLEFT', at, top)
        w.bg:SetWidth(ch.w)
        w.bg:SetColorTexture(look.bg[1], look.bg[2], look.bg[3], look.bg[4])
        w.bg:Show()
        say(w.text, ch.text, look.fg)
        w.text:SetWidth(math.max(1, ch.w - 8))
        w.text:ClearAllPoints()
        w.text:SetPoint('TOPLEFT', s, 'TOPLEFT', at + 6, top - 3)
        w.text:Show()
        if ch.state == 'done' then
            w.strike:ClearAllPoints()
            w.strike:SetPoint('TOPLEFT', s, 'TOPLEFT', at + 5, top - C.TRIP_CHIP_H / 2)
            w.strike:SetWidth(math.max(1, ch.w - 10))
            w.strike:Show()
        else
            w.strike:Hide()
        end
    end
    s.chipsShown = {}
    for i, ch in ipairs(chips) do
        local room = avail - x - (i == #chips and 0 or (moreW + C.TRIP_GAP))
        if n >= C.TRIP_CHIPS or (ch.w > room and ch.state ~= 'now') then break end
        n = n + 1
        paint(s.chips[n], ch, x)
        s.chipsShown[n] = {text = ch.text, state = ch.state}
        x = x + ch.w + C.TRIP_GAP
    end
    local left = #chips - n
    if left > 0 then
        n = n + 1
        paint(s.chips[n], {text = '+' .. left, state = 'more', w = moreW}, x)
        s.chipsShown[n] = {text = '+' .. left, state = 'more'}
    end
    for i = n + 1, #s.chips do
        local w = s.chips[i]
        w.bg:Hide(); w.text:Hide(); w.strike:Hide()
    end
    local barTop = top - C.TRIP_CHIP_H - 3
    s.barBg:ClearAllPoints()
    s.barBg:SetPoint('TOPLEFT', s, 'TOPLEFT', 2, barTop)
    s.barBg:SetWidth(avail - 2)
    s.barBg:Show()
    local part = math.max(0, math.min(1, tonumber(t.part) or 0))
    s.part = part
    if part > 0 then
        s.bar:ClearAllPoints()
        s.bar:SetPoint('TOPLEFT', s, 'TOPLEFT', 2, barTop)
        s.bar:SetWidth(math.max(1, (avail - 2) * part))
        s.bar:Show()
    else
        s.bar:Hide()
    end
    local h = C.TRIP_HEAD_H + whatH + C.TRIP_CHIP_H + 3 + C.TRIP_BAR_H + 4
    s:SetHeight(h)
    s:Show()
    return h
end

------------------------------------------------------------------------------------------------- the buff bar
-- UI-43: the buttons change only out of a fight; with nothing missing the bar is gone. Their icons and counts may be
-- drawn any time.
-- UI-43a (12-14, Grimsby's Smoked Sagefish: "i know i have the food buff in my bags you had me buy it but it never has me
-- eat it"): an item named the secure way, "item:21072" (OTHER-19), is that item; read as a bare number it was none, so the
-- button showed the question mark and no count, and was never seen as his food
local function idOf(s)
    return tonumber(tostring(s or ''):match('^item:(%d+)')) or FS.game.itemId(s)
end
local function buffItem(r)
    local id = tonumber(r.item) or (type(r.item) == 'string' and idOf(r.item))
    if id then return id end
    local a = r.act
    if a and a.type == 'item' and type(a.item) == 'string' then
        local bag, slot = a.item:match('^(%-?%d+)%s+(%d+)$')
        local s = bag and FS.game.slotItem and FS.game.slotItem(tonumber(bag), tonumber(slot))
        if s then return FS.game.itemId(s.item) end
        return idOf(a.item)
    end
    return nil
end
local buffsQueued = false
function C.drawBuffs()
    if not W.buffBar then return end
    local list = shown.buffs or {}
    for i, b in ipairs(W.buffs) do
        local r = list[i]
        b.row = r
        if r then
            local id = buffItem(r)
            b.icon:SetTexture((id and FS.game.itemIcon and FS.game.itemIcon(id)) or 134400)
            local n = id and FS.ask('Characters', 'count', id, 'bags') or nil
            b.count:SetText((n and n > 1) and tostring(n) or '')
        end
    end
    if buffsQueued then return end
    buffsQueued = true
    ui.whenCalm(C, function()
        buffsQueued = false
        local rows = shown.buffs or {}
        local n = 0
        for i, b in ipairs(W.buffs) do
            if rows[i] then b:Show(); n = n + 1 else b:Hide() end
        end
        if n > 0 then
            W.buffBar:SetHeight(n * C.BUFF_SIZE + (n - 1) * C.BUFF_GAP)
            W.buffBar:Show()
        else
            W.buffBar:Hide()
        end
    end)
end

--------------------------------------------------------------------------------------------------------- drawing
-- UI-18: the rows past the top, kept so the To do's row shows when it moves.
function C.scroll(d, which)
    if which == 'errands' then eoffset = math.max(0, eoffset + (d or 0))                    -- UI-67a
    else offset = math.max(0, offset + (d or 0)) end
    C.draw(shown.rows, shown.waiting, shown.topId, shown.quick, shown.buffs)
end
-- UI-18: "N above, M below" under the rows.
function C.moreText(above, below)
    if above > 0 and below > 0 then return above .. ' above, ' .. below .. ' below' end
    if above > 0 then return above .. ' above: scroll up' end
    if below > 0 then return below .. ' more below: scroll' end
    return ''
end
function C.fold()
    C:saved().folded = (not own().folded) or nil
    C.draw(shown.rows, shown.waiting, shown.topId, shown.quick, shown.buffs)
end

-- Drawing: texts and the rows only, so it runs in a fight as well.
-- UI-67 (11-30 later: "can we divide between yellow and blue? like they each get their own section, maybe with some kind
-- of colors or way to see them apart maybe like a colored border"; his picks: sections with stripes, the errands folded
-- to one line, near ones on the compass): the list in two sections, Journey (the quests, gold) over Errands (mail,
-- repairs, vendors, buys: blue), each under its head with a stripe down each row's left edge in its colour. The Errands
-- section is one line out of a town ("Errands: ..." naming them, UI-66), open in a town or when the To do leads to an
-- errand; a click on its head opens or folds it until he next comes into or leaves a town.
-- UI-67b (12-02: "can you add a separate section just like the errands sections for the 'on your way' quests? just title
-- it On your way... and make it clear what i'm supposed to kill on my way"): a third, its rows the kills and loot of his
-- quests done as he passes, each with its count and its quest.
C.SECTION = {journey = {1, 0.82, 0.2}, errands = {0.35, 0.65, 1}, way = {1, 0.45, 0.35}}
C.WAY_TEXT = {0.95, 0.9, 0.85}
-- QUEST-25b (12-07: "you need to make timer quests actually stick out in a visibe way"): a timed row's text and stripe in
-- orange, red in its last 2 minutes (Leveling's TIMED_RED)
C.TIMED_TEXT, C.TIMED_LATE = {1, 0.55, 0.1}, {1, 0.2, 0.15}
C.TIMED_RED = 120
local function timedColor(r)
    if not r.timed then return nil end
    return (tonumber(r.timeLeft) or math.huge) <= C.TIMED_RED and C.TIMED_LATE or C.TIMED_TEXT
end
C.HEAD_TIPS = {
    journey = {GOLD .. 'Journey|r', {'Your quests, in the order the plan takes them. The To do button follows them.'}},
    errands = {'|cff59a6ffErrands|r', {'Town errands: mail, repairs, vendors, the bank, buys.',
        'Near ones (within 500 yd) are on your compass; the small button takes the one you stand at.',
        'Click to open or fold. Open in a town by itself.'}},
    way = {'|cffff7359On your way|r', {'Kill and loot these as you meet them: their quests are in your log and the plan',
        'does them on the way, never as a trip of their own. The count shows how far each is.'}},
}
function C.errandsOpen(top)
    if top and top.section == 'errands' then return true end
    local o = own().errandsOpen
    if o ~= nil then return o end
    return FS.ask('Travel', 'inTown') == true
end
function C.toggleErrands()
    local s = C:saved()
    if not s then return end
    s.errandsOpen = not C.errandsOpen(shown.top)
    C.draw(shown.rows, shown.waiting, shown.topId, shown.quick, shown.buffs)
end
C:listen('Travel.town', function()
    local s = C:saved()
    if s then s.errandsOpen = nil end
end)
-- UI-67a: each window's rows, the Journey's and the Errands'.
function C.split(rows)
    local journey, errands, way = {}, {}, {}
    for _, r in ipairs(rows) do
        if r.section == 'errands' then errands[#errands + 1] = r
        elseif r.section == 'way' then way[#way + 1] = r                                    -- UI-67b
        else journey[#journey + 1] = r end
    end
    return journey, errands, way
end
-- UI-18: the offset that keeps row `at` of a window of `n` rows in view.
function C.inView(off, at, n)
    if at <= off then return at - 1 end
    if at > off + n then return at - n end
    return off
end
local function drawRow(w, r, y)
    local sc = timedColor(r) or C.SECTION[r.section or 'journey']                 -- QUEST-25b
    w.stripe:SetColorTexture(sc[1], sc[2], sc[3], r.wait and 0.35 or 0.9)
    w.stripe:Show()
    w.rowId, w.row = r.id, r
    local prefix = (r.picked and '> ' or '') .. (r.stop and (r.stop .. '. ') or '')   -- the town's stop (CITY-08)
    local color = (r.section == 'way' and C.WAY_TEXT) or (r.wait and {0.5, 0.5, 0.5}) or timedColor(r)    -- QUEST-25b
        or KIND_COLOR[r.kind] or KIND_COLOR.step
    -- QUEST-29g ("there is NOTHING that says "CLASS QUEST" on the companion"): a row's label, and its reward's line under it
    local tag = r.tag and ('|cff' .. tostring(r.tagColor or 'ffd100') .. tostring(r.tag) .. ':|r ') or ''   -- QUEST-25b's own
    local sub = r.sub and ('\n|cffbfbfbf' .. tostring(r.sub) .. '|r') or ''
    say(w.text, prefix .. tag .. r.words .. sub, color)                       -- UI-67b: On your way's in plain sight
    local look = FS.ask('Wayfinding', 'look', r)
    if look then
        local l = r.wait and {0.5, 0.5, 0.5} or look.light
        w.icon:SetTexture(FS.game.icon(look.glyph))
        w.icon:SetVertexColor(l[1], l[2], l[3], 1)
        w.icon:Show()
    else
        w.icon:Hide()
    end
    local h = ui.textHeight(w.text, ROW_H - 4) + 4
    w:SetHeight(h)
    w:ClearAllPoints()
    w:SetPoint('TOPLEFT', W.box, 'TOPLEFT', 6, -y)
    w:Show()
    return y + h
end
local function drawMore(m, above, below, y)
    local more = C.moreText(above, below)
    if more == '' then m:Hide(); return y end
    say(m.text, more, {0.6, 0.6, 0.6})
    m:ClearAllPoints()
    m:SetPoint('TOPLEFT', W.box, 'TOPLEFT', 6, -y)
    m:Show()
    return y + ROW_H
end
local function clearRows(list, from)
    for k = from, #list do list[k].rowId, list[k].row = nil, nil; list[k]:Hide() end
end
local function drawHead(h, e, y)
    local c = C.SECTION[e.head]
    if e.head == 'journey' then
        h.where = e.where                                                                  -- JOURNEY-35
        say(h.words, ((e.where and e.where.label) or 'JOURNEY')                             -- JOURNEY-08j: DUNGEON
            .. ((e.where and e.where.head) and (' · ' .. e.where.head) or ''), c)
        say(h.count, tostring(e.n), c)
    elseif e.head == 'way' then                                                                 -- UI-67b
        say(h.words, 'ON YOUR WAY', c)
        say(h.count, tostring(e.n), c)
    elseif e.open then
        say(h.words, 'ERRANDS · on your compass', c)
        say(h.count, e.n .. '  [-]', c)
    else
        say(h.words, 'Errands: ' .. (e.names ~= '' and e.names or (e.n .. ' waiting')), c)
        say(h.count, '[+]', c)
    end
    h.line:SetColorTexture(c[1], c[2], c[3], 0.45)
    h:ClearAllPoints()
    h:SetPoint('TOPLEFT', W.box, 'TOPLEFT', 6, -y)
    h:Show()
end

-- ROUTE-20o (12-03, Moonglade: "can't tell what you are having me do the message gets cut off on the todo button"):
-- the trip and its leg (ROUTE-20m) as fits the button's two lines, the leg always whole: the trip without its
-- "(...)", then the trip's first words, then the leg alone.
C.BUTTON_CHARS = 80
C.WORK_GLINT = 56          -- UI-28b: the working light's width (px) and one slide across (s)
C.WORK_SWEEP = 1.8
local function fits(label, s)
    if #s > C.BUTTON_CHARS then return false end
    if not (label and label.IsTruncated) then return true end
    label:SetText(s)
    return not label:IsTruncated()
end
function C.legWords(trip, leg, label)
    leg = tostring(leg)
    local bare = (tostring(trip):gsub('%s*%b()$', ''))
    local short = bare:match('^(.-) · ') or bare
    for _, s in ipairs({bare .. ': ' .. leg, short .. ': ' .. leg}) do
        if fits(label, s) then return s end
    end
    return leg
end

function C.draw(rows, waiting, topId, quick, buffs)
    if not W.panel then return end
    shown = {rows = rows or {}, waiting = waiting or {}, topId = topId, quick = quick, buffs = buffs or shown.buffs or {}}
    local lead = FS.ask('Director', 'mode')
    local friend = FS.ask('Party', 'friend')                                  -- QUEST-40: its name, on both copies
    -- JOURNEY-35: the head says where the journey goes; DUNGEON-08: "DUNGEON" there, the title "Dungeon" (MODE-04)
    local where = lead and FS.ask(lead, 'where') or nil
    if type(where) ~= 'table' then where = nil end
    local title = friend == 'lead' and 'Level a friend' or friend == 'follow' and 'Following'
        or (where and where.label == 'DUNGEON' and 'Dungeon')
        or (lead and (C.MODE_WORDS[lead] or lead)) or 'ForeverSquire'
    say(W.title, tostring(title), {0.44, 0.76, 0.8})
    C.drawSwitch()
    local top, topAt
    for i, r in ipairs(shown.rows) do if r.id == topId then top, topAt = r, i end end
    shown.top = top
    local idle = FS.ask('Auction', 'houseOpen') == true and 'Nothing more at the house' or 'Nothing to do'   -- UI-28
    local busy = not top and (FS.ask('Director', 'houseBusy') or FS.ask('Director', 'idleWords'))          -- UI-28a, J-19g
    if type(busy) == 'table' and busy.words then idle = tostring(busy.words) end
    local working = type(busy) == 'table' and busy.working == true                          -- UI-28b
    -- ROUTE-20m (12-02, "Travel to Duskwood? where? how?"): a trip of ours under way names the leg it is on
    local words = top and top.words or idle
    local way = top and not top.wait and FS.ask('Trips', 'way')
    if type(way) == 'table' and way.id == top.id and way.n and way.words and way.words ~= top.words
            and not (way.mode == 'walk' and way.n == way.of) then
        words = C.legWords(top.words, way.words, W['To do'].label)                         -- ROUTE-20o
    end
    if top and top.tag and words == top.words then words = '|cffffd100' .. tostring(top.tag) .. ':|r ' .. words end   -- 29g
    say(W['To do'].label, words, top and {1, 1, 1} or (working and {0.82, 0.9, 1}) or {0.55, 0.55, 0.55})
    if W['To do'].working then W['To do']:working(working, working and busy.frac or nil) end         -- UI-28b
    say(W.Quick.label, quick and quick.words or '', {0.85, 0.85, 0.85})
    setEdge(W['To do'].edges, top and top.alert)                                     -- FIGHT-18a
    setEdge(W.Quick.edges, quick and quick.alert)                                    -- FIELD-05
    local qi = W.Quick.icon                                                          -- QUEST-06s
    local icon = quick and quick.item and FS.game.itemIcon and FS.game.itemIcon(quick.item)
    -- UI-65: each button wears its task's colour and icon; a new task lights the To do a moment
    local tl = top and FS.ask('Wayfinding', 'look', top)
    local ql = quick and FS.ask('Wayfinding', 'look', quick)
    if W['To do'].theme then
        W['To do']:theme(tl and not top.wait and tl.light or nil)
        local ti = W['To do'].taskIcon
        if ti then
            if tl and tl.glyph then
                ti:SetTexture(FS.game.icon(tl.glyph))
                local l = top.wait and {0.5, 0.5, 0.5} or tl.light or {1, 1, 1}
                ti:SetVertexColor(l[1], l[2], l[3], 1)
                ti:Show()
            else
                ti:Hide()
            end
        end
        if top and top.id ~= C.lastPulsed then
            C.lastPulsed = top.id
            W['To do']:pulse()
        end
    end
    if W.Quick.theme then
        W.Quick:theme((quick and quick.alert == 'quest' and {1, 0.82, 0}) or (ql and not (quick and quick.wait) and ql.light) or nil)
        if quick and quick.id ~= C.lastQuickPulsed then
            C.lastQuickPulsed = quick.id
            W.Quick:pulse()
        end
    end
    if qi then
        if icon then
            qi:SetTexture(icon); qi:SetVertexColor(1, 1, 1, 1); qi:Show()
        elseif ql and ql.glyph then
            qi:SetTexture(FS.game.icon(ql.glyph))
            qi:SetVertexColor(ql.light[1], ql.light[2], ql.light[3], 1)
            qi:Show()
        else
            qi:Hide()
        end
    end
    local folded = own().folded
    local y = 2
    y = y + C.drawStrip(FS.ask('Trips', 'strip'), y)                                 -- UI-58, 58c
    y = y + C.drawPush(y)                                                            -- UI-64
    -- UI-67a (12-01, his: "2 SEPARATE scrollable windows, not one window, so i can actually see the blue todos"): the
    -- Journey's rows and the Errands' in two windows, one under the other, each with its head, its own wheel and its own
    -- "N above, M below"; the To do's row kept in view in its own window (UI-18). Folded (UI-19), the town lines stay.
    local journey, errands, way = C.split(shown.rows)
    local jAt, eAt
    for i, r in ipairs(journey) do if r.id == topId then jAt = i end end
    for i, r in ipairs(errands) do if r.id == topId then eAt = i end end
    if topId ~= lastTop then
        if jAt then offset = C.inView(offset, jAt, C.ROWS) end
        if eAt then eoffset = C.inView(eoffset, eAt, C.ERRAND_ROWS) end
    end
    lastTop = topId
    offset = math.max(0, math.min(offset, #journey - C.ROWS))
    eoffset = math.max(0, math.min(eoffset, #errands - C.ERRAND_ROWS))
    for _, h in pairs(W.heads) do h:Hide() end
    if folded then
        clearRows(W.rows, 1)
        W.more:Hide()
    else
        -- JOURNEY-35: the head says where the journey goes ("JOURNEY · to Wetlands · levels 25-28"), so it shows
        -- whenever the mode can say it (asked above, with the title)
        if (#errands > 0 or #way > 0 or where) and #journey > 0 then
            drawHead(W.heads.journey, {head = 'journey', n = #journey, where = where}, y)
            y = y + ROW_H
        end
        local j = 0
        for i = offset + 1, math.min(#journey, offset + C.ROWS) do
            j = j + 1
            y = drawRow(W.rows[j], journey[i], y)
        end
        clearRows(W.rows, j + 1)
        y = drawMore(W.more, offset, math.max(0, #journey - offset - C.ROWS), y)
    end
    local count = 0
    for _, v in pairs(shown.waiting) do count = count + v end
    W.waitLine:ClearAllPoints()
    W.waitLine:SetPoint('TOPLEFT', W.box, 'TOPLEFT', 6, -y)
    local own2 = FS.ask(FS.ask('Director', 'mode') or '', 'waitingWords', count)
    if own2 == false then count = 0 end                      -- the mode shows its own line for them (Party)
    if count > 0 and not folded then
        local names = FS.ask('Director', 'waitingNames')                                       -- UI-66: say what
        say(W.waitLine.text, type(own2) == 'string' and own2
            or ('Waiting: ' .. ((type(names) == 'string' and names ~= '') and names or tostring(count))), {0.6, 0.6, 0.6})
        W.waitLine:Show()
        y = y + ROW_H
    else
        W.waitLine:Hide()
    end
    W.bgJ:SetHeight(y + 1)
    -- UI-67b: the On your way window, under the Journey's
    local wk = 0
    if #way > 0 and not folded then
        y = y + C.GAP
        local wTop = y
        drawHead(W.heads.way, {head = 'way', n = #way}, y)
        y = y + ROW_H
        for i = 1, math.min(#way, C.WAY_ROWS) do
            wk = wk + 1
            y = drawRow(W.wrows[wk], way[i], y)
        end
        W.bgW:ClearAllPoints()
        W.bgW:SetPoint('TOPLEFT', W.box, 'TOPLEFT', 0, -(wTop - 2))
        W.bgW:SetHeight(y - wTop + 4)
        W.bgW:Show()
        y = y + 2
    else
        W.bgW:Hide()
    end
    clearRows(W.wrows, wk + 1)
    -- the Errands window: its head (one line naming them while folded, UI-67), its rows, its scroll, the town's lines
    local lines = FS.ask('Errands', 'lines') or {}                 -- CITY-03, CITY-17: the town's own lines
    local withErrands = #errands > 0 and not folded
    if withErrands or #lines > 0 then
        y = y + C.GAP
        local eTop = y
        local k = 0
        W.emore:Hide()
        if withErrands then
            local open = C.errandsOpen(top)
            local names = FS.director and FS.director.namesOf and FS.director.namesOf(errands, 2) or ''
            drawHead(W.heads.errands, {head = 'errands', n = #errands, open = open, names = names}, y)
            y = y + ROW_H
            if open then
                for i = eoffset + 1, math.min(#errands, eoffset + C.ERRAND_ROWS) do
                    k = k + 1
                    y = drawRow(W.erows[k], errands[i], y)
                end
                y = drawMore(W.emore, eoffset, math.max(0, #errands - eoffset - C.ERRAND_ROWS), y)
            end
        end
        clearRows(W.erows, k + 1)
        for i, b in ipairs(W.townLines) do
            local l = lines[i]
            b.line = l
            if l then
                say(b.text, l.text, l.color or {0.6, 0.6, 0.6})
                b:ClearAllPoints()
                b:SetPoint('TOPLEFT', W.box, 'TOPLEFT', 6, -y)
                b:Show()
                y = y + ROW_H
            else
                b:Hide()
            end
        end
        W.bgE:ClearAllPoints()
        W.bgE:SetPoint('TOPLEFT', W.box, 'TOPLEFT', 0, -(eTop - 2))
        W.bgE:SetHeight(y - eTop + 4)
        W.bgE:Show()
        W.errWheel:ClearAllPoints()
        W.errWheel:SetPoint('TOPLEFT', W.box, 'TOPLEFT', 0, -(eTop - 2))
        W.errWheel:SetSize(C.WIDTH, y - eTop + 4)
        W.errWheel:Show()
        y = y + 2
    else
        clearRows(W.erows, 1)
        W.emore:Hide()
        for _, b in ipairs(W.townLines) do b:Hide() end
        W.bgE:Hide()
        W.errWheel:Hide()
    end
    say(W.goBtn.text, FS.ask('Errands', 'goNow') and 'Full list' or 'Go now')    -- UI-40
    say(W.fold.text, folded and '+' or '-', {0.75, 0.75, 0.75})                 -- UI-19
    -- the fold sits at the bottom right; the last line (or row) leaves it room
    W.box:SetHeight(math.max(ROW_H, y + 2))
    C.drawBuffs()
end

---------------------------------------------------------------------------------------- the push panel (UI-64)
-- UI-64 (11-30 later: "when in crafting mode give me numbers ... how much gold is being held for savings and how much
-- gold its gonna take to make the push ... what the main push is, to what level"; his pick: a panel and the switch's
-- tip): while Crafting Mode is on, above the rows: who and which profession, from where to which milestone, a bar of
-- the way from the last milestone, then the gold: what the push needs, what it gives back, what is held back, what he
-- has, and what is short (or that the gold is there).
C.PUSH_LINE = 14
C.PUSH_LABEL_W = 92
local PUSH_LABEL, PUSH_VALUE = {0.6, 0.63, 0.67}, {1, 1, 1}
function C.buildPush(box)
    local f = ui.button(box)
    f:SetSize(C.WIDTH - 12, C.PUSH_LINE)
    f.bg = ui.texture(f)
    f.bg:SetAllPoints()
    f.bg:SetColorTexture(0.12, 0.1, 0.05, 0.55)
    f.head = ui.text(f, 'small', C.WIDTH - 24, 1)
    f.head:SetPoint('TOPLEFT', f, 'TOPLEFT', 4, -3)
    f.bar = ui.texture(f, 'ARTWORK')
    f.barFill = ui.texture(f, 'OVERLAY')
    f.labels, f.values = {}, {}
    for i = 1, 7 do
        f.labels[i] = ui.text(f, 'small', C.PUSH_LABEL_W, 1)
        f.values[i] = ui.text(f, 'small', C.WIDTH - 24 - C.PUSH_LABEL_W, 1)
    end
    f:SetScript('OnEnter', function(self)
        local lines = {}
        for _, l in ipairs(C.pushLines(FS.ask('Crafting', 'summary'))) do lines[#lines + 1] = l end
        lines[#lines + 1] = C.DIVIDER
        lines[#lines + 1] = '|cff9aa1a8Every character helps: what the push needs is gathered, bought or mailed to the '
            .. 'crafter. Switch back to Leveling any time.|r'
        ui.tooltip(self, GOLD .. 'Crafting Mode: the push|r', lines)
    end)
    f:SetScript('OnLeave', function() ui.hideTooltip() end)
    f:Hide()
    W.push = f
end
function C.drawPush(y)
    local f = W.push
    if not f then return 0 end
    local sm = FS.ask('Director', 'goal') == 'Crafting' and FS.ask('Crafting', 'summary') or nil
    if not sm or own().folded then f:Hide(); return 0 end
    say(f.head, string.format("%s's %s  %d -> %d", tostring(sm.name), tostring(sm.prof), sm.skill, sm.mark), {1, 0.82, 0.2})
    local inner = C.WIDTH - 20
    f.bar:ClearAllPoints()
    f.bar:SetPoint('TOPLEFT', f, 'TOPLEFT', 4, -18)
    f.bar:SetSize(inner, 4)
    f.bar:SetColorTexture(0.22, 0.24, 0.28, 1)
    local share = math.max(0, math.min(1, (sm.skill - sm.start) / math.max(1, sm.mark - sm.start)))
    f.barFill:ClearAllPoints()
    f.barFill:SetPoint('TOPLEFT', f, 'TOPLEFT', 4, -18)
    f.barFill:SetSize(math.max(1, inner * share), 4)
    f.barFill:SetColorTexture(1, 0.82, 0.2, 1)
    local rows = {
        {'Points to go', string.format('%d (to %d, your next legacy point)', sm.points, sm.mark)},
        {'Push needs', moneyWords(sm.need or sm.cost) .. (sm.on and ' still to pay' or ' up front')},
        {'Gives back', 'about ' .. moneyWords(sm.back) .. ' as it sells'},
        {'Held back', moneyWords(sm.keep) .. ' for spells and repairs'},
        {'You have', moneyWords(sm.have)},
        sm.short > 0 and {'Short', moneyWords(sm.short) .. ': farm it first', {1, 0.42, 0.36}}
            or {'Gold', 'all there', {0.25, 0.82, 0.42}},
    }
    local line = 26
    for i = 1, #f.labels do
        local r = rows[i]
        local l, v = f.labels[i], f.values[i]
        if r then
            l:ClearAllPoints()
            l:SetPoint('TOPLEFT', f, 'TOPLEFT', 8, -line)
            v:ClearAllPoints()
            v:SetPoint('TOPLEFT', f, 'TOPLEFT', 8 + C.PUSH_LABEL_W, -line)
            say(l, r[1], PUSH_LABEL)
            say(v, r[2], r[3] or PUSH_VALUE)
            l:Show(); v:Show()
            line = line + C.PUSH_LINE
        else
            l:Hide(); v:Hide()
        end
    end
    local h = line + 4
    f:SetHeight(h)
    f:ClearAllPoints()
    f:SetPoint('TOPLEFT', W.box, 'TOPLEFT', 6, -y)
    f:Show()
    return h + 2
end

---------------------------------------------------------------------------------- Crafting asks first (UI-64)
-- UI-64 (his pick "Ask first": "so users can maybe think twice about crafting mode"): flipping the switch to Crafting
-- opens our own small window (no game popup: the gamepad style blocks an addon's, OTHER-14f) with the push and its gold;
-- Start switches every character, Cancel keeps Leveling. Back to Leveling never asks.
function C.askCrafting()
    local f = W.confirm
    if not f then
        f = ui.frame('ForeverSquireCraftConfirm')
        f:SetSize(360, 196)
        f:SetPoint('CENTER', ui.root(), 'CENTER', 0, 120)
        if f.SetFrameStrata then f:SetFrameStrata('DIALOG') end
        if f.EnableMouse then f:EnableMouse(true) end
        local bg = ui.texture(f)
        bg:SetAllPoints()
        bg:SetColorTexture(0.05, 0.07, 0.1, 0.96)
        f.title = ui.text(f, 'normal', 340, 1)
        f.title:SetPoint('TOP', f, 'TOP', 0, -10)
        f.body = ui.text(f, 'small', 330, 12)
        f.body:SetPoint('TOPLEFT', f, 'TOPLEFT', 14, -34)
        if f.body.SetJustifyH then f.body:SetJustifyH('LEFT') end
        local function btn(text, x, fn)
            local b = ui.button(f)
            b:SetSize(130, 24)
            b:SetPoint('BOTTOM', f, 'BOTTOM', x, 12)
            local face = ui.texture(b)
            face:SetAllPoints()
            face:SetColorTexture(0.16, 0.2, 0.26, 1)
            b.text = ui.text(b, 'normal')
            b.text:SetPoint('CENTER', b, 'CENTER', 0, 0)
            b.text:SetText(text)
            b:SetScript('OnClick', fn)
            return b
        end
        f.start = btn('Start Crafting', -72, function() f:Hide(); C:announce('switch', 'Crafting') end)
        f.cancel = btn('Cancel', 72, function() f:Hide() end)
        W.confirm = f
    end
    say(f.title, 'Start Crafting Mode?', {1, 0.82, 0.2})
    local lines = {'Questing pauses on every character while they work on one push together.', ''}
    for _, l in ipairs(C.pushLines(FS.ask('Crafting', 'summary'))) do lines[#lines + 1] = l end
    lines[#lines + 1] = ''
    lines[#lines + 1] = '|cff9aa1a8You can switch back to Leveling any time.|r'
    f.body:SetText(table.concat(lines, '\n'))
    f:Show()
end

------------------------------------------------------------------------------------------- the switch (MODE-01)
-- MODE-01 (11-29: "literally make a toggle switch with leveling and crafting on either side, can only be 1 of the 2"):
-- under the header "Leveling ◀━● Crafting", the whole account's; a click flips it for every character. MODE-02 ("then
-- farming supports both leveling and crafting mode"): Farming and Free play beside it, this character's own, lit while
-- on; MODE-03: Party while his partner is in his party, lit while it leads (a click ends it, or resumes it).
local SIDE_ON, SIDE_OFF = {1, 0.82, 0.2}, {0.55, 0.55, 0.55}
local CHIP_ON, CHIP_OFF = {0.35, 0.85, 0.45}, {0.6, 0.6, 0.6}
-- UI-64 (11-30 later: "she's really confused by what leveling mode and crafting mode does ... tell new user of the
-- companion what it does, what to expect"): each tip says what it does, what to expect and when to use it
local CHIP_TIPS = {
    Farming = {'Farming  ·  this character only', {
        'Gathers and kills for gold, or for what your plan is short of.',
        'With the switch on Leveling: gold for whoever needs it (training, gear, supplies).',
        'With the switch on Crafting: the materials the push needs, then gold for it.',
        'Use it when a row says you are short of gold. Click again to stop, or click the lit Leveling/Crafting word.'}},
    ['No Mode'] = {'Free play  ·  this character only', {
        'A quiet list: only what is urgent and what you pass near.',
        'Nothing leads you anywhere. Use it to play your own way for a while.',
        'Click again to stop, or click the lit Leveling/Crafting word.'}},
    Party = {'Party', {
        'Your partner is in your party: the adventure you share leads while this is lit.',
        'Click to end it or resume it. The Leveling/Crafting switch stays where it is.',
        'Menu > Level a friend: you follow your own leveling path and your partner follows you.'}},
    -- DUNGEON-08: what the Dungeon button does
    Dungeon = {'Dungeon  ·  this character, or you both in Party', {
        'Click to pick a dungeon: green when you are high enough for all its quests.',
        'Its quests first, wherever their givers are, then the run, then its turn-ins.',
        'While it is lit the list is only that dungeon\'s, inside it too: no leveling quests.',
        'Going into a dungeon turns it on by itself. Click again to stop it or pick another;',
        'Farming or Free play turns it off.'}},
}
-- the push's lines (the switch's tip and the confirm window), from Crafting's summary
function C.pushLines(sm)
    if not sm then return {'No push is worked out yet: the routes are still being planned.'} end
    local out = {string.format("%s's %s  %d -> %d", tostring(sm.name), tostring(sm.prof), sm.skill, sm.mark),
                 string.format('%s%d more skill points; %d is your next legacy point', C.INDENT, sm.points, sm.mark),
                 string.format('%sNeeds %s up front, gives back about %s as it sells', C.INDENT, moneyWords(sm.need or sm.cost),
                     moneyWords(sm.back)),
                 string.format('%sYou have %s; %s is held back for your next spells and repairs', C.INDENT,
                     moneyWords(sm.have), moneyWords(sm.keep))}
    if sm.short > 0 then
        out[#out + 1] = string.format('%s|cffff6b5bShort %s|r: farm it first (Farming, or the Make Money board)', C.INDENT,
            moneyWords(sm.short))
    else
        out[#out + 1] = C.INDENT .. '|cff40d26bThe gold is there.|r'
    end
    return out
end
function C.buildSwitch(p)
    local sw = ui.button(p)
    sw:SetSize(134, C.SWITCH_H - 4)
    sw:SetPoint('TOPLEFT', p, 'TOPLEFT', 8, -(C.HEAD_H - 2))
    sw.left = ui.text(sw, 'small')
    sw.left:SetPoint('LEFT', sw, 'LEFT', 0, 0)
    sw.left:SetText('Leveling')
    sw.track = ui.texture(sw, 'ARTWORK')
    sw.track:SetSize(C.TRACK_W, C.TRACK_H)
    sw.track:SetPoint('LEFT', sw, 'LEFT', 52, 0)
    sw.track:SetColorTexture(0.22, 0.26, 0.32, 1)
    sw.knob = ui.circle(sw, 'OVERLAY', C.KNOB, SIDE_ON, 1)
    sw.right = ui.text(sw, 'small')
    sw.right:SetPoint('LEFT', sw.track, 'RIGHT', 6, 0)
    sw.right:SetText('Crafting')
    sw:SetScript('OnClick', function() C.flip() end)
    local function switchTip(self)
        local lines = {GOLD .. 'LEVELING|r',
            C.INDENT .. 'Gets your characters to max level. Each follows a quest path, zone by zone;',
            C.INDENT .. 'its professions are kept on pace along the way. Use it when you want to quest.',
            C.DIVIDER, GOLD .. 'CRAFTING|r',
            C.INDENT .. 'Pauses questing. Your characters work together on one profession push to its',
            C.INDENT .. 'next milestone (150, 225, 300) for legacy points. It costs gold up front, and',
            C.INDENT .. 'goes back to Leveling by itself when no push is left.',
            C.DIVIDER, GOLD .. (FS.ask('Director', 'goal') == 'Crafting' and 'THE PUSH NOW' or 'THE PUSH IT WOULD START') .. '|r'}
        for _, l in ipairs(C.pushLines(FS.ask('Crafting', 'summary'))) do lines[#lines + 1] = C.INDENT .. l end
        lines[#lines + 1] = C.DIVIDER
        lines[#lines + 1] = '|cff9aa1a8A click switches every character. Crafting asks first.|r'
        lines[#lines + 1] = '|cff9aa1a8While Free play or Farming is on, a click on the lit word ends it.|r'      -- MODE-02a
        ui.tooltip(sw, GOLD .. 'Leveling or Crafting  ·  all your characters|r', lines)
    end
    sw:SetScript('OnEnter', switchTip)
    sw:SetScript('OnLeave', function() ui.hideTooltip() end)
    -- MODE-02a (12-06: "i hit freeplay and there's no way to exit it", he clicked Leveling and Crafting asked to start): each side's word is a
    -- button of its own over the switch; the lit side's word ends Free play or Farming (that side leads again), the other
    -- side's word, the track and the knob flip the switch as before (MODE-01, Farming kept: FARM-50b).
    local function sideHit(side, w)
        local h = ui.button(sw)
        h:SetSize(w, C.SWITCH_H - 4)
        h.side = side
        h:SetScript('OnClick', function() C.sideClick(side) end)
        h:SetScript('OnEnter', switchTip)
        h:SetScript('OnLeave', function() ui.hideTooltip() end)
        return h
    end
    sw.levelingHit = sideHit('Leveling', 50)
    sw.levelingHit:SetPoint('LEFT', sw, 'LEFT', 0, 0)
    sw.craftingHit = sideHit('Crafting', 134 - 52 - C.TRACK_W - 2)
    sw.craftingHit:SetPoint('LEFT', sw.track, 'RIGHT', 2, 0)
    W.switch = sw
    W.chips = {}
    local right = -6
    for _, name in ipairs({'No Mode', 'Farming', 'Dungeon', 'Party'}) do              -- DUNGEON-08: Dungeon beside them
        local b = ui.button(p)
        b:SetSize(C.CHIP_W[name], C.SWITCH_H - 4)
        b:SetPoint('TOPRIGHT', p, 'TOPRIGHT', right, -(C.HEAD_H - 2))
        right = right - C.CHIP_W[name] - 3
        b.bg = ui.texture(b)
        b.bg:SetAllPoints()
        b.text = ui.text(b, 'small')
        b.text:SetPoint('CENTER', b, 'CENTER', 0, 0)
        b.text:SetText(C.MODE_WORDS[name] or name)
        if name == 'Dungeon' then                                                   -- DUNGEON-08: it asks which
            b:SetScript('OnClick', function() C.dungeonMenu() end)
        else
            b:SetScript('OnClick', function() C:announce('mode', name, true) end)  -- a second click turns it off
        end
        b:SetScript('OnEnter', function(self)
            local t = CHIP_TIPS[name]
            local lines = {}
            local dg = name == 'Dungeon' and FS.ask('Director', 'dungeon')
            if type(dg) == 'table' then
                lines[1] = '|cff59d96bNow: ' .. tostring(dg.name) .. (dg.both and ' (for you both)' or '') .. '|r'
            end
            for _, l in ipairs(t[2]) do lines[#lines + 1] = C.INDENT .. l end
            ui.tooltip(self, GOLD .. t[1] .. '|r', lines)
        end)
        b:SetScript('OnLeave', function() ui.hideTooltip() end)
        W.chips[name] = b
    end
end
-- UI-71 (12-06: "the Set on the top right off the companion doesn't work anymore"): Find and Set open another module's window; when that module was stopped
-- by an error this session the press would do nothing at all, so a chat line says so and how to get it back.
C.OPENS = {find = {'Find panel', 'Find'}, settings = {'Settings', 'Settings'}}
function C.open(what)
    local o = C.OPENS[what]
    if o and FS.state(o[1]) == 'stopped' then
        FS.game.say(string.format('The %s window stopped on an error this session, so it cannot open. Type /fs debug: it '
            .. 'saves the error for us and reloads, and the window works again after the reload.', o[2]))
    end
    C:announce(what)
end
-- MODE-01: the switch flipped (Crafting asks first, UI-64).
function C.flip()
    if FS.ask('Director', 'goal') == 'Crafting' then
        C:announce('switch', 'Leveling')
    else
        C.askCrafting()                     -- UI-64: Crafting asks first, with what the push costs
    end
end
-- MODE-02a: a side's word clicked: the lit side's ends Free play or Farming; else the switch flips.
function C.sideClick(side)
    local a = FS.ask('Director', 'activity')
    if side == FS.ask('Director', 'goal') and (a == 'No Mode' or a == 'Farming') then
        C:announce('mode', side)
        return
    end
    C.flip()
end
function C.drawSwitch()
    local sw = W.switch
    if not sw then return end
    local crafting = FS.ask('Director', 'goal') == 'Crafting'
    sw.knob:ClearAllPoints()
    sw.knob:SetPoint('CENTER', sw.track, crafting and 'RIGHT' or 'LEFT', crafting and -C.KNOB / 2 + 1 or C.KNOB / 2 - 1, 0)
    local l, r = crafting and SIDE_OFF or SIDE_ON, crafting and SIDE_ON or SIDE_OFF
    sw.left:SetTextColor(l[1], l[2], l[3])
    sw.right:SetTextColor(r[1], r[2], r[3])
    sw.track:SetColorTexture(crafting and 0.32 or 0.22, crafting and 0.26 or 0.26, crafting and 0.14 or 0.32, 1)
    local own = FS.ask('Director', 'activity')
    local partner = FS.ask('Party link', 'partner')
    local dungeon = FS.ask('Director', 'dungeon') ~= nil                               -- DUNGEON-08: lit while picked
    for name, b in pairs(W.chips or {}) do
        local on = own == name or (name == 'Dungeon' and dungeon)
        if name == 'Party' and not (partner or on) then
            b:Hide()
        else
            local c = on and CHIP_ON or CHIP_OFF
            b.text:SetTextColor(c[1], c[2], c[3])
            b.bg:SetColorTexture(on and 0.12 or 0.1, on and 0.3 or 0.12, on and 0.16 or 0.15, on and 0.95 or 0.7)
            b:Show()
        end
    end
end
local function redraw() C.draw(shown.rows, shown.waiting, shown.topId, shown.quick, shown.buffs) end
C:listen('Core.ready', function()
    ui.whenCalm(C, function()
        build()
        local rows, waiting, quick, top, buffs = FS.ask('Director', 'list')
        C.draw(rows, waiting, top, quick, buffs)
    end)
end)
C:listen('Director.list', function(rows, waiting, topId, quick, buffs) C.draw(rows, waiting, topId, quick, buffs) end)
-- TRAIN-19f (12-05: "talent point todos should only show on the 2nd todo"): the talent is the Quick button's, so where
-- the two builds part (TRAIN-19c) its press opens the builds' menu under the Quick button (the row's menu, no row)
C:listen('Training.pickBuild', function()
    local q, b = shown.quick, W and W.Quick
    if not (b and q and q.owner == 'Training' and q.key == 'talent') then return end
    b.row, b.rowId = q, q.id
    C.rowMenu(b)
end)
-- UI-62a: a press shows on the button whose action ran (his key on To do doing the Quick row's: the Quick button)
C.FLASH = 0.15
C.PULSE = 0.5                    -- UI-65: s a new task lights its button
C:listen('Game.flash', function(name)
    local b = W[name]
    if not (b and b.pressedLook) then return end
    b.pressedLook(b, true)
    C:after(C.FLASH, function() b.pressedLook(b, false) end, 'press look')
end)
for _, e in ipairs({'Director.mode', 'Errands.lines', 'Trips.legs', 'Trips.started', 'Trips.ended'}) do
    C:listen(e, redraw)
end
for _, e in ipairs({'Party link.joined', 'Party link.left', 'Crafting.changed'}) do
    C:listen(e, function() C.drawSwitch() end)                                -- MODE-03: the Party chip, the switch's side
end
C:listen('Characters.bags', function() C.drawBuffs() end)                        -- UI-43: the counts
-- Q-SEC-14: a drag ends before the fight's lock starts.
C:listen('PLAYER_REGEN_DISABLED', function()
    if dragging and W.panel then
        dragging = false
        W.panel:StopMovingOrSizing()
        rememberPlace()
    end
end)

C:answer('debug', function()
    return {shown = #shown.rows, top = shown.topId, built = W.panel ~= nil, offset = offset, folded = own().folded or nil,
            locked = own().locked or nil, buffs = #(shown.buffs or {}), strip = W.strip and W.strip.chipsShown and #W.strip.chipsShown or nil}
end)
