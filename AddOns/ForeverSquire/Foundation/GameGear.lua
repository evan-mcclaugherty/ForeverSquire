-- ForeverSquire foundation: the game adapter, gear and training (squire/spec/gear.md).
-- An item's stats, kind and tooltip lines, the talent points, the weapon skills known, putting a piece on, and the
-- trainer's window, read and bought the way ArthasForever2's Game/Value.lua, Game/Readers.lua, Game/ExecItems.lua and
-- Game/ExecTrainer.lua did, with their quirk ids. Like Game.lua, this file touches WoW.
local ADDON, FS = ...
local Game = FS.game
local call = Game.call
local num, str = Game.num, Game.str

local function note(what, detail)
    if FS.recorder then FS.recorder.note('action', what .. (detail ~= nil and (' ' .. tostring(detail)) or '')) end
end
local function strip(t)
    if type(t) ~= 'string' then return nil end
    return (t:gsub('|c%x%x%x%x%x%x%x%x', ''):gsub('|r', ''))
end

----------------------------------------------------------------------------------------------------------- items
-- Q-ITEM-04: the item string the client answers for a key: a roll as a bonus id, a negative one as a Classic suffix.
function Game.itemString(key)
    local id, roll = tostring(key or ''):match('^(%d+):(%-?%d+)$')
    if id then
        roll = tonumber(roll)
        if roll < 0 then return 'item:' .. id .. ':0:0:0:0:0:' .. roll end
        return 'item:' .. id .. string.rep(':', 12) .. '1:' .. roll
    end
    id = tostring(key or ''):match('^(%d+)$')
    return id and ('item:' .. id) or nil
end
-- The key's own link (no enchant, no maker: GEAR-10, Q-ITEM-28), nothing while the client has not loaded it.
function Game.itemLinkOf(key)
    local s = Game.itemString(key)
    if not s then return nil end
    local _, link = call('C_Item.GetItemInfo', s)
    if not link then _, link = call('GetItemInfo', s) end
    return str(link)
end
-- Q-ITEM-12: GetItemStats answers with the ITEM_MOD_*_SHORT keys; nothing while the item is not loaded.
function Game.itemStats(key, link)
    local l = Game.itemLinkOf(key) or link
    if not l then return nil end
    local t = call('C_Item.GetItemStats', l)
    if type(t) ~= 'table' then t = call('GetItemStats', l) end
    if type(t) ~= 'table' then return nil end
    local out = {}
    for k, v in pairs(t) do if num(v) then out[k] = v end end
    return out
end
-- Q-ITEM-01: an item's class, subclass and slot without loading it; nothing when the client cannot say.
function Game.itemKind(id)
    local _, _, _, equip, _, cls, sub = call('C_Item.GetItemInfoInstant', id)
    if cls == nil then _, _, _, equip, _, cls, sub = call('GetItemInfoInstant', id) end
    if cls == nil then return nil end
    equip = Game.equipSlot(equip)                                           -- 11-29: INVTYPE_NON_EQUIP_IGNORE is no slot
    return {class = cls, sub = sub, equip = (equip ~= '' and equip) or nil}
