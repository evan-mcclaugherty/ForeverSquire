-- ForeverSquire UI: the flight map's glow (squire/spec/travel.md; ArthasForever2's UI/Flight.lua, RULES.md ROUTE-23).
-- 11-25: "and yes to the Flight master because brittany never ever knows where to fly to". At a flight master the node
-- to fly to glows on the flight map: the one the trip's flight goes to (Trips' flightNode: our leg, or Shortest Path's
-- journey of ours), "Fly here · 3 min"; else, when the stop the way leads to is 600 yd or more away and a flight brings
-- him closer, the reachable node nearest it, "Closest to Marda Weller". One chat line names it. It answers the game's
-- flight map events and draws over the node's button; the flight map's frames are never hooked. It works in the gamepad
-- style, where the auto flight (ROUTE-17) stays off: there this is what tells her where to fly.
local _, FS = ...
local FL = FS.module('Flight glow', {
    job = 'At a flight master, the node to fly to glows on the flight map.',
    screen = {title = 'The flight map', order = 3},                        -- UI-70: on the Settings page's Screen tab
    settings = {
        {screen = true, key = 'glow', default = true, words = 'At a flight master the node to fly to glows on the flight map, with one chat line (ROUTE-23)'},
    },
})
FL.WAIT = 0.4               -- seconds after the map opens: its buttons are laid out (ArthasForever2's)
FL.FAR = 600                -- yd: a stop this far is worth a flight (ArthasForever2's)
FL.TEAL = {0.09, 0.78, 0.68}

local ui = FS.game.ui
local game = FS.game
local W = {}
local shown

local function dist(a, b)
    local c1, x1, y1 = game.toWorld(a.map, a.x, a.y)
    local c2, x2, y2 = game.toWorld(b.map, b.x, b.y)
    if not (x1 and x2) or c1 ~= c2 then return nil end
    return math.sqrt((x2 - x1) ^ 2 + (y2 - y1) ^ 2)
end

-- The node to fly to: {slot, name, seconds?, near?} and why ('trip', 'near'), or nil.
-- ROUTE-23a (12-03, Party at Dungar Longdrink: "when i got to the flight path it said to fly to lakeshire but the icon
-- on the flight map wasn't highlighted": the To do was the journey's "Fly to Lakeshire, Redridge", its place the
-- flight master he stood at): a journey's flight leg leading,
-- its node glows ("Fly here"), found by the flight map's own name for it.
local function plain(name) return tostring(name or ''):lower():gsub('%s+', ' '):match('^%s*(.-)%s*$') end
function FL.legNode(flyTo)
    if not flyTo then return nil end
    local want = plain(flyTo)
    local wantTown = want:match('^([^,]+)')
    local byTown
    for _, n in ipairs(game.taxiMapNodes()) do
        if n.type == 'REACHABLE' and n.name then
            local have = plain(n.name)
            if have == want then return {slot = n.slot, name = n.name} end
            if not byTown and wantTown and have:match('^([^,]+)') == wantTown then byTown = {slot = n.slot, name = n.name} end
        end
    end
    return byTown
end
function FL.target()
    local node = FS.ask('Trips', 'flightNode')
    if node then return node, 'trip' end
    local r = FS.ask('Director', 'leading')
    local leg = r and FL.legNode(r.flyTo)                                                      -- ROUTE-23a
    if leg then return leg, 'trip' end
    local dest = r and type(r.place) == 'table' and r.place.map and r.place.x and r.place or nil
    if not dest then return nil end
    local far = FS.ask('Travel', 'yards', dest)
    if far and far < FL.FAR then return nil end
    local best, bd
    for _, n in ipairs(game.taxiMapNodes()) do
        if n.type == 'REACHABLE' and n.map and n.x then
            local d = dist(dest, n)
            if d and (not bd or d < bd) then best, bd = n, d end
        end
    end
    if not best or (far and bd >= far) then return nil end              -- flying would not bring it closer
    return {slot = best.slot, name = best.name, near = tostring(dest.name or r.words or 'your next stop')}, 'near'
end

local function build(parent)
    if W.frame then
        if W.frame.GetParent and W.frame:GetParent() ~= parent and W.frame.SetParent then W.frame:SetParent(parent) end
        return W.frame
    end
    local f = ui.frame(nil, parent)
    f:SetSize(44, 44)
    if f.SetFrameStrata then f:SetFrameStrata('DIALOG') end
    f:EnableMouse(false)
    W.glow = ui.picture(f, 'BACKGROUND', 'glow', 64, 64)
    W.glow:SetPoint('CENTER', f, 'CENTER', 0, 0)
    W.glow:SetVertexColor(FL.TEAL[1], FL.TEAL[2], FL.TEAL[3], 0.9)
    W.label = ui.words(f, 12, {0.62, 0.94, 0.89})
    W.label:SetPoint('TOP', f, 'BOTTOM', 0, -2)
    W.pulse = ui.pulse(W.glow, 0.45, 1, 0.7)
    W.frame = f
    return f
end

function FL.hide()
    if W.frame then W.frame:Hide() end
    if W.pulse and W.pulse.Stop then W.pulse:Stop() end
    shown = nil
end

function FL.show()
    shown = nil
    if not FL:setting('glow') then return FL.hide() end
    local t, why = FL.target()
    local btn = t and game.taxiButton(t.slot)
    if not btn then return FL.hide() end
    local f = build(game.taxiFrame() or (btn.GetParent and btn:GetParent()) or ui.root())
    f:ClearAllPoints()
    f:SetPoint('CENTER', btn, 'CENTER', 0, 0)
    local mins = tonumber(t.seconds) and math.max(1, math.floor(tonumber(t.seconds) / 60 + 0.5)) or nil
    local text = why == 'trip' and ('Fly here' .. (mins and (' · ' .. mins .. ' min') or '')) or ('Closest to ' .. tostring(t.near))
    W.label:SetText(text)
    f:Show()
    if W.pulse and W.pulse.Play then W.pulse:Play() end
    shown = {slot = t.slot, name = t.name, text = text, why = why}
    game.say('Fly to ' .. tostring(t.name) .. ' (glowing on the flight map)' .. (why == 'near' and ('; closest to ' .. tostring(t.near)) or '') .. '.')
    return shown
end

FL:listen('TAXIMAP_OPENED', function() FL:after(FL.WAIT, FL.show, 'glow') end)
FL:listen('TAXIMAP_CLOSED', function() FL.hide() end)
FL.def.off = function() FL.hide() end
FL:answer('debug', function() return shown or {} end)
