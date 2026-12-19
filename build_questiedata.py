#!/usr/bin/env python3
"""Builds AddOns/ArthasForever2/Data/QuestieData.lua from QuestieDB, the database Questie reads, in its WoW: Forever
build (the player, 11-23: "whoa, i didn't know questieDB was still installed! ... YES, USE IT FOR EVERYTHING, take FULL
ADVANTAGE OF EVERYTHING YOU CAN"; "if what we are using is old or questionable replace it with Queste").

QuestieDB (GPL-3.0; data: Muehe, TheCrux (BreakBB), Drejjmit, Dyaxler, Cheeq, TechnoHunter, Yttrium and others) keeps
its data baked into its .toc as CBOR rows (base64, the id lists zlib-compressed), read in the game through
C_AddOns.GetAddOnMetadata and C_EncodingUtil. Here its own Lua runs in lupa with those few client functions supplied
from Python, so every read goes through its own decoder and its own Forever corrections, never a copy of them.

What is kept (stage 1, 11-23): every NPC friendly to a player side ("A", "H", "AH") with a spawn: its name, its title
(the subname: "Mining Trainer", "Trade Supplies"), the side, where it stands (the client's uiMapID, x, y in percent;
the zone of most spawns first), its service flags in our own bits (Q.FLAG below) and the quests it starts and ends.

Stage 2 (11-24, RULES.md QUEST-05, QUEST-17a): every quest open to an Alliance character, the mobs and objects those
quests use (their spawns gathered into at most SPOTS_KEEP spots a map), the items they need, give or start with with
their droppers and vendors, the zones' maps, the dungeons, and each zone's stories (its longest chains, the finale the
last step). Records are written as strings the addon unpacks only when first asked for (Core/QuestData.lua).

Run: python build_questiedata.py [QuestieDB folder]   (default: the game's AddOns/QuestieDB)
"""
import base64
import hashlib
import math
import datetime
import struct
import sys
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parent
OUT = ROOT / 'AddOns' / 'ArthasForever2' / 'Data' / 'QuestieData.lua'
DEFAULT = Path(r'C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\QuestieDB')

# Our own service bits (the addon reads these, whatever QuestieDB's expansion numbers them).
FLAG = {'VENDOR': 1, 'TRAINER': 2, 'REPAIR': 4, 'FLIGHT_MASTER': 8, 'INNKEEPER': 16, 'BANKER': 32, 'AUCTIONEER': 64,
        'STABLEMASTER': 128, 'QUEST_GIVER': 256}

STUBS = r'''
GetLocale = function() return 'enUS' end
GetBuildInfo = function() return '1.15.0', '00000', 'Nov 14 2023', 11500 end
WOW_PROJECT_ID = 2; WOW_PROJECT_CLASSIC = 2; WOW_PROJECT_MAINLINE = 1
CreateFrame = function() local f = {}; setmetatable(f, {__index = function() return function() end end}); return f end
UnitFactionGroup = function() return 'Alliance', 'Alliance' end
UnitRace = function() return 'Human', 'Human', 1 end
UnitClass = function() return 'Warrior', 'WARRIOR', 1 end
UnitClassBase = function() return 'WARRIOR', 1 end
UnitLevel = function() return 60 end
UnitName = function() return 'Builder' end
GetRealmName = function() return 'Forever' end
IsAddOnLoaded = function() return false end
C_AddOns.IsAddOnLoaded = function() return false end
GetQuestsCompleted = function() return {} end
C_QuestLog = {IsQuestFlaggedCompleted = function() return false end}
IsQuestFlaggedCompleted = function() return false end
GetServerTime = os.time; GetTime = function() return 0 end
time = os.time; date = os.date
tinsert = table.insert; tremove = table.remove
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
strtrim = function(s) return (s:gsub('^%s+', ''):gsub('%s+$', '')) end
QDB_NS = {}
'''


class CBOR:
    """A small CBOR reader: what QuestieDB's rows hold (integers, strings, arrays, maps, floats, true/false/null)."""
    def __init__(self, b):
        self.b, self.i = b, 0

    def uint(self, info):
        if info < 24:
            return info
        n = {24: 1, 25: 2, 26: 4, 27: 8}[info]
        v = int.from_bytes(self.b[self.i:self.i + n], 'big')
        self.i += n
        return v

    def item(self):
        ib = self.b[self.i]
        self.i += 1
        major, info = ib >> 5, ib & 31
        if major == 0:
            return self.uint(info)
        if major == 1:
            return -1 - self.uint(info)
        if major in (2, 3):
            n = self.uint(info)
            v = self.b[self.i:self.i + n]
            self.i += n
            return bytes(v)
        if major == 4:
            return [self.item() for _ in range(self.uint(info))]
        if major == 5:
            out = {}
            for _ in range(self.uint(info)):
                k = self.item()
                out[k] = self.item()
            return out
        if major == 6:
            self.uint(info)
            return self.item()
        if info == 20:
            return False
        if info == 21:
            return True
        if info in (22, 23):
            return None
        fmt, n = {25: ('>e', 2), 26: ('>f', 4), 27: ('>d', 8)}[info]
        v = struct.unpack(fmt, self.b[self.i:self.i + n])[0]
        self.i += n
        return v


