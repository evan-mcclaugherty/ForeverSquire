-- ForeverSquire UI: the Settings page (squire/spec/director.md, part 3). Two pages, each fitting the window with no
-- scrolling and no paging (UI-51):
-- * "Who does what" states facts, who does what (UI-31): "Who levels what", each profession with every character that has
--   it, its skill and the legacy pace's line and a tick (on at first: since 11-29 every character levels every profession it
--   has, Craft routes' switch only keeps one back), with the cook and the fisherman as the most-skilled; "Characters", a
--   character a row in its class colour with Resting and its specs (the picked one lit; a click on it again clears it), a
--   Resting row dimmed; the upgrade minimums in their own "Gear" panel under it. First Aid is a profession's tick now.
-- * "Modules": every module that can be switched off (the blueprint's "Any module can be switched off": off, it raises
--   no needs and the Director carries on without it), built from the modules themselves (FS.moduleList), so a module's
--   new setting shows here with no change to this page. A module picked shows its On/Off and its settings.
-- * "Screen" (UI-70, 12-05: "ok, the personal character health bar/mana/character icon we made disappear in party lenna wants it back now so can you just make it an optional setting somewhere appropriate? you might need to redesign the menu and options"): what the addon shows on his screen and the game frames it changes, a line of
--   plain words each with its switch, gathered from the modules' own `screen` cards (a module's title, its On/Off in
--   words, its settings marked `screen`), so a new one shows here with no change to this page.
-- A change goes through the foundation (FS.setSetting, FS.setSettingOf, FS.setEnabled), which never stores a value outside
-- its setting's range; a fact another module keeps (who levels what) is that module's to change. Send debug and the
-- setup check (OTHER-16) are here too. Opened by the Companion's Set, /fs settings, /fs setup.
local _, FS = ...
local S = FS.module('Settings', {
    job = "The Settings page: who does what, every module's settings and its on/off switch, the setup check.",
    always = true,           -- the page that switches modules back on is never itself switched off
})
S.WIDTH, S.HEIGHT = 960, 560
S.LINES = 12                 -- a module's lines at most (its On/Off and its settings; 9 is the most any has, 11-29)
S.VALUE_W = 104              -- the value column, at the right of each line
S.GAP, S.ROW_H, S.HEAD_H = 12, 24, 46
S.NAME_W, S.REST_W, S.SPEC_W, S.CHAR_H = 130, 62, 72, 22
S.CHARS_W = 8 + S.NAME_W + 8 + S.REST_W + 10 + 4 * S.SPEC_W + 6 + 16
S.LEFT_W = S.WIDTH - 16 - S.GAP - S.CHARS_W          -- "Who levels what"
S.LABEL_W, S.LINE_ROW = 92, 18                       -- its profession column, a line of ticks
S.CHIP_W = math.floor((S.LEFT_W - 16 - S.LABEL_W) / 2)  -- a tick, two a line (three when two would not fit)
S.COLS, S.CELL_W, S.CELL_H = 5, 104, 18          -- the module grid
S.SIDE_W = S.WIDTH - 16 - S.COLS * S.CELL_W - S.GAP
S.MAX_ROWS = 12
S.SCREEN_ROWS = 24           -- UI-70: the Screen tab's lines at most (3 cards, 14 lines, 12-05)
S.SCREEN_W = S.WIDTH - 32
S.PROFS = {'Alchemy', 'Blacksmithing', 'Enchanting', 'Engineering', 'Leatherworking', 'Tailoring', 'Herbalism',
           'Mining', 'Skinning', 'Cooking', 'First Aid', 'Fishing'}
