#!/usr/bin/env python3
"""Builds AddOns/ArthasForever2/Data/GuideData.lua: where the vendors, trainers, mailboxes, banks, auction
houses, flight masters, innkeepers and stable masters stand, what each vendor sells (and so what kind of
vendor it is: food and drink, ammo, poison supplies, class reagents, trade supplies, fishing supplies,
weapons, armor, bags) and what each profession trainer teaches,
for the places the addon has not been yet (the player, 2026-11-11: "i've been running around everywhere
making sure i get the locations and items of vendors and trainers and everything. is there a website
we can reach out to that already has what we collect?" ... "yes load them, and trainers from vmangos").
What the addon sees itself always wins over this.
The old addon (AddOns/ArthasForever) is frozen since 11-15: its own GuideData.lua is no longer written.
Step E (11-16) added innkeepers, stable masters, weapon masters and the vendor kinds for the companion's
Find menu ("one click points the arrow at the nearest one").

From two sources:
- pfQuest's Classic (vanilla) database (MIT License, Copyright (c) 2017-2021 Eric Mauser (Shagu); its
  data comes from VMaNGOS): where each creature and mailbox stands (zone, x, y), which side it is
  friendly to, and its lists of mailboxes, bankers, auctioneers, flight masters and repairers.
- VMaNGOS's world database (the world_full_*.sql of its releases, GPL-2.0 project; the data is facts
  of the game): who is an innkeeper or a stable master (creature_template.npc_flags) or a weapon master
  (its subname), what each vendor sells (npc_vendor, npc_vendor_template) at what price (item_template),
  and what each profession trainer teaches (npc_trainer, npc_trainer_template), for what, at what skill
  and level, the recipe's item (spell_template) and its profession (skill_line_ability). Patch 1.12.

Run: python build_guidedata.py <pfQuest db folder> <VMaNGOS world_full_*.sql>
The pfQuest files are read as data in a Lua sandbox; the SQL dump is read as text (vmangos_sql.py).
"""
import datetime
import sys
from collections import Counter
from pathlib import Path

import build_farmdata as F
import vmangos_sql as V

ROOT = Path(__file__).resolve().parent
OUT = ROOT / 'AddOns' / 'ArthasForever2' / 'Data' / 'GuideData.lua'
BUILD = 5875          # 1.12.1
PATCH = 10            # creature_template / item_template patch for 1.12
# The client's zone maps (Classic uiMapIDs) by the zone's name; the cities too.
UIMAP = {
    'Durotar': 1411, 'Mulgore': 1412, 'The Barrens': 1413, 'Alterac Mountains': 1416, 'Arathi Highlands': 1417,
    'Badlands': 1418, 'Blasted Lands': 1419, 'Tirisfal Glades': 1420, 'Silverpine Forest': 1421,
    'Western Plaguelands': 1422, 'Eastern Plaguelands': 1423, 'Hillsbrad Foothills': 1424, 'The Hinterlands': 1425,
    'Dun Morogh': 1426, 'Searing Gorge': 1427, 'Burning Steppes': 1428, 'Elwynn Forest': 1429, 'Deadwind Pass': 1430,
    'Duskwood': 1431, 'Loch Modan': 1432, 'Redridge Mountains': 1433, 'Stranglethorn Vale': 1434,
    'Swamp of Sorrows': 1435, 'Westfall': 1436, 'Wetlands': 1437, 'Teldrassil': 1438, 'Darkshore': 1439,
    'Ashenvale': 1440, 'Thousand Needles': 1441, 'Stonetalon Mountains': 1442, 'Desolace': 1443, 'Feralas': 1444,
    'Dustwallow Marsh': 1445, 'Tanaris': 1446, 'Azshara': 1447, 'Felwood': 1448, "Un'Goro Crater": 1449,
    'Moonglade': 1450, 'Silithus': 1451, 'Winterspring': 1452, 'Stormwind City': 1453, 'Orgrimmar': 1454,
    'Ironforge': 1455, 'Thunder Bluff': 1456, 'Darnassus': 1457, 'Undercity': 1458,
}
CITIES = {1519: 'Stormwind City', 1537: 'Ironforge', 1657: 'Darnassus', 1637: 'Orgrimmar', 1638: 'Thunder Bluff', 1497: 'Undercity'}
ZONES = dict(F.OUTDOOR)
ZONES.update(CITIES)
PROFESSIONS = {164: 'Blacksmithing', 165: 'Leatherworking', 171: 'Alchemy', 182: 'Herbalism', 185: 'Cooking',
               186: 'Mining', 197: 'Tailoring', 202: 'Engineering', 333: 'Enchanting', 356: 'Fishing',
               393: 'Skinning', 129: 'First Aid'}