def read_toc(folder):
    meta, files = {}, []
    toc = next(folder.glob('QuestieDB_*.toc'))
    with open(toc, encoding='utf-8', errors='replace') as f:
        for line in f:
            line = line.rstrip('\r\n')
            if line.startswith('## '):
                k, _, v = line[3:].partition(':')
                meta[k.strip()] = v.strip()
            elif line.strip() and not line.startswith('#'):
                files.append(line.strip())
    return meta, files


KEPT = ROOT / 'sources' / 'QuestieDB'      # DATA-20: the files a build reads, kept with every rebuild


def source_files(folder):
    """DATA-20: every file a build reads: the toc (its data rows) and the Lua it lists."""
    folder = Path(folder)
    _, files = read_toc(folder)
    return [next(folder.glob('QuestieDB_*.toc'))] + [folder / rel.replace('\\', '/') for rel in files]


def source_stamp(folder):
    """DATA-20: 'QuestieDB <version> (<fingerprint of the files read>)'."""
    meta, _ = read_toc(Path(folder))
    h = hashlib.sha1()
    for f in source_files(folder):
        h.update(f.relative_to(folder).as_posix().encode())
        h.update(f.read_bytes())
    return f"QuestieDB {meta.get('Version', '?')} ({h.hexdigest()[:12]})"


def load(folder):
    """QuestieDB's own Lua, loaded as the game would, with the client's decoders from Python."""
    from lupa.lua51 import LuaRuntime
    meta, files = read_toc(folder)
    lua = LuaRuntime(unpack_returned_tuples=True, encoding=None)
    G = lua.globals()

    def to_lua(v):
        if isinstance(v, list):
            t = lua.table()
            for i, x in enumerate(v, 1):
                t[i] = to_lua(x)
            return t
        if isinstance(v, dict):
            t = lua.table()
            for k, x in v.items():
                t[k] = to_lua(x)
            return t
        return v

    lua.execute('C_AddOns = {}; C_EncodingUtil = {}')
    G.C_AddOns.GetAddOnMetadata = lambda addon, key: (meta.get(key.decode() if isinstance(key, bytes) else key) or '').encode() or None
    G.C_EncodingUtil.DecodeBase64 = lambda s: base64.b64decode(bytes(s))
    G.C_EncodingUtil.DecompressString = lambda s, method=None: zlib.decompress(bytes(s))
    G.C_EncodingUtil.DeserializeCBOR = lambda s: to_lua(CBOR(bytes(s)).item())
    lua.execute(STUBS)
    for rel in files:
        path = (folder / rel.replace('\\', '/')).as_posix()
        lua.eval(f'function() return assert(loadfile("{path}")) end')()(b'QuestieDB', G.QDB_NS)
    return lua, meta


EXTRACT = r'''
local flags = LibQuestieDB.Enum.npcFlags or {}
local ours = ...
local zones = LibQuestieDB.Support.Get('ZoneDB').private
local map = assert(loadstring(zones.areaIdToUiMapId))()
local over = zones.areaIdToUiMapIdOverride and assert(loadstring(zones.areaIdToUiMapIdOverride))() or {}
for k, v in pairs(over) do map[k] = v end
local N = NpcDB
local out = {}
for _, id in ipairs(N.GetAllIds()) do
    local side = N.friendlyToFaction(id)
    local spawns = side and N.spawns(id)
    if spawns then
        -- the zone of most spawns, its first spot
        local bestZone, bestN
        for z, list in pairs(spawns) do
            if type(list) == 'table' and #list > 0 and (map[z] or 0) > 0 and (not bestN or #list > bestN) then bestZone, bestN = z, #list end
        end
        local spot = bestZone and spawns[bestZone][1]
        if spot and spot[1] and spot[2] then
            local f, bits = N.npcFlags(id) or 0, 0
            for name, bit in pairs(ours) do
                local v = flags[name]
                if v and v > 0 and math.floor(f / v) % 2 == 1 then bits = bits + bit end
            end
            local starts, ends = N.questStarts(id), N.questEnds(id)
            out[#out + 1] = {id, N.name(id) or '', N.subName(id) or '', side, map[bestZone], spot[1], spot[2], bits,
                starts and #starts > 0 and starts or nil, ends and #ends > 0 and ends or nil}
        end
    end
end
return out
'''



# QUEST-05b: every mailbox QuestieDB knows, {object, uiMap, x, y, area} (Forever's build: its new zones, its remade
# capitals); compare_questie.py compares them with the guide's.
MAILBOXES = r'''
local zones = LibQuestieDB.Support.Get('ZoneDB').private
local map = assert(loadstring(zones.areaIdToUiMapId))()
local over = zones.areaIdToUiMapIdOverride and assert(loadstring(zones.areaIdToUiMapIdOverride))() or {}
for k, v in pairs(over) do map[k] = v end
local O = ObjectDB
local out = {}
for _, id in ipairs(O.GetAllIds()) do
    if O.name(id) == 'Mailbox' then
        for z, list in pairs(O.spawns(id) or {}) do
            local m = map[z]
            for _, p in ipairs(type(list) == 'table' and list or {}) do
                if m and m > 0 and p[1] and p[1] >= 0 then out[#out + 1] = {id, m, p[1], p[2], z} end
            end
        end
    end
end
return out
'''
MAIL_SAME = 1.5                       # percent: two of its mailbox spots this close are one box (QUEST-05b)


