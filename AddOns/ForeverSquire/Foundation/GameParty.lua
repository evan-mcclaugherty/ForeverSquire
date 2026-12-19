-- ForeverSquire foundation: the game adapter, the party, dungeons and the calendar (squire/spec/party.md).
-- Like Game.lua, this file touches WoW: the group's roster and names, the party's addon messages, where a party member
-- stands, sharing a quest, the instance he is in and the game's calendar. Ported from ArthasForever2's Game/Partner.lua,
-- Game/Together.lua, Game/DungeonRun.lua and the calendar part of Game/Readers.lua, with their rule and quirk ids.
local ADDON, FS = ...
local Game = FS.game
local call = Game.call
local num, str = Game.num, Game.str

local function note(what, detail)
    if FS.recorder then FS.recorder.note('action', what .. (detail ~= nil and (' ' .. tostring(detail)) or '')) end
end

----------------------------------------------------------------------------------------------------------- names
-- A unit's name as Game.name reads his own (QUEST-13h): the first, and the second part when it is a surname, not a realm.
function Game.unitName(unit)
    local first, last = call('UnitName', unit)
    first = str(first)
    if not first then return nil end
    if type(last) == 'string' and last ~= '' and last ~= call('GetRealmName') then return first .. ' ' .. last end
    return first
end

----------------------------------------------------------------------------------------------------------- the group
-- 'raid', 'party' or nothing.
function Game.groupKind()
    if call('IsInRaid') then return 'raid' end
    if call('IsInGroup') then return 'party' end
    return nil
end
-- QUEST-13a, Q-OTHER-05: the channel a party's addon messages go on.
function Game.groupChannel()
    local k = Game.groupKind()
    return k == 'raid' and 'RAID' or (k == 'party' and 'PARTY') or nil
end
function Game.isLeader() return call('UnitIsGroupLeader', 'player') and true or false end

-- The others in his party (or raid): {{unit, name, level, class, classId, leader, online}}, and the group's kind.
-- OTHER-11ai (12-08, Party mode in Stonetalon: ~18 reads on each 25 yd step, seven game calls a member each): read once a
-- frame and again after anything is said (a roster or level event among it); its askers only read it
local rosterAt, rosterSerial, rosterOut, rosterKind
function Game.roster()
    local t, serial = GetTime(), FS.bus and FS.bus.serial
    if rosterOut and rosterAt == t and rosterSerial == serial then return rosterOut, rosterKind end
    local out, kind = Game.readRoster()
    rosterAt, rosterSerial, rosterOut, rosterKind = t, serial, out, kind
    return out, kind
end
function Game.readRoster()
    local kind = Game.groupKind()
    local out = {}
    if not kind then return out, nil end
    for i = 1, kind == 'raid' and 40 or 4 do
        local unit = kind .. i
        if call('UnitExists', unit) and not call('UnitIsUnit', unit, 'player') then
            local name = Game.unitName(unit)
            if name then
                local _, cls, classId = call('UnitClass', unit)
                out[#out + 1] = {unit = unit, name = name, level = num(call('UnitLevel', unit)), class = str(cls),
                                 classId = num(classId), leader = call('UnitIsGroupLeader', unit) and true or false,
                                 online = call('UnitIsConnected', unit) ~= false}
            end
        end
    end
    return out, kind
end

------------------------------------------------------------------------------------------------- addon messages
-- Q-OTHER-05: a prefix is registered at PLAYER_LOGIN; a copy hears only while it is online.
function Game.addonPrefix(prefix)
    local ok = call('C_ChatInfo.RegisterAddonMessagePrefix', prefix)
    note('addon prefix', prefix)
    return ok