CLASSES = {1: 'WARRIOR', 2: 'PALADIN', 3: 'HUNTER', 4: 'ROGUE', 5: 'PRIEST', 7: 'SHAMAN', 8: 'MAGE', 9: 'WARLOCK', 11: 'DRUID'}
LEARN_SPELL, CREATE_ITEM = 36, 24
PLACES = {'bank': 'banker', 'house': 'auctioneer', 'flight': 'flight', 'repair': 'repair'}
# npc_flags (1.12): an innkeeper and a stable master, read from VMaNGOS (pfQuest lists neither).
FLAG_INNKEEPER, FLAG_STABLE = 0x80, 0x2000
NPC_PLACES = {'inn': FLAG_INNKEEPER, 'stable': FLAG_STABLE}
# The kinds of vendor the Find menu asks for, by what they sell (docs/history/REDESIGN.md step E, "the companion's Find
# menu"). A vendor is of a kind when it sells one item of the id lists, or of the item classes below.
FOOD_SPELLS = {'Food', 'Drink', 'Refreshment', 'Food & Drink'}
POISON_SUPPLIES = {2928, 2930, 5173, 8923, 8924, 5140}         # Dust of Decay, Essence of Pain, Deathweed, ...; Flash Powder
CLASS_REAGENTS = {17020, 17021, 17026, 17028, 17029, 17030, 17031, 17032, 17033, 17034, 17035, 17036, 17037, 17038,
                  17056, 17057, 17058, 5565, 16583}           # Arcane Powder, candles, Ankh, runes, seeds, Light Feather...
TRADE_SUPPLIES = {2320, 2321, 4291, 8343, 14341, 3371, 3372, 8925, 18256, 2880, 3466}   # thread, vials, flux
FISHING_SUPPLIES = {6256, 6365, 6529, 6530, 6532, 6533}       # poles, baubles, nightcrawlers, the attractor
GEAR_MIN = 3          # a weapons or armor vendor sells at least three pieces (a general store's one staff is not)
VENDOR_KINDS = ('food', 'ammo', 'poison', 'reagent', 'trade', 'fishing', 'weapon', 'armor', 'bag')
SPELL_COLS = {'entry', 'build', 'name', 'effect1', 'effect2', 'effect3', 'effectTriggerSpell1', 'effectTriggerSpell2',
              'effectTriggerSpell3', 'effectItemType1', 'effectItemType2', 'effectItemType3'}
LICENSE = F.LICENSE.replace('-- Drop data:', '-- Places and positions:') + """
-- Vendor stock, prices and trainer lessons: the VMaNGOS world database (https://github.com/vmangos/core),
--   patch 1.12, read from its world_full_14_june_2021.sql release."""


def spot(coords):
    """The first spawn in a zone with a map: (zone id, x, y)."""
    for c in (coords or {}).values():
        c = [c[i] for i in sorted(c)] if isinstance(c, dict) else c
        if len(c) >= 3 and c[2] in ZONES and c[0] is not None and c[0] >= 0:
            return c[2], round(c[0], 1), round(c[1], 1)
    return None


def spots(coords):
    out = []
    for c in (coords or {}).values():
        c = [c[i] for i in sorted(c)] if isinstance(c, dict) else c
        if len(c) >= 3 and c[2] in ZONES and c[0] is not None and c[0] >= 0:
            out.append((c[2], round(c[0], 1), round(c[1], 1)))
    return out


def in_build(r):
    return (r.get('build_min') or 0) <= BUILD <= (r.get('build_max') or BUILD)