def mailboxes(lua):
    rows = lua.execute(MAILBOXES)
    boxes = []
    for i in range(1, len(rows) + 1):
        r = rows[i]
        m, x, y = int(r[2]), round(float(r[3]), 2), round(float(r[4]), 2)
        if not any(b[0] == m and math.hypot(b[1] - x, b[2] - y) <= MAIL_SAME for b in boxes):
            boxes.append((m, x, y))
    return sorted(boxes)


# DATA-32 (12-14, Grimsby sent to Highlord Bolvar for Exploring the Alliance, a Skyborne quest: "not here, the quest is
# not here"): Forever's own Alliance race, Skyborne (race 95), is bit 32 in QuestieDB's race lists (its
# src/corrections/enum/expansions.lua raceMaskById, from Forever's ChrRaces), never 2^(race - 1). A quest only Skyborne
# take was left out here, so the planner knew nothing of it but its giver's list, and one taken by Farstride was led to
# every character of his.
SKYBORNE_ALLIANCE = 4294967296
CLASSIC_ALLIANCE = 1 + 4 + 8 + 64     # Human, Dwarf, Night Elf, Gnome
ALLIANCE_RACES = (1, 4, 8, 64, SKYBORNE_ALLIANCE)   # the race bits of a quest open to Alliance
# QUEST-20d (12-07, Loch Modan's 35 Forest Lurkers kept as 8 squares of 2 or 3, the arrow sent to a square of 2 while he
# stood among the rest): finer squares and more of them (was: 8 squares of 4%)
SPOTS_KEEP = 40                       # spots kept per mob or object per map (ours)
SPOT_GRID = 2.0                       # percent: spawns within one 2% square are one spot
MANY_DROPPERS = 40                    # an item more mobs drop than this is a common drop: its droppers are not listed
STORY_MIN = 4                         # QUEST-17a: a chain of 4 steps or more is a story (else a zone's longest 3-step one)
STORIES_KEEP = 4                      # stories kept per zone (ours)

