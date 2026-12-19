-- The fake game's party, addon messages, instances and calendar, for step 13's tests (squire/spec/party.md). Loaded
-- after fakegame.lua; it adds to the fake and never changes what fakegame.lua's own tests rely on.

------------------------------------------------------------------------------------------------- addon messages
-- What his copy sent: fake.addonSent = {{prefix, text, channel}}; fake.throttle = n makes the next n sends come back
-- held for going too fast (the game's own answer); fake.prefixes = the registered ones.
fake.addonSent, fake.prefixes, fake.throttle = {}, {}, 0
Enum.SendAddonMessageResult = {Success = 0, InvalidPrefix = 1, InvalidMessage = 2, AddonMessageThrottle = 3,
                               InvalidChatType = 4, NotInGroup = 5, ChannelThrottle = 8, GeneralError = 9}
C_ChatInfo = {
    RegisterAddonMessagePrefix = function(prefix) fake.prefixes[prefix] = true; return true end,
    SendAddonMessage = function(prefix, text, channel)
        if not fake.prefixes[prefix] then return Enum.SendAddonMessageResult.InvalidPrefix end
        if #text > 255 then error('addon message over 255 letters: ' .. #text) end
        if not fake.me.group then return Enum.SendAddonMessageResult.NotInGroup end
        if fake.throttle > 0 then fake.throttle = fake.throttle - 1; return Enum.SendAddonMessageResult.AddonMessageThrottle end
        fake.addonSent[#fake.addonSent + 1] = {prefix, text, channel}
        return Enum.SendAddonMessageResult.Success
    end,
}

---------------------------------------------------------------------------------------------------------- the group
-- fake.joinParty('Lenna', 'Marvel', {level, class = {'Hunter', 'HUNTER', 3}, race = {...}, leader, pos = {map, x, y}})
-- puts her in party1; fake.leaveParty() ends the party.
function fake.joinParty(first, last, opts)
    opts = opts or {}
    fake.me.group = true
    fake.units.party1 = {name = first, last = last, level = opts.level or 20, player = true, friend = true,
                         class = opts.class or {'Hunter', 'HUNTER', 3}, race = opts.race or {'Night Elf', 'NightElf', 4},
                         leader = opts.leader, pos = opts.pos}
end
function fake.leaveParty()
    fake.me.group = false
    fake.units.party1 = nil
end
function IsInRaid() return fake.me.raid or false end
function UnitIsGroupLeader(u)
    if u == 'player' then return fake.me.leader or false end
    local x = fake.units[u]
    return x and x.leader or false
end
function UnitIsConnected(u) local x = fake.units[u]; return x == nil or x.online ~= false end
function UnitIsUnit(a, b) return a == b end
local unitName = UnitName
function UnitName(unit)
    local u = unit ~= 'player' and fake.units[unit]
    if u then return u.name, u.last end
    return unitName(unit)
end
function UnitClass(unit)
    local u = unit and unit ~= 'player' and fake.units[unit]
    if u and u.class then return unpack(u.class) end
    return unpack(fake.me.class)
end
function UnitRace(unit)
    local u = unit and unit ~= 'player' and fake.units[unit]
    if u and u.race then return unpack(u.race) end
    return unpack(fake.me.race)
end
-- a party member's spot: fake.units.party1.pos = {map, x, y} (0..1)
local bestMap, mapPos = C_Map.GetBestMapForUnit, C_Map.GetPlayerMapPosition
C_Map.GetBestMapForUnit = function(unit)
    if unit ~= 'player' then local u = fake.units[unit]; return u and u.pos and u.pos.map end
    return bestMap(unit)
end
C_Map.GetPlayerMapPosition = function(map, unit)
    if unit ~= 'player' then
        local u = fake.units[unit]
        if u and u.pos and u.pos.map == map then return {GetXY = function() return u.pos.x, u.pos.y end} end
        return nil
    end
    return mapPos(map, unit)
end
function UnitPosition() return nil end

------------------------------------------------------------------------------------------------- sharing a quest
-- fake.pushable[id] = false: the game says it cannot be shared; a share goes to fake.acts as {'share', id}.
fake.pushable = {}
C_QuestLog.IsPushableQuest = function(id) return fake.pushable[id] ~= false end
C_QuestLog.SetSelectedQuest = function(id) fake.selectedQuest = id end
function SelectQuestLogEntry(i) fake.selectedIndex = i end
function QuestLogPushQuest() table.insert(fake.acts, {'share', fake.selectedQuest}) end

-------------------------------------------------------------------------------------------------------- instances
-- fake.instanceInfo = {name, id} while fake.instance is set
function GetInstanceInfo()
    local i = fake.instanceInfo or {}
    return i.name, fake.instance, nil, nil, nil, nil, nil, i.id
end

-------------------------------------------------------------------------------------------------------- the calendar
-- fake.calendar = {[month offset] = {numDays, days = {[day] = {{calendarType, title, startTime, endTime}}}}};
-- fake.realmClock = {year, month, monthDay, hour, minute}; fake.calendarAsked counts OpenCalendar.
fake.calendar, fake.calendarAsked = {}, 0
C_Calendar = {
    OpenCalendar = function() fake.calendarAsked = fake.calendarAsked + 1 end,
    GetMonthInfo = function(offset) local m = fake.calendar[offset]; return {numDays = m and m.numDays or 30} end,
    GetNumDayEvents = function(offset, day)
        local m = fake.calendar[offset]
        return m and m.days and m.days[day] and #m.days[day] or 0
    end,
    GetDayEvent = function(offset, day, i) return fake.calendar[offset].days[day][i] end,
    SetAbsMonth = function() error('the calendar month is never moved (Q-EVT-15)') end,
}
C_DateAndTime = {GetCurrentCalendarTime = function() return fake.realmClock end}
function GetGameTime() if fake.realmClock then return fake.realmClock.hour, fake.realmClock.minute end end
CalendarFrame = {IsShown = function() return fake.windows.calendar == true end}

-- QUEST-40c: following. FollowUnit starts following (AUTOFOLLOW_BEGIN) unless fake.followNeedsClick and no press is
-- under way (fake.inClick): then the game blocks it, as Forever may (ADDON_ACTION_FORBIDDEN naming the addon).
-- fake.stopFollow() ends it (AUTOFOLLOW_END).
function FollowUnit(unit)
    fake.acts[#fake.acts + 1] = {'follow', unit}
    if fake.followNeedsClick and not fake.inClick then
        fake.fire('ADDON_ACTION_FORBIDDEN', 'ForeverSquire', 'FollowUnit()')
        return
    end
    fake.following = unit
    local u = fake.units[unit]
    fake.fire('AUTOFOLLOW_BEGIN', u and u.name or unit)
end
function fake.stopFollow()
    fake.following = nil
    fake.fire('AUTOFOLLOW_END')
end
