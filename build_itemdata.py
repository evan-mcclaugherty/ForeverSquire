#!/usr/bin/env python3
"""Builds AddOns/ArthasForever2/Data/Items.lua: the name, quality, item level, required level, kind
(class and subclass), equip slot and vendor price of every item the big window's Browse can show, so
an item is found by name away from town (docs/history/REDESIGN.md step E: "the desktop builds an item list (names,
levels, slots, vendors) so 27k items search by name").

Browse shows what the auction house can sell and what a vendor sells, so an item is listed when it can
go to the house (not bound on pickup, not a quest item) or when a vendor sells it. Test and placeholder
items ("Deprecated", "(Test)", "Monster - ...") are left out. Forever's own items (ids past VMaNGOS's)
are not in any database: the addon reads them from the game (the client's item cache) and the house.

The kinds are the live client's numbers, not 1.12's: the client files trade goods as Cloth, Leather,
Metal & Stone, Cooking, Herb, Elemental, Other and Enchanting, and consumables as Food & Drink, Potion,
Elixir, Flask, Scroll, Item Enhancement, Bandage and Other (read from his saved file on 11-16: Linen
Cloth 7/5, Light Leather 7/6, Copper Bar 7/7, Raw Brilliant Smallfish 7/8, Strange Dust 7/12, Empty
Vial 7/11, Refreshing Spring Water 0/5), while VMaNGOS (1.12) has them all as 7/0 and 0/0. They are
mapped here by name and use; in the game the client's own answer (GetItemInfoInstant) wins.

From VMaNGOS's world database (the world_full_*.sql of its releases, GPL-2.0 project; the data is facts
of the game): item_template (patch 1.12), npc_vendor and npc_vendor_template (what vendors sell), and
spell_template (an item's use spell, to tell food and drink).

Run: python build_itemdata.py <VMaNGOS world_full_*.sql>
"""
import datetime
import re
import sys
from pathlib import Path

import vmangos_sql as V

ROOT = Path(__file__).resolve().parent
OUT = ROOT / 'AddOns' / 'ArthasForever2' / 'Data' / 'Items.lua'
PATCH = 10            # item_template patch for 1.12
BUILD = 5875          # spell_template build for 1.12.1

# Test and placeholder items: never real stock.
JUNK = re.compile(r'(?i)deprecated|\(test\)|^test |\btest$|^monster - |\[ph\]|^unused |^zzold|^npc equip|debug|^qa')
OLD = re.compile(r'^OLD[A-Z ]')        # "OLDRecruit's Belt": retired copies
BOUND_PICKUP, BOUND_QUEST, BOUND_QUEST2 = 1, 4, 5

# The live client's trade goods (class 7) and consumables (class 0) subclasses.
CLOTH, LEATHER, METAL, COOKING, HERB, ELEMENTAL, OTHER, ENCHANTING = 5, 6, 7, 8, 9, 10, 11, 12
PARTS, EXPLOSIVES, DEVICES = 1, 2, 3
FOOD, POTION, ELIXIR, FLASK, SCROLL, ENHANCE, BANDAGE, MISC = 5, 1, 2, 3, 4, 6, 7, 8

HERBS = {'Peacebloom', 'Silverleaf', 'Earthroot', 'Mageroyal', 'Briarthorn', 'Stranglekelp', 'Bruiseweed',
         'Wild Steelbloom', 'Grave Moss', 'Kingsblood', 'Liferoot', 'Fadeleaf', 'Goldthorn', "Khadgar's Whisker",
         'Wintersbite', 'Firebloom', 'Purple Lotus', "Arthas' Tears", 'Sungrass', 'Blindweed', 'Ghost Mushroom',
         'Gromsblood', 'Golden Sansam', 'Dreamfoil', 'Mountain Silversage', 'Plaguebloom', 'Icecap', 'Black Lotus',
         'Swiftthistle', 'Wildvine', 'Bloodvine'}
RE_CLOTH = re.compile(r'\bCloth\b|^Bolt of|Mooncloth|Felcloth|Runecloth|Mageweave')
RE_LEATHER = re.compile(r'(?i)leather|\bhide\b|scale\b|scales\b|dragonscale|\bpelt\b|^ruined leather')
RE_METAL = re.compile(r'\bOre\b|\bBar\b|^(Rough|Coarse|Heavy|Solid|Dense) Stone$|^(Tigerseye|Malachite|Shadowgem|Moss Agate|'
                      r'Lesser Moonstone|Jade|Citrine|Aquamarine|Star Ruby|Blue Sapphire|Large Opal|Huge Emerald|'
                      r'Azerothian Diamond|Arcane Crystal|Black Diamond|Blood of the Mountain|Elementium Ore)$')