-- GEAR-08: each class's trees, standing in for Gear weights' names (OneForAll's) when the plug does not say.
S.SPECS = {
    WARRIOR = {'Arms', 'Fury', 'Protection'}, PALADIN = {'Holy', 'Protection', 'Retribution'},
    HUNTER = {'Beast Mastery', 'Marksmanship', 'Survival'}, ROGUE = {'Assassination', 'Combat', 'Subtlety'},
    PRIEST = {'Discipline', 'Holy', 'Shadow'}, SHAMAN = {'Elemental', 'Enhancement', 'Restoration'},
    MAGE = {'Arcane', 'Fire', 'Frost'}, WARLOCK = {'Affliction', 'Demonology', 'Destruction'},
    DRUID = {'Balance', 'Feral Combat', 'Restoration', 'Feral (Bear)'},
}
S.GEAR = {{key = 'minUpgrade', words = 'Armor: least gain to buy or craft'}, {key = 'weaponMin', words = 'Weapon: least gain'}}
S.LIT = {0.62, 0.46, 0.12}
S.PLAIN = {0.15, 0.165, 0.195}
S.NOBODY = {0.55, 0.56, 0.6}
S.GOLD = {1, 0.82, 0}
S.SETUP_SAY_AFTER = 20       -- OTHER-16: seconds after the login before the chat line (the other addons' settings loaded)

local ui = FS.game.ui
local W = {lines = {}, cells = {}, chars = {}, setup = {rows = {}}}
local tab = 'who'
local picked                 -- the module picked on the Modules page
local LINE_H = 18

local function me() return FS.game.me() end
local function say(t) FS.game.say(t) end
local function short(key) return key and (tostring(key):gsub('%-.*$', '')) or 'Nobody' end
local function valueText(v)
    if type(v) == 'boolean' then return v and 'On' or 'Off' end
    if type(v) == 'number' then return (math.floor(v) == v) and tostring(v) or string.format('%.1f', v) end
    return tostring(v)
end

---------------------------------------------------------------------------------------------- the facts (UI-31)
local function chars()
    local all = FS.ask('Characters', 'all') or {}
    local out = {}
    for key, c in pairs(all) do out[#out + 1] = c; c.key = c.key or key end
    table.sort(out, function(a, b) return tostring(a.key) < tostring(b.key) end)
    return out
end
local function classOf(key)
    local c = (FS.ask('Characters', 'all') or {})[key]
    return c and c.class and tostring(c.class):upper() or nil
end
local function knows(key, prof)
    local s = (FS.ask('Characters', 'skills', key) or {})[prof]
    return type(s) == 'table' and (s.rank or 0) > 0
end
-- His characters all share a first name ("Corwin"): the ticks show the rest of it.
function S.shortName(name)
    name = tostring(name or '')
    local first, rest = name:match('^(%S+)%s+(.+)$')
    if not first then return name end
    for _, c in ipairs(chars()) do
        if not tostring(c.key):match('^' .. first:gsub('%p', '%%%0') .. ' ') then return name end
    end
    return rest
end
function S.specsOf(class)
    local names = class and FS.ask('Gear weights', 'specs', class)
    if type(names) == 'table' and #names > 0 then return names end
    return S.SPECS[class or ''] or {}
end

-- "Who levels what" (11-29, his crafting design, squire/spec/crafting.md; PROF-02 retired): every character levels every
-- profession it has, crafts, gathering and secondaries alike; Craft routes' switch, on at first, only keeps one back. Each
-- profession lists every character that has it, with its skill and the legacy pace's line (PROF-04), and a tick.
-- {label, prof, leader (the one leveling it with the most skill), chars = {{key, name, skill, max, line, target, behind,
-- on}}}.
function S.levelerRows()
    local all = chars()
    local out = {}
    for _, p in ipairs(S.PROFS) do
        local list = {}
        for _, c in ipairs(all) do
            local s = (FS.ask('Characters', 'skills', c.key) or {})[p]
            if type(s) == 'table' and (s.rank or 0) > 0 then
                local pace = FS.ask('Craft routes', 'pace', c.key, p) or {}
                list[#list + 1] = {key = c.key, name = short(c.key), class = c.class and tostring(c.class):upper(),
                                   skill = pace.skill or s.rank, max = pace.max or s.max, line = pace.line,
                                   target = pace.target, behind = pace.behind,
                                   on = FS.ask('Craft routes', 'levels', c.key, p) ~= false}
            end
        end
        if #list > 0 then
            table.sort(list, function(a, b)
                if (a.skill or 0) ~= (b.skill or 0) then return (a.skill or 0) > (b.skill or 0) end
                return a.key < b.key
            end)
            out[#out + 1] = {label = p, prof = p, leader = FS.ask('Craft routes', 'leveler', p), chars = list}
        end
    end
    return out
end
-- The cook (PROF-10: the most-skilled character leveling Cooking, who makes the experience food) and the fisherman (the
-- fisherman Fishing keeps, else the most-skilled leveling Fishing): {cook, fisherman}.
function S.roles()
    return {cook = FS.ask('Cooking', 'cook') or FS.ask('Craft routes', 'leveler', 'Cooking'),
            fisherman = FS.ask('Fishing', 'fisherman') or FS.ask('Craft routes', 'leveler', 'Fishing')}
end
-- "Characters": {key, name, class, level, resting, spec (0 from talents), specs, me}.
function S.charRows()
    local out = {}
    for _, c in ipairs(chars()) do
        local class = c.class and tostring(c.class):upper()
        out[#out + 1] = {key = c.key, name = short(c.key), class = class, level = c.level, resting = c.resting == true,
                         spec = FS.settingOf('Gear', 'spec', c.key) or 0, specs = S.specsOf(class), me = c.key == me()}
    end
    return out
end
-- The page as plain lines (UI-31: "Settings state facts, who does what"): the tests and the chat.
function S.factsText()
    local t = {}
    for _, r in ipairs(S.levelerRows()) do
        local each = {}
        for _, c in ipairs(r.chars) do
            each[#each + 1] = c.name .. ' ' .. tostring(c.skill) .. (c.line and ('/' .. c.line) or '') .. (c.on and '' or ' (kept back)')
        end
        t[#t + 1] = r.label .. ': ' .. table.concat(each, ', ')
    end
    local roles = S.roles()
    t[#t + 1] = 'Cook (most skill): ' .. short(roles.cook)
    t[#t + 1] = 'Fisherman: ' .. short(roles.fisherman)
    for _, c in ipairs(S.charRows()) do
        local spec = c.spec > 0 and c.specs[c.spec] or 'from talents'
        t[#t + 1] = c.name .. ': ' .. (c.resting and 'resting' or 'playing') .. ', spec ' .. tostring(spec)
    end
    return t
end

---------------------------------------------------------------------------------------------------- the changes
-- A tick is that character's own switch in Craft routes, for him and the others alike (Settings.leveler, which Craft
-- routes takes through FS.setSettingOf); said when nothing took it.
function S.toggleLeveling(prof, key)
    if not (prof and key) then return end
    local on = FS.ask('Craft routes', 'levels', key, prof) == false
    S:announce('leveler', prof, key, on)
    if (FS.ask('Craft routes', 'levels', key, prof) ~= false) ~= on then
        say(prof .. ' for ' .. short(key) .. ': not switched (Craft routes did not take it; is it switched off?).')
    end
    S.draw()
end
function S.toggleResting(key)
    local on = FS.settingOf('Characters', 'resting', key) ~= true
    FS.setSettingOf('Characters', 'resting', on, key)
    S.draw()
end
function S.setSpec(key, i)
    local cur = FS.settingOf('Gear', 'spec', key) or 0
    FS.setSettingOf('Gear', 'spec', cur == i and 0 or i, key)
    S.draw()
end
function S.stepGear(k, dir)
    local spec
    for _, m in ipairs(FS.moduleList()) do
        if m.name == 'Gear' then for _, s in ipairs(m.settings) do if s.key == k then spec = s end end end
    end
    if not spec then return end
    local v = spec.value + dir * (spec.step or 5)
    if spec.min and v < spec.min then v = spec.min end
    if spec.max and v > spec.max then v = spec.max end
    FS.setSetting('Gear', k, v)
    S.draw()
end

--------------------------------------------------------------------------------------------- the setup check (OTHER-16)
-- OTHER-16 (11-22: "9 setup list yes"; the list of 11-21): what the addon counts on in the game and the other addons, a
-- line each, OK or Check, and why. A game setting has a Fix button (his click sets it); another addon's setting is a step
-- to do in that addon (never written into its saved settings). An addon that is not there is no line. Once a session a
-- chat line says how many are to check. Left out of ArthasForever2's list: Shortest Path's own arrow and minimap line off
-- (Trips stands them down itself while our legs lead, JOURNEY-09, and they guide when its part is picked), and its
-- journey tracker off (QUEST-18e: until ForeverSquire's own trip strip shows on the companion).
-- ROUTE-05d, JOURNEY-09: a mage's teleport only when it saves Trips' teleportMinutes (the Settings page's, 10 at first).
local function teleportMin() return FS.setting('Trips', 'teleportMinutes') or 10 end
local function loaded(name) return FS.game.isLoaded(name) end
local function spfDB() return loaded('ShortestPathForever') and (FS.game.otherAddonSettings().spf) or nil end
S.SETUP = {
    {text = 'Game: friendly NPC nameplates on', why = 'The marks over your errand NPCs need them (ROUTE-14).',
     check = function() local v = FS.game.cvarText('nameplateShowFriendlyNPCs'); if v == nil then return nil end; return v == '1' end,
     fix = function() return FS.game.setCVarText('nameplateShowFriendlyNPCs', '1') end},
    {text = 'Game: interact icons over NPCs off', why = 'You turned them off; Sparkles_Forever kept turning them back on.',
     check = function() local v = FS.game.cvarText('SoftTargetIconInteract'); if v == nil then return nil end; return v == '0' end,
     fix = function() return FS.game.setCVarText('SoftTargetIconInteract', '0') end},
    {text = 'Sparkles_Forever off', why = 'It switches your finders and turns the interact icons back on at every login.',
     check = function() if loaded('Sparkles_Forever') then return false end end,
     step = 'AddOns list (character select): untick Sparkles_Forever'},
    {text = 'TrackingSwitch_X off', why = 'ForeverSquire switches Ore and Herb tracking itself (FARM-45).',
     check = function() if loaded('TrackingSwitch_X') then return false end end,
     step = 'AddOns list (character select): untick TrackingSwitch_X'},
    {text = "GatherMate2's own minimap icons off", why = 'Ours replace them; both at once crowd the minimap.',
     check = function()
         if not loaded('GatherMate2') then return nil end
         local v = FS.game.otherAddonSettings().gatherMinimap
         if v == nil then return nil end
         return v == false
     end,
     step = '/gathermate, Display: untick "Show Minimap Icons"'},
    {text = "Shortest Path's journeys on", why = 'Far trips go through it (flights, the tram, boats); off, the arrow points straight (ROUTE-01b).',
     check = function() local db = spfDB(); if not db then return nil end; return db.journey ~= false end,
     step = '/path, Guidance page: tick "Enable journeys"'},
    {text = "Shortest Path's trips to map pins off", why = 'Our pin for a near place would start a trip of its own (ROUTE-20k).',
     check = function() local db = spfDB(); if not db then return nil end; return db.mapPinRoutes == false end,
     step = '/path, Guidance page, Planning: untick "Route to your map pin"'},
    {text = 'Shortest Path: teleports only when they save your minimum',
     why = "A rune is spent only when the teleport saves the minutes set in Trips' settings (ROUTE-05d, JOURNEY-09).",
     check = function()
         local db = spfDB()
         if not db or classOf(me()) ~= 'MAGE' then return nil end
         return db.teleports ~= false and (db.teleportMin or 0) >= teleportMin() * 60
     end,
     step = '/path, Guidance page, Route choices: tick "Use class teleports", "Minimum teleport saving" to your minimum'},
    {text = 'OneForAll on', why = 'Gear is weighed with its stat weights (GEAR-08).',
     check = function() return loaded('OneForAll') end,
     step = 'AddOns list (character select): tick OneForAll'},
    {text = 'Waypoint UI out', why = 'ForeverSquire draws its own beacon; Waypoint UI would draw a second marker (ROUTE-20a).',
     check = function() if loaded('WaypointUI') then return false end end,
     step = 'The desktop app takes it out at its next update (or untick Waypoint UI in the AddOns list)'},
}
-- The lines that apply: {ok, text, why, fix, step}.
function S.setupLines()
    local out = {}
    for _, e in ipairs(S.SETUP) do
        local okC, ok = pcall(e.check)
        if okC and ok ~= nil then
            out[#out + 1] = {ok = ok, text = e.text, why = e.why, fix = (not ok) and e.fix or nil, step = (not ok) and e.step or nil}
        end
    end
    return out
end
function S.setupLeft()
    local n = 0
    for _, l in ipairs(S.setupLines()) do if not l.ok then n = n + 1 end end
    return n
end

----------------------------------------------------------------------------------------------------- the widgets
local function smallButton(parent, w, h)
    local b = ui.button(parent)
    b:SetSize(w, h or 16)
    b.bg = ui.texture(b)
    b.bg:SetAllPoints()
    b.bg:SetColorTexture(S.PLAIN[1], S.PLAIN[2], S.PLAIN[3], 1)
    b.text = ui.text(b, 'small', w - 6, 1)
    b.text:SetPoint('CENTER', b, 'CENTER', 0, 0)
    if b.text.SetJustifyH then b.text:SetJustifyH('CENTER') end
    return b
end
local function lit(b, on)
    local c = on and S.LIT or S.PLAIN
    b.bg:SetColorTexture(c[1], c[2], c[3], 1)
    b.on = on and true or nil
end
local function classColor(class)
    local c = FS.game.classColor and FS.game.classColor(class)
    return c or {1, 1, 1}
end
local function panel(parent, title, sub, w)
    local f = ui.frame(nil, parent)
    f:SetWidth(w)
    local bg = ui.texture(f)
    bg:SetAllPoints()
    bg:SetColorTexture(0.085, 0.095, 0.115, 1)
    f.title = ui.text(f, 'normal', w - 24, 1)
    f.title:SetPoint('TOPLEFT', f, 'TOPLEFT', 10, -8)
    f.title:SetText(title)
    f.title:SetTextColor(S.GOLD[1], S.GOLD[2], S.GOLD[3])
    if sub then
        f.sub = ui.text(f, 'grey', w - 20, 1)
        f.sub:SetPoint('TOPLEFT', f, 'TOPLEFT', 10, -26)
        f.sub:SetText(sub)
    end
    return f
end

local function buildWho(f)
    local top = -32
    local lv = panel(f, 'Who levels what', 'Every character levels what it has (skill / the pace now). Untick to keep one back.',
                     S.LEFT_W)
    lv:SetPoint('TOPLEFT', f, 'TOPLEFT', 8, top)
    lv:SetHeight(S.HEIGHT - 32 - 34)
    W.levelers = lv
    W.roles = ui.text(lv, 'small', S.LEFT_W - 20, 1)
    W.roles:SetPoint('TOPLEFT', lv, 'TOPLEFT', 10, -S.HEAD_H)
    W.profLabels, W.chips = {}, {}
    -- the right column: Characters, then Gear under it
    local chw = S.WIDTH - 16 - S.LEFT_W - S.GAP
    local ch = panel(f, 'Characters', 'Resting characters are left out of the plans. The spec decides how gear is weighed.', chw)
    ch:SetPoint('TOPLEFT', f, 'TOPLEFT', 8 + S.LEFT_W + S.GAP, top)
    ch:SetHeight(S.HEAD_H + 16 + S.MAX_ROWS * S.CHAR_H + 8)
    W.charsPanel = ch
    local x0 = 12
    for _, h in ipairs({{'Character', x0}, {'Resting', x0 + S.NAME_W + 4},
                        {'Spec (a click again: from talents)', x0 + S.NAME_W + 14 + S.REST_W}}) do
        local t = ui.text(ch, 'grey', 220, 1)
        t:SetPoint('TOPLEFT', ch, 'TOPLEFT', h[2], -S.HEAD_H)
        t:SetText(h[1])
    end
    for i = 1, S.MAX_ROWS do
        local r = ui.button(ch)
        r:SetSize(chw - 16, S.CHAR_H)
        r:SetPoint('TOPLEFT', ch, 'TOPLEFT', 8, -S.HEAD_H - 16 - (i - 1) * S.CHAR_H)
        local hl = ui.texture(r, 'HIGHLIGHT')                       -- UI-51: a row lights under the mouse
        hl:SetAllPoints()
        hl:SetColorTexture(1, 0.82, 0, 0.08)
        r.name = ui.text(r, 'small', S.NAME_W, 1)
        r.name:SetPoint('LEFT', r, 'LEFT', 4, 0)
        r.rest = smallButton(r, S.REST_W, S.CHAR_H - 6)
        r.rest:SetPoint('LEFT', r, 'LEFT', 4 + S.NAME_W + 4, 0)
        r.rest.text:SetText('Resting')
        r.rest:SetScript('OnClick', function() if r.data then S.toggleResting(r.data.key) end end)
        r.spec = {}
        for j = 1, 4 do
            local s = smallButton(r, S.SPEC_W, S.CHAR_H - 6)
            if j == 1 then s:SetPoint('LEFT', r.rest, 'RIGHT', 10, 0) else s:SetPoint('LEFT', r.spec[j - 1], 'RIGHT', 2, 0) end
            s:SetScript('OnClick', function() if r.data then S.setSpec(r.data.key, j) end end)
            s:SetScript('OnEnter', function(self) if self.full then ui.tooltip(self, self.full, {}) end end)
            s:SetScript('OnLeave', function() ui.hideTooltip() end)
            r.spec[j] = s
        end
        r:Hide()
        W.chars[i] = r
    end
    local gear = panel(f, 'Gear', 'Bought or made only when this much better.', chw)
    gear:SetPoint('TOPLEFT', ch, 'BOTTOMLEFT', 0, -S.GAP)
    gear:SetHeight(S.HEAD_H + #S.GEAR * S.ROW_H + 6)
    W.gear = gear
    W.gearLines = {}
    for i, g in ipairs(S.GEAR) do
        local r = ui.frame(nil, gear)
        r:SetSize(chw - 16, S.ROW_H)
        r:SetPoint('TOPLEFT', gear, 'TOPLEFT', 8, -S.HEAD_H - (i - 1) * S.ROW_H)
        r.label = ui.text(r, 'small', chw - 130, 1)
        r.label:SetPoint('LEFT', r, 'LEFT', 4, 0)
        r.label:SetText(g.words)
        r.plus = smallButton(r, 20)
        r.plus:SetPoint('RIGHT', r, 'RIGHT', -2, 0)
        r.plus.text:SetText('+')
        r.plus:SetScript('OnClick', function() S.stepGear(g.key, 1) end)
        r.val = ui.text(r, 'small', 46, 1)
        r.val:SetPoint('RIGHT', r.plus, 'LEFT', -4, 0)
        if r.val.SetJustifyH then r.val:SetJustifyH('CENTER') end
        r.minus = smallButton(r, 20)
        r.minus:SetPoint('RIGHT', r.val, 'LEFT', -4, 0)
        r.minus.text:SetText('-')
        r.minus:SetScript('OnClick', function() S.stepGear(g.key, -1) end)
        W.gearLines[i] = r
    end
end

-- A line of switches (the Modules page's side panel, the Screen tab): a title, a module's On/Off, or a setting.
local function lineWidget(parent, rowW)
    local w = ui.button(parent)
    w:SetSize(rowW, LINE_H)
    w.label = ui.text(w, 'small', rowW - S.VALUE_W - 22, 2)
    w.label:SetPoint('LEFT', w, 'LEFT', 2, 0)
    w.val = ui.text(w, 'small', 56, 1)
    if w.val.SetJustifyH then w.val:SetJustifyH('CENTER') end
    w.val:SetPoint('RIGHT', w, 'RIGHT', -24, 0)
    w.a = smallButton(w, 40)
    w.a:SetPoint('RIGHT', w, 'RIGHT', -84, 0)
    w.a:SetScript('OnClick', function() if w.line then S.change(w.line, -1) end end)
    w.b = smallButton(w, 20)
    w.b:SetPoint('RIGHT', w, 'RIGHT', -2, 0)
    w.b:SetScript('OnClick', function() if w.line then S.change(w.line, 1) end end)
    w:SetScript('OnEnter', function(self)
        local l = self.line
        if l and l.kind == 'module' then ui.tooltip(self, l.module, {l.job})
        elseif l and l.kind == 'setting' then ui.tooltip(self, l.s.words or l.s.key, {'Now: ' .. valueText(l.s.value)}) end
    end)
    w:SetScript('OnLeave', function() ui.hideTooltip() end)
    w:Hide()
    return w
end

local function buildModules(f)
    W.modNote = ui.text(f, 'grey', S.COLS * S.CELL_W, 1)
    W.modNote:SetPoint('TOPLEFT', f, 'TOPLEFT', 10, -32)
    W.modNote:SetText('Every module can be switched off: off, it raises no needs and the rest carry on. Pick one.')
    for i = 1, 120 do
        local c = smallButton(f, S.CELL_W - 4, S.CELL_H - 2)
        local col, row = (i - 1) % S.COLS, math.floor((i - 1) / S.COLS)
        c:SetPoint('TOPLEFT', f, 'TOPLEFT', 8 + col * S.CELL_W, -50 - row * S.CELL_H)
        if c.text.SetJustifyH then c.text:SetJustifyH('LEFT') end
        c:SetScript('OnClick', function(self) if self.mod then picked = self.mod; S.draw() end end)
        c:SetScript('OnEnter', function(self) if self.mod then ui.tooltip(self, self.mod, {self.job or ''}) end end)
        c:SetScript('OnLeave', function() ui.hideTooltip() end)
        c:Hide()
        W.cells[i] = c
    end
    local side = panel(f, 'A module', nil, S.SIDE_W)
    side:SetPoint('TOPLEFT', f, 'TOPLEFT', 8 + S.COLS * S.CELL_W + S.GAP, -32)
    side:SetHeight(S.HEIGHT - 72)
    W.side = side
    W.sideJob = ui.text(side, 'grey', S.SIDE_W - 20, 3)
    W.sideJob:SetPoint('TOPLEFT', side, 'TOPLEFT', 10, -28)
    for i = 1, S.LINES do W.lines[i] = lineWidget(side, S.SIDE_W - 16) end
end

-- UI-70: the Screen tab, one panel of lines
local function buildScreen(f)
    local p = panel(f, 'Your screen', 'What the addon shows on your screen, and the game frames it changes. A click switches it.',
                    S.WIDTH - 16)
    p:SetPoint('TOPLEFT', f, 'TOPLEFT', 8, -32)
    p:SetHeight(S.HEIGHT - 32 - 34)
    W.screen = p
    W.screenLines = {}
    for i = 1, S.SCREEN_ROWS do W.screenLines[i] = lineWidget(p, S.SCREEN_W) end
end

local function tabButton(f, label, which, x)
    local b = smallButton(f, 100, 18)
    b:SetPoint('TOPLEFT', f, 'TOPLEFT', x, -6)
    b.text:SetText(label)
    b:SetScript('OnClick', function() tab = which; S.draw() end)
    return b
end

local function build()
    local f = ui.frame('ForeverSquireSettings')
    W.frame = f
    ui.window(f)
    f:SetSize(S.WIDTH, S.HEIGHT)
    f:SetPoint('CENTER', ui.root(), 'CENTER', 0, 40)
    f:EnableMouse(true)
    local bg = ui.texture(f)
    bg:SetAllPoints()
    bg:SetColorTexture(0.05, 0.07, 0.1, 0.96)
    local title = ui.text(f, 'normal', 200, 1)
    title:SetPoint('TOPLEFT', f, 'TOPLEFT', 8, -6)
    title:SetText('ForeverSquire settings')
    W.tabWho = tabButton(f, 'Who does what', 'who', 230)
    W.tabMods = tabButton(f, 'Modules', 'modules', 336)
    W.tabScreen = tabButton(f, 'Screen', 'screen', 442)                          -- UI-70
    local close = smallButton(f, 50)
    close:SetPoint('TOPRIGHT', f, 'TOPRIGHT', -6, -6)
    close.text:SetText('Close')
    close:SetScript('OnClick', function() f:Hide() end)
    local setup = smallButton(f, 100)
    setup:SetPoint('RIGHT', close, 'LEFT', -6, 0)
    setup.text:SetText('Setup check')
    setup:SetScript('OnClick', function() S.showSetup() end)
    W.setupButton = setup
    W.who = ui.frame(nil, f)
    W.who:SetAllPoints()
    buildWho(W.who)
    W.mods = ui.frame(nil, f)
    W.mods:SetAllPoints()
    buildModules(W.mods)
    W.screenPage = ui.frame(nil, f)
    W.screenPage:SetAllPoints()
    buildScreen(W.screenPage)
    local debugB = smallButton(f, 90)
    debugB:SetPoint('BOTTOMRIGHT', f, 'BOTTOMRIGHT', -8, 8)
    debugB.text:SetText('Send debug')
    debugB:SetScript('OnClick', function() FS.debug.send() end)
    local dt = ui.text(f, 'grey', 330, 1)
    dt:SetPoint('BOTTOMRIGHT', f, 'BOTTOMRIGHT', -104, 10)
    dt:SetText('Something wrong? Send debug saves a report and reloads.')
    if dt.SetJustifyH then dt:SetJustifyH('RIGHT') end
    f:Hide()
end

------------------------------------------------------------------------------------------------------- drawing
-- A profession's label, and a character's tick: lit when it levels it; its name in the class colour, its skill and the
-- pace's line (orange when behind it); on hover the numbers in words.
local function labelAt(i)
    local t = W.profLabels[i]
    if t then return t end
    t = ui.text(W.levelers, 'small', S.LABEL_W - 4, 1)
    W.profLabels[i] = t
    return t
end
local function chipAt(i)
    local b = W.chips[i]
    if b then return b end
    b = ui.button(W.levelers)
    b:SetSize(S.CHIP_W - 4, S.LINE_ROW - 2)
    b.box = ui.texture(b, 'ARTWORK')
    b.box:SetSize(10, 10)
    b.box:SetPoint('LEFT', b, 'LEFT', 2, 0)
    b.text = ui.text(b, 'small', S.CHIP_W - 20, 1)
    b.text:SetPoint('LEFT', b, 'LEFT', 16, 0)
    local hl = ui.texture(b, 'HIGHLIGHT')
    hl:SetAllPoints()
    hl:SetColorTexture(1, 0.82, 0, 0.08)
    b:SetScript('OnClick', function(self) if self.prof then S.toggleLeveling(self.prof, self.key) end end)
    b:SetScript('OnEnter', function(self) if self.tip then ui.tooltip(self, self.tipTitle, self.tip) end end)
    b:SetScript('OnLeave', function() ui.hideTooltip() end)
    b.chip = i
    W.chips[i] = b
    return b
end
local function hex(c) return string.format('%02x%02x%02x', math.floor(c[1] * 255), math.floor(c[2] * 255), math.floor(c[3] * 255)) end

local function drawWho()
    local rows = S.levelerRows()
    local roles = S.roles()
    W.roles:SetText('Cook (most skill): ' .. short(roles.cook) .. '   \194\183   Fisherman: ' .. short(roles.fisherman))
    -- two ticks a line, or three when two would run past the panel (no scrolling, UI-51)
    local topY = S.HEAD_H + 22
    local room = math.floor((S.HEIGHT - 32 - 34 - topY - 6) / S.LINE_ROW)
    local per = 2
    local function linesFor(n) local t = 0 for _, r in ipairs(rows) do t = t + math.ceil(#r.chars / n) end return t end
    if linesFor(per) > room then per = 3 end
    local chipW = math.floor((S.LEFT_W - 16 - S.LABEL_W) / per)
    for _, t in ipairs(W.profLabels) do t:Hide() end
    for _, b in ipairs(W.chips) do b:Hide(); b.prof = nil end
    local y, li, ci, shown = topY, 0, 0, 0
    for _, r in ipairs(rows) do
        local need = math.ceil(#r.chars / per)
        if (y - topY) / S.LINE_ROW + need > room then break end
        shown = shown + 1
        li = li + 1
        local l = labelAt(li)
        l:SetText(r.label)
        l:ClearAllPoints()
        l:SetPoint('TOPLEFT', W.levelers, 'TOPLEFT', 10, -y - 2)
        l:Show()
        for i, c in ipairs(r.chars) do
            ci = ci + 1
            local b = chipAt(ci)
            b:SetSize(chipW - 4, S.LINE_ROW - 2)
            b.text:SetWidth(chipW - 22)
            local col, line = (i - 1) % per, math.floor((i - 1) / per)
            b:ClearAllPoints()
            b:SetPoint('TOPLEFT', W.levelers, 'TOPLEFT', 8 + S.LABEL_W + col * chipW, -y - line * S.LINE_ROW)
            local cc = classColor(c.class)
            local nums = tostring(c.skill or '?') .. (c.line and (' / ' .. c.line) or '')
            local numC = (c.behind or 0) > 0 and 'ff9a3c' or 'a8b0bc'
            b.text:SetText('|cff' .. hex(cc) .. S.shortName(c.name) .. '|r |cff' .. numC .. nums .. '|r')
            local bc = c.on and S.LIT or S.PLAIN
            b.box:SetColorTexture(bc[1], bc[2], bc[3], 1)
            b.on, b.prof, b.key = c.on or nil, r.prof, c.key
            if b.SetAlpha then b:SetAlpha(c.on and 1 or 0.6) end
            b.tipTitle = c.name .. ': ' .. r.label .. (r.leader == c.key and ' (most skill)' or '')
            b.tip = {string.format('Skill %s of %s; the legacy pace is at %s now%s (PROF-04).', tostring(c.skill), tostring(c.max),
                         tostring(c.line or '?'), (c.behind or 0) > 0 and (', ' .. c.behind .. ' behind as far as its ranks reach') or ''),
                     c.on and 'Leveled. A click keeps it back.' or 'Kept back. A click levels it again.'}
            b:Show()
        end
        y = y + need * S.LINE_ROW
    end
    if shown < #rows then
        li = li + 1
        local l = labelAt(li)
        l:SetText('+' .. (#rows - shown) .. ' more')
        l:ClearAllPoints()
        l:SetPoint('TOPLEFT', W.levelers, 'TOPLEFT', 10, -y - 2)
        l:Show()
    end
    if #rows == 0 then
        li = li + 1
        local l = labelAt(li)
        l:SetText('No profession read yet')
        l:ClearAllPoints()
        l:SetPoint('TOPLEFT', W.levelers, 'TOPLEFT', 10, -topY - 2)
        l:Show()
    end
    for i, g in ipairs(S.GEAR) do W.gearLines[i].val:SetText(tostring(FS.setting('Gear', g.key) or '?') .. '%') end
    local cs = S.charRows()
    for i, r in ipairs(W.chars) do
        local d = cs[i]
        r.data = d
        if d then
            r.name:SetText(d.name .. (d.level and (' (' .. d.level .. ')') or '') .. (d.me and ' \194\183 you' or ''))
            local c = classColor(d.class)
            r.name:SetTextColor(c[1], c[2], c[3])
            lit(r.rest, d.resting)
            for j, s in ipairs(r.spec) do
                local name = d.specs[j]
                if name then
                    s.text:SetText(name)
                    s.full = name
                    lit(s, d.spec == j)
                    s:Show()
                else
                    s:Hide()
                end
            end
            if r.SetAlpha then r:SetAlpha(d.resting and 0.55 or 1) end
            r:Show()
        else
            r:Hide()
        end
    end
end

-- The Modules page's lines for the module picked: its On/Off, then its settings.
function S.moduleLines(name)
    for _, m in ipairs(FS.moduleList()) do
        if m.name == name and not m.always then
            local out = {{kind = 'module', module = m.name, state = m.state, job = m.job}}
            for _, s in ipairs(m.settings or {}) do out[#out + 1] = {kind = 'setting', module = m.name, s = s} end
            return out, m
        end
    end
    return {}
end
-- UI-70: the Screen tab's lines, the modules' `screen` cards by their order: a title, the module's On/Off in its card's
-- words (when it has them), then its settings marked `screen`.
function S.screenLines()
    local cards = {}
    for i, m in ipairs(FS.moduleList()) do
        if type(m.screen) == 'table' then cards[#cards + 1] = {m = m, order = tonumber(m.screen.order) or 9, i = i} end
    end
    table.sort(cards, function(a, b) if a.order ~= b.order then return a.order < b.order end return a.i < b.i end)
    local out = {}
    for _, c in ipairs(cards) do
        local m, sc = c.m, c.m.screen
        out[#out + 1] = {kind = 'head', words = sc.title or m.name}
        if sc.words and not m.always then
            out[#out + 1] = {kind = 'module', module = m.name, state = m.state, job = m.job, words = sc.words}
        end
        for _, s in ipairs(m.settings or {}) do
            if s.screen then out[#out + 1] = {kind = 'setting', module = m.name, s = s} end
        end
    end
    return out
end
function S.switchable()
    local out = {}
    for _, m in ipairs(FS.moduleList()) do if not m.always then out[#out + 1] = m end end
    return out
end

-- One line filled: a title (gold, no switch), a module's On/Off (its card's words on the Screen tab, else "This
-- module"), or a setting (- value + for a number, On/Off for a switch).
local function fillLine(w, l)
    w.line = l
    w.val:Hide()
    w.a:ClearAllPoints()
    if l.kind == 'head' then
        w.label:SetText(l.words)
        w.label:SetTextColor(S.GOLD[1], S.GOLD[2], S.GOLD[3])
        w.a:Hide()
        w.b:Hide()
    elseif l.kind == 'module' then
        local stopped = l.state == 'stopped'
        if l.words then
            w.label:SetText(l.words .. (stopped and ' (stopped by an error: Send debug has it)' or ''))
            w.label:SetTextColor(0.9, 0.9, 0.9)
        else
            w.label:SetText(stopped and 'Stopped by an error (Send debug has it)' or 'This module')
            w.label:SetTextColor(0.44, 0.76, 0.8)
        end
        w.a:SetWidth(60)
        w.a:SetPoint('RIGHT', w, 'RIGHT', -24, 0)
        w.a.text:SetText(l.state == 'off' and 'Off' or (stopped and 'Stopped' or 'On'))
        w.a:Show()
        w.b:Hide()
    else
        local v = l.s.value
        w.label:SetText(l.s.words or l.s.key)
        w.label:SetTextColor(0.9, 0.9, 0.9)
        if type(v) == 'number' then
            w.a:SetWidth(20)
            w.a:SetPoint('RIGHT', w, 'RIGHT', -84, 0)
            w.a.text:SetText('-')
            w.val:SetText(valueText(v))
            w.val:Show()
            w.b.text:SetText('+')
            w.a:Show()
            w.b:Show()
        elseif type(v) == 'boolean' then
            w.a:SetWidth(60)
            w.a:SetPoint('RIGHT', w, 'RIGHT', -24, 0)
            w.a.text:SetText(valueText(v))
            w.a:Show()
            w.b:Hide()
        else
            w.val:SetText(valueText(v))
            w.val:Show()
            w.a:Hide()
            w.b:Hide()
        end
    end
end
-- The lines laid out down a panel from y, a little room before each title but the first.
local function placeLines(widgets, all, parent, y)
    for i, w in ipairs(widgets) do
        local l = all[i]
        if not l then
            w.line = nil
            w:Hide()
        else
            w:Show()
            fillLine(w, l)
            if l.kind == 'head' and i > 1 then y = y + 8 end
            local h = ui.textHeight(w.label, LINE_H - 4) + 4
            w:SetHeight(h)
            w:ClearAllPoints()
            w:SetPoint('TOPLEFT', parent, 'TOPLEFT', 8, -y)
            y = y + h
        end
    end
end

local function drawModules()
    local mods = S.switchable()
    if not picked and mods[1] then picked = mods[1].name end
    for i, c in ipairs(W.cells) do
        local m = mods[i]
        c.mod, c.job = m and m.name or nil, m and m.job or nil
        if m then
            c.text:SetText(m.name)
            local col = m.state == 'ready' and {0.85, 0.95, 0.85} or (m.state == 'stopped' and {1, 0.4, 0.35} or {0.5, 0.5, 0.52})
            c.text:SetTextColor(col[1], col[2], col[3])
            lit(c, m.name == picked)
            c:Show()
        else
            c:Hide()
        end
    end
    local all, m = S.moduleLines(picked)
    W.side.title:SetText(picked or 'A module')
    W.sideJob:SetText(m and m.job or '')
    placeLines(W.lines, all, W.side, 28 + ui.textHeight(W.sideJob, 12) + 8)
end

-- UI-70: the Screen tab
local function drawScreen() placeLines(W.screenLines, S.screenLines(), W.screen, 50) end

function S.draw()
    if not W.frame then return end
    lit(W.tabWho, tab == 'who')
    lit(W.tabMods, tab == 'modules')
    lit(W.tabScreen, tab == 'screen')
    W.who:Hide(); W.mods:Hide(); W.screenPage:Hide()
    if tab == 'who' then W.who:Show(); drawWho()
    elseif tab == 'screen' then W.screenPage:Show(); drawScreen()
    else W.mods:Show(); drawModules() end
end

function S.change(l, dir)
    if l.kind == 'module' then
        FS.setEnabled(l.module, l.state ~= 'ready')
    else
        local s, v = l.s, l.s.value
        if type(v) == 'number' then
            local nv = v + dir * (s.step or 1)
            if s.min and nv < s.min then nv = s.min end
            if s.max and nv > s.max then nv = s.max end
            FS.setSetting(l.module, s.key, nv)
        elseif type(v) == 'boolean' then
            FS.setSetting(l.module, s.key, not v)
        end
    end
    S.draw()
end

------------------------------------------------------------------------------------------------- the setup window
local function buildSetup()
    local f = ui.window(ui.frame('ForeverSquireSetup'))
    f:SetSize(640, 200)
    f:SetPoint('CENTER', ui.root(), 'CENTER', 0, 60)
    f:EnableMouse(true)
    local bg = ui.texture(f)
    bg:SetAllPoints()
    bg:SetColorTexture(0.055, 0.06, 0.075, 0.97)
    local title = ui.text(f, 'normal', 400, 1)
    title:SetPoint('TOPLEFT', f, 'TOPLEFT', 10, -8)
    title:SetText('ForeverSquire: setup check')
    local close = smallButton(f, 50)
    close:SetPoint('TOPRIGHT', f, 'TOPRIGHT', -8, -6)
    close.text:SetText('Close')
    close:SetScript('OnClick', function() f:Hide() end)
    for i = 1, #S.SETUP do
        local r = ui.frame(nil, f)
        r:SetSize(620, 36)
        r:SetPoint('TOPLEFT', f, 'TOPLEFT', 10, -32 - (i - 1) * 38)
        r.mark = ui.text(r, 'small', 44, 1)
        r.mark:SetPoint('TOPLEFT', r, 'TOPLEFT', 0, -2)
        r.text = ui.text(r, 'small', 330, 1)
        r.text:SetPoint('TOPLEFT', r, 'TOPLEFT', 48, -2)
        r.why = ui.text(r, 'grey', 560, 1)
        r.why:SetPoint('TOPLEFT', r, 'TOPLEFT', 48, -18)
        r.fix = smallButton(r, 50)
        r.fix:SetPoint('TOPRIGHT', r, 'TOPRIGHT', 0, -2)
        r.fix.text:SetText('Fix')
        r.step = ui.text(r, 'small', 230, 2)
        r.step:SetPoint('TOPRIGHT', r, 'TOPRIGHT', 0, -2)
        r:Hide()
        W.setup.rows[i] = r
    end
    W.setup.frame = f
    f:Hide()
end
function S.drawSetup()
    local f = W.setup.frame
    if not f then return end
    local lines = S.setupLines()
    for i, r in ipairs(W.setup.rows) do
        local l = lines[i]
        if l then
            r.mark:SetText(l.ok and 'OK' or 'Check')
            if l.ok then r.mark:SetTextColor(0.25, 0.82, 0.25) else r.mark:SetTextColor(1, 0.31, 0.31) end
            r.text:SetText(l.text)
            r.why:SetText(l.why or '')
            if l.fix then
                r.fix:Show(); r.step:Hide()
                r.fix:SetScript('OnClick', function()
                    local ok, why = l.fix()
                    if not ok then say('Setup: not set (' .. tostring(why or 'refused') .. ').') end
                    S.drawSetup()
                end)
            else
                r.fix:Hide()
                r.step:SetText(l.step or '')
                if l.step then r.step:Show() else r.step:Hide() end
            end
            r:Show()
        else
            r:Hide()
        end
    end
    f:SetHeight(44 + #lines * 38)
end
function S.showSetup()
    if not W.setup.frame then return end
    W.setup.frame:Show()
    S.drawSetup()
end

local function toggle()
    if not W.frame then return end
    if W.frame:IsShown() then W.frame:Hide() else S.draw(); W.frame:Show() end
end

S:answer('facts', function() return {levelers = S.levelerRows(), roles = S.roles(), chars = S.charRows(), text = S.factsText()} end)
S:answer('setup', S.setupLines)
-- UI-70: the Screen tab's lines as words and values (tests, Send debug)
S:answer('screen', function()
    local out = {}
    for _, l in ipairs(S.screenLines()) do
        local v
        if l.kind == 'setting' then v = l.s.value elseif l.kind == 'module' then v = l.state end
        out[#out + 1] = {kind = l.kind, module = l.module, key = l.s and l.s.key or nil,
                         words = l.s and l.s.words or l.words, value = v}
    end
    return out
end)
S:listen('Core.ready', function()
    build()
    buildSetup()
    -- OTHER-16: once a session, a chat line when something is to check
    S:after(S.SETUP_SAY_AFTER, function()
        local n = S.setupLeft()
        if n > 0 then say(string.format('Setup: %d thing%s to check: /fs setup', n, n == 1 and '' or 's')) end
    end, 'setup check')
end)
S:listen('Companion.settings', toggle)
S:listen('Debug.settings', toggle)
S:listen('Debug.setup', function() S.showSetup() end)
for _, e in ipairs({'Core.settingChanged', 'Core.settingOfChanged', 'Core.moduleSwitched', 'Core.moduleStopped'}) do
    S:listen(e, function() if W.frame and W.frame:IsShown() then S.draw() end end)
end
