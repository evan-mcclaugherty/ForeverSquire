-- ForeverSquire UI: the follower's buttons (QUEST-40e..h). Shows what Party's `Party.friendButton` says while her copy
-- follows in Level a friend: one big secure button ('Friend') and, when she knows a heal, a grid of heal tiles under it
-- ('Friend heal 1'.., a party member each, QUEST-40u), all armed by Party with their macros; this window only places and
-- dresses them. The big button's
-- words say what a left click does right now (hit the leader's target, fly, or follow him) and what its right and
-- middle clicks do; its middle click is let through to the game (her Interact with Target, QUEST-40f). Each tile shows
-- its member's health when the game tells it. The big button's face warms while the leader fights. It holds secure
-- buttons, so it shows, hides, resizes and moves only out of a fight (Q-SEC-13); its words and colours change in one
-- (regions only). The strip on top drags it.
local _, FS = ...
local B = FS.module('Friend button', {
    job = "The follower's buttons in Level a friend: hit the leader's target, else follow; loot; heals on their own button.",
    saved = {version = 1, limit = 2000},
})
local ui = FS.game.ui
B.W, B.H, B.GRIP, B.GAP = 240, 64, 14, 4
B.TILE_H, B.BAR_H = 34, 5       -- QUEST-40u: a heal tile, its health strip (ours)
B.WEAK_SOUL = 'Weakened Soul'   -- QUEST-40t: the shield's debuff, by the name Forever's own talent text gives it
-- QUEST-40u: a class's colour when the game's own table (Game.classColor) has none
B.CLASS = {WARRIOR = {0.78, 0.61, 0.43}, PALADIN = {0.96, 0.55, 0.73}, HUNTER = {0.67, 0.83, 0.45},
           ROGUE = {1, 0.96, 0.41}, PRIEST = {1, 1, 1}, SHAMAN = {0, 0.44, 0.87}, MAGE = {0.25, 0.78, 0.92},
           WARLOCK = {0.53, 0.53, 0.93}, DRUID = {1, 0.49, 0.04}}
B.TICK = 0.15          -- seconds between reads of the leader's target, fight, health and her loot (ours)
local CALM, FIGHT, GRIP = {0.10, 0.16, 0.24}, {0.45, 0.16, 0.08}, {0.06, 0.07, 0.09}
local W = {}
local view, ticker
local tried = {}       -- QUEST-40k: corpses her left click went to (when her game cannot say whether loot is left)
local function over(fr) return fr ~= nil and type(fr.IsMouseOver) == 'function' and fr:IsMouseOver() == true end

local function remember()
    local point, _, rel, x, y = W.frame:GetPoint()
    local s = B:saved()
    if point and s then s.point = {point, rel or point, x or 0, y or 0} end
end
local function place()
    local pt = (B:saved() or {}).point
    W.frame:ClearAllPoints()
    if type(pt) == 'table' then
        W.frame:SetPoint(pt[1], ui.root(), pt[2], pt[3], pt[4])
    else
        W.frame:SetPoint('CENTER', ui.root(), 'CENTER', 0, -170)
    end
end

local function build()
    if W.frame then return end
    -- 12-04 (her debug: the wheel clicks reached nothing): the window itself takes no clicks, so a middle click let
    -- through a button reaches the game below it; only the strip on top drags it.
    local f = ui.frame('ForeverSquireFriend')
    f:SetSize(B.W, B.GRIP + B.H + 3)
    f:SetFrameStrata('MEDIUM')
    f:SetMovable(true)
    f:EnableMouse(false)
    f:SetClampedToScreen(true)
    local bg = ui.texture(f)
    bg:SetAllPoints()
    bg:SetColorTexture(GRIP[1], GRIP[2], GRIP[3], 0.9)
    local g = ui.frame(nil, f)
    g:SetSize(B.W, B.GRIP)
    g:SetPoint('TOP', f, 'TOP', 0, 0)
    g:EnableMouse(true)
    g:RegisterForDrag('LeftButton')
    g:SetScript('OnDragStart', function()
        if not FS.game.inCombat() then W.dragging = true; f:StartMoving() end
    end)
    g:SetScript('OnDragStop', function()
        if W.dragging and not FS.game.inCombat() then
            W.dragging = false
            f:StopMovingOrSizing()
            remember()
        end
    end)
    W.grip = ui.text(g, 'grey', B.W - 10, 1)
    W.grip:SetPoint('TOPLEFT', g, 'TOPLEFT', 6, -1)
    local b = ui.secure('Friend')
    b:SetParent(f)
    b:SetSize(B.W - 6, B.H - 3)
    b:ClearAllPoints()
    b:SetPoint('TOP', f, 'TOP', 0, -B.GRIP)
    W.face = ui.texture(b)
    W.face:SetAllPoints()
    W.face:SetColorTexture(CALM[1], CALM[2], CALM[3], 1)
    W.main = ui.text(b, 'title', B.W - 20, 1)
    W.main:SetPoint('TOP', b, 'TOP', 0, -8)
    W.sub = ui.text(b, 'small', B.W - 20, 2)
    W.sub:SetPoint('TOP', W.main, 'BOTTOM', 0, -4)
    b:Show()
    -- QUEST-40k: her left click is her own again the moment her cursor leaves the button
    b:SetScript('OnLeave', function() if W.leftPass and not FS.game.inCombat() then B.leftOff() end end)
    f:Hide()
    W.button, W.frame, W.gripFrame, W.tiles = b, f, g, {}
    place()
end
-- QUEST-40u (12-05: "lets just make a grid for the party members, including lennas, colored by CLASS, with their NAME
-- IN CAPS in contrast, easily readable against the class colored buttons"): a tile, made out of a fight the first time
-- one is wanted: the class's colour all over, the first name in capitals in black or white (whichever stands out on that
-- colour), the shield's seconds at its right, and a strip along its foot: the health the game tells (white on black).
local function tile(i)
    if W.tiles[i] then return W.tiles[i] end
    local t = ui.secure('Friend heal ' .. i)
    t:SetParent(W.frame)
    t:SetSize(B.W - 6, B.TILE_H)
    t:ClearAllPoints()
    t:SetPoint('TOP', i == 1 and W.button or W.tiles[i - 1].frame, 'BOTTOM', 0, -B.GAP)
    local face = ui.texture(t)
    face:SetAllPoints()
    local track = ui.texture(t, 'BORDER')
    track:SetPoint('BOTTOMLEFT', t, 'BOTTOMLEFT', 0, 0)
    track:SetPoint('BOTTOMRIGHT', t, 'BOTTOMRIGHT', 0, 0)
    track:SetHeight(B.BAR_H)
    track:SetColorTexture(0, 0, 0, 0.85)
    local bar = ui.texture(t, 'ARTWORK')
    bar:SetPoint('BOTTOMLEFT', t, 'BOTTOMLEFT', 0, 0)
    bar:SetHeight(B.BAR_H)
    bar:SetColorTexture(1, 1, 1, 1)
    local name = ui.text(t, 'title', B.W - 84, 1)
    name:SetPoint('LEFT', t, 'LEFT', 8, 2)
    local note = ui.text(t, 'small', 64, 1)
    note:SetJustifyH('RIGHT')
    note:SetPoint('RIGHT', t, 'RIGHT', -6, 2)
    t:Hide()
    W.tiles[i] = {frame = t, face = face, track = track, bar = bar, name = name, note = note}
    return W.tiles[i]
end
-- QUEST-40u: the seconds left before a unit can be shielded again: her own last shield on that name (15 s), else a
-- Weakened Soul the game shows on it; nothing when neither (or the fight keeps it secret, OTHER-14n).
local function shieldLeft(unit, first, mine)
    if mine and mine.name and first and mine.name:lower():match('^%S+') == first:lower() then return mine.left end
    local left = FS.game.debuffLeft(unit, B.WEAK_SOUL)
    return type(left) == 'number' and left > 0 and left or nil
end
local function setText(fs, words) if fs:GetText() ~= words then fs:SetText(words) end end
-- QUEST-40u: each tile as things are now (a fight too: regions only); its colours set again only when its class
-- changes. What each says, for Send debug: {name, note, class, share, dark}.
function B.dressTiles()
    local out, mine = {}, view.shield and FS.ask('Party', 'shieldOn') or nil
    for i, unit in ipairs(view.tiles or {}) do
        local t = W.tiles[i]
        if t then
            local full = FS.game.unitName(unit)
            local first = full and full:match('^(%S+)') or (unit == view.unit and view.leader) or nil
            local cls = FS.game.unitClass(unit)
            if t.cls ~= (cls or '') then
                t.cls = cls or ''
                local c = FS.game.classColor(cls) or B.CLASS[cls or ''] or {0.5, 0.5, 0.5}
                t.dark = (0.299 * c[1] + 0.587 * c[2] + 0.114 * c[3]) > 0.5        -- black words on a light colour
                t.face:SetColorTexture(c[1], c[2], c[3], 1)
                local ink = t.dark and 0.05 or 1
                t.name:SetTextColor(ink, ink, ink)
                t.note:SetTextColor(ink, ink, ink)
            end
            setText(t.name, first and first:upper() or '?')
            local left = view.shield and shieldLeft(unit, first, mine) or nil
            setText(t.note, left and string.format('SHIELD %d', math.ceil(left)) or '')
            local share = FS.game.unitHealthShare(unit)
            if share then
                t.bar:SetWidth(math.max(1, math.min(1, share) * (B.W - 6)))
                t.bar:Show()
                t.track:Show()
            else
                t.bar:Hide()
                t.track:Hide()
            end
            out[i] = {name = t.name:GetText(), note = t.note:GetText(), class = cls,
                      share = share and math.floor(share * 100 + 0.5) or nil, dark = t.dark}
        end
    end
    return out
end

-- QUEST-40k (12-05: "basically i just want to left click after a fight is that possible to loot?"; "what if its not
-- her turn to loot?"): out of a fight, with no live foe on his target, while the game's own pick in front of her is a
-- corpse holding loot for her (its word; when her game cannot say, one try a corpse) and her cursor is over the big
-- button, its left click goes through to the game as Interact with Target: she walks to it and loots. Else the left
-- click is the button's own (Smite, follow). Changed only out of a fight; put back as a fight begins (Q-SEC-14).
-- QUEST-40o (12-05: "lennas loot button isn't working for mobs, adn can it work for quest pick up items as well?"; her
-- debug: her game's soft pick set to controller only and switched off in each fight, so it never held a corpse): her own
-- target first, the mob she hit; then the game's soft pick: a corpse, or an object one of her open quests still needs
-- (its name), picked up while her target is none or a corpse (whether the game's Interact then takes the object or the
-- corpse is not known yet: Send debug's loot clicks say what each did).
local questNames            -- what her open quests still need, by name: their objectives and the objects that give them
B:listen('Quests.logChanged', function() questNames = nil end)
function B.questObject(name)
    if type(name) ~= 'string' or name == '' then return false end
    if not questNames then
        questNames = {}
        for _, q in ipairs(FS.ask('Quests', 'log') or {}) do
            local open = false
            for _, o in ipairs(q.objs or {}) do
                if not o.done then
                    open = true
                    if o.name then questNames[o.name] = true end
                end
            end
            if open and q.id then
                for _, o in ipairs(FS.ask('Quest data', 'objectives', q.id) or {}) do
                    if o.kind == 'object' and o.name then questNames[o.name] = true end
                    if o.kind == 'item' and o.objects then
                        for _, sp in ipairs(o.spots or {}) do if sp.name then questNames[sp.name] = true end end
                    end
                end
            end
        end
    end
    return questNames[name] == true
end
-- QUEST-40y (12-07: "lenna has characters that skin too can we work that in"): a character of hers with Skinning
-- skins with the same left click: once a corpse holds nothing more for her to loot and the game's tooltip says it is
-- Skinnable (her target first, then the game's pick in front of her), the left click goes through to Interact, which
-- skins it. A corpse is tried at most B.SKIN_TRIES times, B.SKIN_AGAIN seconds apart (his loot still on it, her skill
-- too low, a cast cut short), then left.
-- QUEST-40y1 (12-07 "skinning never pops up"): the game's "Skinnable" comes before the loot read (its corpse holds
-- nothing more to loot; her game's loot read may still say loot while his share lies on it); each corpse's read is kept
-- half a second, and the last ones read, with what each said, go to Send debug.
B.SKIN_TRIES, B.SKIN_AGAIN, B.SKIN_READ = 3, 4, 0.5
local skinTried = {}       -- corpse guid: {n, at}
local skinRead = {}        -- corpse guid: {yes, how, at}
function B.skins() return (FS.ask('Characters', 'skill', 'Skinning') or 0) > 0 end
local function noteSkin(p, unit, yes, how)
    local key = tostring(p.guid) .. tostring(yes) .. tostring(p.loot) .. tostring(how)
    if key == W.skinKey then return end
    W.skinKey = key
    W.skinSeen = W.skinSeen or {}
    local l = W.skinSeen
    l[#l + 1] = string.format('%.1f %s (%s, loot %s): %s · %s', FS.game.now() or 0, tostring(p.name), unit,
        tostring(p.loot), yes == true and 'Skinnable' or (yes == false and 'not skinnable' or 'cannot say'),
        tostring(how or ''))
    while #l > 10 do table.remove(l, 1) end
end
local function skinPick(p, unit)
    if not (p and p.guid and p.dead and not p.object) or not B.skins() then return nil end
    local k = skinTried[p.guid]
    if k and (k.n >= B.SKIN_TRIES or FS.game.time() - k.at < B.SKIN_AGAIN) then return nil end
    local now = FS.game.now() or 0
    local r = skinRead[p.guid]
    if not (r and now - r.at < B.SKIN_READ) then
        local yes, how = FS.game.unitSkinnable(unit)
        r = {yes = yes, how = how, at = now}
        skinRead[p.guid] = r
        noteSkin(p, unit, yes, how)
    end
    if r.yes ~= true then return nil end
    p.how, p.skin = 'skin', true
    return p
end
local function lootNow()
    if W.leftRefused or not (view and view.loot) or FS.game.inCombat() or not over(W.button) then return nil end
    if FS.game.unitFoe(view.unit) then return nil end
    local t = FS.game.lootPick('target')
    local sk = skinPick(t, 'target')                                                         -- QUEST-40y1
    if sk then return sk end
    if t and t.dead and t.guid and not t.object and (t.loot == true or (t.loot == nil and not tried[t.guid])) then
        t.how = 'target'
        return t
    end
    local s = FS.game.softLoot()
    if not (s and s.guid) then return nil end
    if s.object then
        if (t and not t.dead) or tried[s.guid] or not B.questObject(s.name) then return nil end
        s.how, s.pickup = 'object', true
        return s
    end
    if not (t and t.guid == s.guid) then                                                     -- QUEST-40y1
        sk = skinPick(s, 'softinteract')
        if sk then return sk end
    end
    if not s.dead or s.loot == false or (s.loot == nil and tried[s.guid]) then return nil end
    s.how = 'soft'
    return s
end
-- QUEST-40o: what her game's soft pick held, each change out of a fight (the last 12), for Send debug
local function noteSoft()
    local s = FS.game.softLoot()
    local key = s and (tostring(s.guid) .. tostring(s.dead) .. tostring(s.loot)) or 'none'
    if key == W.softKey then return end
    W.softKey = key
    W.softSeen = W.softSeen or {}
    local l = W.softSeen
    l[#l + 1] = string.format('%.1f %s', FS.game.now() or 0, s and (tostring(s.name) .. (s.object and ' (object)' or '')
        .. (s.dead and ' (dead)' or '') .. (s.loot == true and ' loot for her' or (s.loot == false and ' nothing for her' or '')))
        or 'none')
    while #l > 12 do table.remove(l, 1) end
end
local function setLeft(s)
    local on = s ~= nil
    W.leftOn = on and s or nil
    if (W.leftPass or false) == on then return end
    if FS.game.inCombat() then return end
    if on then FS.game.passThrough(W.button, 'LeftButton', 'MiddleButton') else FS.game.passThrough(W.button, 'MiddleButton') end
    FS.game.leftLoot(on)
    W.leftPass = on
    W.leftBinding = FS.game.bindingOf('BUTTON1')
    -- her game would not put Interact on her left click: the left click stays the button's own this session
    if on and W.leftBinding ~= 'INTERACTTARGET' then
        W.leftRefused = W.leftBinding or '(none)'
        FS.game.passThrough(W.button, 'MiddleButton')
        FS.game.leftLoot(false)
        W.leftPass, W.leftOn = false, nil
        if FS.recorder then FS.recorder.note('action', 'left loot refused', W.leftRefused) end
    end
end
B.lootNow = lootNow
function B.leftOff() setLeft(nil) end

-- The words and the faces, as things are now (a fight too: regions only).
function B.dress()
    if not (view and W.frame) then return end
    if not FS.game.inCombat() then noteSoft(); setLeft(lootNow()) end
    local foe = FS.game.unitFoe(view.unit)
    local main
    if W.leftOn then
        main = (W.leftOn.pickup and 'Pick up ' or W.leftOn.skin and 'Skin ' or 'Loot ')                     -- QUEST-40o, 40y
            .. tostring(W.leftOn.name or 'it')
    elseif foe then
        local spells = {}                                                                       -- QUEST-40m
        for _, k in ipairs({'open', 'burst', 'hit', 'strike'}) do                               -- QUEST-40w: the strike
            if view[k] then spells[#spells + 1] = (k == 'hit' and view.wand) and 'wand' or view[k] end   -- QUEST-40s
        end
        main = (view.hit and table.concat(spells, ', ') or 'Attack') .. ': ' .. foe
    elseif view.fly then
        main = 'Fly to ' .. view.fly
    else
        main = (view.following and 'Following ' or 'Follow ') .. view.leader
    end
    W.main:SetText(main)
    -- QUEST-40w: while his foe is there, a melee hitter's wheel (the game's Interact) runs her to it and hits it
    local runIn = foe and view.loot and (view.melee or not view.hit)
    local right = (view.fly and view.master) and ('Right: ' .. view.master .. ' · Wheel: talk')
        or ('Right: follow' .. (runIn and ' · Wheel: run to it and hit' or (view.loot and ' · Wheel: loot' or '')))
    W.sub:SetText((W.leftOn and (W.leftOn.pickup and 'Left: pick up, again to follow'
            or W.leftOn.skin and 'Left: skin, again to follow' or 'Left: loot, again to follow') or               -- QUEST-40y
        ('Left: ' .. (view.melee and (view.hit and 'seal, judge and hit' or 'seal and hit')                -- QUEST-40w
            or view.wand and ((view.open and (view.open .. ' and ') or '') .. 'wand on') or view.hit or 'attack')
            .. ' ' .. view.leader .. "'s target, else follow")) .. '\n' .. right)
    local c = FS.game.unitFighting(view.unit) and FIGHT or CALM
    W.face:SetColorTexture(c[1], c[2], c[3], 1)
    if view.tiles then
        W.tileWords = B.dressTiles()                                                            -- QUEST-40u
        if FS.game.inCombat() then W.fightHeal = {at = FS.game.time(), tiles = W.tileWords} end  -- Send debug
    end
end
function B.draw(v)
    view = v
    if not W.frame then return end
    if not v then
        if ticker then ticker.stop(); ticker = nil end
        FS.game.leftLoot(false)
        W.leftPass, W.leftOn = nil, nil
        FS.game.passThrough(W.button)
        for _, t in ipairs(W.tiles) do FS.game.passThrough(t.frame) end
        W.passes = nil
        W.frame:Hide()
        return
    end
    -- QUEST-40l: her build on the strip; his newer one named, so a test on an old copy is seen at once
    W.grip:SetText(v.behind and (v.leader .. ' has ' .. v.behind .. ': update the app, /reload')
        or ('Level a friend ' .. tostring(v.mine or '') .. ' · drag here'))
    local n = v.tiles and #v.tiles or 0                                                          -- QUEST-40u
    for i = 1, math.max(n, #W.tiles) do
        if i <= n then tile(i).frame:Show() else W.tiles[i].frame:Hide() end
    end
    W.frame:SetHeight(B.GRIP + B.H + 3 + n * (B.GAP + B.TILE_H))
    -- QUEST-40f: the middle click over any button goes through to the game (her Interact)
    if v.loot then
        W.passes = FS.game.passThrough(W.button, 'MiddleButton')
        for _, t in ipairs(W.tiles) do FS.game.passThrough(t.frame, 'MiddleButton') end
    else
        FS.game.passThrough(W.button)
        for _, t in ipairs(W.tiles) do FS.game.passThrough(t.frame) end
        W.passes = nil
    end
    B.dress()
    W.frame:Show()
    if not ticker then ticker = B:every(B.TICK, B.dress, 'words') end
end

B:listen('Core.ready', function() ui.whenCalm(B, function() build(); B.draw(view) end) end)
-- QUEST-40o: her soft-target settings as they change, and who changed them when it was code calling SetCVar (the last 12)
local SOFT = {softtargetinteract = true, softtargetinteractarc = true, softtargetinteractrange = true}
local function noteCVar(line)
    W.cvarLog = W.cvarLog or {}
    W.cvarLog[#W.cvarLog + 1] = string.format('%.1f %s%s', FS.game.now() or 0, line, FS.game.inCombat() and ' (fight)' or '')
    while #W.cvarLog > 12 do table.remove(W.cvarLog, 1) end
end
B:listen('Core.ready', function()
    FS.game.watchCVars({'SoftTargetInteract', 'SoftTargetInteractArc', 'SoftTargetInteractRange'}, function(name, value, from)
        noteCVar('set ' .. name .. ' ' .. value .. ' by ' .. from)
    end)
end)
B:listen('CVAR_UPDATE', function(name, value)
    if SOFT[tostring(name or ''):lower()] then noteCVar('now ' .. tostring(name) .. ' ' .. tostring(value)) end
end)
B:listen('Party.friendButton', function(v)
    view = v
    ui.whenCalm(B, function() build(); B.draw(view) end)
end)
-- QUEST-40k: her left click is the button's own again before a fight's lock (Q-SEC-14; the game's hook runs while
-- changes are still allowed).
FS.game.beforeLock(function()
    if W.leftPass and W.button then
        FS.game.passThrough(W.button, 'MiddleButton')
        FS.game.leftLoot(false)
        W.leftPass, W.leftOn = false, nil
    end
end)
-- Q-SEC-14: a drag ends before the fight's lock.
B:listen('PLAYER_REGEN_DISABLED', function()
    if W.dragging and W.frame then
        W.dragging = false
        W.frame:StopMovingOrSizing()
        remember()
    end
end)
-- QUEST-40f: each middle click while she follows, with her target then, kept for Send debug (the click itself is the
-- game's; nothing of ours runs in it).
B:listen('GLOBAL_MOUSE_DOWN', function(mouse)
    if not (view and W.frame) then return end
    local left = mouse == 'LeftButton' and W.leftPass and W.leftOn
    if mouse ~= 'MiddleButton' and not left then return end
    local onTile = false
    for _, t in ipairs(W.tiles) do if t.frame:IsShown() and over(t.frame) then onTile = true end end
    local where = (over(W.button) or onTile) and 'over the buttons' or 'elsewhere'
    if left and W.leftOn.skin then                                                   -- QUEST-40y: its tries
        local k = skinTried[W.leftOn.guid] or {n = 0}
        k.n, k.at = k.n + 1, FS.game.time()
        skinTried[W.leftOn.guid] = k
    elseif left then tried[W.leftOn.guid] = FS.game.time() end                       -- QUEST-40k: one try a corpse
    W.lastLoot = {target = FS.game.targetWords(), where = where, at = FS.game.time(), mouse = mouse,
                  soft = left and W.leftOn.name or nil, how = left and W.leftOn.how or nil}         -- QUEST-40o: which pick
    if FS.recorder then FS.recorder.note('action', 'loot click', mouse, W.lastLoot.soft or W.lastLoot.target, where) end
end)
B:answer('shown', function() return W.frame ~= nil and W.frame:IsShown() == true end)
B:answer('lines', function()
    if not (W.frame and W.frame:IsShown()) then return nil end
    return {W.main:GetText(), W.sub:GetText()}
end)
B:answer('tiles', function() return W.frame and W.frame:IsShown() and W.tileWords or nil end)   -- QUEST-40u
-- QUEST-40f: what Send debug shows: whether her middle click reaches the game's Interact, and her settings for it.
B:answer('debug', function()
    return {shown = W.frame ~= nil and W.frame:IsShown() == true, interactKey = FS.game.hasInteractKey(),
            passThrough = W.passes, lootClick = FS.game.lootClickOn(), clickToMove = FS.game.cvarText('autoInteract'),
            autoLoot = FS.game.cvarText('autoLootDefault'), softInteract = FS.game.cvarText('SoftTargetInteract'),
            lastLoot = W.lastLoot, view = view,
            -- QUEST-40k: whether her game tells the corpse in front of her and its loot, and takes her left click
            grip = W.grip and W.grip:GetText() or nil, lootRule = FS.game.lootRule(),          -- QUEST-40l
            leftLoot = {on = W.leftPass == true, binding = W.leftBinding, refused = W.leftRefused, soft = FS.game.softLoot(),
                        canLootUnit = FS.game.canLootKnown(), target = FS.game.lootPick('target'),     -- QUEST-40o
                        arc = FS.game.cvarText('SoftTargetInteractArc'), range = FS.game.cvarText('SoftTargetInteractRange')},
            softSeen = W.softSeen, cvarLog = W.cvarLog, controllers = FS.game.controllers(),             -- QUEST-40o
            skin = {skill = FS.ask('Characters', 'skill', 'Skinning'), seen = W.skinSeen},               -- QUEST-40y1
            tiles = W.tileWords, fightHeal = W.fightHeal}   -- QUEST-40u: the grid now and in her last fight (what it read)
end)