RE_ELEMENTAL = re.compile(r'^Elemental (Earth|Fire|Water|Air)$|^Essence of (Fire|Earth|Water|Air|Undeath)$|^Heart of Fire$|'
                          r'^Globe of Water$|^Breath of Wind$|^Core of Earth$|^Living Essence$|^Ichor of Undeath$|'
                          r'^Heart of the Wild$|^Essence of Air$')
RE_ENCHANTING = re.compile(r'^(Strange|Soul|Vision|Dream|Illusion) Dust$|(Magic|Astral|Mystic|Nether|Eternal) Essence$|'
                           r'Glimmering Shard$|Glowing Shard$|Radiant Shard$|Brilliant Shard$|^Nexus Crystal$')


def trade_kind(r):
    """The live client's trade goods subclass for a 1.12 trade good or reagent."""
    sub, name = r.get('subclass') or 0, r['name']
    if r.get('class') == 7 and sub in (PARTS, EXPLOSIVES, DEVICES):
        return sub
    if name in HERBS:
        return HERB
    if RE_ENCHANTING.search(name):
        return ENCHANTING
    if RE_ELEMENTAL.search(name):
        return ELEMENTAL
    if RE_CLOTH.search(name):
        return CLOTH
    if RE_METAL.search(name):
        return METAL
    if (r.get('food_type') or 0) > 0 or name.startswith('Raw '):
        return COOKING
    if RE_LEATHER.search(name):
        return LEATHER
    return OTHER


def consumable_kind(r, spell_name):
    """The live client's consumable subclass for a 1.12 consumable."""
    name = r['name']
    if 'Bandage' in name:
        return BANDAGE
    if name.startswith('Scroll of'):
        return SCROLL
    if 'Flask' in name:
        return FLASK
    if 'Elixir' in name:
        return ELIXIR
    if 'Potion' in name or 'Draught' in name:
        return POTION
    if re.search(r'Sharpening Stone|Weightstone|Wizard Oil|Mana Oil|Poison\b|Fishing Lure|Shiny Bauble|Bright Baubles|'
                 r'Nightcrawlers|Aquadynamic', name):
        return ENHANCE
    if spell_name in ('Food', 'Drink', 'Refreshment', 'Food & Drink') or (r.get('food_type') or 0) > 0:
        return FOOD
    return MISC


def kind(r, spell_name):
    """(class, subclass) as the live client files it."""
    cls, sub, name = r.get('class') or 0, r.get('subclass') or 0, r['name']
    if cls == 0 and name.startswith('Raw ') and (r.get('food_type') or 0) > 0:
        return 7, COOKING                      # raw fish are trade goods to the live client (6291 is 7/8)
    if cls == 7:
        return 7, trade_kind(r)
    if cls == 5:
        k = trade_kind(r)
        return (7, k) if k != OTHER or name == 'Simple Wood' else (5, sub)
    if cls == 0 and sub == 0:
        return 0, consumable_kind(r, spell_name)
    return cls, sub


def build(sql_path):
    t = V.read_tables(sql_path, {
        'item_template': {'entry', 'patch', 'class', 'subclass', 'name', 'quality', 'sell_price', 'inventory_type',
                          'item_level', 'required_level', 'bonding', 'food_type', 'spellid_1'},
        'npc_vendor': {'entry', 'item'}, 'npc_vendor_template': {'entry', 'item'},
        'spell_template': {'entry', 'build', 'name'},
    })
    items = V.latest(t['item_template'], top=PATCH)
    spells = V.latest(t['spell_template'], version='build', top=BUILD)
    sold = {r['item'] for r in t['npc_vendor']} | {r['item'] for r in t['npc_vendor_template']}
    rows, skipped = [], {'junk': 0, 'bound': 0, 'quest': 0, 'key': 0}
    for iid in sorted(items):
        r = items[iid]
        name = (r.get('name') or '').strip()
        if not name or JUNK.search(name) or OLD.search(name) or (r.get('quality') or 0) >= 6:
            skipped['junk'] += 1
            continue
        if r.get('class') == 13:
            skipped['key'] += 1
            continue
        bound = r.get('bonding') in (BOUND_PICKUP, BOUND_QUEST, BOUND_QUEST2)
        if bound and iid not in sold:
            skipped['bound'] += 1
            continue
        if r.get('class') == 12 and iid not in sold:
            skipped['quest'] += 1
            continue
        spell = spells.get(r.get('spellid_1') or 0) or {}
        cls, sub = kind(r, spell.get('name'))
        flags = 1 if bound else 0              # 1: never at the house (listed because a vendor sells it)
        rows.append((iid, r.get('quality') or 0, r.get('item_level') or 0, r.get('required_level') or 0, cls, sub,
                     r.get('inventory_type') or 0, r.get('sell_price') or 0, flags, name))
    return rows, skipped