EXTRACT_QUESTS = r"""
local Q, N, O, I = QuestDB, NpcDB, ObjectDB, ItemDB
local XP = (LibQuestieDB.Support.Get('QuestXP') or {}).db or {}
local many = ...
local function hasbit(v, b) return math.floor(v / b) % 2 == 1 end
local function ally(r)
  if not r or r == 0 then return true end
  for _, b in ipairs({1, 4, 8, 64, 4294967296}) do if hasbit(r, b) then return true end end   -- DATA-32: Skyborne
  return false
end
local function ids(t)
  if type(t) ~= 'table' then return '' end
  local out = {}
  for _, e in ipairs(t) do
    local v = type(e) == 'table' and e[1] or e
    if type(v) == 'number' then out[#out + 1] = string.format('%d', v) end
  end
  return table.concat(out, ',')
end
local function n0(v) if type(v) == 'number' then return string.format('%.0f', v) end return '0' end
local function idsOr(v) if type(v) == 'number' then return string.format('%.0f', v) end return ids(v) end
local function clean(v) return (tostring(v or ''):gsub('[|\n^]', ' ')) end
local function spawnStr(sp)
  if type(sp) ~= 'table' then return '' end
  local zones = {}
  for z, pts in pairs(sp) do
    if type(pts) == 'table' then
      local p = {}
      for _, pt in ipairs(pts) do
        if type(pt) == 'table' and type(pt[1]) == 'number' and type(pt[2]) == 'number' then
          p[#p + 1] = string.format('%.1f,%.1f', pt[1], pt[2])
        end
      end
      if #p > 0 then zones[#zones + 1] = string.format('%d', z) .. ':' .. table.concat(p, ';') end
    end
  end
  return table.concat(zones, '/')
end
local mobs, objs, items = {}, {}, {}
local lines = {}
for _, id in ipairs(Q.GetAllIds()) do
  if ally(Q.requiredRaces(id)) then
    local o = Q.objectives(id) or {}
    local sb, fb = Q.startedBy(id) or {}, Q.finishedBy(id) or {}
    for _, e in ipairs(o[1] or {}) do if type(e[1]) == 'number' then mobs[e[1]] = true end end
    for _, e in ipairs(o[2] or {}) do if type(e[1]) == 'number' then objs[e[1]] = true end end
    for _, e in ipairs(o[3] or {}) do if type(e[1]) == 'number' then items[e[1]] = true end end
    local kc = {}
    for _, e in ipairs(o[5] or {}) do
      local list = {}
      for _, m in ipairs(e[1] or {}) do mobs[m] = true; list[#list + 1] = string.format('%d', m) end
      kc[#kc + 1] = n0(e[2]) .. ':' .. table.concat(list, '+')
    end
    for _, m in ipairs(sb[2] or {}) do objs[m] = true end
    for _, m in ipairs(fb[2] or {}) do objs[m] = true end
    for _, m in ipairs(sb[3] or {}) do items[m] = true end
    local src = Q.sourceItemId(id)
    if type(src) == 'number' and src > 0 then items[src] = true else src = nil end
    local rs = Q.requiredSourceItems(id)
    for _, m in ipairs(rs or {}) do items[m] = true end
    local sk = Q.requiredSkill(id)
    local te = Q.triggerEnd(id)
    local trig = ''
    if type(te) == 'table' and type(te[2]) == 'table' then
      for z, pts in pairs(te[2]) do
        local p = type(pts) == 'table' and pts[1]
        if type(p) == 'table' and p[1] then trig = clean(te[1]) .. '^' .. n0(z) .. '^' .. p[1] .. '^' .. p[2]; break end
      end
    end
    local rep = Q.requiredMinRep(id)
    local x = XP[id]
    lines[#lines + 1] = table.concat({'Q', n0(id), clean(Q.name(id)), n0(Q.questLevel(id)), n0(Q.requiredLevel(id)),
      n0(Q.requiredRaces(id)), n0(Q.requiredClasses(id)), n0(Q.zoneOrSort(id)), x and n0(x[2]) or '0',
      n0(Q.specialFlags(id)), n0(Q.questFlags(id)),
      ids(sb[1]), ids(sb[2]), ids(sb[3]), ids(fb[1]), ids(fb[2]),
      ids(o[1]), ids(o[2]), ids(o[3]), table.concat(kc, ','),
      ids(Q.preQuestSingle(id)), ids(Q.preQuestGroup(id)), n0(Q.nextQuestInChain(id)), ids(Q.exclusiveTo(id)),
      ids(Q.breadcrumbs(id)), n0(Q.breadcrumbForQuestId(id)), src and n0(src) or '0', ids(rs),
      type(sk) == 'table' and (n0(sk[1]) .. ':' .. n0(sk[2])) or '', trig,
      ids(Q.childQuests(id)), n0(Q.parentQuest(id)),
      type(rep) == 'table' and (n0(rep[1]) .. ':' .. n0(rep[2])) or '',
      (function() local m = Q.requiredMaxRep(id); return type(m) == 'table' and (n0(m[1]) .. ':' .. n0(m[2])) or '' end)(),
      n0(Q.requiredMaxLevel(id)), idsOr(Q.disabledByQuest(id)), idsOr(Q.availableUntilCompleted(id)),
      idsOr(Q.availableStartingWith(id)), n0(Q.requiredSpell(id)), n0(Q.requiredSpecialization(id)),
      (function() local t = Q.objectivesText and Q.objectivesText(id); if type(t) ~= 'table' then return '' end
        local o = {}; for _, v in ipairs(t) do o[#o + 1] = clean(v) end; return table.concat(o, ' ~ ') end)(),
      -- QUEST-14b: the reputation it gives, "faction:value;..."
      (function() local r = Q.reputationReward and Q.reputationReward(id); if type(r) ~= 'table' then return '' end
        local o = {}; for _, v in ipairs(r) do if type(v) == 'table' and v[1] then o[#o + 1] = n0(v[1]) .. ':' .. n0(v[2]) end end
        return table.concat(o, ';') end)()}, '|')
  end
end
for it in pairs(items) do
  local nd, od = I.npcDrops(it) or {}, I.objectDrops(it) or {}
  local common = #nd > many
  if not common then for _, m in ipairs(nd) do mobs[m] = true end end
  for _, m in ipairs(od) do objs[m] = true end
  lines[#lines + 1] = table.concat({'I', n0(it), clean(I.name(it)), n0(I.class(it)), common and '' or ids(nd),
    common and '1' or '0', ids(od), ids(I.itemDrops(it)), ids(I.vendors(it)), n0(I.startQuest(it))}, '|')
end
for m in pairs(mobs) do
  if N.name(m) then
    lines[#lines + 1] = table.concat({'M', n0(m), clean(N.name(m)), n0(N.minLevel(m)), n0(N.maxLevel(m)), n0(N.rank(m)),
      spawnStr(N.spawns(m))}, '|')
  end
end
for m in pairs(objs) do
  if O.name(m) then
    lines[#lines + 1] = table.concat({'O', n0(m), clean(O.name(m)), spawnStr(O.spawns(m))}, '|')
  end
end
local Z = LibQuestieDB.Support.Get('ZoneDB').private
local map = assert(loadstring(Z.areaIdToUiMapId))()
local over = Z.areaIdToUiMapIdOverride and assert(loadstring(Z.areaIdToUiMapIdOverride))() or {}
for k, v in pairs(over) do map[k] = v end
for area, ui in pairs(map) do
  if type(ui) == 'number' and ui > 0 then lines[#lines + 1] = 'Z|' .. n0(area) .. '|' .. n0(ui) end
end
local ok, ZM = pcall(function() return QuestieLoader:ImportModule('ZoneDB') end)
local ZS = (ok and ZM) or LibQuestieDB.Support.Get('ZoneDB')
for _, zids in ipairs({ZS and ZS.zoneIDs, ZS and ZS.private and ZS.private.zoneIDs}) do
  if type(zids) == 'table' then
    for name, area in pairs(zids) do
      if type(area) == 'number' then lines[#lines + 1] = 'N|' .. n0(area) .. '|' .. clean(name) end
    end
  end
end
for area, d in pairs(Z.dungeons or {}) do
  local ents = {}
  for _, e in ipairs(d[4] or {}) do
    if type(e) == 'table' and e[1] then ents[#ents + 1] = n0(e[1]) .. ':' .. e[2] .. ':' .. e[3] end
  end
  lines[#lines + 1] = table.concat({'D', n0(area), clean(d[1]), ids(d[2]), n0(d[3]), table.concat(ents, ',')}, '|')
end
return table.concat(lines, '\n')
"""


