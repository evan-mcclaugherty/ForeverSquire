-- Settings: his switches (docs/history/REDESIGN.md round 7, item 4), opened by /af settings. It states facts, "who
-- does what" (UI-31): the leveler of each profession (one each, round 6), the one cook and the one
-- fisherman (round 8, item 7), First Aid and Resting per character (OTHER-09), the spec pick (GEAR-08),
-- and the upgrade minimum (GEAR-02). It writes settings[char] and settings['account'] facts; the rules
-- read them with ctx:setting and ctx:leveler.
local _, NS = ...
local G, U = NS.Game, NS.U
local SP = {}
NS.SettingsPage = SP          -- never the global `Settings` (the game's own options API, Q-UI-06)

NS.UI = NS.UI or {}
local UI = NS.UI
UI.commands = UI.commands or {}

SP.PROFESSIONS = {'Alchemy', 'Blacksmithing', 'Enchanting', 'Engineering', 'Leatherworking', 'Tailoring',
    'Herbalism', 'Mining', 'Skinning'}
-- Each class's specs (GEAR-08; a druid's fourth, Feral (Bear), OneForAll's since 6.2.13); the gear rules turn the pick into a weapon style and weights,
-- so their list (NS.Gear.SPECS) names them when it is loaded; this one only stands in for it.
SP.SPECS = {
    WARRIOR = {'Arms', 'Fury', 'Protection'}, PALADIN = {'Holy', 'Protection', 'Retribution'},
    HUNTER = {'Beast Mastery', 'Marksmanship', 'Survival'}, ROGUE = {'Assassination', 'Combat', 'Subtlety'},
    PRIEST = {'Discipline', 'Holy', 'Shadow'}, SHAMAN = {'Elemental', 'Enhancement', 'Restoration'},
    MAGE = {'Arcane', 'Fire', 'Frost'}, WARLOCK = {'Affliction', 'Demonology', 'Destruction'},
    DRUID = {'Balance', 'Feral Combat', 'Restoration', 'Feral (Bear)'},
}
function SP.specsOf(class)
    local g = NS.Gear and NS.Gear.SPECS and NS.Gear.SPECS[class or '']
    if type(g) == 'table' and #g > 0 then
        local out = {}
        for i, e in ipairs(g) do out[i] = type(e) == 'table' and e[1] or e end
        return out
    end
    return SP.SPECS[class or ''] or {}
end
SP.MIN_UPGRADE = 50           -- GEAR-02: his 50%
SP.UPGRADE_STEP = 5           -- ours
SP.WIDTH, SP.LINE_H = 500, 22

---------------------------------------------------------------------------------------------------
-- Settings facts. A copy is changed and written back, so the store sees a new value and the plan is
-- rebuilt (a table changed in place would compare equal and change nothing).

function UI.settings(key)
    local s = NS.store and NS.store:get('settings', key)
    return s or {}
end

function UI.setSetting(key, field, value)
    if not NS.store then return false end
    local s = U.copy(NS.store:get('settings', key) or {})
    s[field] = value
    return NS.store:set('settings', key, s)
end

local function chars()
    local out = {}
    local ids = NS.store and NS.store.db.facts.identity or {}
    for _, k in ipairs(U.keys(ids)) do out[#out + 1] = k end
    return out
end
SP.chars = chars

local function short(char) return NS.Planner.short(char) end

local function skillsOf(char)
    return (NS.store and NS.store:get('skills', char)) or {}
end
local function classOf(char)
    local id = NS.store and NS.store:get('identity', char)
    return id and id.class
end

-- The professions known on the account (a profession no character has read is not listed).
function SP.professions()
    local out = {}
    for _, p in ipairs(SP.PROFESSIONS) do
        for _, c in ipairs(chars()) do
            if skillsOf(c)[p] then out[#out + 1] = p; break end
        end
    end
    return out
end

-- Who may level a skill: the characters that know it (all characters when none is read: everyone
-- knows Cooking on Forever, round 5).
function SP.candidates(skill, everyone)
    local out = {}
    for _, c in ipairs(chars()) do if skillsOf(c)[skill] then out[#out + 1] = c end end
    if #out == 0 and everyone then return chars() end
    return out
end

-- The next one in a list after `cur`, then nobody, then round again.
local function nextOf(list, cur)
    if #list == 0 then return nil end
    if cur == nil then return list[1] end
    for i, c in ipairs(list) do
        if c == cur then return list[i + 1] end         -- past the last: nobody
    end
    return list[1]
end

-- One leveler a profession (round 6): a click moves it to the next character who knows it.
function SP.cycleLeveler(prof)
    local acct = U.copy(UI.settings('account'))
    acct.levelers = acct.levelers or {}
    acct.levelers[prof] = nextOf(SP.candidates(prof), acct.levelers[prof])
    NS.store:set('settings', 'account', acct)
    SP.redraw()
    return acct.levelers[prof]
end

-- The one cook and the one fisherman (round 5, round 8 item 7).
function SP.cycleRole(field, skill)
    local acct = U.copy(UI.settings('account'))
    acct[field] = nextOf(SP.candidates(skill, true), acct[field])
    NS.store:set('settings', 'account', acct)
    SP.redraw()
    return acct[field]
end
function SP.cycleCook() return SP.cycleRole('cook', 'Cooking') end
function SP.cycleFisherman() return SP.cycleRole('fisherman', 'Fishing') end

-- Resting (OTHER-09) per character: on, or not set.
function SP.toggle(char, field)
    if field == 'firstAid' then return SP.toggleFirstAid(char) end
    local on = not UI.settings(char)[field]
    UI.setSetting(char, field, on or nil)
    SP.redraw()
    return on
end

-- First Aid per character (round 5: leveled only on a character switched on for it). It is written
-- as on or off, never left unset by a click: the rules read an unset one their own way (Rules/Bag.lua
-- keeps First Aid recipes on a doubt), so the page says "not set" until he picks.
function SP.toggleFirstAid(char)
    local on = UI.settings(char).firstAid ~= true
    UI.setSetting(char, 'firstAid', on)
    SP.redraw()
    return on
end
local function firstAidText(v)
    if v == true then return 'on' elseif v == false then return 'off' end
    return 'not set'
end

-- The spec pick (GEAR-08): one of the class's three; pressing it again clears it.
function SP.setSpec(char, spec)
    local cur = UI.settings(char).spec
    UI.setSetting(char, 'spec', cur ~= spec and spec or nil)
    SP.redraw()
    return UI.settings(char).spec
end

-- QUEST-18a: the game's own quest list, emptied while the addon shows the quests; this puts it back (and empties it again).
function SP.questListShown() return UI.settings('account').gameQuestList == true end
function SP.toggleQuestList()
    UI.setSetting('account', 'gameQuestList', not SP.questListShown() or nil)
    if NS.QuestWatch and NS.QuestWatch.soon then NS.QuestWatch.soon(0.1) end
    SP.redraw()
    return SP.questListShown()
end
function SP.questListText()
    if SP.questListShown() then return "Game's quest list: shown" end
    return "Game's quest list: hidden (your quests are in the To do)"
end

-- ROUTE-17a (11-24: "a way to turn off auto flight somewhere in the settings"): our trip's flight taken by itself or not.
function SP.autoFlight() return UI.settings('account').noAutoFlight ~= true end
function SP.toggleAutoFlight()
    UI.setSetting('account', 'noAutoFlight', SP.autoFlight() or nil)
    SP.redraw()
    return SP.autoFlight()
end
-- QUEST-06n (11-25: "auto turn in and auto accept both each have an on/off switch"): the account's, on at first.
function SP.autoTurnIn() return UI.settings('account').noAutoTurnIn ~= true end
function SP.autoAccept() return UI.settings('account').noAutoAccept ~= true end
function SP.toggleAutoTurnIn()
    UI.setSetting('account', 'noAutoTurnIn', SP.autoTurnIn() or nil)
    SP.redraw()
    return SP.autoTurnIn()
end
function SP.toggleAutoAccept()
    UI.setSetting('account', 'noAutoAccept', SP.autoAccept() or nil)
    SP.redraw()
    return SP.autoAccept()
end
function SP.autoTurnInText() return 'Auto turn-in: ' .. (SP.autoTurnIn() and 'on' or 'off (you hand them in)') end
function SP.autoAcceptText() return 'Auto accept: ' .. (SP.autoAccept() and 'on' or 'off (you take them)') end
-- UI-56, ROUTE-20 (11-25): the compass bar and the beacon in the world, each on at first
function SP.compassOn() return UI.settings('account').noCompass ~= true end
function SP.beaconOn() return UI.settings('account').noBeacon ~= true end
function SP.toggleCompass() UI.setSetting('account', 'noCompass', SP.compassOn() or nil); SP.redraw(); return SP.compassOn() end
function SP.toggleBeacon() UI.setSetting('account', 'noBeacon', SP.beaconOn() or nil); SP.redraw(); return SP.beaconOn() end
function SP.compassText() return 'Compass bar: ' .. (SP.compassOn() and 'on' or "off (the companion's arrow points)") end
function SP.beaconText() return 'Beacon in the world: ' .. (SP.beaconOn() and 'on' or "off (the game's own marker)") end
-- UI-57: the route on the world map, on at first
function SP.mapRouteOn() return UI.settings('account').noMapRoute ~= true end
function SP.toggleMapRoute() UI.setSetting('account', 'noMapRoute', SP.mapRouteOn() or nil); SP.redraw(); return SP.mapRouteOn() end
function SP.mapRouteText() return 'Route on the world map: ' .. (SP.mapRouteOn() and 'on' or 'off') end
-- ROUTE-23: the flight map's glow, on at first (ROUTE-24: no arrival banner, 11-26)
function SP.flightGlowOn() return UI.settings('account').noFlightGlow ~= true end
function SP.toggleFlightGlow() UI.setSetting('account', 'noFlightGlow', SP.flightGlowOn() or nil); SP.redraw(); return SP.flightGlowOn() end
function SP.flightGlowText() return 'Where to fly, glowing on the flight map: ' .. (SP.flightGlowOn() and 'on' or 'off') end
-- UI-59: the minimap's trail (never while the HUD shows), on at first
function SP.miniTrailOn() return UI.settings('account').noMiniTrail ~= true end
function SP.toggleMiniTrail() UI.setSetting('account', 'noMiniTrail', SP.miniTrailOn() or nil); SP.redraw(); return SP.miniTrailOn() end
function SP.miniTrailText() return 'Trail on the minimap (HUD closed): ' .. (SP.miniTrailOn() and 'on' or 'off') end

function SP.autoFlightText()
    -- ROUTE-01a: without Shortest Path no flight is planned: the arrow points straight at each place
    if not (NS.Route and NS.Route.on()) then return 'Flights on your trips: none planned (Shortest Path is off: the arrow points straight at each place)' end
    if SP.autoFlight() then return 'Flights on your trips: taken by themselves' end
    return 'Flights on your trips: you pick them on the flight map'
end

-- The upgrade minimum (GEAR-02), in steps.
function SP.minUpgrade()
    return UI.settings('account').minUpgrade or SP.MIN_UPGRADE
end
function SP.stepUpgrade(d)
    local v = math.max(0, math.min(500, SP.minUpgrade() + (d or 0) * SP.UPGRADE_STEP))
    UI.setSetting('account', 'minUpgrade', v)
    SP.redraw()
    return v
end

---------------------------------------------------------------------------------------------------
-- The page in words: each line a fact (UI-31), each with what a click on it does.

local function who(char)
    if not char then return 'nobody' end
    return short(char) .. (UI.settings(char).resting and ' (resting)' or '')
end

-- UI-62: the wayfinding switches the page draws (and its words list): {name, on, toggle}.
SP.WAYS = {
    {name = 'Compass', on = function() return SP.compassOn() end, toggle = function() return SP.toggleCompass() end},
    {name = 'Beacon', on = function() return SP.beaconOn() end, toggle = function() return SP.toggleBeacon() end},
    {name = 'Map route', on = function() return SP.mapRouteOn() end, toggle = function() return SP.toggleMapRoute() end},
    {name = 'Fly glow', on = function() return SP.flightGlowOn() end, toggle = function() return SP.toggleFlightGlow() end},
    {name = 'Trail', on = function() return SP.miniTrailOn() end, toggle = function() return SP.toggleMiniTrail() end},
}


-- JOURNEY-09 (11-27: "8. yes for now, that could be a setting i imagine i could tweak in the settings page"): the journey's
-- three: our arrow leads every leg (Shortest Path only works out the route), the minutes off the plan before "Replan from
-- here?", and the minutes a teleport must save (Shortest Path's own "Minimum teleport saving" is asked to match, OTHER-16).
SP.REPLAN_STEPS = {5, 10, 15, 20, 30}
SP.TELEPORT_STEPS = {5, 10, 15, 20, 30}
local function nextOf(list, cur)
    for i, v in ipairs(list) do if v == cur then return list[i % #list + 1] end end
    return list[1]
end
function SP.travelOurs() return UI.settings('account').travelOurs ~= false end
function SP.toggleTravelOurs()
    UI.setSetting('account', 'travelOurs', (not SP.travelOurs()) and nil or false)
    SP.redraw()
    return SP.travelOurs()
end
function SP.replanAfter() return tonumber(UI.settings('account').replanAfter) or 10 end
function SP.cycleReplan()
    UI.setSetting('account', 'replanAfter', nextOf(SP.REPLAN_STEPS, SP.replanAfter()))
    SP.redraw()
    return SP.replanAfter()
end
function SP.teleportMin() return tonumber(UI.settings('account').teleportMin) or 10 end
function SP.cycleTeleport()
    UI.setSetting('account', 'teleportMin', nextOf(SP.TELEPORT_STEPS, SP.teleportMin()))
    SP.redraw()
    return SP.teleportMin()
end
function SP.travelText() return 'Travel: ' .. (SP.travelOurs() and 'our arrow leads every leg' or 'Shortest Path leads') end
function SP.replanText() return 'Off the plan: ask to replan after ' .. SP.replanAfter() .. ' min' end
function SP.teleportText() return 'Teleport only when it saves ' .. SP.teleportMin() .. ' min' end

-- {text, click, kind, char} per line.
function SP.lines()
    local out = {}
    local acct = UI.settings('account')
    local lev = acct.levelers or {}
    out[#out + 1] = {kind = 'head', text = 'Who levels what'}
    local profs = SP.professions()
    if #profs == 0 then out[#out + 1] = {kind = 'note', text = 'No profession read yet: open each character once.'} end
    for _, p in ipairs(profs) do
        out[#out + 1] = {kind = 'line', text = p .. ': ' .. who(lev[p]), click = function() SP.cycleLeveler(p) end}
    end
    out[#out + 1] = {kind = 'line', text = 'Cook: ' .. who(acct.cook), click = SP.cycleCook}
    out[#out + 1] = {kind = 'line', text = 'Fisherman: ' .. who(acct.fisherman), click = SP.cycleFisherman}
    out[#out + 1] = {kind = 'line', text = 'Upgrade minimum: ' .. SP.minUpgrade() .. '%', minus = function() SP.stepUpgrade(-1) end,
        plus = function() SP.stepUpgrade(1) end}
    out[#out + 1] = {kind = 'line', text = SP.questListText(), click = SP.toggleQuestList}
    out[#out + 1] = {kind = 'line', text = SP.autoFlightText(), click = SP.toggleAutoFlight}            -- ROUTE-17a
    out[#out + 1] = {kind = 'line', text = SP.autoTurnInText(), click = SP.toggleAutoTurnIn}            -- QUEST-06n
    out[#out + 1] = {kind = 'line', text = SP.autoAcceptText(), click = SP.toggleAutoAccept}            -- QUEST-06n
    out[#out + 1] = {kind = 'line', text = SP.travelText(), click = SP.toggleTravelOurs}                -- JOURNEY-09
    out[#out + 1] = {kind = 'line', text = SP.replanText(), click = SP.cycleReplan}                     -- JOURNEY-09
    out[#out + 1] = {kind = 'line', text = SP.teleportText(), click = SP.cycleTeleport}                 -- JOURNEY-09
    out[#out + 1] = {kind = 'line', text = SP.compassText(), click = SP.toggleCompass}                  -- UI-56
    out[#out + 1] = {kind = 'line', text = SP.beaconText(), click = SP.toggleBeacon}                    -- ROUTE-20
    out[#out + 1] = {kind = 'line', text = SP.mapRouteText(), click = SP.toggleMapRoute}                -- UI-57
    out[#out + 1] = {kind = 'line', text = SP.flightGlowText(), click = SP.toggleFlightGlow}            -- ROUTE-23
    out[#out + 1] = {kind = 'line', text = SP.miniTrailText(), click = SP.toggleMiniTrail}              -- UI-59
    out[#out + 1] = {kind = 'head', text = 'Characters'}
    for _, c in ipairs(chars()) do
        local s = UI.settings(c)
        local class = classOf(c)
        local spec = s.spec
        out[#out + 1] = {kind = 'char', char = c,
            text = short(c) .. ': ' .. (s.resting and 'resting' or 'playing') .. ', First Aid ' .. firstAidText(s.firstAid)
                .. ', spec ' .. (spec or 'not picked'),
            specs = SP.specsOf(class)}
    end
    return out
end

-- The page as plain text (tests, and /af settings print).
function SP.text()
    local t = {}
    for _, l in ipairs(SP.lines()) do t[#t + 1] = l.text end
    return table.concat(t, '\n')
end

---------------------------------------------------------------------------------------------------
-- The page (UI-51).

local INK, GOLD, SOFT = {1, 1, 1}, {1, 0.82, 0}, {0.80, 0.83, 0.88}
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
local function smallButton(parent, w, label)
    local b = CreateFrame('Button', nil, parent)
    b:SetSize(w, SP.LINE_H - 4)
    local bg = b:CreateTexture(nil, 'BACKGROUND')
    bg:SetAllPoints()
    bg:SetColorTexture(0.13, 0.145, 0.175, 1)
    local t = words(b, 11, INK)
    t:SetPoint('CENTER')
    t:SetJustifyH('CENTER')
    t:SetText(label)
    return b, t, bg
end

-- UI-51 (11-20: "honestly this is horribly designed, not easy to see or read, and not pleasent to look at. Sparkwright is
-- on here twice"): two panels side by side that fit the window, no scrolling. "Who levels what": a profession a row,
-- its leveler's name (in the class colour, "Nobody" grey) on a button that opens a short list to pick from; the
-- cook and the fisherman the same; the upgrade minimum in its own panel under it. "Characters": a character a row,
-- its name in its class colour, Resting and First Aid, the three specs (the picked one lit; a click on it again
-- clears it); a Resting character's row is dimmed. A row lights under the mouse. "Send debug" at the bottom right.
SP.LEFT_W, SP.GAP, SP.ROW_H, SP.HEAD_H = 276, 12, 26, 50
SP.NAME_W, SP.REST_W, SP.AID_W, SP.SPEC_W = 128, 60, 66, 82
SP.MAX_PROFS, SP.MAX_CHARS, SP.MAX_PICK = 14, 14, 14
SP.LIT = {bg = {0.62, 0.46, 0.12}, text = {1, 0.96, 0.82}}
SP.DARK = {bg = {0.13, 0.145, 0.175}, text = {0.62, 0.64, 0.68}}
SP.PLAIN = {bg = {0.15, 0.165, 0.195}, text = {0.92, 0.92, 0.94}}
SP.CARD = {0.085, 0.095, 0.115}
SP.NOBODY = {0.55, 0.56, 0.6}
local W = {profs = {}, chars = {}, pick = {lines = {}}}   -- the widgets (never fields read off a frame, Q-UI-03)
SP.widgets = W

-- A class's colour (the game's own table), white when it cannot say.
function SP.classColor(class)
    local t = rawget(_G, 'RAID_CLASS_COLORS')
    local c = type(t) == 'table' and t[tostring(class or ''):upper()]
    if type(c) == 'table' and type(c.r) == 'number' then return {c.r, c.g, c.b} end
    return INK
end
local function paint(b, l)
    b.bg:SetColorTexture(l.bg[1], l.bg[2], l.bg[3], 1)
    b.t:SetTextColor(l.text[1], l.text[2], l.text[3], 1)
end
SP.paint = paint
local function button(parent, w, h, label, size)
    local b = CreateFrame('Button', nil, parent)
    b:SetSize(w, h)
    local bg = b:CreateTexture(nil, 'BACKGROUND')
    bg:SetAllPoints()
    local t = words(b, size or 11, INK)
    t:SetPoint('LEFT', 6, 0)
    t:SetPoint('RIGHT', -6, 0)
    t:SetJustifyH('CENTER')
    t:SetText(label or '')
    local o = {b = b, bg = bg, t = t}
    paint(o, SP.PLAIN)
    return o
end
local function panel(parent, title, sub, compact)
    local f = CreateFrame('Frame', nil, parent)
    local bg = f:CreateTexture(nil, 'BACKGROUND')
    bg:SetAllPoints()
    bg:SetColorTexture(SP.CARD[1], SP.CARD[2], SP.CARD[3], 1)
    local h = words(f, 14, GOLD)
    h:SetPoint('TOPLEFT', 12, -10)
    h:SetText(title)
    local s = words(f, 11, SOFT)
    s:SetPoint('TOPLEFT', 12, -29)
    s:SetPoint('RIGHT', f, 'RIGHT', -12, 0)
    s:SetText(sub or '')
    if compact then return f end                       -- UI-62: a title only, its buttons right under it
    local line = f:CreateTexture(nil, 'ARTWORK')
    line:SetHeight(1)
    line:SetPoint('TOPLEFT', 12, -SP.HEAD_H + 6)
    line:SetPoint('TOPRIGHT', -12, -SP.HEAD_H + 6)
    line:SetColorTexture(1, 0.82, 0, 0.22)
    return f
end
-- A row: a faint stripe every other one, lit under the mouse.
local function row(parent, i, top)
    local r = CreateFrame('Button', nil, parent)
    r:SetHeight(SP.ROW_H)
    r:SetPoint('TOPLEFT', 8, top - (i - 1) * SP.ROW_H)
    r:SetPoint('TOPRIGHT', -8, top - (i - 1) * SP.ROW_H)
    local stripe = r:CreateTexture(nil, 'BACKGROUND')
    stripe:SetAllPoints()
    stripe:SetColorTexture(1, 1, 1, i % 2 == 0 and 0.03 or 0)
    local hl = r:CreateTexture(nil, 'HIGHLIGHT')
    hl:SetAllPoints()
    hl:SetColorTexture(1, 0.82, 0, 0.08)
    r:Hide()
    return r
end

-- The rows of "Who levels what": each profession someone knows, then the cook and the fisherman.
function SP.levelerRows()
    local acct = UI.settings('account')
    local lev = acct.levelers or {}
    local out = {}
    for _, p in ipairs(SP.professions()) do
        local e = {label = p, who = lev[p], pick = function(c) SP.setLeveler(p, c) end, skill = p}
        -- PROF-02a: a gathering profession may have several: the list ticks each on and off
        if SP.GATHERING[p] then
            e.multi = true
            e.also = U.keys(type(acct.alsoLevel) == 'table' and acct.alsoLevel[p] or {})
            e.pick = function(c) SP.toggleLeveler(p, c) end
        end
        out[#out + 1] = e
    end
    out[#out + 1] = {label = 'Cook', who = acct.cook, pick = function(c) SP.setRole('cook', c) end, skill = 'Cooking',
        everyone = true}
    out[#out + 1] = {label = 'Fisherman', who = acct.fisherman, pick = function(c) SP.setRole('fisherman', c) end,
        skill = 'Fishing'}
    return out
end

-- parent: the big window's Settings page draws into it; without one it is its own window.
function SP.build(parent)
    if W.frame then return W.frame end
    local f, close
    if parent then
        SP.parent = parent
        f = CreateFrame('Frame', 'ArthasForever2Settings', parent)
        f:SetAllPoints(parent)
    else
        f = CreateFrame('Frame', 'ArthasForever2Settings', UIParent)
        f:SetSize(860, 520)
        f:SetPoint('CENTER', UIParent, 'CENTER', 0, 40)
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
        local title = words(f, 15, GOLD)
        title:SetPoint('TOPLEFT', 12, -10)
        title:SetText('Arthas Forever: settings')
        close = smallButton(f, 60, 'Close')
        close:SetPoint('TOPRIGHT', -10, -8)
        close:SetScript('OnClick', function() SP.hide() end)
    end
    local top = parent and 0 or -36
    -- Who levels what
    local lv = panel(f, 'Who levels what', 'Click a name to pick who levels it. Its crafts are planned there.')
    lv:SetPoint('TOPLEFT', f, 'TOPLEFT', 0, top)
    lv:SetWidth(SP.LEFT_W)
    W.levelers = lv
    for i = 1, SP.MAX_PROFS do
        local r = row(lv, i, -SP.HEAD_H)
        local label = words(r, 12, INK)
        label:SetPoint('LEFT', 6, 0)
        local pill = button(r, 140, SP.ROW_H - 6, '', 12)
        pill.b:SetPoint('RIGHT', -4, 0)
        local open = function() SP.openPick(i, pill.b) end
        pill.b:SetScript('OnClick', open)
        r:SetScript('OnClick', open)
        W.profs[i] = {row = r, label = label, pill = pill}
    end
    -- Gear: the upgrade minimum
    local gear = panel(f, 'Gear', 'Gear is bought or made only when it is at least this much better.')
    gear:SetPoint('TOPLEFT', lv, 'BOTTOMLEFT', 0, -SP.GAP)
    gear:SetWidth(SP.LEFT_W)
    gear:SetHeight(SP.HEAD_H + 36)
    local gl = words(gear, 12, INK)
    gl:SetPoint('TOPLEFT', 14, -SP.HEAD_H - 8)
    gl:SetText('Upgrade minimum')
    local minus = button(gear, 28, 20, '-', 13)
    local value = words(gear, 13, GOLD)
    value:SetJustifyH('CENTER')
    value:SetWidth(52)
    local plus = button(gear, 28, 20, '+', 13)
    plus.b:SetPoint('TOPRIGHT', gear, 'TOPRIGHT', -12, -SP.HEAD_H - 4)
    value:SetPoint('RIGHT', plus.b, 'LEFT', -4, 0)
    minus.b:SetPoint('RIGHT', value, 'LEFT', -4, 0)
    minus.b:SetScript('OnClick', function() SP.stepUpgrade(-1) end)
    plus.b:SetScript('OnClick', function() SP.stepUpgrade(1) end)
    W.gear, W.minus, W.plus, W.upgrade = gear, minus, plus, value
    -- UI-62 (11-26: "there is no beacon settings in /af settings"): the wayfinding switches under Gear, three a line under
    -- a title only (the left column has 542 px with 11 professions: 344 + 86 + this 86 and the gaps)
    local ways = panel(f, 'Wayfinding (lit is on)', nil, true)
    ways:SetPoint('TOPLEFT', gear, 'BOTTOMLEFT', 0, -SP.GAP)
    ways:SetWidth(SP.LEFT_W)
    local per = 3
    local bw = math.floor((SP.LEFT_W - 24 - (per - 1) * 4) / per)
    W.ways = {}
    for i, sw in ipairs(SP.WAYS) do
        local b = button(ways, bw, 20, '', 10)
        local col, line = (i - 1) % per, math.floor((i - 1) / per)
        b.b:SetPoint('TOPLEFT', ways, 'TOPLEFT', 12 + col * (bw + 4), -32 - line * 24)
        b.b:SetScript('OnClick', function() sw.toggle(); SP.redraw() end)
        W.ways[i] = b
    end
    ways:SetHeight(32 + math.ceil(#SP.WAYS / per) * 24 + 6)
    W.waysPanel = ways
    -- QUEST-18a: the game's own quest list
    local ql = panel(f, 'Questing', "Your quests are in the To do; the game's own list is emptied.")
    ql:SetHeight(SP.HEAD_H + 192)                       -- placed under Characters, below (JOURNEY-09: three more)
    local qt = words(ql, 12, INK)
    qt:SetPoint('TOPLEFT', 14, -SP.HEAD_H - 8)
    local qb = button(ql, 110, 20, '', 12)
    qb.b:SetPoint('TOPRIGHT', ql, 'TOPRIGHT', -12, -SP.HEAD_H - 4)
    qb.b:SetScript('OnClick', function() SP.toggleQuestList() end)
    W.questList, W.questText, W.questButton = ql, qt, qb
    -- ROUTE-17a: flights on our trips taken by themselves, or picked by him
    local ft = words(ql, 12, INK)
    ft:SetPoint('TOPLEFT', 14, -SP.HEAD_H - 34)
    local fb = button(ql, 110, 20, '', 12)
    fb.b:SetPoint('TOPRIGHT', ql, 'TOPRIGHT', -12, -SP.HEAD_H - 30)
    fb.b:SetScript('OnClick', function() SP.toggleAutoFlight() end)
    W.flightText, W.flightButton = ft, fb
    -- QUEST-06n: auto turn-in and auto accept, each its own switch
    local tt = words(ql, 12, INK)
    tt:SetPoint('TOPLEFT', 14, -SP.HEAD_H - 60)
    local tb = button(ql, 110, 20, '', 12)
    tb.b:SetPoint('TOPRIGHT', ql, 'TOPRIGHT', -12, -SP.HEAD_H - 56)
    tb.b:SetScript('OnClick', function() SP.toggleAutoTurnIn() end)
    local at = words(ql, 12, INK)
    at:SetPoint('TOPLEFT', 14, -SP.HEAD_H - 86)
    local ab = button(ql, 110, 20, '', 12)
    ab.b:SetPoint('TOPRIGHT', ql, 'TOPRIGHT', -12, -SP.HEAD_H - 82)
    ab.b:SetScript('OnClick', function() SP.toggleAutoAccept() end)
    W.turnInText, W.turnInButton, W.acceptText, W.acceptButton = tt, tb, at, ab
    -- JOURNEY-09: travel, the replan question, the teleport minimum
    W.journey = {}
    for i, fn in ipairs({SP.toggleTravelOurs, SP.cycleReplan, SP.cycleTeleport}) do
        local jt = words(ql, 12, INK)
        jt:SetPoint('TOPLEFT', 14, -SP.HEAD_H - 86 - i * 26)
        local jb = button(ql, 110, 20, '', 12)
        jb.b:SetPoint('TOPRIGHT', ql, 'TOPRIGHT', -12, -SP.HEAD_H - 82 - i * 26)
        jb.b:SetScript('OnClick', function() fn() end)
        W.journey[i] = {text = jt, button = jb}
    end
    -- Characters
    local ch = panel(f, 'Characters', 'Resting characters are left out of the plans. The spec decides how gear is weighed.')
    ch:SetPoint('TOPLEFT', lv, 'TOPRIGHT', SP.GAP, 0)
    ch:SetPoint('RIGHT', f, 'RIGHT', 0, 0)
    W.charsPanel = ch
    -- 11-25 ("window is cutoff"): with four switches the Questing panel ran past the window's foot in the left column;
    -- it sits under Characters, as wide as it
    ql:SetPoint('TOPLEFT', ch, 'BOTTOMLEFT', 0, -SP.GAP)
    ql:SetPoint('RIGHT', f, 'RIGHT', 0, 0)
    local heads = {{'Character', 14}, {'Resting', 14 + SP.NAME_W + 8}, {'First Aid', 14 + SP.NAME_W + 8 + SP.REST_W + 4},
        {'Spec', 14 + SP.NAME_W + 8 + SP.REST_W + 4 + SP.AID_W + 10}}
    for _, hd in ipairs(heads) do
        local t = words(ch, 10, SOFT)
        t:SetPoint('TOPLEFT', hd[2], -SP.HEAD_H - 2)
        t:SetText(hd[1])
    end
    for i = 1, SP.MAX_CHARS do
        local r = row(ch, i, -SP.HEAD_H - 16)
        local name = words(r, 12, INK)
        name:SetPoint('LEFT', 6, 0)
        name:SetWidth(SP.NAME_W)
        local rest = button(r, SP.REST_W, SP.ROW_H - 6, 'Resting')
        rest.b:SetPoint('LEFT', 6 + SP.NAME_W + 8, 0)
        local aid = button(r, SP.AID_W, SP.ROW_H - 6, 'First Aid')
        aid.b:SetPoint('LEFT', rest.b, 'RIGHT', 4, 0)
        local specs = {}
        for j = 1, 3 do
            local s = button(r, SP.SPEC_W, SP.ROW_H - 6, '', 10)
            if j == 1 then s.b:SetPoint('LEFT', aid.b, 'RIGHT', 10, 0)
            else s.b:SetPoint('LEFT', specs[j - 1].b, 'RIGHT', 2, 0) end
            specs[j] = s
        end
        W.chars[i] = {row = r, name = name, rest = rest, aid = aid, spec = specs}
    end
    -- "Send debug" opens three short questions first (the player, 11-16: "can a small text window appear to
    -- explain what you need from her to send"); its own Send gathers the report and reloads.
    local debug = smallButton(f, 100, 'Send debug')
    debug:SetPoint('BOTTOMRIGHT', f, 'BOTTOMRIGHT', -2, 2)
    debug:SetScript('OnClick', function() SP.ask() end)
    local dt = words(f, 11, SOFT)
    dt:SetPoint('RIGHT', debug, 'LEFT', -8, 0)
    dt:SetText('Something wrong? Send debug saves a report and reloads.')
    W.debug = debug
    local setup = smallButton(f, 100, 'Setup check')                       -- OTHER-16
    setup:SetPoint('BOTTOMLEFT', f, 'BOTTOMLEFT', 2, 2)
    setup:SetScript('OnClick', function() SP.showSetup() end)
    W.setup = setup
    W.frame = f
    if parent then return f end                     -- the window shows, hides and closes it
    f:Hide()
    -- Escape closes it (Q-UI-05).
    if type(UISpecialFrames) == 'table' then table.insert(UISpecialFrames, 'ArthasForever2Settings') end
    f:SetScript('OnHide', function()
        if NS.Companion and NS.Companion.windowClosed then pcall(NS.Companion.windowClosed) end
    end)
    return f
end

-- The pick list under a leveler's button: everyone who knows it (in the class colour, the current one lit), then
-- Nobody; a click picks and closes it, as does a press anywhere else.
function SP.buildPick()
    local P = W.pick
    if P.frame then return P.frame end
    local f = CreateFrame('Frame', 'ArthasForever2SettingsPick', UIParent)
    f:SetSize(170, 30)
    f:SetFrameStrata('FULLSCREEN_DIALOG')
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    local bg = f:CreateTexture(nil, 'BACKGROUND')
    bg:SetAllPoints()
    bg:SetColorTexture(0.04, 0.045, 0.06, 0.98)
    for i = 1, SP.MAX_PICK do
        local b = button(f, 162, 20, '', 12)
        b.b:SetPoint('TOPLEFT', 4, -4 - (i - 1) * 22)
        b.b:SetScript('OnClick', function() SP.choose(i) end)
        b.b:Hide()
        P.lines[i] = b
    end
    f:SetScript('OnEvent', function(_, event)
        if event ~= 'GLOBAL_MOUSE_DOWN' then return end
        local over = f.IsMouseOver and f:IsMouseOver()
        local anchor = P.anchor
        if not over and not (anchor and anchor.IsMouseOver and anchor:IsMouseOver()) then f:Hide() end
    end)
    f:SetScript('OnHide', function(self) pcall(self.UnregisterEvent, self, 'GLOBAL_MOUSE_DOWN') end)
    f:Hide()
    if type(UISpecialFrames) == 'table' then table.insert(UISpecialFrames, 'ArthasForever2SettingsPick') end
    P.frame = f
    return f
end
function SP.pickShown() return W.pick.frame ~= nil and W.pick.frame:IsShown() and true or false end
function SP.openPick(i, anchor)
    local r = W.profs[i] and W.profs[i].data
    if not r then return end
    local P = W.pick
    if SP.pickShown() and P.for_ == i then P.frame:Hide(); return end
    SP.buildPick()
    local list = {}
    for _, c in ipairs(SP.candidates(r.skill, r.everyone)) do list[#list + 1] = {char = c} end
    list[#list + 1] = {char = nil}
    P.entries, P.for_, P.anchor, P.data = list, i, anchor, r
    for j, b in ipairs(P.lines) do
        local e = list[j]
        if e then
            local cur = e.char == r.who
            if r.multi and e.char then
                for _, a in ipairs(r.also or {}) do if a == e.char then cur = true end end
            end
            paint(b, cur and SP.LIT or SP.PLAIN)
            b.t:SetText(e.char and short(e.char) or 'Nobody')
            if not cur then
                local c = e.char and SP.classColor(classOf(e.char)) or SP.NOBODY
                b.t:SetTextColor(c[1], c[2], c[3], 1)
            end
            b.b:Show()
        else
            b.b:Hide()
        end
    end
    P.frame:SetHeight(8 + #list * 22)
    P.frame:ClearAllPoints()
    if anchor then P.frame:SetPoint('TOPRIGHT', anchor, 'BOTTOMRIGHT', 0, -2)
    else P.frame:SetPoint('CENTER', UIParent, 'CENTER', 0, 0) end
    P.frame:Show()
    pcall(P.frame.RegisterEvent, P.frame, 'GLOBAL_MOUSE_DOWN')
end
function SP.choose(j)
    local P = W.pick
    local e = P.entries and P.entries[j]
    if P.frame then P.frame:Hide() end
    if e and P.data then P.data.pick(e.char) end
end
-- PROF-02a: a gathering profession's levelers ticked on and off: the first named stays the one materials go to; a
-- second is kept as also leveling it; ticking the first off makes the next one first; Nobody clears them all.
SP.GATHERING = {Herbalism = true, Mining = true, Skinning = true}
function SP.toggleLeveler(prof, char)
    local acct = U.copy(UI.settings('account'))
    acct.levelers = U.copy(acct.levelers or {})
    acct.alsoLevel = U.copy(acct.alsoLevel or {})
    local also = U.copy(acct.alsoLevel[prof] or {})
    if char == nil then
        acct.levelers[prof], also = nil, {}
    elseif acct.levelers[prof] == char then
        local nextOne = U.keys(also)[1]
        acct.levelers[prof] = nextOne
        if nextOne then also[nextOne] = nil end
    elseif also[char] then
        also[char] = nil
    elseif acct.levelers[prof] == nil then
        acct.levelers[prof] = char
    else
        also[char] = true
    end
    acct.alsoLevel[prof] = next(also) and also or nil
    NS.store:set('settings', 'account', acct)
    SP.redraw()
end

-- A leveler, the cook or the fisherman set straight (the list's pick); nil is nobody.
function SP.setLeveler(prof, char)
    local acct = U.copy(UI.settings('account'))
    acct.levelers = U.copy(acct.levelers or {})
    acct.levelers[prof] = char
    NS.store:set('settings', 'account', acct)
    SP.redraw()
end
function SP.setRole(field, char)
    local acct = U.copy(UI.settings('account'))
    acct[field] = char
    NS.store:set('settings', 'account', acct)
    SP.redraw()
end

function SP.redraw()
    if not (W.frame and W.frame:IsShown()) then return end
    -- Who levels what
    local rows = SP.levelerRows()
    for i, w in ipairs(W.profs) do
        local r = rows[i]
        w.data = r
        if r then
            w.label:SetText(r.label)
            local names = r.who and short(r.who) or 'Nobody'
            if r.who and r.multi and #(r.also or {}) > 0 then names = names .. ' +' .. #r.also end   -- PROF-02a
            w.pill.t:SetText(names)
            local c = r.who and SP.classColor(classOf(r.who)) or SP.NOBODY
            w.pill.t:SetTextColor(c[1], c[2], c[3], 1)
            w.row:Show()
        else
            w.row:Hide()
        end
    end
    W.levelers:SetHeight(SP.HEAD_H + math.min(#rows, SP.MAX_PROFS) * SP.ROW_H + 8)
    W.upgrade:SetText(SP.minUpgrade() .. '%')
    if W.questText then
        W.questText:SetText(SP.questListShown() and "The game's list: shown" or "The game's list: hidden")
        W.questButton.t:SetText(SP.questListShown() and 'Hide it' or 'Show it')
    end
    if W.flightText then                                                               -- ROUTE-17a
        W.flightText:SetText((not (NS.Route and NS.Route.on())) and 'Flights: none (Shortest Path off)'        -- ROUTE-01a
            or SP.autoFlight() and 'Flights: taken by themselves' or 'Flights: you pick them')
        W.flightButton.t:SetText(SP.autoFlight() and 'Turn off' or 'Turn on')
    end
    for i, b in ipairs(W.ways or {}) do                                                -- UI-62
        local sw = SP.WAYS[i]
        local on = sw.on()
        b.t:SetText(sw.name .. (on and ' on' or ' off'))
        paint(b, on and SP.LIT or SP.DARK)
    end
    if W.turnInText then                                                               -- QUEST-06n
        W.turnInText:SetText('Auto turn-in: ' .. (SP.autoTurnIn() and 'on' or 'off'))
        W.turnInButton.t:SetText(SP.autoTurnIn() and 'Turn off' or 'Turn on')
        W.acceptText:SetText('Auto accept: ' .. (SP.autoAccept() and 'on' or 'off'))
        W.acceptButton.t:SetText(SP.autoAccept() and 'Turn off' or 'Turn on')
    end
    if W.journey and W.journey[3] then                                                 -- JOURNEY-09
        W.journey[1].text:SetText(SP.travelText())
        W.journey[1].button.t:SetText(SP.travelOurs() and 'Turn off' or 'Turn on')
        W.journey[2].text:SetText(SP.replanText())
        W.journey[2].button.t:SetText('Change')
        W.journey[3].text:SetText(SP.teleportText())
        W.journey[3].button.t:SetText('Change')
    end
    -- Characters
    local list = chars()
    for i, w in ipairs(W.chars) do
        local c = list[i]
        w.char = c
        if c then
            local s = UI.settings(c)
            local class = classOf(c)
            w.name:SetText(short(c))
            local cc = SP.classColor(class)
            w.name:SetTextColor(cc[1], cc[2], cc[3], 1)
            paint(w.rest, s.resting and SP.LIT or SP.DARK)
            paint(w.aid, s.firstAid == true and SP.LIT or SP.DARK)
            w.rest.b:SetScript('OnClick', function() SP.toggle(c, 'resting') end)
            w.aid.b:SetScript('OnClick', function() SP.toggle(c, 'firstAid') end)
            local specs = SP.specsOf(class)
            for j, b in ipairs(w.spec) do
                local spec = specs[j]
                if spec then
                    b.t:SetText(spec)
                    paint(b, s.spec == spec and SP.LIT or SP.DARK)
                    b.b:SetScript('OnClick', function() SP.setSpec(c, spec) end)
                    b.b:Show()
                else
                    b.b:Hide()
                end
            end
            w.row:SetAlpha(s.resting and 0.55 or 1)
            w.row:Show()
        else
            w.row:Hide()
        end
    end
    W.charsPanel:SetHeight(SP.HEAD_H + 16 + math.min(#list, SP.MAX_CHARS) * SP.ROW_H + 8)
end

-- With the big window loaded, the page is its Settings tab (/af settings opens it there).
---------------------------------------------------------------------------------------------------
-- The debug question (the player, 11-16, for his partner's reports; OTHER-14g, 11-22: "please just give one big text box i can
-- write in as much as i want i don't need 3 short ones just one with 'What went wrong?'", her words had been cut at 240
-- letters): one big box, no limit, optional, saved with the report. Send is a secure button: only a secure button may
-- reload (Q-OTHER-20); the report is gathered as it goes down, then its /reload macro writes the saved file, and the
-- desktop app uploads the report. Made out of combat only (a secure button, Q-SEC-13).
SP.QUESTIONS = {
    {key = 'wrong', text = 'What went wrong?'},
}
SP.ASK_W, SP.ASK_H = 520, 360
local A = {boxes = {}}
SP.askWidgets = A
function SP.answers()
    local out, any = {}, false
    for _, q in ipairs(SP.QUESTIONS) do
        local b = A.boxes[q.key]
        local t = b and b:GetText() or ''
        t = tostring(t):gsub('^%s+', ''):gsub('%s+$', '')
        if t ~= '' then out[q.key] = t; any = true end
    end
    return any and out or nil
end
function SP.buildAsk()
    if A.frame then return A.frame end
    local f = CreateFrame('Frame', 'ArthasForever2DebugAsk', UIParent)
    f:SetSize(SP.ASK_W, SP.ASK_H)
    f:SetPoint('CENTER', UIParent, 'CENTER', 0, 80)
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
    local title = words(f, 15, GOLD)
    title:SetPoint('TOPLEFT', 14, -12)
    title:SetText('Send a debug report')
    local q = SP.QUESTIONS[1]
    local label = words(f, 12, INK)
    label:SetPoint('TOPLEFT', 14, -36)
    label:SetText(q.text .. '  (write as much as you like; optional)')
    -- the writing well: a scrolling box of many lines
    local well = f:CreateTexture(nil, 'BORDER')
    well:SetPoint('TOPLEFT', 12, -54)
    well:SetPoint('BOTTOMRIGHT', -12, 46)
    well:SetColorTexture(0.11, 0.12, 0.15, 1)
    local ok, scroll = pcall(CreateFrame, 'ScrollFrame', 'ArthasForever2DebugAskScroll', f, 'UIPanelScrollFrameTemplate')
    if not ok or not scroll then scroll = CreateFrame('ScrollFrame', 'ArthasForever2DebugAskScroll', f) end
    scroll:SetPoint('TOPLEFT', 18, -60)
    scroll:SetPoint('BOTTOMRIGHT', -34, 52)
    local box = CreateFrame('EditBox', 'ArthasForever2DebugAsk1', scroll)
    box:SetMultiLine(true)
    box:SetMaxLetters(0)
    box:SetFontObject(ChatFontNormal)
    box:SetWidth(SP.ASK_W - 56)
    box:SetHeight(SP.ASK_H - 112)
    box:SetAutoFocus(false)
    box:SetScript('OnEscapePressed', function(self) self:ClearFocus() end)
    local onCursor, onUpdate = rawget(_G, 'ScrollingEdit_OnCursorChanged'), rawget(_G, 'ScrollingEdit_OnUpdate')
    if onCursor and onUpdate then                       -- the caret stays in view as the writing grows
        box:SetScript('OnCursorChanged', onCursor)
        box:SetScript('OnUpdate', function(self, elapsed) onUpdate(self, elapsed, scroll) end)
    end
    scroll:SetScrollChild(box)
    scroll:EnableMouse(true)
    scroll:SetScript('OnMouseDown', function() box:SetFocus() end)
    A.boxes[q.key] = box
    A.scroll = scroll
    local ok2, send = pcall(CreateFrame, 'Button', 'ArthasForever2DebugButton', f, 'SecureActionButtonTemplate')
    if not ok2 or not send then send = CreateFrame('Button', 'ArthasForever2DebugButton', f) end
    send:SetSize(120, SP.LINE_H)
    local sbg = send:CreateTexture(nil, 'BACKGROUND')
    sbg:SetAllPoints()
    sbg:SetColorTexture(SP.LIT.bg[1], SP.LIT.bg[2], SP.LIT.bg[3], 1)
    local st = words(send, 12, SP.LIT.text)
    st:SetPoint('CENTER')
    st:SetJustifyH('CENTER')
    st:SetText('Send')
    send:SetPoint('BOTTOMRIGHT', f, 'BOTTOMRIGHT', -14, 12)
    send:SetAttribute('type', 'macro')
    send:SetAttribute('macrotext', '/reload')
    send:RegisterForClicks('AnyUp', 'AnyDown')
    send:SetScript('PreClick', function(_, _, down)
        if down ~= false and NS.Debug then NS.Debug.collectOnce('settings button', SP.answers()) end
    end)
    A.send = send
    local cancel = smallButton(f, 90, 'Cancel')
    cancel:SetPoint('RIGHT', send, 'LEFT', -8, 0)
    cancel:SetScript('OnClick', function() f:Hide() end)
    A.cancel = cancel
    local note = words(f, 10, SOFT)
    note:SetPoint('BOTTOMLEFT', 14, 16)
    note:SetText('Send reloads the game; the desktop app uploads it.')
    A.frame = f
    f:Hide()
    return f
end
function SP.ask()
    if G.call('InCombatLockdown') then
        G.say('The debug report waits for the end of the fight.')
        return false
    end
    local f = SP.buildAsk()
    for _, b in pairs(A.boxes) do b:SetText('') end
    f:Show()
    local first = A.boxes[SP.QUESTIONS[1].key]
    if first and first.SetFocus then first:SetFocus() end
    return true
end

local function window() return NS.Window and NS.Window.show and NS.Window or nil end

function SP.show()
    local win = window()
    if win then win.show('settings'); return end
    SP.build()
    W.frame:Show()
    SP.redraw()
end
function SP.hide()
    local win = window()
    if win then win.hide(); return end              -- the settings window is the big window now
    if W.frame then W.frame:Hide() end
    if NS.Companion and NS.Companion.windowClosed then pcall(NS.Companion.windowClosed) end
end
function SP.isShown()
    local win = window()
    if win then return win.isShown() and win.current() == 'settings' end
    return W.frame ~= nil and W.frame:IsShown() and true or false
end

---------------------------------------------------------------------------------------------------
-- PROF-03a (11-20: "when they learn a profession they should just get a notification that if they want it auto
-- leveled they have to turn it on with a popup window, which would allow them to hit yes or no right from there";
-- Sparkwright's Engineering had nobody, so its Rough Stone went to the vendor): the character he plays, knowing a
-- profession nobody levels (or Cooking with no cook, Fishing with no fisherman, First Aid not set for it), is asked
-- once: "Level Engineering on Corwin Sparkwright?" Yes switches it on, as the Settings line does (PROF-02: one
-- leveler, so it is this character); No is kept (settings[char].noLevel) and never asked again. The Settings page
-- still changes either. Never in combat, never a Resting character, one question at a time.
SP.ASK_DELAY = 8              -- seconds after a login before the first question (ours: the screen settles first)
function SP.pendingAsk(char)
    if not NS.store or not char or not NS.store:get('identity', char) then return nil end
    local s = UI.settings(char)
    if s.resting then return nil end
    local no = type(s.noLevel) == 'table' and s.noLevel or {}
    local sk = skillsOf(char)
    local acct = UI.settings('account')
    local lev = acct.levelers or {}
    for _, p in ipairs(SP.PROFESSIONS) do
        if sk[p] and lev[p] == nil and not no[p] then return p end
    end
    if sk.Cooking and acct.cook == nil and not no.Cooking then return 'Cooking' end
    if sk.Fishing and acct.fisherman == nil and not no.Fishing then return 'Fishing' end
    if sk['First Aid'] and s.firstAid == nil then return 'First Aid' end
    return nil
end
function SP.answerAsk(char, prof, yes)
    if not (NS.store and char and prof) then return end
    if prof == 'First Aid' then
        UI.setSetting(char, 'firstAid', yes and true or false)
    elseif yes then
        local acct = U.copy(UI.settings('account'))
        if prof == 'Cooking' then acct.cook = char
        elseif prof == 'Fishing' then acct.fisherman = char
        else
            acct.levelers = U.copy(acct.levelers or {})
            acct.levelers[prof] = char
        end
        NS.store:set('settings', 'account', acct)
    else
        local no = U.copy(UI.settings(char).noLevel or {})
        no[prof] = true
        UI.setSetting(char, 'noLevel', no)
    end
    G.say(yes and (prof .. ' is leveled on ' .. short(char) .. ' now. /af settings changes it.')
        or ('Not leveling ' .. prof .. ' on ' .. short(char) .. '. /af settings changes it.'))
    SP.redraw()
end

local Q = {}
SP.askLevelWidgets = Q
function SP.buildAskLevel()
    if Q.frame then return Q.frame end
    local f = CreateFrame('Frame', 'ArthasForever2AskLevel', UIParent)
    f:SetSize(360, 128)
    f:SetPoint('TOP', UIParent, 'TOP', 0, -140)
    f:SetFrameStrata('DIALOG')
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    local bg = f:CreateTexture(nil, 'BACKGROUND')
    bg:SetAllPoints()
    bg:SetColorTexture(0.055, 0.06, 0.075, 0.97)
    Q.title = words(f, 14, GOLD)
    Q.title:SetPoint('TOPLEFT', 12, -10)
    Q.title:SetPoint('RIGHT', f, 'RIGHT', -12, 0)
    Q.text = words(f, 12, INK)
    Q.text:SetPoint('TOPLEFT', 12, -34)
    Q.text:SetPoint('RIGHT', f, 'RIGHT', -12, 0)
    Q.text:SetWordWrap(true)
    Q.yes = smallButton(f, 100, 'Yes')
    Q.yes:SetPoint('BOTTOMRIGHT', f, 'BOTTOM', -6, 10)
    Q.yes:SetScript('OnClick', function() SP.answered(true) end)
    Q.no = smallButton(f, 100, 'No')
    Q.no:SetPoint('BOTTOMLEFT', f, 'BOTTOM', 6, 10)
    Q.no:SetScript('OnClick', function() SP.answered(false) end)
    Q.frame = f
    f:Hide()
    return f
end
function SP.askShown() return Q.frame ~= nil and Q.frame:IsShown() and true or false end
function SP.answered(yes)
    local char, prof = Q.char, Q.prof
    if Q.frame then Q.frame:Hide() end
    Q.char, Q.prof = nil, nil
    SP.answerAsk(char, prof, yes)
    SP.checkAsk()                                    -- the next one, if any
end
function SP.askText(char, prof)
    local who = short(char)
    if prof == 'First Aid' then
        return 'First Aid on ' .. who .. '?', 'Level First Aid on this character? The To do plans its bandages and keeps its cloth.'
    end
    if prof == 'Cooking' or prof == 'Fishing' then
        return prof .. ' on ' .. who .. '?', 'Nobody levels ' .. prof .. '. Level it on this character? The To do plans it '
            .. 'and keeps what it needs.'
    end
    return 'Level ' .. prof .. ' on ' .. who .. '?', who .. ' knows ' .. prof .. ' and nobody levels it. Level it on this '
        .. 'character? The To do plans its crafts and keeps its materials; otherwise they may be sold.'
end
-- Asked when nothing is in the way: not in combat, not while another question waits.
function SP.checkAsk()
    if SP.askShown() or G.inCombat() then return false end
    local char = G.charKey()
    local prof = SP.pendingAsk(char)
    if not prof then return false end
    SP.buildAskLevel()
    Q.char, Q.prof = char, prof
    local title, text = SP.askText(char, prof)
    Q.title:SetText(title)
    Q.text:SetText(text .. ' You can change it later in /af settings.')
    Q.frame:Show()
    return true
end
G.on('PLAYER_LOGIN', function()
    if C_Timer and C_Timer.After then C_Timer.After(SP.ASK_DELAY, function() pcall(SP.checkAsk) end) end
end)
G.on('PLAYER_REGEN_ENABLED', function() pcall(SP.checkAsk) end)
NS.onLoad = NS.onLoad or {}
table.insert(NS.onLoad, function(store)
    store:onChange(function(kind)
        if (kind == 'skills' or kind == 'settings') and SP.loggedIn then pcall(SP.checkAsk) end
    end)
end)
G.on('PLAYER_LOGIN', function() SP.loggedIn = true end)

---------------------------------------------------------------------------------------------------
-- /af: Boot.lua owns the command and its own words (why, plan, snap); the UI's words come first here.
-- The dispatcher is put in place at load, after Boot.lua has set SlashCmdList.ARTHASFOREVERTWO.

UI.commands.settings = function(rest)
    if (rest or ''):lower() == 'print' then
        for line in SP.text():gmatch('[^\n]+') do print('  ' .. line) end
        return
    end
    SP.show()
end

UI.HELP = '/af settings, /af companion [lock|fold|reset|off], /af ready'
UI.BOOT_WORDS = {why = true, plan = true, snap = true, destroy = true, rules = true, debug = true}

NS.onLoad = NS.onLoad or {}
-- A switch changed elsewhere (another character's first read, the desktop): the open page follows.
local REDRAW = {settings = true, identity = true, skills = true}
table.insert(NS.onLoad, function(store)
    store:onChange(function(kind) if REDRAW[kind] then pcall(SP.redraw) end end)
end)
table.insert(NS.onLoad, function()
    local base = SlashCmdList and SlashCmdList.ARTHASFOREVERTWO
    if not base or UI.dispatching then return end
    UI.dispatching = true
    SlashCmdList.ARTHASFOREVERTWO = function(msg)
        local cmd, rest = tostring(msg or ''):match('^%s*(%S*)%s*(.-)%s*$')
        local fn = UI.commands[(cmd or ''):lower()]
        if fn then
            local ok, err = pcall(fn, rest or '')
            if not ok then G.say('/af ' .. tostring(cmd) .. ' failed: ' .. tostring(err)) end
            return
        end
        base(msg)
        local word = (cmd or ''):lower()
        if not UI.BOOT_WORDS[word] and not (NS.commands and NS.commands[word]) then G.say(UI.HELP) end   -- Boot said its own help
    end
end)

---------------------------------------------------------------------------------------------------
-- OTHER-16 (11-22: "9 setup list yes"; the list of 11-21): what the addon counts on in the game and in the other
-- addons, a line each, OK or Check, and why. A game setting has a Fix button (his click sets it); another addon's
-- setting is a step to do in that addon (never written into its saved settings: it could overwrite them, and the two
-- would fight). An addon that is not there is no line. Once a session, a chat line when something is to check.
local function cvar(k) return G.call('C_CVar.GetCVar', k) or G.call('GetCVar', k) end
local function setCVar(k, v)
    if type(C_CVar) == 'table' and type(C_CVar.SetCVar) == 'function' then return G.call('C_CVar.SetCVar', k, v) end
    return G.call('SetCVar', k, v)
end
local function loaded(name)
    return (G.call('C_AddOns.IsAddOnLoaded', name) or G.call('IsAddOnLoaded', name)) and true or false
end
SP.SETUP = {
    {text = 'Game: friendly NPC nameplates on', why = 'The gold numbers over your errand NPCs need them.',
        check = function() return cvar('nameplateShowFriendlyNPCs') == '1' end,
        fix = function() setCVar('nameplateShowFriendlyNPCs', '1') end},
    {text = 'Game: interact icons over NPCs off', why = 'You turned them off; Sparkles_Forever kept turning them back on.',
        check = function() local v = cvar('SoftTargetIconInteract'); if v == nil then return nil end; return v == '0' end,
        fix = function() setCVar('SoftTargetIconInteract', '0') end},
    {text = 'Sparkles_Forever off', why = 'It switches your finders and turns the interact icons back on at every login.',
        check = function() if loaded('Sparkles_Forever') then return false end end,
        step = 'AddOns list (character select): untick Sparkles_Forever'},
    {text = 'TrackingSwitch_X off', why = 'Arthas Forever switches Ore and Herb tracking itself now (FARM-45).',
        check = function() if loaded('TrackingSwitch_X') then return false end end,
        step = 'AddOns list (character select): untick TrackingSwitch_X'},
    -- FARM-42m: GatherMate2 is no longer needed (its Forever data is the addon's own, Data/GatherData.lua)
    {text = "GatherMate2's own minimap icons off", why = 'Ours replace them; both at once crowd the minimap.',
        check = function()
            if not loaded('GatherMate2') then return nil end
            local gm = rawget(_G, 'GatherMate2')
            local p = type(gm) == 'table' and type(gm.db) == 'table' and gm.db.profile
            if type(p) ~= 'table' or p.showMinimap == nil then return nil end
            return p.showMinimap == false
        end,
        step = '/gathermate, Display: untick "Show Minimap Icons"'},
    -- QUEST-18e: the trip's legs are on the panel; Shortest Path's own column is the second window
    {text = "Shortest Path's journey tracker off", why = 'Your trip and its legs show on the companion now: one window.',
        check = function()
            if not loaded('ShortestPathForever') then return nil end
            local db = rawget(_G, 'ShortestPathForeverDB')
            if type(db) ~= 'table' then return nil end
            return db.journeyTracker == false                          -- its "Show the journey tracker" (11-25)
        end,
        step = '/path, Guidance page: untick "Show the journey tracker"'},
    -- ROUTE-01b (11-25: "My trip to westfall is not using shortest route"): its journeys on, or it refuses every trip
    {text = "Shortest Path's journeys on", why = 'Far trips go through it (flights, the tram, boats); off, the arrow points straight.',
        check = function()
            if not loaded('ShortestPathForever') then return nil end
            local db = rawget(_G, 'ShortestPathForeverDB')
            if type(db) ~= 'table' then return nil end
            return db.journey ~= false
        end,
        step = '/path, Guidance page: tick "Enable journeys"'},
    -- ROUTE-05c (11-25: "the arrow isn't in our companion its still showing on the screen"): one arrow, the companion's
    {text = "Shortest Path's own arrow off", why = 'Its route shows on the companion\'s arrow: one arrow on the screen.',
        check = function()
            if not loaded('ShortestPathForever') then return nil end
            local db = rawget(_G, 'ShortestPathForeverDB')
            if type(db) ~= 'table' then return nil end
            return db.arrow == false
        end,
        step = '/path, Interface page: untick "Show direction arrow"'},
    -- ROUTE-05d (11-27: "3. yes": a teleport for a trip when it saves 5 minutes or more): a mage's teleports in its trips
    -- JOURNEY-09: the minimum is the Settings page's (10 min at first)
    {text = "Shortest Path: teleports only when they save your minimum", why = 'A rune is spent only when the teleport saves the minutes set on this page.',
        check = function()
            if not loaded('ShortestPathForever') then return nil end
            if select(2, G.call('UnitClass', 'player')) ~= 'MAGE' then return nil end
            local db = rawget(_G, 'ShortestPathForeverDB')
            if type(db) ~= 'table' then return nil end
            return db.teleports ~= false and (tonumber(db.teleportMinimumSavings) or 0) >= SP.teleportMin() * 60
        end,
        step = '/path, Guidance page, Route choices: tick "Use class teleports", "Minimum teleport saving" to your minimum'},
    -- JOURNEY-09 (11-27: "we need to get rid of shortest path showing up in the mini map"): its minimap line and its trips
    -- to map pins off (our own trail and waypoint lead)
    {text = "Shortest Path's minimap line off", why = 'Our own trail and waypoint lead every leg; its line would be a second one.',
        check = function()
            if not loaded('ShortestPathForever') then return nil end
            local db = rawget(_G, 'ShortestPathForeverDB')
            if type(db) ~= 'table' then return nil end
            return db.minimapLine == false
        end,
        step = '/path, Map marks page, Walking route: untick "Show minimap trail"'},
    {text = "Shortest Path's trips to map pins off", why = 'Our pins would start trips of its own that move the waypoint away from your plan.',
        check = function()
            if not loaded('ShortestPathForever') then return nil end
            local db = rawget(_G, 'ShortestPathForeverDB')
            if type(db) ~= 'table' then return nil end
            return db.mapPinRoutes == false
        end,
        step = '/path, Guidance page, Planning: untick "Route to your map pin"'},
    {text = 'OneForAll on', why = 'Gear is weighed with its stat weights.',
        check = function() return loaded('OneForAll') end,
        step = 'AddOns list (character select): tick OneForAll'},
    -- ROUTE-20a (11-25: "replace and remove"): the addon's own beacon draws the waypoint; the app takes Waypoint UI out
    {text = 'Waypoint UI out', why = 'The addon draws its own beacon; Waypoint UI would draw a second marker.',
        check = function() if loaded('WaypointUI') then return false end end,
        step = 'The desktop app takes it out at its next update (or untick Waypoint UI in the AddOns list)'},
}
-- The lines that apply: {ok, text, why, fix, step}.
function SP.setupLines()
    local out = {}
    for _, e in ipairs(SP.SETUP) do
        local okC, ok = pcall(e.check)
        if okC and ok ~= nil then
            out[#out + 1] = {ok = ok, text = e.text, why = e.why, fix = (not ok) and e.fix or nil, step = (not ok) and e.step or nil}
        end
    end
    return out
end
function SP.setupLeft()
    local n = 0
    for _, l in ipairs(SP.setupLines()) do if not l.ok then n = n + 1 end end
    return n
end

local SW = {rows = {}}
SP.setupWidgets = SW
SP.SETUP_W, SP.SETUP_ROW = 620, 40
function SP.drawSetup()
    local f = SW.frame
    if not f then return end
    local lines = SP.setupLines()
    for i, l in ipairs(lines) do
        local r = SW.rows[i]
        if not r then
            r = CreateFrame('Frame', nil, f)
            r:SetSize(SP.SETUP_W - 24, SP.SETUP_ROW - 4)
            r:SetPoint('TOPLEFT', 12, -40 - (i - 1) * SP.SETUP_ROW)
            r.mark = words(r, 12, INK); r.mark:SetPoint('TOPLEFT', 0, -2); r.mark:SetWidth(50)
            r.text = words(r, 12, INK); r.text:SetPoint('TOPLEFT', 54, -2)
            r.why = words(r, 10, SOFT); r.why:SetPoint('TOPLEFT', 54, -18)
            r.fix = smallButton(r, 60, 'Fix'); r.fix:SetPoint('TOPRIGHT', 0, -2)
            r.step = words(r, 10, GOLD); r.step:SetPoint('TOPRIGHT', 0, -4); r.step:SetJustifyH('RIGHT')
            SW.rows[i] = r
        end
        r.mark:SetText(l.ok and '|cff40d040OK|r' or '|cffff5050Check|r')
        r.text:SetText(l.text)
        r.why:SetText(l.why or '')
        if l.fix then
            r.fix:Show(); r.step:Hide()
            r.fix:SetScript('OnClick', function() pcall(l.fix); SP.drawSetup() end)
        else
            r.fix:Hide()
            r.step:SetText(l.step or '')
            if l.step then r.step:Show() else r.step:Hide() end
        end
        r:Show()
    end
    for i = #lines + 1, #SW.rows do SW.rows[i]:Hide() end
    f:SetHeight(56 + #lines * SP.SETUP_ROW)
end
function SP.showSetup()
    if not SW.frame then
        local f = CreateFrame('Frame', 'ArthasForever2Setup', UIParent)
        f:SetSize(SP.SETUP_W, 200)
        f:SetPoint('CENTER', UIParent, 'CENTER', 0, 60)
        f:SetFrameStrata('DIALOG')
        f:EnableMouse(true)
        f:SetMovable(true)
        f:RegisterForDrag('LeftButton')
        f:SetScript('OnDragStart', function(self) self:StartMoving() end)
        f:SetScript('OnDragStop', function(self) self:StopMovingOrSizing() end)
        local bg = f:CreateTexture(nil, 'BACKGROUND')
        bg:SetAllPoints()
        bg:SetColorTexture(0.055, 0.06, 0.075, 0.97)
        local title = words(f, 15, GOLD)
        title:SetPoint('TOPLEFT', 12, -10)
        title:SetText('Arthas Forever: setup check')
        local close = smallButton(f, 60, 'Close')
        close:SetPoint('TOPRIGHT', -10, -8)
        close:SetScript('OnClick', function() f:Hide() end)
        if type(UISpecialFrames) == 'table' then table.insert(UISpecialFrames, 'ArthasForever2Setup') end
        SW.frame = f
    end
    SW.frame:Show()
    SP.drawSetup()
end
NS.commands = NS.commands or {}
NS.commands.setup = function() SP.showSetup() end
SP.SETUP_SAY_AFTER = 20      -- seconds after a login (ours: the other addons have loaded their settings)
G.on('PLAYER_LOGIN', function()
    if not (C_Timer and C_Timer.After) then return end
    C_Timer.After(SP.SETUP_SAY_AFTER, function()
        if SP.setupSaid then return end
        local okN, n = pcall(SP.setupLeft)
        if okN and n > 0 then
            SP.setupSaid = true
            G.say(string.format('Setup: %d thing%s to check: /af setup', n, n == 1 and '' or 's'))
        end
    end)
end)
