#!/usr/bin/env python3
"""Builds AddOns/ArthasForever2/Data/DungeonData.lua from Forever's dungeon journal (ForeverDungeonJournal, by Exehn),
for the dungeon module (RULES.md QUEST-10a; 11-23: "pick up all dungeon quests, the prerequisites, how to do them in
order, minimal distance so that we can be prepared for ALL dungeons").

The journal is WoW: Forever's own: its level ranges, entrances, bosses, the dungeons' quests (who gives them in words,
the level each needs, the side or class, a quest an item starts) and the steps each needs first ("required to unlock"
lists, not storylines), Forever's new dungeons too. Its own data files run here in lupa (a stub client around them), so
what is kept is what the journal itself loads, its own corrections included. The game's instance ids come from its
INSTANCE_ID_TO_DUNGEON table. QuestieDB (Data/QuestieData.lua) adds each dungeon's area and its instance's map.

Run: python build_dungeondata.py [ForeverDungeonJournal folder]   (default: the game's AddOns/ForeverDungeonJournal)
"""
import datetime
import hashlib
import re
import sys
from pathlib import Path

from lupa.lua51 import LuaRuntime, lua_type

ROOT = Path(__file__).resolve().parent
OUT = ROOT / 'AddOns' / 'ArthasForever2' / 'Data' / 'DungeonData.lua'
QUESTIE = ROOT / 'AddOns' / 'ArthasForever2' / 'Data' / 'QuestieData.lua'
DEFAULT = Path(r'C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\ForeverDungeonJournal')

STUBS = r'''
local function stub()
    return setmetatable({}, {__index = function() return stub() end, __call = function() return stub() end})
end
setmetatable(_G, {__index = function(_, k) return stub() end})
GetLocale = function() return 'enUS' end
FDJNS = {}
'''

# A journal dungeon's name as QuestieDB's dungeon list words it, where the two differ (the wings share one area).
QUESTIE_NAME = {
    'Scarlet Monastery: Graveyard': 'Scarlet Monastery', 'Scarlet Monastery: Library': 'Scarlet Monastery',
    'Scarlet Monastery: Armory': 'Scarlet Monastery', 'Scarlet Monastery: Cathedral': 'Scarlet Monastery',
    'Lower Blackrock Spire': 'Blackrock Spire', 'Upper Blackrock Spire': 'Blackrock Spire',
    'Dire Maul: East': 'Dire Maul', 'Dire Maul: West': 'Dire Maul', 'Dire Maul: North': 'Dire Maul',
    'Stratholme: Living': 'Stratholme', 'Stratholme: Undead': 'Stratholme',
    'Sunken Temple': "The Temple of Atal'Hakkar",
}
SIDE = {'Alliance': 'A', 'Horde': 'H'}


def toc_files(folder):
    out = []
    for line in (folder / 'ForeverDungeonJournal.toc').read_text(encoding='utf-8').splitlines():
        line = line.strip().replace('\\', '/')
        if line.endswith('.lua'):
            out.append(line)
    return out


def version(folder):
    for line in (folder / 'ForeverDungeonJournal.toc').read_text(encoding='utf-8').splitlines():
        if line.startswith('## Version:'):
            return line.split(':', 1)[1].strip()
    return '?'


KEPT = ROOT / 'sources' / 'ForeverDungeonJournal'      # DATA-20: the files a build reads, kept with every rebuild


def data_files(folder):
    # Data and its localization only: the journal's frames, maps and run log are none of ours.
    return [rel for rel in toc_files(folder)
            if not (rel.startswith(('UI/', 'Systems/', 'Libs/')) or rel in ('Core/Journal.lua', 'Core/Fonts.lua'))]


def source_files(folder):
    """DATA-20: every file a build reads: the toc, its data and localization, and Core/Journal.lua (instance ids)."""
    folder = Path(folder)
    return [folder / 'ForeverDungeonJournal.toc'] + [folder / rel for rel in data_files(folder)] + [folder / 'Core' / 'Journal.lua']