def build(pf_folder, sql_path):
    pf = F.load_pfdb(pf_folder)
    t = V.read_tables(sql_path, {
        'creature_template': {'entry', 'patch', 'name', 'subname', 'npc_flags', 'trainer_type', 'trainer_class', 'trainer_id', 'vendor_id',
                              'trainer_spell'},
        'npc_trainer': None, 'npc_trainer_template': None, 'npc_vendor': None, 'npc_vendor_template': None,
        'spell_template': SPELL_COLS, 'skill_line_ability': {'skill_id', 'spell_id', 'build'},
        'item_template': {'entry', 'patch', 'buy_count', 'buy_price', 'class', 'subclass', 'container_slots', 'food_type', 'item_level',
                          'spellid_1', 'required_reputation_faction', 'required_reputation_rank'},
    })
    creatures = V.latest(t['creature_template'], top=PATCH)
    items = V.latest(t['item_template'], top=PATCH)
    spells = V.latest(t['spell_template'], version='build', top=BUILD)
    skill_of = {}
    for r in t['skill_line_ability']:
        if (r.get('build') or 0) <= BUILD and r['skill_id'] in PROFESSIONS:
            skill_of[r['spell_id']] = PROFESSIONS[r['skill_id']]
    units, names = pf['units'], pf['unitNames']

    zone_index, zone_list = {}, []

    def zi(zone):
        if zone not in zone_index:
            name = ZONES[zone]
            zone_list.append((name, UIMAP.get(name)))
            zone_index[zone] = len(zone_list)
        return zone_index[zone]

    npcs = {}

    # Every npc read here is a vendor, a trainer or a town's service (bank, house, flight, repair).
    # pfQuest marks only those friendly to a side ('A', 'H', 'AH'); the neutral towns' goblins (Booty
    # Bay, Gadgetzan, Ratchet, Everlook) carry no mark and were all left out (the player, 2026-11-14: "i just
    # got to booty bay and i'm not going to every vendor because i'm relying on you to know what they
    # all sell"). Unmarked, they serve both sides: 'AH'.
    def npc(uid):
        if uid in npcs:
            return npcs[uid] is not None
        u = units.get(uid) or {}
        fac = u.get('fac') or 'AH'
        s = spot(u.get('coords'))
        name = names.get(uid) or (creatures.get(uid) or {}).get('name')
        if not (s and fac in ('A', 'H', 'AH') and name):
            npcs[uid] = None
            return False
        npcs[uid] = (name, fac, zi(s[0]), s[1], s[2])
        return True

    # Vendors: what each sells (an npc's own list and its template's), priced from the item.
    by_vendor = {}
    for r in t['npc_vendor']:
        by_vendor.setdefault(r['entry'], []).append(r)
    by_template = {}
    for r in t['npc_vendor_template']:
        by_template.setdefault(r['entry'], []).append(r)
    vendors, prices = {}, {}
    for cid, c in creatures.items():
        rows = list(by_vendor.get(cid, [])) + list(by_template.get(c.get('vendor_id') or 0, []))
        if not rows or not npc(cid):
            continue
        out, seen = [], set()
        for r in rows:
            item = r['item']
            it = items.get(item)
            if (r.get('condition_id') or 0) != 0 or item in seen or not it or (it.get('buy_price') or 0) <= 0:
                continue
            seen.add(item)
            # PROF-60b (11-20): an item a vendor sells only at a reputation (Timbermaw's, the Argent Dawn's patterns)
            rep = it.get('required_reputation_faction') or 0
            prices[item] = (it['buy_price'], it.get('buy_count') or 1) + ((rep, it.get('required_reputation_rank') or 0) if rep else ())
            out.append(-item if (r.get('maxcount') or 0) > 0 else item)
        if out:
            vendors[cid] = sorted(out, key=abs)

    # The kinds of vendor (the Find menu), from what each sells.
    def vendor_kinds(stock):
        ids = [abs(i) for i in stock]
        rows = [items.get(i) or {} for i in ids]
        out = set()
        for i, r in zip(ids, rows):
            cls, sub = r.get('class'), r.get('subclass') or 0
            spell = (spells.get(r.get('spellid_1') or 0) or {}).get('name')
            if cls == 0 and spell in FOOD_SPELLS:
                out.add('food')
            if cls == 6 and sub in (2, 3):
                out.add('ammo')
            if cls == 1 and sub == 0:
                out.add('bag')
            if i in POISON_SUPPLIES:
                out.add('poison')
            if i in CLASS_REAGENTS:
                out.add('reagent')
            if i in TRADE_SUPPLIES:
                out.add('trade')
            if i in FISHING_SUPPLIES:
                out.add('fishing')
        if sum(1 for r in rows if r.get('class') == 2 and (r.get('subclass') or 0) not in (14, 20)) >= GEAR_MIN:
            out.add('weapon')
        if sum(1 for r in rows if r.get('class') == 4 and (r.get('subclass') or 0) in (1, 2, 3, 4, 6)) >= GEAR_MIN:
            out.add('armor')
        return out
    kinds = {k: [] for k in VENDOR_KINDS}
    for cid in sorted(vendors):
        for k in vendor_kinds(vendors[cid]):
            kinds[k].append(cid)

    # Places: the mailboxes where they stand; bankers, auctioneers, flight masters and repairers.
    places = {'mailbox': []}
    for oid, fac in sorted(pf['meta'].get('mailbox', {}).items()):
        o = pf['objects'].get(abs(oid)) or {}
        if fac not in ('A', 'H', 'AH'):
            continue
        for z, x, y in spots(o.get('coords')):
            places['mailbox'].append((zi(z), x, y, fac))
    for kind, meta in PLACES.items():
        places[kind] = sorted(uid for uid in pf['meta'].get(meta, {}) if npc(uid))
    for kind, flag in NPC_PLACES.items():
        places[kind] = sorted(cid for cid, c in creatures.items() if (c.get('npc_flags') or 0) & flag and npc(cid))

    # Trainers: a profession trainer's lessons; a class trainer's class.
    by_trainer, by_ttemplate = {}, {}
    for r in t['npc_trainer']:
        if in_build(r):
            by_trainer.setdefault(r['entry'], []).append(r)
    for r in t['npc_trainer_template']:
        if in_build(r):
            by_ttemplate.setdefault(r['entry'], []).append(r)
    trainers, lists, list_ids = {}, [], {}
    for cid, c in creatures.items():
        kind = c.get('trainer_type')
        if kind == 0 and c.get('trainer_class') in CLASSES and npc(cid):
            trainers[cid] = ('class:' + CLASSES[c['trainer_class']],)
            continue
        # A hunter's pet trainer (trainer_type 3) and the skills it sells, by level (the player, 2026-11-13:
        # "hunters have pet training to do as well and we need to keep track of when she can train her pet").
        if kind == 3 and npc(cid):
            services = []
            for r in list(by_trainer.get(cid, [])) + list(by_ttemplate.get(c.get('trainer_id') or 0, [])):
                teach = spells.get(r['spell']) or {}
                learned_id = teach['effectTriggerSpell1'] if teach.get('effect1') == LEARN_SPELL and teach.get('effectTriggerSpell1') else r['spell']
                name = teach.get('name') or (spells.get(learned_id) or {}).get('name')
                if name:
                    services.append([name, r.get('spellcost') or 0, 0, r.get('reqlevel') or 0, 0, None])
            services.sort(key=lambda s: (s[3], s[0]))
            key = tuple(tuple(s) for s in services)
            if services and key not in list_ids:
                lists.append(services)
                list_ids[key] = len(lists)
            trainers[cid] = ('pet', list_ids[key]) if services else ('pet',)
            continue
        # A weapon master (the player's Find menu, 11-16): its lessons are weapon skills, no profession; each
        # skill it teaches is named after the tag, so "Learn Two-Handed Maces" goes to one that teaches it
        # (11-16: "send me to the weapon master location when i click the todo button").
        if kind == 2 and (c.get('subname') or '') == 'Weapon Master' and npc(cid):
            skills = set()
            for r in list(by_trainer.get(cid, [])) + list(by_ttemplate.get(c.get('trainer_id') or 0, [])):
                teach = spells.get(r['spell']) or {}
                learned_id = teach['effectTriggerSpell1'] if teach.get('effect1') == LEARN_SPELL and teach.get('effectTriggerSpell1') else r['spell']
                name = (spells.get(learned_id) or {}).get('name') or teach.get('name')
                if name:
                    skills.add(name)
            trainers[cid] = ('weapon',) + tuple(sorted(skills))
            continue
        if kind != 2:
            continue
        rows = list(by_trainer.get(cid, [])) + list(by_ttemplate.get(c.get('trainer_id') or 0, []))
        if not rows or not npc(cid):
            continue
        services = []
        for r in rows:
            teach = spells.get(r['spell']) or {}
            learned_id = r['spell']
            if teach.get('effect1') == LEARN_SPELL and teach.get('effectTriggerSpell1'):
                learned_id = teach['effectTriggerSpell1']
            learned = spells.get(learned_id) or {}
            item = 0
            for n in (1, 2, 3):
                if learned.get(f'effect{n}') == CREATE_ITEM and learned.get(f'effectItemType{n}'):
                    item = learned[f'effectItemType{n}']
                    break
            skill = skill_of.get(learned_id) or PROFESSIONS.get(r.get('reqskill') or 0)
            name = teach.get('name') or learned.get('name')
            if not name:
                continue
            services.append([name, r.get('spellcost') or 0, r.get('reqskillvalue') or 0, r.get('reqlevel') or 0, item, skill])
        skills = Counter(s[5] for s in services if s[5])
        if not skills:
            continue
        prof = skills.most_common(1)[0][0]
        for s in services:
            s[5] = None if s[5] in (None, prof) else s[5]
        services.sort(key=lambda s: (s[2], s[0]))
        key = tuple(tuple(s) for s in services)
        if key not in list_ids:
            lists.append(services)
            list_ids[key] = len(lists)
        # PROF-60a (11-20): a specialization's trainer (Gnomish or Goblin Engineering, Armorsmith, Dragonscale ...)
        # teaches only those who know its spell (creature_template.trainer_spell): the spell's id says which
        need = c.get('trainer_spell') or 0
        trainers[cid] = (prof, list_ids[key], need) if need else (prof, list_ids[key])
    # Plain bags (class 1, subclass 0) and their slots, to weigh any bag the house sells by its size.
    bags = {i: r['container_slots'] for i, r in items.items() if r.get('class') == 1 and (r.get('subclass') or 0) == 0 and (r.get('container_slots') or 0) > 0}
    # What a hunter's pet eats (the player, 2026-11-14: "other pets eat fruits, fungus"): each food's kind
    # (1 meat, 2 fish, 3 cheese, 4 bread, 5 fungus, 6 fruit) and item level, which says how happy it
    # makes a pet of a given level.
    petfood = {i: (r['food_type'], r.get('item_level') or 0) for i, r in items.items() if (r.get('food_type') or 0) > 0}
    return zone_list, {k: v for k, v in npcs.items() if v}, vendors, prices, places, trainers, lists, bags, petfood, kinds