end
-- One message (the game takes 255 letters, prefix apart). Returns true when the game took it, else false and why:
-- 'throttle' when the game held it back for sending too fast (its own answer, Enum.SendAddonMessageResult, by name),
-- 'refused' for any other no. An older client answers nothing or true for a message taken.
function Game.sendAddon(prefix, text, channel)
    local r = call('C_ChatInfo.SendAddonMessage', prefix, text, channel)
    local E = rawget(_G, 'Enum') and Enum.SendAddonMessageResult
    if r == nil or r == true then return true end
    if r == false then return false, 'refused' end
    if type(r) == 'number' then
        if type(E) == 'table' then
            if r == E.Success then return true end
            if r == E.AddonMessageThrottle or r == E.ChannelThrottle then return false, 'throttle' end
            return false, 'refused'
        end
        return r == 0, r ~= 0 and 'refused' or nil
    end
    return true
end

---------------------------------------------------------------------------------------------- where they stand
-- Q-MAP-12, Q-MAP-01: where a party member stands: the game's map position for the unit on its map, else its world
-- position (UnitPosition: north, west, height, instance, Q-MAP-05); nothing inside an instance or out of reach.
-- {map, x, y (percent), continent, wx, wy (yards)}.
function Game.unitPlace(unit)
    local inside, kind = call('IsInInstance')
    if inside and kind and kind ~= 'none' then return nil end
    local map = num(call('C_Map.GetBestMapForUnit', unit))
    if map then
        local v = call('C_Map.GetPlayerMapPosition', map, unit)
        if v then
            local x, y = v.x, v.y
            if (not x) and v.GetXY then x, y = v:GetXY() end
            x, y = num(x), num(y)
            if x and y and (x > 0 or y > 0) then
                local c, wx, wy = Game.toWorld(map, x * 100, y * 100)
                return {map = map, x = x * 100, y = y * 100, continent = c, wx = wx, wy = wy}
            end
        end
    end
    local n, w, _, inst = call('UnitPosition', unit)
    n, w = num(n), num(w)
    if n and w then return {continent = num(inst), wx = n, wy = w} end
    return nil
end