def _ints(s):
    """A list of ids; 0 is no id (QuestieDB answers 0 for a field a quest has not)."""
    return [int(x) for x in s.split(',') if x and x.lstrip('-').isdigit() and int(x) != 0]


def _spots(spawn, uimap):
    """'zone:x,y;x,y/zone:...' -> {map: [(x, y, n), ...]}: spawns within one SPOT_GRID square are one spot (their
    middle), the SPOTS_KEEP with the most spawns kept. Maps are the client's uiMapID; an area with none is -area."""
    out = {}
    for part in spawn.split('/') if spawn else []:
        z, _, pts = part.partition(':')
        if not z:
            continue
        area = int(z)
        key = uimap.get(area) or -area
        cells = {}
        for p in pts.split(';'):
            if ',' not in p:
                continue
            x, y = (float(v) for v in p.split(','))
            c = cells.setdefault((int(x // SPOT_GRID), int(y // SPOT_GRID)), [0.0, 0.0, 0])
            c[0] += x
            c[1] += y
            c[2] += 1
        spots = sorted(((round(c[0] / c[2], 1), round(c[1] / c[2], 1), c[2]) for c in cells.values()), key=lambda t: -t[2])
        if spots:
            out.setdefault(key, []).extend(spots[:SPOTS_KEEP])
    return out


def _lua_list(v):
    return '{' + ','.join(str(x) for x in v) + '}'


def _spots_lua(sp):
    return '{' + ','.join(f'[{k}]={{' + ','.join(f'{{{x},{y},{n}}}' for x, y, n in v) + '}' for k, v in sorted(sp.items())) + '}'


def _record(fields):
    """A Lua table constructor of the fields that have a value, for the addon to unpack when it is first asked for."""
    parts = []
    for k, v in fields:
        if v is None or v == '' or v == 0 or v == [] or v == {}:
            continue
        if isinstance(v, str) and not v.startswith('{'):
            v = lua_str(v)
        elif isinstance(v, list):
            v = _lua_list(v)
        parts.append(f'{k}={v}')
    return '{' + ','.join(parts) + '}'


def item_counts(q, items):
    """{item id: count} for the quest's item objectives whose count its objective text names."""
    import re
    text = (q.get('ot') or '').lower()
    out = {}
    if not text:
        return out
    for it in q.get('i') or []:
        name = (items.get(it) or {}).get('n')
        if not name:
            continue
        n = name.lower()
        forms = [n, n + 's', n + 'es']
        if n.endswith('y'):
            forms.append(n[:-1] + 'ies')
        if n.endswith('f'):
            forms.append(n[:-1] + 'ves')
        for form in forms:
            m = re.search(r'(\d+)\s+' + re.escape(form) + r'(?![a-z])', text)
            if m:
                out[it] = int(m.group(1))
                break
    return out


def extract_quests(lua):
    raw = lua.execute(EXTRACT_QUESTS, MANY_DROPPERS)
    text = raw.decode('utf-8', 'replace') if isinstance(raw, bytes) else raw
    quests, items, mobs, objs, uimap, names, dungeons = {}, {}, {}, {}, {}, {}, {}
    rows = [line.split('|') for line in text.split('\n') if line]
    for p in rows:
        if p[0] == 'Z':
            uimap[int(p[1])] = int(p[2])
        elif p[0] == 'N':
            names[int(p[1])] = p[2]
    for p in rows:
        kind = p[0]
        if kind == 'Q':
            q = dict(id=int(p[1]), n=p[2], l=int(p[3]), r=int(p[4]), ra=int(p[5]), c=int(p[6]), z=int(p[7]), x=int(p[8]),
                     sf=int(p[9]), qf=int(p[10]), sn=_ints(p[11]), so=_ints(p[12]), si=_ints(p[13]), fn=_ints(p[14]),
                     fo=_ints(p[15]), k=_ints(p[16]), o=_ints(p[17]), i=_ints(p[18]), kc=p[19], p1=_ints(p[20]),
                     pg=_ints(p[21]), nx=int(p[22]), ex=_ints(p[23]), bc=_ints(p[24]), bf=int(p[25]), src=int(p[26]),
                     rs=_ints(p[27]), sk=p[28], tr=p[29], ch=_ints(p[30]), pa=int(p[31]), rep=p[32],
                     xrep=p[33], ml=int(p[34] or 0), db=_ints(p[35]), uc=_ints(p[36]), sw=_ints(p[37]),
                     sp=int(p[38] or 0), spec=int(p[39] or 0), ot=p[40] if len(p) > 40 else '',
                     rw=p[41] if len(p) > 41 else '')
            quests[q['id']] = q
        elif kind == 'I':
            items[int(p[1])] = dict(n=p[2], c=int(p[3]), nd=_ints(p[4]), many=int(p[5]), od=_ints(p[6]), cd=_ints(p[7]),
                                    v=_ints(p[8]), sq=int(p[9]))
        elif kind == 'M':
            mobs[int(p[1])] = dict(n=p[2], l1=int(p[3]), l2=int(p[4]), rk=int(p[5]), sp=_spots(p[6], uimap))
        elif kind == 'O':
            objs[int(p[1])] = dict(n=p[2], sp=_spots(p[3], uimap))
        elif kind == 'D':
            ents = []
            for e in p[5].split(',') if p[5] else []:
                z, x, y = e.split(':')
                ents.append((uimap.get(int(z)) or -int(z), round(float(x), 1), round(float(y), 1)))
            dungeons[int(p[1])] = dict(n=p[2], alt=_ints(p[3]), parent=int(p[4]), ents=ents)
    # QUEST-11a (11-24): how many of each item a quest asks for, as its objective text says ("Bring 10 Gold Dust"); an
    # item the text gives no number for has none (never a guess)
    for q in quests.values():
        q['ic'] = item_counts(q, items)
    return quests, items, mobs, objs, uimap, names, dungeons


def find_stories(quests):
    """QUEST-17a: each zone's stories. A chain runs through next-in-chain and prerequisite links among quests open to
    every Alliance character of any class (no repeatables); from each start its longest path (by steps, then
    experience). One story per finale; its zone is where most of its steps are. A zone keeps its chains of STORY_MIN
    steps or more (at most STORIES_KEEP, the longest first), else its longest 3-step chain."""
    ok = {i: q for i, q in quests.items() if q['l'] > 0 and not q['c'] and not (q['sf'] & 1)
          and not (q['ra'] and not q['ra'] & CLASSIC_ALLIANCE)}         # DATA-32: no Skyborne-only story
    nxt = {}
    for i, q in ok.items():
        if q['nx'] in ok:
            nxt.setdefault(i, set()).add(q['nx'])
        for p in q['p1'] + q['pg']:
            if p in ok:
                nxt.setdefault(p, set()).add(i)
    has_prev = {j for s in nxt.values() for j in s}
    memo = {}

    def longest(i, seen):
        if i in memo:
            return memo[i]
        best = [i]
        for j in sorted(nxt.get(i, ())):
            if j in seen:
                continue
            cand = [i] + longest(j, seen | {i})
            if (len(cand), sum(ok[c]['x'] for c in cand)) > (len(best), sum(ok[c]['x'] for c in best)):
                best = cand
        memo[i] = best
        return best

    import sys as _sys
    _sys.setrecursionlimit(10000)
    by_finale = {}
    for h in sorted(i for i in ok if i not in has_prev):
        c = longest(h, frozenset())
        if len(c) < 3:
            continue
        old = by_finale.get(c[-1])
        if not old or (len(c), sum(ok[x]['x'] for x in c)) > (len(old), sum(ok[x]['x'] for x in old)):
            by_finale[c[-1]] = c
    by_zone = {}
    for c in by_finale.values():
        zones = [ok[x]['z'] for x in c if ok[x]['z'] > 0]
        if not zones:
            continue
        zone = max(set(zones), key=lambda z: (zones.count(z), z == ok[c[-1]]['z']))
        by_zone.setdefault(zone, []).append(c)
    stories = []
    for zone, chains in sorted(by_zone.items()):
        chains.sort(key=lambda c: (-len(c), -sum(ok[x]['x'] for x in c)))
        keep = [c for c in chains if len(c) >= STORY_MIN][:STORIES_KEEP] or chains[:1]
        for c in keep:
            stories.append((zone, c[-1], sum(ok[x]['x'] for x in c), c))
    return stories


def stage2_lines(lua):
    quests, items, mobs, objs, uimap, names, dungeons = extract_quests(lua)
    stories = find_stories(quests)
    used_areas = {q['z'] for q in quests.values() if q['z'] > 0} | set(dungeons) | {d['parent'] for d in dungeons.values()}
    for d in dungeons.values():
        used_areas |= set(d['alt'])
    out = ['quests = {']
    for i in sorted(quests):
        q = quests[i]
        kc = []
        for e in q['kc'].split(',') if q['kc'] else []:
            credit, _, list_ = e.partition(':')
            kc.append('{' + credit + ',' + _lua_list(_ints(list_.replace('+', ','))) + '}')
        sk = q['sk'].split(':') if q['sk'] else None
        rep = q['rep'].split(':') if q['rep'] else None
        tr = None
        if q['tr']:
            t, z, x, y = q['tr'].split('^')
            tr = '{' + lua_str(t) + ',' + str(uimap.get(int(z)) or -int(z)) + ',' + str(round(float(x), 1)) + ',' + str(round(float(y), 1)) + '}'
        rec = _record([('n', q['n']), ('l', q['l']), ('r', q['r']), ('ra', q['ra']), ('c', q['c']), ('z', q['z']), ('x', q['x']),
                       ('rp', 1 if q['sf'] & 1 else 0), ('qf', q['qf']), ('sn', q['sn']), ('so', q['so']), ('si', q['si']),
                       ('fn', q['fn']), ('fo', q['fo']), ('k', q['k']), ('o', q['o']), ('i', q['i']),
                       ('kc', '{' + ','.join(kc) + '}' if kc else None), ('p1', q['p1']), ('pg', q['pg']), ('nx', q['nx']),
                       ('ex', q['ex']), ('bc', q['bc']), ('bf', q['bf']), ('src', q['src']), ('rs', q['rs']),
                       ('sk', '{' + sk[0] + ',' + sk[1] + '}' if sk else None), ('tr', tr), ('ch', q['ch']), ('pa', q['pa']),
                       ('rep', '{' + rep[0] + ',' + rep[1] + '}' if rep else None),
                       ('xrep', '{' + q['xrep'].split(':')[0] + ',' + q['xrep'].split(':')[1] + '}' if q['xrep'] else None),
                       ('ml', q['ml']), ('db', q['db']), ('uc', q['uc']), ('sw', q['sw']), ('spl', q['sp']),
                       ('spec', q['spec']),
                       ('ic', '{' + ','.join(f'[{k}]={v}' for k, v in sorted(q['ic'].items())) + '}' if q.get('ic') else None),
                       ('rw', '{' + ','.join('{' + a + '}' for a in (x.replace(':', ',') for x in q['rw'].split(';')) if a) + '}'
                        if q.get('rw') else None)])
        out.append(f'[{i}]=[=[{rec}]=],')
    out += ['},', 'mobs = {']
    for i in sorted(mobs):
        m = mobs[i]
        rec = _record([('n', m['n']), ('l1', m['l1']), ('l2', m['l2']), ('rk', m['rk']), ('sp', _spots_lua(m['sp']) if m['sp'] else None)])
        out.append(f'[{i}]=[=[{rec}]=],')
    out += ['},', 'objects = {']
    for i in sorted(objs):
        o = objs[i]
        rec = _record([('n', o['n']), ('sp', _spots_lua(o['sp']) if o['sp'] else None)])
        out.append(f'[{i}]=[=[{rec}]=],')
    out += ['},', 'items = {']
    for i in sorted(items):
        it = items[i]
        rec = _record([('n', it['n']), ('c', it['c'] if it['c'] >= 0 else None), ('nd', it['nd']), ('many', it['many']),
                       ('od', it['od']), ('cd', it['cd']), ('v', it['v']), ('sq', it['sq'])])
        out.append(f'[{i}]=[=[{rec}]=],')
    out += ['},', 'zones = {']
    for a in sorted(used_areas):
        if a in uimap or a in names:
            out.append(f'[{a}]={{{uimap.get(a, 0)},{lua_str(names.get(a, ""))}}},')
    out += ['},', 'dungeons = {']
    for a in sorted(dungeons):
        d = dungeons[a]
        ents = ','.join(f'{{{m},{x},{y}}}' for m, x, y in d['ents'])
        out.append(f'[{a}]={{{lua_str(d["n"])},{d["parent"]},{_lua_list(d["alt"])},{{{ents}}}}},')
    out += ['},', 'stories = {']
    for zone, finale, xp, steps in stories:
        out.append(f'{{{zone},{finale},{xp},{_lua_list(steps)}}},')
    out.append('},')
    # QUEST-09: each dungeon's quests (its own area and its other areas), for the ready notice
    area_of = {}
    for a, d in dungeons.items():
        area_of[a] = a
        for b in d['alt']:
            area_of[b] = a
    by_dungeon = {}
    for i, q in quests.items():
        a = area_of.get(q['z'])
        if a and not (q['sf'] & 1):
            by_dungeon.setdefault(a, []).append(i)
    out.append('dungeonQuests = {')
    for a in sorted(by_dungeon):
        out.append(f'[{a}]={_lua_list(sorted(by_dungeon[a]))},')
    out.append('},')
    boxes = mailboxes(lua)                                                  # QUEST-05b
    out.append('mailboxes = {' + ', '.join(f'{{{m}, {x:g}, {y:g}}}' for m, x, y in boxes) + '},')
    counts = dict(quests=len(quests), mobs=len(mobs), objects=len(objs), items=len(items), dungeons=len(dungeons),
                  stories=len(stories), new=sum(1 for i in quests if i >= 90000), mailboxes=len(boxes))
    return out, counts


def lua_str(s):
    if isinstance(s, (bytes, bytearray)):
        s = bytes(s).decode('utf-8', errors='replace')
    return '"' + str(s).replace('\\', '\\\\').replace('"', '\\"').replace('\n', ' ') + '"'


def main(argv):
    folder = Path(argv[1]) if len(argv) > 1 else DEFAULT
    if len(argv) <= 1 and not DEFAULT.exists():
        folder = KEPT
        print(f'QuestieDB is not installed: building from the kept copy at {KEPT}')
    source = source_stamp(folder)
    lua, meta = load(folder)
    ours = lua.table()
    for k, v in FLAG.items():
        ours[k.encode()] = v
    rows = lua.execute(EXTRACT, ours)
    npcs = []
    for i in range(1, len(rows) + 1):
        r = rows[i]
        starts = [int(r[9][j]) for j in range(1, len(r[9]) + 1)] if r[9] else []
        ends = [int(r[10][j]) for j in range(1, len(r[10]) + 1)] if r[10] else []
        bits = int(r[8]) | (FLAG['QUEST_GIVER'] if starts or ends else 0)
        npcs.append((int(r[1]), r[2], r[3], r[4], int(r[5]), round(float(r[6]), 2), round(float(r[7]), 2), bits, starts, ends))
    npcs.sort()
    stamp = datetime.date.today().isoformat()
    version = meta.get('Version', '?')
    lines = [
        '-- Source: ' + source + ' -- rebuilt on install when it changes (DATA-20)',
        '-- QuestieData: WoW: Forever\'s NPCs from QuestieDB (its Forever build, ' + version + '): every NPC friendly to a',
        '-- side, where it stands, its title, its services and the quests it starts and ends. Built by build_questiedata.py',
        '-- on ' + stamp + '; do not edit by hand, run the script again. QuestieDB is GPL-3.0 (data: Muehe, TheCrux',
        '-- (BreakBB), Drejjmit, Dyaxler, Cheeq, TechnoHunter, Yttrium and others). What the addon sees itself wins over it.',
        '-- npcs: [npc id] = {name, title, side ("A", "H", "AH"), uiMapID, x, y (percent), services (bits below),',
        '--                   quests it starts {id, ...} or nil, quests it ends {id, ...} or nil}',
        '-- flags: ' + ', '.join(f'{k} = {v}' for k, v in FLAG.items()),
        '-- Stage 2 (QUEST-05): quests, mobs, objects and items are strings, each a table unpacked by Core/QuestData.lua when',
        '-- first asked for. quests [id]: n name, l level, r required level, ra races, c classes, z zone or sort, x experience,',
        '--   rp repeatable, qf flags, sn/so/si started by npcs/objects/items, fn/fo finished by npcs/objects, k kill mobs,',
        '--   o objects, i items, kc kill credits {credit, {mobs}}, p1 any one of these first, pg all of these first, nx next in',
        '--   chain, ex exclusive to, bc breadcrumbs, bf breadcrumb for, src item given, rs items needed to start, sk {skill,',
        '--   value}, tr {text, map, x, y} trigger spot, ch child quests, pa parent quest, rep {faction, value} minimum,',
        '--   xrep {faction, value} maximum, ml max level, db gone once any of these is done, uc offered until any of these is',
        '--   done, sw offered once any of these is done, spl spell needed (negative: never known), spec specialization, rw reputation it gives {{faction, value}} (QUEST-14b).',
        '-- mobs [id]: n, l1/l2 levels, rk rank (1 elite, 2 rare elite, 3 boss, 4 rare), sp {[map] = {{x, y, spawns}, ...}}.',
        '-- objects [id]: n, sp. items [id]: n, c class (12 quest item), nd dropped by mobs, many (dropped by too many to',
        '--   list), od objects, cd containers, v vendors, sq the quest it starts. Maps are uiMapIDs (-area where none).',
        '-- zones [area] = {uiMapID, name}; dungeons [area] = {name, parent area, {other areas}, {{map, x, y} entrances}};',
        '-- stories {zone, finale, experience, {steps}} (QUEST-17a); dungeonQuests [area] = {quest ids} (QUEST-09);',
        '-- mailboxes {{uiMapID, x, y (percent)}} every mailbox, one a spot (QUEST-05b).',
        'local _, NS = ...',
        'NS.QuestieData = {',
        'flags = {' + ', '.join(f'{k} = {v}' for k, v in FLAG.items()) + '},',
        'npcs = {',
    ]
    for n in npcs:
        q1 = '{' + ','.join(map(str, n[8])) + '}' if n[8] else 'nil'
        q2 = '{' + ','.join(map(str, n[9])) + '}' if n[9] else 'nil'
        lines.append(f'[{n[0]}] = {{{lua_str(n[1])}, {lua_str(n[2])}, {lua_str(n[3])}, {n[4]}, {n[5]}, {n[6]}, {n[7]}, {q1}, {q2}}},')
    lines.append('},')
    more, counts = stage2_lines(lua)
    lines += more
    lines += ['}', '']
    OUT.write_text('\n'.join(lines), encoding='utf-8')
    print(f'{OUT}: {len(npcs)} npcs, {sum(1 for n in npcs if n[8] or n[9])} quest givers, '
          f'{sum(1 for n in npcs if n[7] & FLAG["TRAINER"])} trainers; ' + ', '.join(f'{v} {k}' for k, v in counts.items())
          + f'; {OUT.stat().st_size // 1024} KB')


if __name__ == '__main__':
    main(sys.argv)