def lua_str(s):
    return F.lua_str(s)


def num(x):
    return str(int(x)) if float(x).is_integer() else repr(round(float(x), 1))


def write(zone_list, npcs, vendors, prices, places, trainers, lists, bags, petfood, kinds):
    used = set(vendors) | set(trainers)
    for kind in ('bank', 'house', 'flight', 'repair', 'inn', 'stable'):
        used |= set(places[kind])
    lines = [
        '-- GuideData: where the vendors, trainers, mailboxes, banks, auction houses and flight masters stand,',
        '-- what each vendor sells and what each profession trainer teaches, for the places the addon has not',
        f'-- seen itself. Built by build_guidedata.py on {datetime.date.today().isoformat()}; do not edit by hand, run the script again.',
        '-- zones: [n] = {client zone name, uiMapID}',
        '-- npcs: [npc id] = {name, side it is friendly to ("A", "H", "AH"), zone n, x, y (percent)}',
        '-- vendors: [npc id] = {item, ...}; a negative item is sold in limited number',
        '-- prices: [item] = {copper, how many one purchase gives[, faction id, reputation rank it is sold at (0 hated,',
        '--   3 neutral, 4 friendly, 5 honored, 6 revered, 7 exalted)]}',
        '-- places: mailbox = {{zone n, x, y, side}, ...}; bank, house, flight, repair, inn, stable = {npc id, ...}',
        '-- trainers: [npc id] = {profession, lessons n[, spell id it teaches only those who know: a specialization]},',
        '--   {"class:TOKEN"}, {"pet", lessons n} (a hunter pet trainer)',
        '--   or {"weapon", skill, ...} (a weapon master and the weapon skills it teaches)',
        '-- kinds: [vendor kind] = {npc id, ...}: food, ammo, poison (supplies), reagent (class reagents), trade',
        '--   (thread, vials, flux), fishing, weapon, armor, bag',
        '-- lessons: [n] = {{name, copper, skill needed, level needed, item made (0: none), other profession}, ...}',
        '-- bags: [item] = slots, the plain bags (Forever has made some bigger: a bag seen worn says its own)',
        '-- petfood: [item] = {kind (1 meat, 2 fish, 3 cheese, 4 bread, 5 fungus, 6 fruit), item level}',
        LICENSE,
        'local _, NS = ...',
        'NS.GuideData = {',
        'zones = {' + ', '.join('{%s, %s}' % (lua_str(n), m if m else 'nil') for n, m in zone_list) + '},',
        'npcs = {',
    ]
    for uid in sorted(npcs):
        if uid in used:
            n, fac, z, x, y = npcs[uid]
            lines.append(f'[{uid}] = {{{lua_str(n)}, "{fac}", {z}, {num(x)}, {num(y)}}},')
    lines.append('},')
    lines.append('vendors = {')
    for uid in sorted(vendors):
        lines.append(f'[{uid}] = {{' + ', '.join(str(i) for i in vendors[uid]) + '},')
    lines.append('},')
    lines.append('prices = {')
    row = []
    for item in sorted(prices):
        row.append(f'[{item}] = {{' + ', '.join(str(v) for v in prices[item]) + '}')
        if len(row) == 8:
            lines.append(', '.join(row) + ',')
            row = []
    if row:
        lines.append(', '.join(row) + ',')
    lines.append('},')
    lines.append('places = {')
    lines.append('mailbox = {' + ', '.join(f'{{{z}, {num(x)}, {num(y)}, "{f}"}}' for z, x, y, f in places['mailbox']) + '},')
    for kind in ('bank', 'house', 'flight', 'repair', 'inn', 'stable'):
        lines.append(f'{kind} = {{' + ', '.join(str(u) for u in places[kind]) + '},')
    lines.append('},')
    lines.append('kinds = {')
    for kind in VENDOR_KINDS:
        lines.append(f'{kind} = {{' + ', '.join(str(u) for u in kinds[kind]) + '},')
    lines.append('},')
    lines.append('trainers = {')
    for uid in sorted(trainers):
        tr = trainers[uid]
        lines.append(f'[{uid}] = {{' + ', '.join(lua_str(v) if isinstance(v, str) else str(v) for v in tr) + '},')
    lines.append('},')
    lines.append('lessons = {')
    for services in lists:
        parts = []
        for name, cost, req, level, item, other in services:
            parts.append('{%s, %d, %d, %d, %d%s}' % (lua_str(name), cost, req, level, item, (', ' + lua_str(other)) if other else ''))
        lines.append('{' + ', '.join(parts) + '},')
    lines.append('},')
    lines.append('bags = {' + ', '.join(f'[{i}] = {n}' for i, n in sorted(bags.items())) + '},')
    lines.append('petfood = {')
    row = []
    for item in sorted(petfood):
        kind, ilvl = petfood[item]
        row.append(f'[{item}] = {{{kind}, {ilvl}}}')
        if len(row) == 8:
            lines.append(', '.join(row) + ',')
            row = []
    if row:
        lines.append(', '.join(row) + ',')
    lines.append('},')
    lines.append('}')
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text('\n'.join(lines) + '\n', encoding='utf-8', newline='\n')
    print(f'{OUT}: {OUT.stat().st_size // 1024} KB; {len([u for u in npcs if u in used])} npcs, {len(vendors)} vendors, '
          f'{len(prices)} prices, {len(places["mailbox"])} mailboxes, {len(places["inn"])} innkeepers, '
          f'{len(places["stable"])} stable masters, {len(trainers)} trainers, {len(lists)} lesson lists, {len(bags)} bags, '
          f'{len(petfood)} pet foods; vendor kinds: ' + ', '.join(f'{k} {len(kinds[k])}' for k in VENDOR_KINDS))


if __name__ == '__main__':
    if len(sys.argv) < 3:
        print(__doc__)
        sys.exit(2)
    write(*build(sys.argv[1], sys.argv[2]))