def source_stamp(folder):
    """DATA-20: 'ForeverDungeonJournal <version> (<fingerprint of the files read>)'."""
    folder = Path(folder)
    h = hashlib.sha1()
    for f in source_files(folder):
        h.update(f.relative_to(folder).as_posix().encode())
        h.update(f.read_bytes())
    return f'ForeverDungeonJournal {version(folder)} ({h.hexdigest()[:12]})'


def load(folder):
    lua = LuaRuntime(unpack_returned_tuples=True)
    lua.execute(STUBS)
    for rel in data_files(folder):
        p = (folder / rel).as_posix()
        lua.execute(f'local f = assert(loadfile("{p}")); f("ForeverDungeonJournal", FDJNS)')
    # The game's instance ids: a literal table in its runtime file.
    src = (folder / 'Core' / 'Journal.lua').read_text(encoding='utf-8')
    m = re.search(r'FDJ\.INSTANCE_ID_TO_DUNGEON = (\{.*?\n\})', src, re.S)
    if not m:
        raise SystemExit('the journal has no INSTANCE_ID_TO_DUNGEON table any more: look again before building')
    lua.execute('FDJNS.INSTANCE_ID_TO_DUNGEON = ' + m.group(1))
    return lua


def questie(lua):
    """QuestieDB's dungeons by name: name -> (area, the instance's uiMap)."""
    if not QUESTIE.exists():
        return {}
    lua.execute(f'QNS = {{}}; assert(loadfile("{QUESTIE.as_posix()}"))("ArthasForever2", QNS)')
    rows = lua.eval('''function()
        local out = {}
        local D = QNS.QuestieData
        for area, d in pairs(D.dungeons or {}) do
            local z = D.zones and D.zones[area]
            out[#out + 1] = {d[1], area, z and z[1] or 0}
        end
        return out
    end''')()
    out = {}
    for i in range(1, len(rows) + 1):
        r = rows[i]
        name, area, umap = r[1], int(r[2]), int(r[3] or 0)
        if name not in out or umap:
            out[name] = (area, umap)
    return out


def lua_str(s):
    s = str(s)
    return '"' + s.replace('\\', '\\\\').replace('"', '\\"').replace('\n', '\\n').replace('\r', '') + '"'


def num(v, places=1):
    return ('%.' + str(places) + 'f') % v if isinstance(v, float) else str(v)


def extract(lua):
    return lua.eval('''function()
        local NS = FDJNS
        local out = {dungeons = {}, chains = {}, starts = {}, ids = {}}
        for i, name in ipairs(NS.ORDER or {}) do out.order = out.order or {}; out.order[i] = name end
        -- JOURNEY-08c: the journal's breadcrumbs (its IsBreadcrumbQuest: listed in QUEST_BREADCRUMBS), "optional"
        local crumbs = {}
        for _, list in pairs(NS.QUEST_BREADCRUMBS or {}) do
            for _, c in ipairs(type(list) == 'table' and list or {}) do
                if type(c) == 'table' and c.id then crumbs[c.id] = true end
            end
        end
        for name, d in pairs(NS.DB or {}) do
            local e = d.entrance
            if type(d) == 'table' and type(e) == 'table' and e.mapID and e.x then
                local lo, hi = tostring(d.level or ''):match('^(%d+)%-(%d+)$')
                local rec = {name = name, lo = tonumber(lo), hi = tonumber(hi), loc = d.location,
                    ent = {e.mapID, e.x * 100, e.y * 100, e.detail or e.label}, bosses = {}, quests = {}}
                -- DUNGEON-07: its lowest boss level, the journal's BOSS_LEVELS ("28", "19-21": the first number)
                for _, v in pairs((NS.BOSS_LEVELS or {})[name] or {}) do
                    local n = tonumber(tostring(v):match('%d+'))
                    if n and (not rec.blo or n < rec.blo) then rec.blo = n end
                end
                for _, b in ipairs(d.bosses or {}) do
                    if b.npcID then
                        local alias = {}
                        for _, a in ipairs(b.aliases or {}) do if a ~= b.name then alias[#alias + 1] = a end end
                        rec.bosses[#rec.bosses + 1] = {b.name, b.npcID, b.rare and true or false, alias}
                    end
                end
                for _, q in ipairs(d.quests or {}) do
                    if q.id then
                        rec.quests[#rec.quests + 1] = {id = q.id, name = q.name, l = q.level, r = q.requires, side = q.faction,
                            cls = q.classOnly, pick = q.pickup, turn = q.turnin,
                            item = type(q.startItem) == 'table' and q.startItem[2] or nil, obj = q.objective,
                            out = q.dungeonStep == false or nil, crumb = crumbs[q.id] or nil}
                        if type(q.startMap) == 'table' and q.startMap.mapID then
                            out.starts[q.id] = {q.startMap.mapID, q.startMap.x * 100, q.startMap.y * 100}
                        end
                    end
                end
                out.dungeons[#out.dungeons + 1] = rec
            end
        end
        -- QUEST-10h: a guide chain (how to complete it, NS.QUEST_GUIDE_CHAINS) is no earlier step
        for qid, steps in pairs(NS.QUEST_PREREQ_CHAINS or {}) do
          if not (NS.QUEST_GUIDE_CHAINS or {})[qid] then
            local ids = {}
            for _, s in ipairs(steps) do if s.id then ids[#ids + 1] = s.id end end
            if #ids > 0 then out.chains[qid] = ids end
          end
        end
        for qid, m in pairs(NS.QUEST_START_MAPS or {}) do
            if type(m) == 'table' and m.mapID and m.x and not out.starts[qid] then out.starts[qid] = {m.mapID, m.x * 100, m.y * 100} end
        end
        for id, name in pairs(NS.INSTANCE_ID_TO_DUNGEON or {}) do out.ids[id] = name end
        return out
    end''')()