end
-- Q-ITEM-16: an item's tooltip lines by its id, {{left, right}} with the colour codes stripped; nothing while the client
-- is still retrieving it.
function Game.itemLines(id)
    local data = call('C_TooltipInfo.GetItemByID', id)
    local lines = data and data.lines
    if type(lines) ~= 'table' or #lines < 2 then return nil end
    local first = lines[1] and lines[1].leftText
    if not first or tostring(first):find('Retrieving', 1, true) then return nil end
    local out = {}
    for _, l in ipairs(lines) do out[#out + 1] = {strip(l.leftText) or '', strip(l.rightText) or ''} end
    return out
end
-- The game's own words on an item's tooltip (GEAR-05b: "Classes: Rogue"; GEAR-13b: "Chance on hit:"), and its class
-- names by token.
function Game.itemWords()
    local names = {}
    for _, list in ipairs({rawget(_G, 'LOCALIZED_CLASS_NAMES_MALE') or {}, rawget(_G, 'LOCALIZED_CLASS_NAMES_FEMALE') or {}}) do
        for token, name in pairs(list) do names[name] = token end
    end
    return {unique = str(rawget(_G, 'ITEM_UNIQUE')) or 'Unique',
            classes = (tostring(rawget(_G, 'ITEM_CLASSES_ALLOWED') or 'Classes: %s'):gsub('%%s.*$', '')),
            speed = str(rawget(_G, 'SPEED')) or 'Speed',
            onProc = str(rawget(_G, 'ITEM_SPELL_TRIGGER_ONPROC')) or 'Chance on hit:', classNames = names}
end

---------------------------------------------------------------------------------------------------------- talents
-- GEAR-09a: the talent points in each tree. OneForAll lays Forever's talent nodes into the three trees and counts them
-- (its TalentPointsPerTree: the classic talent calls are absent on Forever); else the classic GetTalentTabInfo, the points
-- found by position (3rd on Classic Era, 5th on later clients). Nothing when neither answers.
function Game.talentPoints()
    local o = rawget(_G, 'OneForAll')
    if type(o) == 'table' and type(o.TalentPointsPerTree) == 'function' then
        local ok, pts = pcall(o.TalentPointsPerTree)
        if ok and type(pts) == 'table' then
            return {tonumber(pts[1]) or 0, tonumber(pts[2]) or 0, tonumber(pts[3]) or 0}, 'OneForAll'
        end
    end
    local n = num((call('GetNumTalentTabs')))
    if n and n > 0 then
        local out = {}
        for i = 1, math.min(n, 3) do
            local r = {call('GetTalentTabInfo', i)}
            out[i] = (num(r[3]) or num(r[5])) or 0
        end
        return out, 'GetTalentTabInfo'
    end
    return nil
end

-- TRAIN-19 (12-05: "the todo could do our talent points as well? or can you highlight what we should learn next"): the
-- talents of the character played, as the game has them now: the active talents' nodes by name ({node, rank, max}), the
-- points spent, and the points free: the game's own count of its talent currency when it gives one, else a point a level
-- from 10 less those spent (OneForAll's 51 points for levels 10 to 60). nil and why when the client cannot.
function Game.talentNow(level)
    local CT, TR = rawget(_G, 'C_ClassTalents'), rawget(_G, 'C_Traits')
    if not (CT and TR and CT.GetActiveConfigID and TR.GetConfigInfo and TR.GetTreeNodes and TR.GetNodeInfo
            and TR.GetEntryInfo and TR.GetDefinitionInfo) then
        return nil, 'this client has no talents to read'
    end
    local ok, configID = pcall(CT.GetActiveConfigID)
    if not (ok and configID) then return nil, 'no active talents' end
    local ci = TR.GetConfigInfo(configID)
    if not (ci and ci.treeIDs) then return nil, 'no trees' end
    local nodes, spent, game = {}, 0, nil
    for _, treeID in ipairs(ci.treeIDs) do
        for _, nodeID in ipairs(TR.GetTreeNodes(treeID) or {}) do
            local ni = TR.GetNodeInfo(configID, nodeID)
            if ni and ni.isVisible ~= false and ni.posX then
                local entryID = (ni.activeEntry and ni.activeEntry.entryID) or (ni.entryIDs and ni.entryIDs[1])
                local ei = entryID and TR.GetEntryInfo(configID, entryID)
                local di = ei and ei.definitionID and TR.GetDefinitionInfo(ei.definitionID)
                local sid = di and (di.spellID or di.overriddenSpellID)
                local name = str(di and di.overrideName) or (sid and Game.spellName(sid)) or nil
                local rank = num(ni.currentRank) or num(ni.ranksPurchased) or 0
                spent = spent + rank
                local was = name and nodes[name]
                -- two nodes of one name (the priest's Holy Specialization, one far below the trees): the one with points,
                -- else the one higher up
                if name and (not was or rank > was.rank or (rank == was.rank and (num(ni.posY) or 0) < was.y)) then
                    nodes[name] = {node = nodeID, rank = rank, max = num(ni.maxRanks) or 1, y = num(ni.posY) or 0}
                end
            end
        end
        if TR.GetTreeCurrencyInfo then
            local okc, cur = pcall(TR.GetTreeCurrencyInfo, configID, treeID, false)
            if okc and type(cur) == 'table' then
                for _, c in ipairs(cur) do
                    if type(c) == 'table' and num(c.quantity) then game = (game or 0) + num(c.quantity) end
                end
            end
        end
    end
    local byLevel = math.max(0, math.max(0, math.min(60, num(level) or 0) - 9) - spent)
    return {config = configID, nodes = nodes, spent = spent, game = game, byLevel = byLevel, free = game or byLevel}
end

-- TRAIN-19: one point into a talent, the way the game's own talent window does it (the rank bought, then the talents
-- applied). Whether Forever lets an addon do it is read from the game itself, as QUEST-40c's follow: ADDON_ACTION_BLOCKED
-- or _FORBIDDEN for ForeverSquire during the calls says it wants his own click in the talent window. Returns done,
-- blocked, why.
local talentWatch, talentCalling, talentBlocked
local function watchTalent()
    if talentWatch then return end
    talentWatch = CreateFrame('Frame')
    for _, e in ipairs({'ADDON_ACTION_BLOCKED', 'ADDON_ACTION_FORBIDDEN'}) do
        pcall(talentWatch.RegisterEvent, talentWatch, e)                              -- Q-EVT-01
    end
    talentWatch:SetScript('OnEvent', function(_, e, addon)
        if not (talentCalling and tostring(addon) == ADDON) then return end
        talentBlocked = true
        if e == 'ADDON_ACTION_FORBIDDEN' then                                          -- its "Disable" popup: put away
            local after = rawget(_G, 'C_Timer') and C_Timer.After
            if after then after(0, function() call('StaticPopup_Hide', 'ADDON_ACTION_FORBIDDEN') end) end
        end
    end)
end
-- TRAIN-19r (12-16, his screenshot: "Unable to learn talent." in red at every point the Quick button placed, the point
-- learned all the same; his debug: PurchaseRank and CommitConfig both true, the talent's spell learned, and the game's
-- error 897 in that same frame). TRAIN-19s (12-16) then read the talent's own rank a second on and sent no commit when
-- it was up. TRAIN-19t (12-17, his "the error message doesn't show up anymore but now i have to open talents and
-- manually hit the Apply Changes button"): on his game a bought rank shows in the talent's own rank while it still
-- waits to be applied, so nothing was sent. The game's waiting check (C_Traits.ConfigHasStagedChanges) says it: a
-- second after the purchase, still waiting, the commit is sent, one way at a time (Game.TALENT_WAYS), each watched for a
-- second. Applied (waiting no more) with no "Unable to learn talent." (UI_ERROR_MESSAGE 897): that way is kept for the
-- account and goes first. Still waiting: the next way is sent at once. Applied with the error: the point stands and
-- the next point tries the other ways first. The way his game's own Apply Changes button takes (its call seen through
-- hooksecurefunc: nothing of the game's is replaced) goes first once seen. The old way, C_ClassTalents.CommitConfig
-- with the active talents' own id (applied, with the error), is the last. Still waiting after every way: the press
-- says to press Apply Changes in the talent window, and that press of his teaches the way.
Game.TALENT_SIGN = 1.0
Game.TALENT_WAYS = {'game', 'loadout', 'traits', 'active'}
Game.TALENT_ERROR = 897
local signWatch, signWait, errWait
local talentMemFallback = {}
local function waiting(configID)
    local TR = rawget(_G, 'C_Traits')
    if not (TR and TR.ConfigHasStagedChanges) then return nil end
    local ok, w = pcall(TR.ConfigHasStagedChanges, configID)
    if not ok then return nil end
    return w and true or false
end
local function nodeRanks(configID, nodeID)
    local TR = rawget(_G, 'C_Traits')
    if not (TR and TR.GetNodeInfo) then return nil end
    local ok, ni = pcall(TR.GetNodeInfo, configID, nodeID)
    if not (ok and type(ni) == 'table') then return nil end
    return {active = num(ni.activeRank), current = num(ni.currentRank), bought = num(ni.ranksPurchased)}
end
local function ranksWords(r)
    if not r then return 'unread' end
    return string.format('active %s current %s bought %s', tostring(r.active), tostring(r.current), tostring(r.bought))
end
-- the saved talent set his loadout menu last picked (the game's own), nil when none; known false when the game cannot
-- say (no such call, or no specialization read)
local function loadoutID()
    local CT = rawget(_G, 'C_ClassTalents')
    if not (CT and CT.GetLastSelectedSavedConfigID) then return nil, false end
    local spec
    local PU = rawget(_G, 'PlayerUtil')
    if PU and PU.GetCurrentSpecID then
        local ok, v = pcall(PU.GetCurrentSpecID); spec = ok and num(v) or nil
    end
    if not spec and rawget(_G, 'GetSpecialization') and rawget(_G, 'GetSpecializationInfo') then
        local ok, i = pcall(GetSpecialization)
        if ok and i then local ok2, v = pcall(GetSpecializationInfo, i); spec = ok2 and num(v) or nil end
    end
    if not spec then return nil, false end
    local ok, id = pcall(CT.GetLastSelectedSavedConfigID, spec)
    if not ok then return nil, false end
    return num(id), true
end
local function activeID()
    local CT = rawget(_G, 'C_ClassTalents')
    if not (CT and CT.GetActiveConfigID) then return nil end
    local ok, id = pcall(CT.GetActiveConfigID)
    return ok and num(id) or nil
end
-- a way's call: the function and its one argument (nil: none), with the words for the debug
local function wayCall(way, configID, mem)
    local TR, CT = rawget(_G, 'C_Traits'), rawget(_G, 'C_ClassTalents')
    local classCommit = CT and CT.CommitConfig
    local traitsCommit = TR and TR.CommitConfig
    if way == 'game' then
        local g = mem.game
        if not g then return nil end
        local fn = (g.fn == 'traits') and traitsCommit or classCommit
        if not fn then return nil end
        if g.arg == 'none' then return fn, nil, g.fn .. '()' end
        if g.arg == 'active' then return fn, configID, g.fn .. '(active ' .. tostring(configID) .. ')' end
        if g.arg == 'loadout' then
            local id = loadoutID()
            return fn, id, g.fn .. '(loadout ' .. tostring(id) .. ')'
        end
        return fn, g.id, g.fn .. '(' .. tostring(g.id) .. ')'
    elseif way == 'loadout' then
        if not classCommit then return nil end
        local id, known = loadoutID()
        if not known or id == configID then return nil end                            -- unknown, or the same as 'active'
        return classCommit, id, 'class(loadout ' .. tostring(id) .. ')'
    elseif way == 'traits' then
        if not traitsCommit then return nil end
        return traitsCommit, configID, 'traits(active ' .. tostring(configID) .. ')'
    elseif way == 'active' then
        if not classCommit then return nil end
        return classCommit, configID, 'class(active ' .. tostring(configID) .. ')'
    end
end
-- the ways in the order they are tried: the one kept first, then those never tried, those that applied with the
-- error, and last those that left the point waiting (each in Game.TALENT_WAYS' order)
local function waysFor(mem)
    mem.ways = mem.ways or {}
    local rank = {}
    for i, w in ipairs(Game.TALENT_WAYS) do
        local m = mem.ways[w] or {}
        local score = (mem.way == w and 0) or (m.stuck and 3) or (m.err and 2) or 1
        rank[#rank + 1] = {w = w, score = score, i = i}
    end
    table.sort(rank, function(a, b) if a.score ~= b.score then return a.score < b.score end; return a.i < b.i end)
    local out = {}
    for _, r in ipairs(rank) do out[#out + 1] = r.w end
    return out
end
local function ensureWatch()
    if signWatch then return end
    signWatch = CreateFrame('Frame')
    for _, e in ipairs({'TRAIT_CONFIG_UPDATED', 'SPELLS_CHANGED', 'UI_ERROR_MESSAGE'}) do
        pcall(signWatch.RegisterEvent, signWatch, e)                                  -- Q-EVT-01
    end
    signWatch:SetScript('OnEvent', function(_, e, code, msg)
        if e == 'UI_ERROR_MESSAGE' then
            local m = type(msg) == 'string' and msg:lower() or ''
            if errWait and (num(code) == Game.TALENT_ERROR or m:find('learn talent', 1, true)) then
                errWait.err = tostring(code) .. ' ' .. tostring(msg)
            end
            return
        end
        if signWait then signWait.sign = signWait.sign or e end
    end)
end
local function tryWay(configID, nodeID, mem, order, i, done)
    local way = order[i]
    if not way then
        note('learn talent', string.format('%s still waiting after every way', tostring(nodeID)))
        if done then done(false) end
        return
    end
    local fn, arg, words = wayCall(way, configID, mem)
    if not fn then return tryWay(configID, nodeID, mem, order, i + 1, done) end
    local e = {}
    errWait = e
    talentCalling = true
    local ok, res = pcall(fn, arg)
    talentCalling = false
    local after = rawget(_G, 'C_Timer') and C_Timer.After
    local function judge()
        if errWait == e then errWait = nil end
        local w = waiting(configID)
        note('learn talent', string.format('%s way %s %s: sent %s; waiting after %s; error %s', tostring(nodeID), way,
                                           words, tostring(ok and res), tostring(w), tostring(e.err or 'none')))
        mem.ways = mem.ways or {}
        local rec = mem.ways[way] or {}
        mem.ways[way] = rec
        if w == true then
            rec.stuck = (rec.stuck or 0) + 1
            if mem.way == way then mem.way = nil end
            return tryWay(configID, nodeID, mem, order, i + 1, done)
        end
        if e.err then
            rec.err = (rec.err or 0) + 1
            if mem.way == way then mem.way = nil end
        else
            rec.ok, rec.err, rec.stuck = (rec.ok or 0) + 1, nil, nil
            if w == false then mem.way = way end                                       -- kept only on the game's word
        end
        if done then done(true, way) end
    end
    if after then after(Game.TALENT_SIGN, judge) else judge() end
end
local function awaitApply(configID, nodeID, mem, done)
    ensureWatch()
    local w = {node = nodeID}
    signWait = w
    local after = rawget(_G, 'C_Timer') and C_Timer.After
    local function look()
        if signWait == w then signWait = nil end
        local now = waiting(configID)
        if now == false then
            note('learn talent', string.format('%s applied by the purchase (%s; %s)', tostring(nodeID),
                                               ranksWords(nodeRanks(configID, nodeID)), tostring(w.sign or 'no sign')))
            if done then done(true, 'purchase') end
            return
        end
        if now == nil and w.sign then                                                  -- no waiting check: a sign stands for it
            note('learn talent', string.format('%s applied by the purchase (no waiting check; %s)', tostring(nodeID), w.sign))
            if done then done(true, 'purchase') end
            return
        end
        tryWay(configID, nodeID, mem, waysFor(mem), 1, done)
    end
    if after then after(Game.TALENT_SIGN, look) else look() end
end
-- TRAIN-19t: the commit his game's own Apply Changes makes, seen (never ours: talentCalling) and kept as the way
local hookedClass, hookedTraits                -- the game's calls as hooked (hooked again only if the game's changed)
function Game.watchTalentCommits(mem)
    if mem then talentMemFallback = mem end
    local hookfn = rawget(_G, 'hooksecurefunc')
    if type(hookfn) ~= 'function' then return end
    local function seen(fnName, arg)
        if talentCalling then return end
        local m = talentMemFallback
        local id, kind = num(arg), nil
        if arg == nil then kind = 'none'
        elseif id and id == activeID() then kind = 'active'
        elseif id and id == loadoutID() then kind = 'loadout'
        else kind = 'number' end
        local was = m.game
        m.game = {fn = fnName, arg = kind, id = id, at = Game.time()}
        if not (was and was.fn == fnName and was.arg == kind) then
            m.ways = m.ways or {}
            m.ways.game = nil                                                          -- a new way: tried afresh
            if m.way == 'game' then m.way = nil end
        end
        note('learn talent', string.format('his own apply: %s(%s %s)', fnName, kind, tostring(arg)))
    end
    local CT, TR = rawget(_G, 'C_ClassTalents'), rawget(_G, 'C_Traits')
    if type(CT) == 'table' and type(CT.CommitConfig) == 'function' and CT.CommitConfig ~= hookedClass then
        pcall(hookfn, CT, 'CommitConfig', function(arg) seen('class', arg) end)
        hookedClass = CT.CommitConfig
    end
    if type(TR) == 'table' and type(TR.CommitConfig) == 'function' and TR.CommitConfig ~= hookedTraits then
        pcall(hookfn, TR, 'CommitConfig', function(arg)
            local id = num(arg)
            if id and id == activeID() then seen('traits', arg) end                    -- his class talents only
        end)
        hookedTraits = TR.CommitConfig
    end
end
-- done(applied, way) is called when the point is applied (or still waits after every way); mem is the account's own
-- table of what was learned about the ways (TRAIN-19t)
function Game.learnTalent(configID, nodeID, mem, done)
    local TR = rawget(_G, 'C_Traits')
    if not (TR and TR.PurchaseRank and configID and nodeID) then return false, false, 'no PurchaseRank' end
    if Game.inCombat() then return false, false, 'in a fight' end
    mem = mem or talentMemFallback
    watchTalent()
    Game.watchTalentCommits(mem)
    local before = nodeRanks(configID, nodeID)
    talentCalling, talentBlocked = true, false
    local ok, bought = pcall(TR.PurchaseRank, configID, nodeID)
    talentCalling = false
    local now = nodeRanks(configID, nodeID)
    local w = waiting(configID)
    note('learn talent', string.format('%s bought %s; before %s; after %s; waiting %s; ways %s', tostring(nodeID),
                                       tostring(bought), ranksWords(before), ranksWords(now), tostring(w),
                                       table.concat(waysFor(mem), ' ')))
    if talentBlocked then return false, true, 'blocked' end
    if not ok then return false, false, tostring(bought) end
    if bought == false then return false, false, 'the rank was refused' end
    awaitApply(configID, nodeID, mem, done)                                            -- TRAIN-19t
    return true, false, nil
end

-- TRAIN-19p (12-12, Idlewood: "got some errors", 76 of "attempt to perform boolean test on a secret boolean value
-- (execution tainted by 'ForeverSquire')" from the gamepad bar's druid forms, and the stance bar and the action bar
-- layout blocked in fights): his Quick press on "Talent point free" opened the talent window from our code, so the game
-- loaded its talent and spellbook addon (Blizzard_PlayerSpells) inside our press and all it set up carried our name.
-- The addon never opens that window itself (it was Game.openTalents): a press that opens it clicks the game's own
-- talent button through the secure button (/click), as his own click would. The button's name, nil when this client
-- has none.
Game.TALENT_BUTTONS = {'PlayerSpellsMicroButton', 'TalentMicroButton'}
function Game.talentsButton()
    for _, name in ipairs(Game.TALENT_BUTTONS) do
        if type(rawget(_G, name)) == 'table' then return name end
    end
    return nil
end
-- TRAIN-19: the talent to take marked on the game's talent window (opened by his press) by a gold ring of ours: a frame
-- of our own laid over the game's button, nothing of the window changed. The ring goes when the button does (the window
-- closed). talentRing(nil) takes it away; it answers whether the button was found.
local ring
local function seen(f)
    local fn = f and (f.IsVisible or f.IsShown)
    return fn ~= nil and fn(f) == true
end
function Game.talentRing(nodeID)
    local f = rawget(_G, 'PlayerSpellsFrame')
    local tf = f and f.TalentsFrame
    local ok, b = pcall(function()
        return nodeID and tf and tf.GetTalentButtonByNodeID and tf:GetTalentButtonByNodeID(nodeID) or nil
    end)
    if not (ok and b and seen(f) and seen(b)) then
        if ring then ring:Hide() end
        return false
    end
    if not ring then
        ring = CreateFrame('Frame', nil, UIParent)
        ring:SetFrameStrata('DIALOG')
        local function edge(a, z, w, h)
            local t = ring:CreateTexture(nil, 'OVERLAY')
            t:SetColorTexture(1, 0.82, 0, 0.95)
            t:SetPoint(a)
            t:SetPoint(z)
            if w then t:SetWidth(w) else t:SetHeight(h) end
        end
        edge('TOPLEFT', 'TOPRIGHT', nil, 3)
        edge('BOTTOMLEFT', 'BOTTOMRIGHT', nil, 3)
        edge('TOPLEFT', 'BOTTOMLEFT', 3, nil)
        edge('TOPRIGHT', 'BOTTOMRIGHT', 3, nil)
        ring:SetScript('OnUpdate', function(self) if not seen(self.over) then self:Hide() end end)
    end
    ring.over = b
    ring:ClearAllPoints()
    ring:SetPoint('TOPLEFT', b, 'TOPLEFT', -5, 5)
    ring:SetPoint('BOTTOMRIGHT', b, 'BOTTOMRIGHT', 5, -5)
    ring:Show()
    return true
end

-- OTHER-21 (12-05: "will you look up all the different talent trees of the priest in wow forever, don't look at outside
-- sources"): a class's talents as Forever's own client tells them, through its talent preview (the trait calls
-- OneForAll's planner uses; any character can preview any class): each node's tree, place, ranks and the game's text at
-- each rank. A read-out: it changes no talent of his. nil and why when the client cannot.
function Game.talentTexts(token)
    local CT, TR, K = rawget(_G, 'C_ClassTalents'), rawget(_G, 'C_Traits'), rawget(_G, 'Constants')
    if not (CT and TR and CT.InitializeViewLoadout and CT.ViewLoadout and TR.GetConfigInfo and TR.GetTreeNodes
            and TR.GetNodeInfo and TR.GetEntryInfo and TR.GetDefinitionInfo and K and K.TraitConsts
            and K.TraitConsts.VIEW_TRAIT_CONFIG_ID) then
        return nil, 'this client has no talent preview'
    end
    if Game.inCombat() then return nil, 'in a fight' end
    token = tostring(token or ''):upper()
    local classID
    for id = 1, 13 do
        local _, file, cid = call('GetClassInfo', id)
        if file == token then classID = num(cid) or id end
    end
    if not classID then return nil, 'no class ' .. token end
    local specID = call('GetSpecializationInfoForClassID', classID, 1)
    if not specID then return nil, 'no spec for ' .. token end
    local ok, err = pcall(CT.InitializeViewLoadout, specID, 60)
    if not ok then return nil, tostring(err) end
    local ok2, res = pcall(CT.ViewLoadout, {})
    if not ok2 or res == false then return nil, 'the preview was refused' end
    local configID = K.TraitConsts.VIEW_TRAIT_CONFIG_ID
    local ci = TR.GetConfigInfo(configID)
    if not (ci and ci.treeIDs) then return nil, 'no trees' end
    local rows, missing = {}, 0
    for ti, treeID in ipairs(ci.treeIDs) do
        for _, nodeID in ipairs(TR.GetTreeNodes(treeID) or {}) do
            local ni = TR.GetNodeInfo(configID, nodeID)
            if ni and ni.isVisible ~= false and ni.posX then
                local entryID = ni.entryIDs and ni.entryIDs[1]
                local ei = entryID and TR.GetEntryInfo(configID, entryID)
                local di = ei and ei.definitionID and TR.GetDefinitionInfo(ei.definitionID)
                local sid = di and (di.spellID or di.overriddenSpellID)
                local texts = {}
                for r = 1, num(ni.maxRanks) or 1 do
                    local okd, d = pcall(TR.GetTraitDescription or function() end, entryID, r)
                    texts[r] = okd and str(d) or nil
                end
                if not texts[1] and sid then texts[1] = str((call('C_Spell.GetSpellDescription', sid))) end
                -- 12-05 (15 of 53 came back empty: the game had not loaded those spells yet): asked to load, read again
                if not texts[1] and sid then call('C_Spell.RequestLoadSpellData', sid); missing = missing + 1 end
                rows[#rows + 1] = {tree = ti, treeID = treeID, subTree = ni.subTreeID, node = nodeID, entry = entryID,
                    spell = sid, name = str(di and di.overrideName) or (sid and Game.spellName(sid)) or nil,
                    ranks = num(ni.maxRanks), x = num(ni.posX), y = num(ni.posY), texts = texts}
            end
        end
    end
    note('talent texts', token .. ' ' .. #rows)
    return {class = token, classID = classID, specID = specID, at = Game.time(),
            build = (select(2, call('GetBuildInfo'))), rows = rows, missing = missing}
end

-- GEAR-07: the spells that are the weapon skills (read on Tidwell 11-09 with IsPlayerSpell).
Game.WEAPON_SKILL_SPELLS = {[196] = 'One-Handed Axes', [197] = 'Two-Handed Axes', [198] = 'One-Handed Maces',
    [199] = 'Two-Handed Maces', [200] = 'Polearms', [201] = 'One-Handed Swords', [202] = 'Two-Handed Swords',
    [227] = 'Staves', [1180] = 'Daggers', [15590] = 'Fist Weapons', [264] = 'Bows', [266] = 'Guns',
    [5011] = 'Crossbows', [2567] = 'Thrown', [5009] = 'Wands', [674] = 'Dual Wield'}
-- The weapon skills he knows, {[skill] = true}; nothing while the client knows none yet (at login the spells may not be
-- in: unknown blocks nothing, "none" would block every weapon).
function Game.weaponSkills()
    local known, any = {}, false
    for id, name in pairs(Game.WEAPON_SKILL_SPELLS) do
        local yes = Game.knowsSpell and Game.knowsSpell(id)
        if yes == nil then yes = call('C_SpellBook.IsSpellKnown', id) end
        if yes then
            known[name] = true
            if name ~= 'Dual Wield' then any = true end
        end
    end
    return any and known or nil
end

-------------------------------------------------------------------------------------------------------- putting on
-- Q-ITEM-28a: the game's bind box ("Equipping this item will bind it to you") is up.
local BIND = {EQUIP_BIND = true, AUTOEQUIP_BIND = true, EQUIP_BIND_TRADEABLE = true, EQUIP_BIND_REFUNDABLE = true}
function Game.bindBoxUp()
    for i = 1, 4 do
        local f = rawget(_G, 'StaticPopup' .. i)
        if type(f) == 'table' and BIND[f.which or ''] and type(f.IsShown) == 'function' and f:IsShown() then return true end
    end
    return false
end
-- Q-ITEM-21, Q-ITEM-28: a piece put on as his hands do it, picked up from its bag slot and laid in the gear slot the Gear
-- module chose (the weaker ring, the hand it improves most), never by its link (a crafted piece's link carries its
-- maker) and never a use of the item (with a vendor open a use sells it, UI-41). Q-ITEM-28a: a piece that binds when
-- worn waits on the cursor while the game asks him, so the cursor is cleared only when no bind box rose. Only where the
-- client lacks EquipCursorItem, by the item's number. Never in a fight. Returns done, and 'bind' when the game asks him.
function Game.equipFromBag(bag, slot, invSlot)
    if Game.inCombat() then return false, 'in a fight' end
    note('equip', bag .. ':' .. slot .. ' to ' .. tostring(invSlot))
    if type(rawget(_G, 'EquipCursorItem')) ~= 'function' then
        local info = call('C_Container.GetContainerItemInfo', bag, slot)
        local id = type(info) == 'table' and info.itemID
        local CI = rawget(_G, 'C_Item')
        local equip = (type(CI) == 'table' and CI.EquipItemByName) or rawget(_G, 'EquipItemByName')
        if id and type(equip) == 'function' then pcall(equip, id, invSlot); return true end
        return false, 'this client cannot put it on'
    end
    call('ClearCursor')
    call('C_Container.PickupContainerItem', bag, slot)
    if not Game.cursorHas() then return false, 'it would not lift from its bag slot' end
    call('EquipCursorItem', invSlot)
    if Game.bindBoxUp() then return true, 'bind' end
    if Game.cursorHas() then
        call('ClearCursor')                                                         -- refused: back in its slot
        return false, 'the game refused it'
    end
    return true
end

-- UI-10, Q-ITEM-22 (his "yes", 11-29): the "Put on" press answers the game's bind box for the piece it just laid in its
-- slot: EquipPendingItem with the box's own slot (the event's, kept as the box's data; else the slot we equipped), then
-- the bind boxes hidden, as ArthasForever2's Game/ExecItems.lua did. Called only inside his click. Never in the gamepad
-- interface style (OTHER-14f: the bind box is his to answer there, Q-SEC-22). Returns done, or false and why.
function Game.answerBind(invSlot)
    if Game.gamepad() then return false, 'gamepad interface style' end
    local box
    for i = 1, 4 do
        local f = rawget(_G, 'StaticPopup' .. i)
        if type(f) == 'table' and BIND[f.which or ''] and type(f.IsShown) == 'function' and f:IsShown() then box = f; break end
    end
    if not box then return false, 'no bind box' end
    local accept = rawget(_G, 'EquipPendingItem')
    if type(accept) ~= 'function' then return false, 'this client has no EquipPendingItem' end
    local slot = tonumber(box.data) or invSlot
    note('bind answered', slot)
    local ok = pcall(accept, slot)
    -- UI-10b (11-30 later: "equipping items now make my spell bars look like this and it doesn't actually equip it"): an
    -- answer the game did not take leaves the piece on the cursor; then the box stays up for his own Okay, never hidden
    -- with the piece still in hand
    if ok and Game.cursorHas() then
        note('bind answer not taken', slot)
        return false, 'the game kept it on the cursor: its box is yours to answer'
    end
    local hide = rawget(_G, 'StaticPopup_Hide')
    if type(hide) == 'function' then
        for which in pairs(BIND) do pcall(hide, which) end
    end
    return ok, (not ok) and 'EquipPendingItem failed' or nil
end

-- UI-10a: the bind box's life, for Send debug: each show and hide of a bind box (and the code that hid it), each pending
-- equip answered or cancelled and by what, each equip call and who made it, and a cursor clear or a hide while a box is
-- up; each goes to the recorder and to `fn (what, detail)`. Installed once; hooks only (hooksecurefunc and HookScript:
-- nothing of the game's own is replaced).
local function caller()
    local ds = rawget(_G, 'debugstack')
    if type(ds) ~= 'function' then return '?' end
    local ok, s = pcall(ds, 2, 12, 0)
    if not ok or type(s) ~= 'string' then return '?' end
    for addon, file, line in s:gmatch('AddOns[/\\]([^/\\]+)[/\\]([^:%]"]+)[:"%]]*(%d*)') do
        if not (addon == FS.name and file:find('GameGear', 1, true)) then
            return addon .. '/' .. file .. (line ~= '' and (':' .. line) or '')
        end
    end
    return 'the game'
end
local traced = false
function Game.traceBind(fn)
    if traced then return end
    traced = true
    local hookfn = rawget(_G, 'hooksecurefunc')
    local function tell(what, detail)
        note('bind ' .. what, detail)
        if fn then pcall(fn, what, detail) end
    end
    for i = 1, 4 do
        local f = rawget(_G, 'StaticPopup' .. i)
        if type(f) == 'table' and type(f.HookScript) == 'function' then
            pcall(f.HookScript, f, 'OnShow', function(self) if BIND[self.which or ''] then tell('box shown', self.which) end end)
            pcall(f.HookScript, f, 'OnHide', function(self) if BIND[self.which or ''] then tell('box hidden', 'by ' .. caller()) end end)
        end
    end
    if type(hookfn) ~= 'function' then return end
    local function hook(host, name, label, onlyUp)
        host = host or _G
        if type(host) == 'table' and type(rawget(host, name)) == 'function' then
            pcall(hookfn, host, name, function(x)
                if onlyUp and not Game.bindBoxUp() then return end
                tell(label, tostring(x) .. ' by ' .. caller())
            end)
        end
    end
    hook(nil, 'EquipPendingItem', 'answered (EquipPendingItem)')
    hook(nil, 'CancelPendingEquip', 'cancelled (CancelPendingEquip)')
    hook(nil, 'EquipCursorItem', 'equip call (EquipCursorItem)')
    hook(nil, 'EquipItemByName', 'equip call (EquipItemByName)')
    hook(rawget(_G, 'C_Item'), 'EquipItemByName', 'equip call (C_Item.EquipItemByName)')
    hook(nil, 'ClearCursor', 'cursor cleared with the box up', true)
    hook(nil, 'StaticPopup_Hide', 'StaticPopup_Hide with the box up', true)
    hook(rawget(_G, 'C_Container'), 'SortBags', 'bags sorted')
end

----------------------------------------------------------------------------------------------------------- trainer
-- Q-SPELL-01: on this client GetTrainerServiceInfo(i) answers (name, category, icon), elsewhere (name, rank, category):
-- the category is found by its value among the 2nd and 3rd answers. Level from GetTrainerServiceLevelReq, cost from
-- GetTrainerServiceCost (one value only: Forever answers (cost, flag), and a second argument is tonumber's base).
local CATEGORIES = {available = true, unavailable = true, used = true, header = true}
function Game.trainerServices()
    local out = {}
    for i = 1, (num((call('GetNumTrainerServices'))) or 0) do
        local name, a2, a3 = call('GetTrainerServiceInfo', i)
        local cat = (CATEGORIES[a2 or ''] and a2) or (CATEGORIES[a3 or ''] and a3) or nil
        name = str(name)
        if name and cat ~= 'header' then
            out[#out + 1] = {index = i, name = name, category = cat, level = num((call('GetTrainerServiceLevelReq', i))) or 0,
                             cost = tonumber((call('GetTrainerServiceCost', i))) or 0}
        end
    end
    return out
end
-- Q-SPELL-05: a profession trainer says so; class, pet, riding and weapon trainers do not.
function Game.tradeskillTrainer() return call('IsTradeskillTrainer') and true or false end
-- Q-SPELL-06a (12-01, his pet trainer: "ADDON_ACTION_FORBIDDEN ... tried to call the protected function" from a To do
-- press): on Forever BuyTrainerService is the game's own; the addon never calls it. The trainer's own Train button buys
-- the lesson the window has selected; a secure /click of it is the way (TRAIN-05a), read here: the button shown, the
-- lesson selected.
Game.TRAIN_BUTTONS = {'ClassTrainerTrainButton', 'TrainerFrameTrainButton'}
function Game.trainButton()
    for _, n in ipairs(Game.TRAIN_BUTTONS) do
        local b = rawget(_G, n)
        if type(b) == 'table' and type(b.IsShown) == 'function' then
            local ok, v = pcall(b.IsShown, b)
            if ok and v then return n end
        end
    end
    return nil
end
function Game.trainerSelected() return num((call('GetTrainerSelectionIndex'))) end
function Game.buyTrainerService(i) note('train (not called: the game\'s own)', i); return false end
-- TRAIN-05c (12-09: "it used to be able to train at professions trainers ... you hit the todo and it learns what you
-- wanted me to learn"): at a profession trainer his press buys the lesson, as it did before 12-01 (Q-SPELL-06a's block was
-- read at his pet trainer). Whether Forever lets it is read from the game itself, as TRAIN-19's talents: a block for
-- ForeverSquire during the call says it wants his own click on Train (the game's popup put away). Returns done, blocked;
-- a block is told to the bus ('Game.lessonBlocked') so it is never tried again.
function Game.buyCraftLesson(i)
    local buy = rawget(_G, 'BuyTrainerService')
    if type(buy) ~= 'function' or not i or not Game.tradeskillTrainer() then return false, false end
    if Game.inCombat() then return false, false end
    watchTalent()
    talentCalling, talentBlocked = true, false
    local ok = pcall(buy, i)
    talentCalling = false
    note('train', i)
    if talentBlocked then
        FS.bus.publish('Game.lessonBlocked', i)
        return false, true
    end
    return ok == true, false
end
function Game.trainerShown()
    for _, name in ipairs({'ClassTrainerFrame', 'TrainerFrame'}) do
        local f = rawget(_G, name)
        if type(f) == 'table' and type(f.IsShown) == 'function' then
            local ok, v = pcall(f.IsShown, f)
            if ok and v then return true end
        end
    end
    return nil
end