------------------------------------------------------------------------------------------- the party on the maps
-- OTHER-02e (12-03, ForeverTogether taken out of the game: "i like the party icons on the maps can we fit that in
-- somewhere else?"): ForeverTogether 0.3.4's portraits, a round face in a ring of the member's class colour, put on the
-- minimap (riding its rim when beyond it) and the world map by the map library another addon carries (HereBeDragons: RareScanner, TomTom, GatherMate2).
local PIN_MASK = 'Interface\\CharacterFrame\\TempPortraitAlphaMask'
local CLASS_ICONS = 'Interface\\GLUES\\CHARACTERCREATE\\UI-CHARACTERCREATE-CLASSES'
local PIN_REF = {}                 -- ours, with the map library
function Game.mapPins()
    local LS = rawget(_G, 'LibStub')
    if LS == nil then return nil end
    local ok, P = pcall(LS, 'HereBeDragons-Pins-2.0', true)
    return ok and type(P) == 'table' and P or nil
end
local function roundOff(frame, tex)
    if frame.CreateMaskTexture and tex.AddMaskTexture then
        local m = frame:CreateMaskTexture()
        m:SetTexture(PIN_MASK, 'CLAMPTOBLACKADDITIVE', 'CLAMPTOBLACKADDITIVE')
        m:SetAllPoints(tex)
        tex:AddMaskTexture(m)
    elseif tex.SetMask then
        tex:SetMask(PIN_MASK)
    end
end
-- A portrait pin `size` pixels across; its tooltip says pin.tip = {name, yards, color}.
function Game.portraitPin(size)
    local f = CreateFrame('Button', nil, UIParent)
    f:SetSize(size, size)
    f.ring = f:CreateTexture(nil, 'BACKGROUND')
    f.ring:SetAllPoints(f)
    f.ring:SetColorTexture(1, 1, 1, 1)
    roundOff(f, f.ring)
    f.pic = f:CreateTexture(nil, 'ARTWORK')
    f.pic:SetPoint('TOPLEFT', f, 'TOPLEFT', 2, -2)
    f.pic:SetPoint('BOTTOMRIGHT', f, 'BOTTOMRIGHT', -2, 2)
    roundOff(f, f.pic)
    f:SetScript('OnEnter', function(self)
        local t, tip = self.tip, rawget(_G, 'GameTooltip')
        if not (t and tip) then return end
        local c = t.color or {1, 1, 1}
        tip:SetOwner(self, 'ANCHOR_RIGHT')
        tip:SetText(tostring(t.name or '?'), c[1], c[2], c[3])
        if t.yards then tip:AddLine(string.format('%d yd', math.floor(t.yards + 0.5)), 1, 1, 1) end
        tip:Show()
    end)
    f:SetScript('OnLeave', function() local tip = rawget(_G, 'GameTooltip'); if tip then tip:Hide() end end)
    f:Hide()
    return f
end
-- Its face: the unit's own portrait while the game shows the unit, else its class's icon; its ring the class colour.
function Game.paintPin(f, unit)
    local _, class = call('UnitClass', unit)
    local c = Game.classColor and Game.classColor(class) or nil
    c = c or {0.6, 0.8, 1}
    local portrait = rawget(_G, 'SetPortraitTexture')
    if call('UnitIsVisible', unit) and portrait then
        f.pic:SetTexCoord(0, 1, 0, 1)
        portrait(f.pic, unit)
        f.face = true
    elseif not f.face then
        local coords = rawget(_G, 'CLASS_ICON_TCOORDS')
        local tc = class and type(coords) == 'table' and coords[class]
        if tc then f.pic:SetTexture(CLASS_ICONS); f.pic:SetTexCoord(tc[1], tc[2], tc[3], tc[4]) end
    end
    f.ring:SetColorTexture(c[1], c[2], c[3], 1)
    return c
end
-- On the minimap at a map place (x, y percent), on its rim when beyond it; nothing without the map library.
function Game.pinMinimap(f, map, x, y)
    local P = Game.mapPins()
    if not P then return false end
    P:AddMinimapIconMap(PIN_REF, f, map, x / 100, y / 100, true, true)
    return true
end
function Game.unpinMinimap(f)
    local P = Game.mapPins()
    if P then P:RemoveMinimapIcon(PIN_REF, f) end
    f:Hide()
end
-- On the world map (taken off and put back to move: put back alone it adds a second).
function Game.pinWorldMap(f, map, x, y)
    local P = Game.mapPins()
    if not P then return false end
    P:RemoveWorldMapIcon(PIN_REF, f)
    P:AddWorldMapIconMap(PIN_REF, f, map, x / 100, y / 100, rawget(_G, 'HBD_PINS_WORLDMAP_SHOW_CONTINENT') or 2)
    return true
end
function Game.unpinWorldMap(f)
    local P = Game.mapPins()
    if P then P:RemoveWorldMapIcon(PIN_REF, f) end
    f:Hide()
end

------------------------------------------------------------------------------------------------- sharing a quest
-- QUEST-13p: the game's own word on whether a quest in his log can be shared (nil when it does not say).
function Game.questPushable(id)
    local v = call('C_QuestLog.IsPushableQuest', id)
    if v == nil then return nil end
    return v and true or false
end
-- QUEST-13r (11-29: "they are not disappearing from her rows once she does share them"): the game's answer to a share,
-- in its own words (its ERR_QUEST_PUSH_* texts, read here, never ours): the kind and the name it names, or nothing.
Game.SHARE_ANSWERS = {ERR_QUEST_PUSH_ACCEPTED_S = 'accepted', ERR_QUEST_PUSH_ONQUEST_S = 'onQuest',
    ERR_QUEST_PUSH_ALREADY_DONE_S = 'done', ERR_QUEST_PUSH_DECLINED_S = 'declined', ERR_QUEST_PUSH_INVALID_S = 'invalid',
    ERR_QUEST_PUSH_LOG_FULL_S = 'logFull', ERR_QUEST_PUSH_BUSY_S = 'busy', ERR_QUEST_PUSH_TOO_FAR_S = 'tooFar',
    ERR_QUEST_PUSH_NOT_IN_PARTY_S = 'notInParty'}
-- QUEST-13z (12-03, Party: "her todo button keeps saying a share quest because i'm not accepting it because i don't
-- have the pre requisites"; his game: "Lenna Bumblewit's attempt to share quest "Search for Incendicite" failed. You must
-- complete all of the prerequisite quests first.", our quest data giving that quest no earlier quest): every
-- ERR_QUEST_PUSH_ text the client has is read from it (its prerequisite one, and any other refusal: 'refused'), the
-- sharer's ("%s ...") and the one who was shared to's ("..._TO_RECIPIENT_S": the sharer's name and the quest's title);
-- "Sharing quest with %s..." (SUCCESS) is no answer. Read once, at the first share answer looked for.
Game.SHARE_CORES = {PREREQUISITE = 'prereq', DEAD = 'dead'}
local shareTexts
local function patternOf(f)
    local order = {}
    local s = f:gsub('%%(%d)%$s', function(i) order[#order + 1] = tonumber(i); return '\001' end)
    if #order == 0 then s = s:gsub('%%s', function() order[#order + 1] = #order + 1; return '\001' end) end
    s = s:gsub('%%d', '\002')
    s = s:gsub('[%^%$%(%)%%%.%[%]%*%+%-%?]', '%%%0')
    s = s:gsub('\001', '(.+)')
    s = s:gsub('\002', '%%d+')
    return '^' .. s .. '$', order
end
function Game.shareTexts()
    if shareTexts then return shareTexts end
    shareTexts = {sender = {}, recipient = {}, names = {}}
    for g, f in pairs(_G) do
        if type(g) == 'string' and type(f) == 'string' and g:sub(1, 15) == 'ERR_QUEST_PUSH_' and f:find('%', 1, true) then
            local core = g:sub(16):gsub('_S$', '')
            local toMe = core:find('_TO_RECIPIENT$') ~= nil
            core = core:gsub('_TO_RECIPIENT$', '')
            local kind = Game.SHARE_ANSWERS['ERR_QUEST_PUSH_' .. core .. '_S'] or Game.SHARE_CORES[core] or 'refused'
            if core ~= 'SUCCESS' and not (toMe and (kind == 'accepted' or kind == 'declined')) then
                local pattern, order = patternOf(f)
                local list = toMe and shareTexts.recipient or shareTexts.sender
                list[#list + 1] = {kind = kind, pattern = pattern, order = order, name = g}
                shareTexts.names[#shareTexts.names + 1] = g
            end
        end
    end
    table.sort(shareTexts.names)
    return shareTexts
end
local function matchOf(e, msg)
    local caps = {msg:match(e.pattern)}
    if #caps == 0 then return nil end
    local out = {}
    for i, at in ipairs(e.order) do out[at] = caps[i] end
    return out
end
function Game.shareAnswer(msg)
    if type(msg) ~= 'string' then return nil end
    for _, e in ipairs(Game.shareTexts().sender) do
        local m = matchOf(e, msg)
        if m then return e.kind, m[1] end
    end
    return nil
end
-- QUEST-13z: a share to him the game refused, in its own words: the kind, the sharer's name, the quest's title.
function Game.shareRefusedToMe(msg)
    if type(msg) ~= 'string' then return nil end
    for _, e in ipairs(Game.shareTexts().recipient) do
        local m = matchOf(e, msg)
        if m and m[1] and m[2] then return e.kind, m[1], m[2] end
    end
    return nil
end
-- QUEST-13d: the game's own share, on his press: the quest selected in the log, then pushed to the party.
function Game.shareQuest(id)
    id = tonumber(id)
    if not id then return false end
    call('C_QuestLog.SetSelectedQuest', id)
    local n = num((call('GetNumQuestLogEntries'))) or 0
    for i = 1, n do
        local _, _, _, header, _, _, _, qid = call('GetQuestLogTitle', i)
        if not header and num(qid) == id then call('SelectQuestLogEntry', i) end
    end
    call('QuestLogPushQuest')
    note('share quest', id)
    return true
end

-- QUEST-40c: following the leader. The game's own FollowUnit, tried on the leader's word (no press of hers): whether
-- Forever lets an addon start it outside a press is read from the game itself. ADDON_ACTION_BLOCKED or _FORBIDDEN for
-- ForeverSquire during the call says it wants her press (its popup is put away a moment later); then the To do's own
-- "/follow <unit>" (a secure macro, her press) does it. Returns called, blocked.
local followWatch, followCalling, followBlocked
local function watchFollow()
    if followWatch then return end
    followWatch = CreateFrame('Frame')
    for _, e in ipairs({'ADDON_ACTION_BLOCKED', 'ADDON_ACTION_FORBIDDEN'}) do
        pcall(followWatch.RegisterEvent, followWatch, e)                              -- Q-EVT-01
    end
    followWatch:SetScript('OnEvent', function(_, e, addon)
        if not (followCalling and tostring(addon) == ADDON) then return end
        followBlocked = true
        if e == 'ADDON_ACTION_FORBIDDEN' then                                          -- its "Disable" popup: put away
            local after = rawget(_G, 'C_Timer') and C_Timer.After
            if after then after(0, function() call('StaticPopup_Hide', 'ADDON_ACTION_FORBIDDEN') end) end
        end
    end)
end
function Game.follow(unit)
    if not unit then return false, false end
    note('follow', unit)
    watchFollow()
    followCalling, followBlocked = true, false
    local ok = pcall(call, 'FollowUnit', unit)
    followCalling = false
    return ok and not followBlocked, followBlocked
end
function Game.followMacro(unit) return {type = 'macro', macrotext = '/follow ' .. tostring(unit)} end

-- QUEST-40e: for the follower's button's words only (the click itself is the macro's own conditions): the name of the
-- unit's target when it is a live one to fight, and whether the unit is in a fight. Nothing when unreadable (a fight's
-- secret values, OTHER-14n).
function Game.unitFoe(unit)
    local t = tostring(unit) .. 'target'
    local ok, name = pcall(function()
        if call('UnitExists', t) ~= true or call('UnitIsDead', t) == true or call('UnitCanAttack', 'player', t) ~= true then
            return nil
        end
        return Game.str((call('UnitName', t))) or '?'
    end)
    return ok and name or nil
end
function Game.unitFighting(unit)
    local ok, yes = pcall(function() return call('UnitAffectingCombat', unit) == true end)
    return ok and yes or false
end
-- QUEST-40f: a unit's health as a share of full (0..1), for words only; nothing when unreadable (OTHER-14n).
function Game.unitHealthShare(unit)
    local ok, share = pcall(function()
        local hp, max = Game.num(call('UnitHealth', unit)), Game.num(call('UnitHealthMax', unit))
        if hp and max and max > 0 then return hp / max end
    end)
    return ok and share or nil
end

-- UI-69 (12-05): his own portrait frame (the game's PlayerFrame) hidden while he is in a party or raid, by the game's
-- own secure state driver ('[group] hide; show'), so a group joined or left in a fight changes it too. Put on or taken
-- off only out of a fight (Q-SEC-13); taken off, the frame shows. True when done; nothing when the game has no such
-- frame or driver, or a fight is on.
function Game.playerFrameInGroup(hide)
    local f = rawget(_G, 'PlayerFrame')
    local reg, unreg = rawget(_G, 'RegisterStateDriver'), rawget(_G, 'UnregisterStateDriver')
    if type(f) ~= 'table' or type(reg) ~= 'function' or type(unreg) ~= 'function' or Game.inCombat() then return nil end
    if hide then
        reg(f, 'visibility', '[group] hide; show')
    else
        unreg(f, 'visibility')
        f:Show()
    end
    note('player frame', hide and 'hidden in a group' or 'shown')
    return true
end

-- QUEST-40u: a unit's class (its token, PRIEST), for the grid's colour; nothing when unreadable.
function Game.unitClass(unit)
    local ok, _, cls = pcall(call, 'UnitClass', unit)
    return ok and str(cls) or nil
end

-- QUEST-40t: the seconds left of a debuff by its name on a unit, for words only: a number, false when the game shows
-- none, nil when it cannot say (no way to read it, or a fight keeps it secret, OTHER-14n).
function Game.debuffLeft(unit, name)
    local ok, left = pcall(function()
        local exp
        local A = rawget(_G, 'C_UnitAuras')
        if type(A) == 'table' and type(A.GetAuraDataBySpellName) == 'function' then
            local d = A.GetAuraDataBySpellName(unit, name, 'HARMFUL')
            if d == nil then return false end
            exp = d.expirationTime
        else
            local U = rawget(_G, 'AuraUtil')
            if not (type(U) == 'table' and type(U.FindAuraByName) == 'function') then return nil end
            local r = {U.FindAuraByName(name, unit, 'HARMFUL')}
            if r[1] == nil then return false end
            exp = r[6]
        end
        if Game.secretValue and Game.secretValue(exp) then return nil end
        exp = Game.num(exp)
        if not exp or exp <= 0 then return nil end
        return math.max(0, exp - Game.now())
    end)
    if ok then return left end
    return nil
end

-- QUEST-40f (12-04: "click to mover and interact would work there won't it? then 2nd mouse click could go back to follow
-- after she loots"): her middle click as the game's own Interact with Target while she follows: with click-to-move on
-- the game walks her to her target and opens it (a corpse's loot, an NPC's talk). A binding of our own, over hers, only
-- while she follows; never set or cleared in a fight (the game refuses then). Whether her game has the binding is read
-- from its own name for it. Returns whether it is as asked.
Game.LOOT_KEY, Game.INTERACT = 'BUTTON3', 'INTERACTTARGET'
local lootOwner, lootBound
function Game.hasInteractKey() return type(rawget(_G, 'BINDING_NAME_' .. Game.INTERACT)) == 'string' end
function Game.lootClick(on)
    on = on and Game.hasInteractKey() or false
    if (lootBound or false) == on then return true end
    if Game.inCombat() then return false end
    if not lootOwner then lootOwner = CreateFrame('Frame', 'ForeverSquireLootClick', UIParent) end
    call('ClearOverrideBindings', lootOwner)
    if on then call('SetOverrideBinding', lootOwner, true, Game.LOOT_KEY, Game.INTERACT) end
    lootBound = on
    note('loot click', on and 'on' or 'off')
    return true
end
function Game.lootClickOn() return lootBound == true end
-- Her target as words, for the record of a loot click: "Kobold Worker (dead)", "none", "?" when unreadable.
function Game.targetWords()
    local ok, w = pcall(function()
        if call('UnitExists', 'target') ~= true then return 'none' end
        return (Game.str((call('UnitName', 'target'))) or '?') .. (call('UnitIsDead', 'target') == true and ' (dead)' or '')
    end)
    return ok and w or '?'
end
-- A mouse button let through a button to the world below it (her middle click on her button reaches the binding above).
-- Out of a fight only; false when her game has no such call.
function Game.passThrough(frame, ...)
    if not (frame and type(frame.SetPassThroughButtons) == 'function') or Game.inCombat() then return false end
    return (pcall(frame.SetPassThroughButtons, frame, ...)) == true                 -- none named: none let through
end

-- QUEST-40k (12-05: "basically i just want to left click after a fight is that possible to loot?"): the game's own pick
-- of what she would interact with (its soft target): {guid, name, dead, loot}; loot is the game's word on whether that
-- corpse holds loot for her (nil when her game cannot say). Nothing when there is none or it cannot be read.
-- QUEST-40o: the same of any unit (her target), and whether it is an object in the world (the game's UnitIsGameObject:
-- a quest object the soft pick holds); an object has no loot word.
function Game.lootPick(unit)
    local ok, r = pcall(function()
        if call('UnitExists', unit) ~= true then return nil end
        local guid = Game.str((call('UnitGUID', unit)))
        local object = call('UnitIsGameObject', unit) == true
        local f = rawget(_G, 'CanLootUnit')
        local loot
        if guid and not object and type(f) == 'function' then loot = f(guid) and true or false end
        return {guid = guid, name = Game.str((call('UnitName', unit))), dead = call('UnitIsDead', unit) == true,
                loot = loot, object = object or nil}
    end)
    return ok and r or nil
end
function Game.softLoot() return Game.lootPick('softinteract') end
-- QUEST-40y: whether the game's own tooltip of a unit says it can be skinned (its "Skinnable" line, the game's
-- UNIT_SKINNABLE_LEATHER); nil when the game cannot say. Second: what was read, for Send debug.
-- QUEST-40y1 (12-07 "skinning never pops up"; Forever's client left lines out of C_TooltipInfo.GetUnit before, the
-- 11-19 nameplate titles): the unit's tooltip data first, else a hidden tooltip of our own shown the unit (SetUnit),
-- read line by line as the game draws it.
local scanTip
local function scanLines(unit)
    local ok, out = pcall(function()
        if not scanTip then
            local cf = rawget(_G, 'CreateFrame')
            if type(cf) ~= 'function' then return nil end
            scanTip = cf('GameTooltip', 'ForeverSquireScanTip', nil, 'GameTooltipTemplate')
        end
        scanTip:SetOwner(rawget(_G, 'WorldFrame') or rawget(_G, 'UIParent'), 'ANCHOR_NONE')
        scanTip:ClearLines()
        scanTip:SetUnit(unit)
        local lines = {}
        for i = 1, scanTip:NumLines() or 0 do
            local fs = rawget(_G, 'ForeverSquireScanTipTextLeft' .. i)
            local t = fs and fs.GetText and Game.str(fs:GetText())
            if t then lines[#lines + 1] = t end
        end
        scanTip:Hide()
        return lines
    end)
    return ok and out or nil
end
local function saysSkinnable(lines, want)
    for _, t in ipairs(lines or {}) do
        local plain = t:gsub('|c%x%x%x%x%x%x%x%x', ''):gsub('|r', ''):lower()
        if plain == want or plain:find('skinnable', 1, true) then return true end
    end
    return false
end
local function firstLines(lines)
    if not lines then return 'none' end
    local out = {}
    for i = 1, math.min(#lines, 5) do out[i] = lines[i] end
    return table.concat(out, ' | ')
end
function Game.unitSkinnable(unit)
    local want = (Game.str(rawget(_G, 'UNIT_SKINNABLE_LEATHER')) or 'Skinnable'):lower()
    local tip
    local ok, data = pcall(call, 'C_TooltipInfo.GetUnit', unit)
    if ok and type(data) == 'table' and type(data.lines) == 'table' then
        tip = {}
        for _, l in ipairs(data.lines) do
            local t = type(l) == 'table' and Game.str(l.leftText)
            if t then tip[#tip + 1] = t end
        end
    end
    if saysSkinnable(tip, want) then return true, 'tooltip data' end
    local scan = scanLines(unit)
    if saysSkinnable(scan, want) then return true, 'hidden tooltip' end
    if #(tip or {}) == 0 and #(scan or {}) == 0 then return nil, 'no lines read' end
    return false, 'data: ' .. firstLines(tip) .. '; hidden: ' .. firstLines(scan)
end
-- QUEST-40o: how many game controllers her game sees (C_GamePad), for Send debug; nil when it cannot say.
function Game.controllers()
    local ok, ids = pcall(call, 'C_GamePad.GetAllDeviceIDs')
    return (ok and type(ids) == 'table') and #ids or nil
end
-- Her left click on the world as the game's Interact with Target, only while her cursor is over her button and there is
-- loot for her (her button lets the left click through then); never set or cleared in a fight.
local leftOwner, leftBound
function Game.leftLoot(on)
    on = on and Game.hasInteractKey() or false
    if (leftBound or false) == on then return true end
    if Game.inCombat() then return false end
    if not leftOwner then leftOwner = CreateFrame('Frame', 'ForeverSquireLeftLoot', UIParent) end
    call('ClearOverrideBindings', leftOwner)
    if on then call('SetOverrideBinding', leftOwner, true, 'BUTTON1', Game.INTERACT) end
    leftBound = on
    note('left loot', on and 'on' or 'off')
    return true
end
function Game.leftLootOn() return leftBound == true end
-- Whether her game has CanLootUnit (QUEST-40k: without it, one left click a corpse), for Send debug.
function Game.canLootKnown() return type(rawget(_G, 'CanLootUnit')) == 'function' end
-- The party's loot rule as the game says it (QUEST-40l: whose turn a corpse is), for Send debug; nil outside a party.
function Game.lootRule()
    if not Game.groupKind() then return nil end                                      -- OTHER-23: alone, never asked
    local ok, method, master = pcall(function()
        local m, who = call('C_PartyInfo.GetLootMethod')
        if m == nil then m, who = call('GetLootMethod') end
        return m, who
    end)
    if not ok or method == nil then return nil end
    return {method = tostring(method), master = master ~= nil and tostring(master) or nil}
end
-- What a key does now, overrides first (the game's GetBindingAction), for Send debug.
function Game.bindingOf(key) return Game.str((call('GetBindingAction', key, true))) end

-------------------------------------------------------------------------------------------------------- instances
-- QUEST-10e (Q-MAP-02): the instance he is in: {kind, name, id (GetInstanceInfo's 8th value)}; nothing outside one.
function Game.instance()
    local inside, kind = call('IsInInstance')
    if not inside or not kind or kind == 'none' then return nil end
    local name, _, _, _, _, _, _, id = call('GetInstanceInfo')
    return {kind = kind, name = str(name), id = num(id)}
end

-------------------------------------------------------------------------------------------------------- the calendar
-- Q-OTHER-11, Q-EVT-15 (SKILL-08a): the game's calendar answers OpenCalendar later (CALENDAR_UPDATE_EVENT_LIST); it is
-- read without moving the month it shows (no SetAbsMonth), and not while its window is up.
function Game.openCalendar() call('C_Calendar.OpenCalendar') end
function Game.calendarShown()
    local f = rawget(_G, 'CalendarFrame')
    return type(f) == 'table' and type(f.IsShown) == 'function' and f:IsShown() and true or false
end
-- The realm's clock: {year, month, monthDay, hour, minute} (C_DateAndTime), else GetGameTime's hour and minute.
function Game.realmClock()
    local t = call('C_DateAndTime.GetCurrentCalendarTime')
    if type(t) == 'table' then return t end
    local h, m = call('GetGameTime')
    if num(h) then return {hour = num(h), minute = num(m) or 0} end
    return nil
end
-- The holidays of the months shown and after, `months` of them: {{title, startTime, endTime}} (realm time tables);
-- nothing when this client has no calendar.
function Game.holidays(months)
    local C = rawget(_G, 'C_Calendar')
    if type(C) ~= 'table' or not (C.GetMonthInfo and C.GetNumDayEvents and C.GetDayEvent) then return nil end
    local out = {}
    for mo = 0, (months or 2) - 1 do
        local okI, info = pcall(C.GetMonthInfo, mo)
        for day = 1, (okI and type(info) == 'table' and tonumber(info.numDays) or 0) do
            local okN, n = pcall(C.GetNumDayEvents, mo, day)
            for i = 1, (okN and tonumber(n) or 0) do
                local okE, e = pcall(C.GetDayEvent, mo, day, i)
                if okE and type(e) == 'table' and e.calendarType == 'HOLIDAY' and str(e.title) then
                    out[#out + 1] = {title = e.title, startTime = e.startTime, endTime = e.endTime}
                end
            end
        end
    end
    return out
end