def main(argv):
    folder = Path(argv[1]) if len(argv) > 1 else DEFAULT
    if len(argv) <= 1 and not (folder / 'ForeverDungeonJournal.toc').exists():
        folder = KEPT
        print(f'ForeverDungeonJournal is not installed: building from the kept copy at {KEPT}')
    if not (folder / 'ForeverDungeonJournal.toc').exists():
        print(f'No ForeverDungeonJournal at {folder}')
        return 2
    lua = load(folder)
    data = extract(lua)
    qdb = questie(lua)
    ver = version(folder)

    lines = [
        f'-- Source: {source_stamp(folder)} -- rebuilt on install when it changes (DATA-20)',
        f'-- DungeonData: WoW: Forever\'s dungeons from its dungeon journal (ForeverDungeonJournal {ver}, by Exehn), for',
        f'-- the dungeon module (RULES.md QUEST-10a). Built by build_dungeondata.py on {datetime.date.today().isoformat()}; do not edit by',
        '-- hand, run the script again. QuestieDB stays the source of givers\' places, of what is open to him and of',
        '-- objectives\' spots; area and map below are QuestieDB\'s for the dungeon.',
        '-- dungeons [name] = {lo, hi (level range), loc, area, map (the instance\'s uiMap), ent = {uiMap, x, y (percent),',
        '--   detail}, blo (its lowest boss level, the journal\'s), bosses = {{name, npc, rare, {aliases}}} in the journal\'s',
        '--   order, quests = {{id, l level, r level',
        '--   needed, side "A"/"H" (nil both), cls class only (one or a list), name, pick, turn (who gives and takes it, in words), item (the item',
        '--   that starts it), obj, out (its objective is outside the instance), crumb (the journal\'s breadcrumb: optional)}}}',
        '-- order {names} the journal\'s; chains [quest] = {the steps it needs first, in order}; starts [quest] = {uiMap, x,',
        '--   y} the journal\'s place for its giver; ids [instance id] = name (the game\'s GetInstanceInfo, 8th value).',
        'local _, NS = ...',
        'NS.DungeonData = {',
        f'source = {lua_str("ForeverDungeonJournal " + ver)},',
    ]
    order = data['order']
    names = [order[i] for i in range(1, len(order) + 1)] if order else []
    dungeons = data['dungeons']
    recs = [dungeons[i] for i in range(1, len(dungeons) + 1)]
    by_name = {r['name']: r for r in recs}
    names = [n for n in names if n in by_name] + sorted(n for n in by_name if n not in names)
    lines.append('order = {' + ', '.join(lua_str(n) for n in names) + '},')
    lines.append('dungeons = {')
    matched = 0
    for n in names:
        r = by_name[n]
        q = qdb.get(QUESTIE_NAME.get(n, n))
        if q:
            matched += 1
        ent = r['ent']
        bosses = r['bosses']
        bl = []
        for i in range(1, len(bosses) + 1):
            b = bosses[i]
            al = b[4]
            alias = '{' + ', '.join(lua_str(al[j]) for j in range(1, len(al) + 1)) + '}' if al and len(al) else 'nil'
            bl.append('{' + lua_str(b[1]) + ', ' + str(int(b[2])) + ', ' + ('true' if b[3] else 'false') + (', ' + alias if alias != 'nil' else '') + '}')
        quests = r['quests']
        ql = []
        for i in range(1, len(quests) + 1):
            x = quests[i]
            parts = [f'id = {int(x["id"])}']
            if x['l'] is not None:
                parts.append(f'l = {int(x["l"])}')
            if x['r'] is not None:
                parts.append(f'r = {int(x["r"])}')
            if x['side'] in SIDE:
                parts.append(f'side = "{SIDE[x["side"]]}"')
            if x['name']:
                parts.append(f'name = {lua_str(x["name"])}')
            for k in ('cls', 'pick', 'turn', 'item', 'obj'):
                if x[k] and lua_type(x[k]) == 'table':
                    # the journal's classOnly can be a list (7507: {"WARRIOR", "PALADIN"}, 11-19)
                    parts.append(f'{k} = {{' + ', '.join(lua_str(v) for v in x[k].values()) + '}')
                elif x[k]:
                    parts.append(f'{k} = {lua_str(x[k])}')
            if x['out']:
                parts.append('out = true')
            if x['crumb']:
                parts.append('crumb = true')
            ql.append('{' + ', '.join(parts) + '}')
        head = (f'[{lua_str(n)}] = {{lo = {r["lo"] or "nil"}, hi = {r["hi"] or "nil"}, loc = {lua_str(r["loc"] or "")}, '
                f'area = {q[0] if q else "nil"}, map = {q[1] if q and q[1] else "nil"}, '
                f'ent = {{{int(ent[1])}, {num(round(ent[2], 2), 2)}, {num(round(ent[3], 2), 2)}, {lua_str(ent[4] or "")}}},'
                + (f' blo = {int(r["blo"])},' if r['blo'] else ''))
        lines.append(head)
        lines.append('  bosses = {' + ', '.join(bl) + '},')
        lines.append('  quests = {' + ',\n    '.join(ql) + '}},')
    lines.append('},')
    chains = data['chains']
    lines.append('chains = {')
    for qid in sorted(chains.keys()):
        ids = chains[qid]
        lines.append(f'[{int(qid)}] = {{' + ', '.join(str(int(ids[i])) for i in range(1, len(ids) + 1)) + '},')
    lines.append('},')
    starts = data['starts']
    lines.append('starts = {')
    for qid in sorted(starts.keys()):
        s = starts[qid]
        lines.append(f'[{int(qid)}] = {{{int(s[1])}, {num(round(s[2], 2), 2)}, {num(round(s[3], 2), 2)}}},')
    lines.append('},')
    ids = data['ids']
    lines.append('ids = {' + ', '.join(f'[{int(k)}] = {lua_str(ids[k])}' for k in sorted(ids.keys())) + '},')
    lines.append('}')
    OUT.write_text('\n'.join(lines) + '\n', encoding='utf-8')
    print(f'{OUT.name}: {len(names)} dungeons ({matched} matched to QuestieDB), {len(list(chains.keys()))} chains, '
          f'{len(list(starts.keys()))} start places, {len(list(ids.keys()))} instance ids; {OUT.stat().st_size // 1024} KB')
    missing = [n for n in names if not qdb.get(QUESTIE_NAME.get(n, n))]
    if missing:
        print('  not in QuestieDB\'s dungeon list:', ', '.join(missing))
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