def write(rows, skipped):
    body = '\n'.join(';'.join(str(v) for v in row) for row in rows)
    level = 1
    while (']' + '=' * level + ']') in body:
        level += 1
    eq = '=' * level
    today = datetime.date.today().isoformat()
    lines = [
        '-- Items: the name, quality, levels, kind, equip slot and vendor price of every item Browse can show (the',
        '-- house can sell it, or a vendor sells it), so an item is found by name away from town. Built by',
        f'-- build_itemdata.py on {today}; do not edit by hand, run the script again.',
        '-- rows: one item a line, "id;quality;item level;required level;class;subclass;slot;vendor pays (copper);flags;name"',
        '--   class and subclass are the live client\'s numbers (trade goods as Cloth 5, Leather 6, Metal & Stone 7,',
        '--   Cooking 8, Herb 9, Elemental 10, Other 11, Enchanting 12; consumables as Food & Drink 5, Potion 1, ...);',
        '--   the game\'s own answer (GetItemInfoInstant) wins over them.',
        '--   slot: the 1.12 inventory type (0 none, 1 head ... 28 relic; SLOTS below names them).',
        '--   flags: 1 = bound on pickup or a quest item (never at the house; listed because a vendor sells it).',
        '-- One string, so the file loads at once; Browse reads it into columns when first opened (UI/Browse.lua).',
        '-- Item data: the VMaNGOS world database (https://github.com/vmangos/core), patch 1.12, read from its',
        '--   world_full_14_june_2021.sql release (GPL-2.0 project; the data is facts of the game).',
        'local _, NS = ...',
        'NS.ItemData = {',
        f"built = '{today}', source = 'VMaNGOS 1.12', count = {len(rows)},",
        'SLOTS = {[1] = "INVTYPE_HEAD", [2] = "INVTYPE_NECK", [3] = "INVTYPE_SHOULDER", [4] = "INVTYPE_BODY", '
        '[5] = "INVTYPE_CHEST", [6] = "INVTYPE_WAIST", [7] = "INVTYPE_LEGS", [8] = "INVTYPE_FEET", [9] = "INVTYPE_WRIST", '
        '[10] = "INVTYPE_HAND", [11] = "INVTYPE_FINGER", [12] = "INVTYPE_TRINKET", [13] = "INVTYPE_WEAPON", '
        '[14] = "INVTYPE_SHIELD", [15] = "INVTYPE_RANGED", [16] = "INVTYPE_CLOAK", [17] = "INVTYPE_2HWEAPON", '
        '[18] = "INVTYPE_BAG", [19] = "INVTYPE_TABARD", [20] = "INVTYPE_ROBE", [21] = "INVTYPE_WEAPONMAINHAND", '
        '[22] = "INVTYPE_WEAPONOFFHAND", [23] = "INVTYPE_HOLDABLE", [24] = "INVTYPE_AMMO", [25] = "INVTYPE_THROWN", '
        '[26] = "INVTYPE_RANGEDRIGHT", [27] = "INVTYPE_QUIVER", [28] = "INVTYPE_RELIC"},',
        f'rows = [{eq}[',
        body,
        f']{eq}],',
        '}',
    ]
    OUT.write_text('\n'.join(lines) + '\n', encoding='utf-8', newline='\n')
    print(f'{OUT}: {OUT.stat().st_size // 1024} KB, {len(rows)} items; left out: '
          + ', '.join(f'{v} {k}' for k, v in skipped.items()))


if __name__ == '__main__':
    if len(sys.argv) < 2:
        print(__doc__)
        sys.exit(2)
    write(*build(sys.argv[1]))
