-- ForeverSquire UI: Wayfinding (squire/spec/travel.md; ArthasForever2's UI/Compass.lua, RULES.md UI-56, ROUTE-20).
-- The compass bar at the top centre of the screen (UI-56, 11-25: "the compasss bar is AWESOME i want it at the top center
-- of the screen and completely replace the arrow"; the look picked: F2, the glass ribbon): 180 degrees wide, the
-- cardinal letters and ticks turning as he turns; on it the one stop the way leads to (the Director's `leading`) as a
-- crystal in its task's colour with its name, yards and minutes, "here" once he is there, his corpse while he is dead.
-- Clicks pass through it; the mouse shows the details. It also gives every picture of the way its look: a row's task
-- colour and line icon (ROUTE-20, ROUTE-14d), so the companion, the beacon, the marks over heads, the minimap and the
-- world map agree. It draws on Travel's and the Director's announcements, and while he moves, turns or looks around
-- (the game's own events) once a frame: nothing runs while he stands still. With the compass switched off the small
-- arrow comes back (UI-56).
local _, FS = ...
local Wf = FS.module('Wayfinding', {
    job = 'Shows the way: the compass bar, and the looks every picture of the way shares.',
    screen = {title = 'Showing the way', order = 2},          -- UI-70: on the Settings page's Screen tab
    settings = {    -- UI-62: the Wayfinding card
        -- UI-56c (12-02: "what if we just got rid of the compass and put the icons on the screen like they are now"): off
        -- unless he turns it on; the disc over the next stop and the discs over NPCs show the way, no small arrow
        {screen = true, key = 'compass', default = false, words = 'The compass bar at the top of the screen (off: the disc over the next stop and the discs over NPCs show the way)'},
        {screen = true, key = 'beacon', default = true, words = 'The disc over the game waypoint, in place of its own marker'},
        {screen = true, key = 'heads', default = true, words = 'A disc over the head of each NPC your errands go to'},
        {screen = true, key = 'trail', default = true, words = 'Gold dots on the minimap to the next stop (not while the HUD shows)'},
        {screen = true, key = 'mapRoute', default = false, words = 'Your stops on the world map, numbered, with their minutes'},   -- UI-57a: off
        -- OTHER-02e (12-03): ForeverTogether's portraits of the party, kept when it was taken out of the game
        {screen = true, key = 'partyPins', default = true, words = "Your party's portraits on the minimap and the world map"},
        {screen = true, key = 'partyPinHide', default = 20, min = 0, max = 100, step = 5,
         words = "Yards within which a party member's minimap portrait steps aside (off your own arrow)"},
        -- UI-63 (11-30: "the icons we have for the blue stuff are just WAY to big and she can't see anything ... just make
        -- them smaller with the option of turning them off"): their sizes, with "heads" and "trail" above to turn them off
        {screen = true, key = 'headSize', default = 100, min = 30, max = 150, step = 10,
         words = "Size of the discs over NPCs' heads, % (smaller lets the game's ! and ? show beside them)"},
        {screen = true, key = 'trailSize', default = 100, min = 50, max = 150, step = 10,
         words = 'Size of the numbered stops and dots on the minimap, %'},
    },
})

local ui = FS.game.ui
local game = FS.game

------------------------------------------------------------------------------------------------------ the looks
-- ROUTE-20 (A1 "but with different colors like A2 for different things"): one colour a task.
Wf.COLORS = {quest = {1, 0.82, 0}, town = {0.31, 0.64, 1}, train = {0.71, 0.55, 1}, travel = {0.09, 0.78, 0.68},
             partner = {0.89, 0.31, 0.55}, corpse = {0.88, 0.90, 0.94}}
-- A row's task by the module that raised it: its colour and its line icon (ROUTE-14d's PL.GLYPH, by owner here).
Wf.OWNERS = {
    Leveling = {'quest', 'g_pickup'}, Quests = {'quest', 'g_pickup'}, Dungeons = {'quest', 'g_pickup'},
    Gathering = {'quest', 'g_objective'}, Farming = {'quest', 'g_objective'}, Drops = {'quest', 'g_objective'},
    Training = {'train', 'g_book'}, Professions = {'train', 'g_book'}, Library = {'train', 'g_book'},
    ['First Aid'] = {'train', 'g_book'}, Cooking = {'train', 'g_book'}, Fishing = {'train', 'g_book'},
    Bank = {'town', 'g_bank'}, Mail = {'town', 'g_mail'}, ['Job board'] = {'town', 'g_mail'},
    Vendor = {'town', 'g_coin'}, Supplies = {'town', 'g_coin'}, Buying = {'town', 'g_coin'}, Camping = {'town', 'g_moon'},
    Selling = {'town', 'g_gavel'}, Auction = {'town', 'g_gavel'}, ['House checks'] = {'town', 'g_gavel'},
    Relisting = {'town', 'g_gavel'}, Flips = {'town', 'g_gavel'},
    Favor = {'town', 'g_turnin'}, Enchanting = {'town', 'g_hammer'}, Potions = {'town', 'g_hammer'},
    Crafting = {'town', 'g_hammer'}, ['Craft routes'] = {'town', 'g_hammer'},
    Trips = {'travel', 'g_feather'}, Travel = {'travel', 'g_feather'},
    Party = {'partner', 'g_heart'}, ['Party link'] = {'partner', 'g_heart'},
    Find = {'town', 'g_pin'},
}
-- A journey step's own kind (Leveling: pick up, turn in, an objective, a flight path to learn).
Wf.STEPS = {pick = {'quest', 'g_pickup'}, turn = {'quest', 'g_turnin'}, obj = {'quest', 'g_objective'},
            learn = {'travel', 'g_feather'}, inn = {'travel', 'g_moon'}}
-- Else its words.
Wf.WORDS = {{'^[Mm]ail', 'town', 'g_mail'}, {'[Bb]ank', 'town', 'g_bank'}, {'^[Tt]rain', 'train', 'g_book'},
            {'^[Ll]earn', 'train', 'g_book'}, {'^[Rr]epair', 'town', 'g_hammer'}, {'^[Ss]ell', 'town', 'g_coin'},
            {'^[Bb]uy', 'town', 'g_coin'}, {'[Aa]uction', 'town', 'g_gavel'}, {'^[Tt]urn in', 'quest', 'g_turnin'},
            {'^[Pp]ick up', 'quest', 'g_pickup'}, {'[Ff]light', 'travel', 'g_feather'}, {'[Hh]earth', 'travel', 'g_moon'}}

-- {kind, color, glyph, light (the icon's lighter colour)} of a row (nil: a plain pin in the quest's gold).
function Wf.look(row)
    local kind, glyph
    if type(row) == 'table' then
        local s = Wf.STEPS[row.look or '']
        local o = Wf.OWNERS[row.owner or '']
        if s then kind, glyph = s[1], s[2]
        elseif o then kind, glyph = o[1], o[2] end
        local words = tostring(row.words or '')
        if row.owner == 'Job board' and words:find('[Bb]ank') then glyph = 'g_bank' end
        if row.owner == 'Buying' and words:find('[Aa]uction') then glyph = 'g_gavel' end
        if not kind then
            for _, w in ipairs(Wf.WORDS) do
                if words:find(w[1]) then kind, glyph = w[2], w[3]; break end
            end
        end
    end
    kind, glyph = kind or 'town', glyph or 'g_pin'
    if type(row) ~= 'table' then kind = 'quest' end
    local c = Wf.COLORS[kind] or Wf.COLORS.quest
    return {kind = kind, color = c, glyph = glyph,
            light = {c[1] + (1 - c[1]) * 0.55, c[2] + (1 - c[2]) * 0.55, c[3] + (1 - c[3]) * 0.55}}
end
Wf:answer('look', Wf.look)
-- FARM-49g (11-30: "make the icons visible from far away for the blue stuff, make them solid and seeable through walls
-- so i know where to stop as i'm doing quests"): each town errand on the list with a place (mail, repair, a vendor, the
-- bank, a trainer) is a solid mark of its own on the HUD, on its rim with its yards while it is far; its switch is the
-- HUD tab's "Errand stops".
Wf.HUD_ERRANDS = 6
Wf.HUD_SIZE = 12                -- px (11-30 later: "the icon symbols on my hud need to be about 1/2 the size"; was 24)
Wf.HUD_KINDS = {town = true, train = true}
function Wf.hudMarks()
    local out = {}
    for _, r in ipairs(FS.ask('Director', 'list') or {}) do
        if #out >= Wf.HUD_ERRANDS then break end
        local p = type(r.place) == 'table' and r.place or nil
        local look = p and not r.wait and Wf.look(r)
        if look and Wf.HUD_KINDS[look.kind] and p.map and p.x then
            local c, wx, wy = FS.game.toWorld(p.map, p.x, p.y)
            if wx then
                local col = look.color
                out[#out + 1] = {id = 'errand:' .. tostring(r.id), wx = wx, wy = wy, continent = c, shape = 'marker',
                                 texture = FS.game.icon(look.glyph), color = {col[1], col[2], col[3], 1}, size = Wf.HUD_SIZE,
                                 rim = true, yards = true, layer = 'errands'}
            end
        end
    end
    return out
end
Wf:answer('hudMarks', Wf.hudMarks)
-- OTHER-11aj (12-08, Loch Modan: the party line's yards made a new list every 10 s, and the HUD drew everything again):
-- told only when the errand marks themselves changed
local errandSig
Wf:listen('Director.list', function()
    local parts = {}
    for _, m in ipairs(Wf.hudMarks()) do
        parts[#parts + 1] = string.format('%s:%d:%d:%s:%.2f:%.2f:%.2f', m.id, math.floor(m.wx), math.floor(m.wy),
                                          tostring(m.texture), m.color[1],
                                          m.color[2], m.color[3])
    end
    local sig = table.concat(parts, '|')
    if sig == errandSig then return end
    errandSig = sig
    Wf:announce('hudMarks')
end)
Wf:answer('colors', function() return Wf.COLORS end)

-- A row's place, when it is one on the map (some needs name the bags or what he wears).
function Wf.placeOf(row)
    local p = type(row) == 'table' and row.place
    if type(p) == 'table' and p.map and p.x and p.y then return p end
    return nil
end

------------------------------------------------------------------------------------------- moving, turning, looking
-- One driver for each picture that follows him (the compass, the beacon, the marks' heights, the minimap's trail):
-- while he moves, turns or looks around (the game's own events, as the HUD's, FARM-42i) a task of its module draws it
-- each frame, and once more after he stops. `wanted` says whether anything of it shows to follow. Returns the drive.
function FS.wayMotion(m, draw, wanted)
    local st, driving = {}, false
    local function drive()
        if driving then return end
        driving = true
        local tail = 1
        m:task(function()
            draw()
            if st.moving or st.turning or st.looking then tail = 1; return true end
            tail = tail - 1
            if tail >= 0 then return true end
            driving = false
            return nil
        end, {label = 'draw', combat = true})
    end
    local function motion(flag, value)
        return function()
            st[flag] = value
            if value and (not wanted or wanted()) then drive() end
        end
    end
    for _, e in ipairs({{'MOVING', 'moving'}, {'TURNING', 'turning'}, {'LOOKING', 'looking'}}) do
        m:listen('PLAYER_STARTED_' .. e[1], motion(e[2], true))
        m:listen('PLAYER_STOPPED_' .. e[1], motion(e[2], false))
    end
    return drive
end

---------------------------------------------------------------------------------------------------- the compass
Wf.W, Wf.BAR_H = 560, 30        -- the bar, in pixels (ours)
Wf.TOP = -6                     -- its distance from the top of the screen (ours)
Wf.SPAN = math.pi               -- 180 degrees across it
Wf.MINUTES_EVERY = 2            -- seconds between two looks at the minutes (Travel's, flights and all) (ours)
Wf.LETTERS = {{'N', 0}, {'NW', math.pi / 4}, {'W', math.pi / 2}, {'SW', 3 * math.pi / 4}, {'S', math.pi},
              {'SE', -3 * math.pi / 4}, {'E', -math.pi / 2}, {'NE', -math.pi / 4}}

local W = {}
local shownStop = {}            -- what the compass shows now (its details, Send debug, the tests)

local function norm(a)
    a = (a + math.pi) % (2 * math.pi) - math.pi
    if a <= -math.pi then a = a + 2 * math.pi end
    return a
end
Wf.norm = norm
-- Where on the bar a bearing relative to straight ahead falls (radians, left positive): x from its left edge, and
-- whether it is on the bar at all.
function Wf.xOf(rel)
    local half = Wf.SPAN / 2
    return Wf.W / 2 - rel / half * (Wf.W / 2), math.abs(rel) <= half
end

-- OTHER-11i (12-01, "fix it at all cost": the compass placed its 8 letters and 24 ticks again every frame, standing
-- still or not): a mark is placed again only when its whole pixel moved, shown or hidden only when that changes
local function at(w, x, y, anchor)
    x, y, anchor = math.floor(x + 0.5), math.floor(y + 0.5), anchor or 'CENTER'
    if w.atX ~= x or w.atY ~= y or w.atA ~= anchor then
        w:ClearAllPoints()
        w:SetPoint(anchor, W.frame, 'TOPLEFT', x, y)
        w.atX, w.atY, w.atA = x, y, anchor
    end
    if not w.atShown then w:Show(); w.atShown = true end
end
local function off(w)
    if w.atShown ~= false then w:Hide(); w.atShown = false end
end

local function buildCompass()
    local f = ui.frame('ForeverSquireCompass')
    f:SetSize(Wf.W, Wf.BAR_H + 44)
    f:SetPoint('TOP', ui.root(), 'TOP', 0, Wf.TOP)
    if f.SetFrameStrata then f:SetFrameStrata('LOW') end
    f:EnableMouse(false)                                                     -- clicks pass through (UI-56)
    W.frame = f
    -- F2: a dark glass middle fading out at both ends
    local fade = math.floor(Wf.W * 0.16)
    local glass = {0.05, 0.065, 0.085}
    for _, part in ipairs({{0, fade, 0, 0.8}, {fade, Wf.W - 2 * fade, 0.8, 0.8}, {Wf.W - fade, fade, 0.8, 0}}) do
        local t = ui.texture(f, 'BACKGROUND')
        t:SetPoint('TOPLEFT', f, 'TOPLEFT', part[1], 0)
        t:SetSize(part[2], Wf.BAR_H)
        ui.fade(t, glass, part[3], part[4])
    end
    W.ticks = {}
    for i = 1, 24 do
        local t = ui.texture(f, 'ARTWORK')
        t:SetColorTexture(1, 1, 1, 0.55)
        t:SetSize(1, 5)
        t:Hide()
        W.ticks[i] = t
    end
    W.letters = {}
    for i, l in ipairs(Wf.LETTERS) do
        local fs = ui.words(f, #l[1] == 1 and 14 or 11)
        fs:SetText(l[1])
        if l[1] == 'N' then fs:SetTextColor(1, 1, 1, 1) else fs:SetTextColor(0.84, 0.86, 0.9, 1) end
        W.letters[i] = fs
    end
    W.notch = ui.picture(f, 'OVERLAY', 'tri', 9, 6)
    W.notch:SetPoint('TOP', f, 'TOPLEFT', Wf.W / 2, -Wf.BAR_H + 1)
    -- the stop: a crystal in its colour, its glow, the chevron at the end, its name, yards and minutes
    W.glow = ui.picture(f, 'ARTWORK', 'glow', 40, 40)
    W.mark = ui.picture(f, 'OVERLAY', 'crystal', 18, 24)
    W.chevron = ui.picture(f, 'OVERLAY', 'chevron', 10, 16)
    W.label = ui.words(f, 12)
    for _, w in ipairs({W.glow, W.mark, W.chevron, W.label}) do w:Hide() end
    -- UI-56b: the errand stops beside the way, each its own icon and yards
    W.extras = {}
    for i = 1, Wf.EXTRA_MAX do
        local icon = ui.picture(f, 'OVERLAY', nil, Wf.EXTRA_SIZE, Wf.EXTRA_SIZE)
        local yd = ui.words(f, 10)
        icon:Hide()
        yd:Hide()
        W.extras[i] = {icon = icon, yd = yd}
    end
    -- UI-56: the details under the mouse, its clicks passing through
    local hit = ui.frame(nil, f)
    hit:SetSize(40, Wf.BAR_H + 4)
    if ui.motionOnly(hit) then
        hit:SetScript('OnEnter', function(self) Wf.tip(self) end)
        hit:SetScript('OnLeave', function() ui.hideTooltip() end)
    end
    hit:Hide()
    W.hit = hit
    f:Hide()
end

-- The small arrow (the companion's, before UI-56): only while the compass is switched off.
local function buildArrow()
    local f = ui.frame('ForeverSquireArrow')
    f:SetSize(180, 56)
    f:SetPoint('TOP', ui.root(), 'TOP', 0, -110)
    W.arrowFrame = f
    W.arrow = ui.texture(f, 'ARTWORK')
    W.arrow:SetSize(32, 32)
    W.arrow:SetPoint('TOP', f, 'TOP', 0, 0)
    W.arrow:SetTexture('Interface\\Minimap\\MiniMap-QuestArrow')
    W.arrowText = ui.text(f, 'small', 240, 1)                -- 11-28: a long name is cut short, never spills
    W.arrowText:SetJustifyH('CENTER')
    W.arrowText:SetPoint('TOP', W.arrow, 'BOTTOM', 0, -2)
    f:Hide()
end

-- What the way leads to: his corpse while he is dead, else the leg under way of a trip of ours (JOURNEY-09: our compass
-- leads every leg; UI-23: Shortest Path's step when its own guidance leads, ROUTE-20i: the end of the walk he is on),
-- else the Director's leading row with a place.
local minutesAt, minutesFor, minutesWas
function Wf.target()
    local corpse = game.corpse()
    if corpse then return {place = corpse, title = 'Your corpse', kind = 'corpse', look = Wf.look(nil)} end
    local r = FS.ask('Director', 'leading')
    local way = r and FS.ask('Trips', 'way')
    if way and way.place and (way.id == r.id or r.owner == 'Trips') then
        local last = not way.mode or (way.mode == 'walk' and way.n == way.of)
        local look = (last and r.owner ~= 'Trips') and Wf.look(r) or Wf.look({owner = 'Trips', look = way.mode == 'teleport' and 'inn' or nil})
        return {row = r, place = way.place, title = way.words, look = look, minutes = way.left, leg = way}
    end
    local p = Wf.placeOf(r)
    if not p then return nil end
    return {row = r, place = p, title = p.name or r.words, look = Wf.look(r)}
end

local function minutesOf(t)
    if t.minutes then return t.minutes end           -- a trip's legs: the time left in all (ROUTE-05)
    local now = game.now()
    local key = t.row and t.row.id or t.title
    if minutesFor ~= key or not minutesAt or now - minutesAt >= Wf.MINUTES_EVERY then
        minutesFor, minutesAt = key, now
        minutesWas = FS.ask('Travel', 'minutes', t.place)
    end
    return minutesWas
end

-- The label: "name · 120 yd · 2 min", "name · here" once he is there (UI-24, UI-27).
function Wf.words(t, yd)
    local here = yd and yd <= (FS.setting('Travel', 'arriveYards') or 6)
    if here then return tostring(t.title) .. ' · here' end
    local out = tostring(t.title)
    if yd then out = out .. ' · ' .. math.floor(yd + 0.5) .. ' yd' end
    local m = yd and minutesOf(t)
    if m and m >= 1 then out = out .. ' · ' .. math.floor(m + 0.5) .. ' min' end
    return out
end

local function hideStop()
    for _, w in ipairs({W.glow, W.mark, W.chevron, W.label, W.hit}) do off(w) end
    shownStop = {}
end

-- UI-56b (11-30: "why can't we show 2 icons on the compass? one for blue items and one for yeloow quest directions?";
-- "instead of a blue diamond you show the icon so i know what it is"; "and you can show multiple icons at once"): the
-- town's errand stops on the list (mail, repair, a vendor, the bank, a trainer: the HUD's errand kinds) beside the way,
-- each its own icon in its colour with its yards under it, up to Wf.EXTRA_MAX; the one the way leads to is the big mark.
Wf.EXTRA_MAX, Wf.EXTRA_SIZE = 6, 20
-- UI-67 (11-30 later: "the blue stuff can just be up all the time right on my compass?"; "Near ones, anywhere"): an
-- errand stop shows when it is within Wf.EXTRA_NEAR yd, in a town or out (a vendor at a quest hub too); farther, not
Wf.EXTRA_NEAR = 500
local extraList = {}
function Wf.extras()
    local out = {}
    for _, r in ipairs(FS.ask('Director', 'list') or {}) do
        if #out >= Wf.EXTRA_MAX then break end
        local p = type(r.place) == 'table' and r.place or nil
        local look = p and not r.wait and Wf.look(r)
        if look and Wf.HUD_KINDS[look.kind] and p.map and p.x then out[#out + 1] = {row = r, place = p, look = look} end
    end
    return out
end
Wf:listen('Director.list', function() extraList = Wf.extras() end)
local function drawExtras(facing, leadId, leadX)
    local n = 0
    for _, e in ipairs(extraList) do
        if n >= Wf.EXTRA_MAX then break end
        if e.row.id ~= leadId then
            local angle, yd = FS.ask('Travel', 'bearing', e.place, true)
            if angle and yd and yd > Wf.EXTRA_NEAR then angle = nil end                  -- UI-67: near ones only
            if angle then
                local x, on = Wf.xOf(norm(angle - facing))
                if on and x > 12 and x < Wf.W - 12 then
                    n = n + 1
                    local w = W.extras[n]
                    local c = e.look.color
                    w.icon:SetTexture(game.icon(e.look.glyph))
                    w.icon:SetVertexColor(c[1], c[2], c[3], 1)
                    at(w.icon, x, -Wf.BAR_H / 2)
                    if yd and not (leadX and math.abs(x - leadX) < 50) then
                        w.yd:SetText(math.floor(yd + 0.5) .. ' yd')
                        w.yd:SetTextColor(c[1], c[2], c[3], 1)
                        at(w.yd, x, -Wf.BAR_H - 2, 'TOP')
                    else
                        off(w.yd)
                    end
                end
            end
        end
    end
    for i = n + 1, Wf.EXTRA_MAX do off(W.extras[i].icon); off(W.extras[i].yd) end
    return n
end

function Wf.draw()
    if not W.frame then return end
    -- UI-56c (12-02): with the compass off nothing is drawn here at all (no small arrow): the beacon leads
    if not Wf:setting('compass') then
        if W.frame:IsShown() then W.frame:Hide() end
        if W.arrowFrame:IsShown() then W.arrowFrame:Hide() end
        if next(shownStop) then hideStop() end
        return
    end
    local facing = game.facing()
    local t = Wf.target()
    local angle, yd
    if t then angle, yd = FS.ask('Travel', 'bearing', t.place, true) end
    W.arrowFrame:Hide()
    if type(facing) ~= 'number' then W.frame:Hide(); hideStop(); return end   -- an instance: no way to tell
    W.frame:Show()
    local mid = -Wf.BAR_H / 2
    -- OTHER-11i (12-01): the letters and ticks move only when he turns
    if not (W.facedAt and math.abs(facing - W.facedAt) < 0.001) then
        W.facedAt = facing
        for i, l in ipairs(Wf.LETTERS) do
            local x, on = Wf.xOf(norm(l[2] - facing))
            if on and x > 10 and x < Wf.W - 10 then at(W.letters[i], x, mid) else off(W.letters[i]) end
        end
        for k = 0, 23 do
            local tk = W.ticks[k + 1]
            local x, on = Wf.xOf(norm(k * math.pi / 12 - facing))
            if k % 3 ~= 0 and on and x > 6 and x < Wf.W - 6 then at(tk, x, -Wf.BAR_H + 4, 'BOTTOM') else off(tk) end
        end
    end
    if not (t and angle) then hideStop(); drawExtras(facing, nil, nil); return end
    local rel = norm(angle - facing)
    local x, on = Wf.xOf(rel)
    local edge = not on
    if edge then x = rel > 0 and 14 or Wf.W - 14 end
    local c = t.kind == 'corpse' and Wf.COLORS.corpse or t.look.color
    -- UI-56b: an errand's own icon as the big mark; a quest keeps the crystal
    local errand = t.kind ~= 'corpse' and t.look and Wf.HUD_KINDS[t.look.kind]
    if errand then
        W.mark:SetTexture(game.icon(t.look.glyph))
        W.mark:SetSize(24, 24)
    else
        W.mark:SetTexture(game.icon('crystal'))
        W.mark:SetSize(18, 24)
    end
    W.mark:SetVertexColor(c[1], c[2], c[3], 1)
    W.glow:SetVertexColor(c[1], c[2], c[3], 0.55)
    at(W.glow, x, mid)
    at(W.mark, x, mid)
    if edge then
        W.chevron:SetVertexColor(1, 1, 1, 1)
        if rel > 0 then W.chevron:SetTexCoord(1, 0, 0, 1) else W.chevron:SetTexCoord(0, 1, 0, 1) end
        at(W.chevron, rel > 0 and x - 14 or x + 14, mid)
    else
        off(W.chevron)
    end
    local text = Wf.words(t, yd)
    W.label:SetText(text)
    W.label:ClearAllPoints()
    if edge and rel < 0 then W.label:SetPoint('TOPRIGHT', W.frame, 'TOPLEFT', Wf.W, -Wf.BAR_H - 4)
    elseif edge then W.label:SetPoint('TOPLEFT', W.frame, 'TOPLEFT', 0, -Wf.BAR_H - 4)
    else W.label:SetPoint('TOP', W.frame, 'TOPLEFT', x, -Wf.BAR_H - 4) end
    if not W.label.atShown then W.label:Show(); W.label.atShown = true end
    at(W.hit, x, mid)
    shownStop = {x = x, edge = edge, label = text, kind = t.kind or t.look.kind, title = t.title, row = t.row, yards = yd}
    shownStop.extras = drawExtras(facing, t.row and t.row.id, x)
end

-- UI-56: the stop's details under the mouse: its place, what is done there, why, the yards and minutes.
function Wf.tip(owner)
    local s = shownStop
    if not s.title then return end
    local lines = {}
    if s.row and s.row.words and s.row.words ~= s.title then lines[#lines + 1] = s.row.words end
    if s.label then lines[#lines + 1] = s.label end
    if s.row and s.row.why then lines[#lines + 1] = s.row.why end
    ui.tooltip(owner, s.title, lines)
end

local drive = FS.wayMotion(Wf, function() Wf.draw() end, function() return W.frame ~= nil and Wf:setting('compass') end)   -- UI-56c

Wf:listen('Core.ready', function()
    buildCompass()
    buildArrow()
    Wf.draw()
end)
for _, e in ipairs({'Travel.moved', 'Travel.changed', 'Travel.flying', 'Director.list', 'Director.mode', 'Trips.legs',
                    'Trips.started', 'Trips.ended', 'PLAYER_DEAD', 'PLAYER_ALIVE', 'PLAYER_UNGHOST'}) do
    Wf:listen(e, function() Wf.draw() end)
end
Wf:listen('Core.settingChanged', function(name) if name == 'Wayfinding' then Wf.draw() end end)

Wf:answer('debug', function()
    return {compass = W.frame ~= nil and W.frame:IsShown() or false, arrow = W.arrowFrame ~= nil and W.arrowFrame:IsShown() or false,
            stop = shownStop.title and {title = shownStop.title, label = shownStop.label, kind = shownStop.kind,
                                        x = shownStop.x, edge = shownStop.edge, extras = shownStop.extras} or nil,
            icons = game.iconFolder()}
end)
Wf.drive = drive
