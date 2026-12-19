-- Flight: at a flight master, the node to fly to glows on the flight map (RULES.md ROUTE-23; 11-25: "and yes to the
-- Flight master because brittany never ever knows where to fly to"; H). The node his trip's flight goes to (Shortest
-- Path's journey, Game/Route.lua R.flightNode), else the one nearest the stop the arrow leads to when that is far: a glow
-- on its button, "Fly here · 3 min" or "Closest to Marda Weller" under it, and one chat line. It answers the game's own
-- flight map events; the flight map's frames are never hooked. In the gamepad style the auto flight (ROUTE-17) stays off
-- (OTHER-14f): this is what tells her where to fly.
local _, NS = ...
local G = NS.Game
local FL = {}
NS.FlightGlow = FL

FL.WAIT = 0.4               -- seconds after the map opens: its buttons are laid out (ours)
FL.FAR = 600                -- yd: a stop this far is worth a flight (ours)
FL.TEAL = {0.09, 0.78, 0.68}
local ICONS = 'Interface\\AddOns\\ArthasForever2\\UI\\Icons\\'
local W = {}
FL.widgets = W

local function nodesOf()
    local taxiMap = G.call('GetTaxiMapID')
    local nodes = taxiMap and G.call('C_TaxiMap.GetAllTaxiNodes', taxiMap) or {}
    return taxiMap, type(nodes) == 'table' and nodes or {}
end
local function posOf(node)
    local pos = node.position
    local x, y = pos and pos.x, pos and pos.y
    if pos and not x and pos.GetXY then x, y = pos:GetXY() end
    return x, y
end

-- The node to fly to: {slot, name, seconds?, near?} and why ('trip', 'near'), or nil.
function FL.target()
    local R = NS.Route
    local node = R and R.flightNode and R.flightNode()
    if node then return node, 'trip' end
    local A = NS.Arrow
    local shown = A and A.shown or {}
    local row = shown.row
    local dest = (row and row.place) or shown.point
    if not (dest and A.locate) then return nil end
    dest = A.locate(dest)
    local here = NS.Pos and NS.Pos.read() or {}
    local far = NS.Pos.distance(here, dest)
    if far and far < FL.FAR then return nil end
    local taxiMap, nodes = nodesOf()
    local best, bd
    for _, n in ipairs(nodes) do
        local x, y = posOf(n)
        if n.slotIndex and x and G.call('TaxiNodeGetType', n.slotIndex) == 'REACHABLE' then
            local d = NS.Pos.distance(dest, A.locate({map = taxiMap, x = x, y = y}))
            if d and (not bd or d < bd) then best, bd = n, d end
        end
    end
    if not best or (far and bd and bd >= far) then return nil end                -- flying would not bring it closer
    return {slot = best.slotIndex, name = tostring(G.call('TaxiNodeName', best.slotIndex) or best.name or ''),
        near = tostring((row and (row.placeName or row.title)) or shown.top or 'your next stop')}, 'near'
end

local function build(parent)
    if W.frame then
        if W.frame.GetParent and W.frame:GetParent() ~= parent and W.frame.SetParent then W.frame:SetParent(parent) end
        return W.frame
    end
    local f = CreateFrame('Frame', nil, parent)
    f:SetSize(44, 44)
    if f.SetFrameStrata then f:SetFrameStrata('DIALOG') end
    if f.EnableMouse then f:EnableMouse(false) end
    W.glow = f:CreateTexture(nil, 'BACKGROUND')
    W.glow:SetTexture(ICONS .. 'glow')
    W.glow:SetSize(64, 64)
    W.glow:SetPoint('CENTER')
    W.glow:SetVertexColor(FL.TEAL[1], FL.TEAL[2], FL.TEAL[3], 0.9)
    W.label = f:CreateFontString(nil, 'OVERLAY')
    W.label:SetFont(STANDARD_TEXT_FONT or 'Fonts\\FRIZQT__.TTF', 12, 'OUTLINE')
    W.label:SetTextColor(0.62, 0.94, 0.89, 1)
    W.label:SetPoint('TOP', f, 'BOTTOM', 0, -2)
    local ag = W.glow.CreateAnimationGroup and W.glow:CreateAnimationGroup() or nil
    if ag and ag.CreateAnimation then
        local a = ag:CreateAnimation('Alpha')
        if a then
            if a.SetFromAlpha then a:SetFromAlpha(0.45) end
            if a.SetToAlpha then a:SetToAlpha(1) end
            if a.SetDuration then a:SetDuration(0.7) end
        end
        if ag.SetLooping then ag:SetLooping('BOUNCE') end
        W.pulse = ag
    end
    W.frame = f
    return f
end

function FL.on()
    local s = NS.store and NS.store:get('settings', 'account')
    return not (type(s) == 'table' and s.noFlightGlow)
end

function FL.show()
    FL.shown = nil
    if not FL.on() then return FL.hide() end
    local t, why = FL.target()
    local btn = t and rawget(_G, 'TaxiButton' .. tostring(t.slot))
    if not btn then return FL.hide() end
    local f = build(rawget(_G, 'TaxiFrame') or (btn.GetParent and btn:GetParent()) or UIParent)
    f:ClearAllPoints()
    f:SetPoint('CENTER', btn, 'CENTER', 0, 0)
    local mins = tonumber(t.seconds) and math.max(1, math.floor(tonumber(t.seconds) / 60 + 0.5)) or nil
    local text = why == 'trip' and ('Fly here' .. (mins and (' · ' .. mins .. ' min') or '')) or ('Closest to ' .. tostring(t.near))
    W.label:SetText(text)
    f:Show()
    if W.pulse and W.pulse.Play then W.pulse:Play() end
    FL.shown = {slot = t.slot, name = t.name, text = text, why = why}
    G.say('Fly to ' .. tostring(t.name) .. ' (glowing on the flight map)' .. (why == 'near' and ('; closest to ' .. tostring(t.near)) or '') .. '.')
    return FL.shown
end
function FL.hide()
    if W.frame then W.frame:Hide() end
    if W.pulse and W.pulse.Stop then W.pulse:Stop() end
end

G.on('TAXIMAP_OPENED', function()
    if C_Timer and C_Timer.After then C_Timer.After(FL.WAIT, function() pcall(FL.show) end) else pcall(FL.show) end
end)
G.on('TAXIMAP_CLOSED', function() pcall(FL.hide) end)
