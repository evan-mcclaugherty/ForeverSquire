"""The job map: every top-level rule of ArthasForever2's RULES.md placed in one ForeverSquire module (or dropped on
purpose), written to JOBS.md. Run it after RULES.md changes; it fails if a rule has no home or a module is unknown.
Sub-rules (06a, 06b...) go with their parent."""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).parent

# group, module, its job in one sentence
MODULES = [
    ('You', 'Companion', 'The To do list, the To do button and the Quick button: what you see and press.'),
    ('You', 'Big window', 'The big window and its pages.'),
    ('You', 'Tooltip', "An item's worth and what it is for, on its tooltip."),
    ('You', 'Find', "Your search: asks every module that answers find(words), lists the nearest, and makes your pick your own "
                    "errand (Now) that Wayfinding leads to. Owns no data."),
    ('You', 'HUD', "The big see-through minimap: draws the layers modules offer (the way, spots, quests, partner) while it "
                   "shows, its menu, north and facing; puts the game's trackings back. Owns no data."),
    ('You', 'Wayfinding', "Shows the way Travel and the Director chose: compass, beacon, map pins, minimap trail, markers over "
                          "heads, the corner minimap's and world map's layers. Owns no data."),
    ('You', 'Settings', "The Settings page, built from each module's own settings."),
    ('Director', 'Director', "Collects every module's needs and decides when each is met: Now, Soon, On the way or Someday."),
    ('Director', 'Errands', "Turns a town's needs into numbered stops on the shortest walk."),
    ('Modes', 'Leveling', 'Follows the compiled journey to the next level.'),
    ('Modes', 'Crafting', "Takes one character's crafts up their routes."),
    ('Modes', 'Farming', 'Gold or materials, by whichever method gets them fastest.'),
    ('Modes', 'Party', "Quests and dungeons with Lenna at any level gap: one journey for two (quests the lower one can take, "
                       "never above the higher one's level, highest first), leaving town, the meeting, End and Resume."),
    ('Modes', 'No Mode', 'Free play: no plan, only the needs.'),
    ('Who you play', 'Characters', "Each character's last read, its role, its rest and its switches."),
    ('Who you play', 'All classes', 'What every class module shares: class items, class quests.'),
    ('Who you play', 'Mage', 'Conjured food and water, teleports and portals, Light Feathers, the wand first.'),
    ('Who you play', 'Hunter', 'Ammo, the pet, its food and its training.'),
    ('Who you play', 'Rogue', "Poisons, Flash Powder, Thieves' Tools, lockpicking, the poison reminder."),
    ('Who you play', 'Shaman', 'Totems, Shiny Fish Scales.'),
    ('Who you play', 'Craft routes', 'The route engine every crafting profession uses: cheapest point first, real costs, stockpiles.'),
    ('Who you play', 'Enchanting', 'Disenchanting, and enchanting as a service.'),
    ('Who you play', 'Tailoring', 'Bags for every character.'),
    ('Who you play', 'Cooking', 'One cook; experience food.'),
    ('Who you play', 'First Aid', 'Bandages.'),
    ('Who you play', 'Fishing', 'One fisherman, lures, the tournament.'),
    ('Who you play', 'Gathering', 'Mining, Herbalism and Skinning: skills ahead of the zones, who gathers, node tracking.'),
    ('Who you play', 'Camping', "Forever's camp items and campfires."),
    ('Who you play', 'Library', "Forever's library books and Study."),
    ('Services', 'Travel', 'Plans the way: walks, flights, boats, teleports, the hearthstone.'),
    ('Services', 'Quests', 'The quest log, the givers, rewards, leftovers, the quest pantry; quests that start from an object in the '
                           'world or an item in the bags (the Quick button starts them), and quests the game offers that the data lacks.'),
    ('Services', 'Dungeons', 'Dungeon quests, prerequisites, what to bring and what to leave.'),
    ('Services', 'Combat', 'Fight helpers and the away-from-keyboard alarm.'),
    ('Services', 'Looting', 'Room for loot when the bags are full.'),
    ('Services', 'Bags', 'One fate for every stack: keep, wear, bank, mail, sell; opens boxes, clams and sacks. Any other item '
                         "is opened, read, learned or used by its owner's module, always through the Quick button."),
    ('Services', 'Bank', 'The field kit out, everything else in, takes and put-aways.'),
    ('Services', 'Vendor', 'Junk, repairs, vendor buys.'),
    ('Services', 'Mail', 'Sending and collecting, only when worth the stamp.'),
    ('Services', 'Auction', 'Scans, checks, buys, posts and relists at the house.'),
    ('Services', 'Flips', "The banker's flips: buy a dip, sell at normal."),
    ('Services', 'Supplies', 'Food, drink, bandages, potions, buff food: kept topped up.'),
    ('Services', 'Gear', 'Upgrades from the bags, the house and our crafters.'),
    ('Services', 'Training', 'Spells due, riding, weapon lessons.'),
    ('Services', 'Gold', "Each character's gold, what a minute is worth, the money board."),
    ("Services", "Merchant's Favor", 'Crates, Favor, Favor recipes, turn-ins at Three Corners.'),
    ('Services', 'Calendar', 'Which event is on: holidays, the fishing tournament.'),
    ('Services', 'Job board', 'What other characters make or fetch for the one crafting.'),
    ('Services', 'Pace', 'Measures fights, kills, quests and walks; the compiler is calibrated on them.'),
    ('Data plugs', 'Quest data', "QuestieDB's Forever build."),
    ('Data plugs', 'Dungeon data', 'ForeverDungeonJournal.'),
    ('Data plugs', 'Prices', "The desktop app's price feed from our own scans."),
    ('Data plugs', 'Route data', 'Shortest Path Forever.'),
    ('Data plugs', 'Gather data', 'GatherMate2 data.'),
    ('Data plugs', 'Trainer data', "WhatsTraining's Forever data."),
    ('Data plugs', 'Gear weights', "OneForAll's stat weights."),
    ('Data plugs', 'Item data', "The game's item info and our own item list."),
    ('Data plugs', 'Recipe data', "Forever's recipe list, tools, disenchant tables."),
    ('Data plugs', 'World', 'Vendors, trainers, flight masters and places met live, shared between players, guide data where unmet.'),
    ('Data plugs', 'Drops', 'Drop rates (pfQuest, VMaNGOS).'),
    ('Foundation', 'Game adapter', 'The only code that touches the game: every Forever quirk, one action per press.'),
    ('Foundation', 'Scheduler', 'A time budget each frame, never in combat; nothing polls.'),
    ('Foundation', 'Saved data', 'Each module its own section, version and size limit.'),
    ('Foundation', 'Party link', "Messages between ForeverSquire copies in a party: versioned, cut to the game's 255 letters. "
                                 'Party and Auction use it.'),
    ('Foundation', 'Desktop link: Sync', "The two-reload round trip to the app (\"Sync 1 of 2\", \"2 of 2\") for prices, the journey for "
                           "two and a rebuilt journey; waits the app's measured time. Part of Desktop link."),
    ('Foundation', 'Desktop link', 'Scans and reports to the PC; prices, the journey and shared data back.'),
    ('Foundation', 'Debug', 'Send debug, read-outs, quest notes; off unless asked.'),
    ('Desktop app', 'Updater', "Keeps Lenna's copy and yours the same."),
    ('Dropped', 'Dropped on purpose', 'Rules about the old engine itself; nothing in ForeverSquire takes them over.'),
]
NAMES = {m for _, m, _ in MODULES}

AREA = {'MONEY': 'Gold', 'FIGHT': 'Supplies', 'BAG': 'Bags', 'CAMP': 'Camping', 'SELL': 'Vendor', 'AH': 'Auction',
        'MAIL': 'Mail', 'BANK': 'Bank', 'TRAIN': 'Training', 'GEAR': 'Gear', 'PROF': 'Craft routes', 'SKILL': 'Characters',
        'CRATE': "Merchant's Favor", 'FARM': 'Farming', 'CITY': 'Errands', 'QUEST': 'Quests', 'FIELD': 'Director',
        'UI': 'Companion', 'ROUTE': 'Wayfinding', 'DATA': 'World', 'OTHER': 'Game adapter', 'JOURNEY': 'Leveling',
        'DUNGEON': 'Dungeons'}


def ids(prefix, *nums):
    return {f'{prefix}-{n:02d}' for n in nums}


def span(prefix, a, b):
    return ids(prefix, *range(a, b + 1))


OVERRIDE = {}
for module, keys in [
    ("Merchant's Favor", ids('MONEY', 6, 27) | {'UI-47#2'}),
    ('Flips', ids('MONEY', 8, 9, 10, 11, 12, 14) | span('AH', 58, 62)),
    ('Enchanting', ids('MONEY', 28) | span('PROF', 44, 49)),
    ('Farming', ids('MONEY', 16)),
    ('Hunter', span('FIGHT', 15, 21) | span('FIGHT', 30, 34) | ids('TRAIN', 12)),
    ('Rogue', span('FIGHT', 22, 29) | ids('BAG', 32) | ids('SKILL', 4, 5, 9, 11) | span('FIELD', 5, 10)),
    ('Shaman', ids('FIGHT', 35) | ids('BAG', 39)),
    ('Mage', ids('BAG', 37, 38) | ids('TRAIN', 16)),
    ('All classes', ids('FIGHT', 36) | ids('QUEST', 29)),
    ('Vendor', ids('FIGHT', 37, 38)),
    ('Fishing', ids('FIGHT', 43) | ids('SKILL', 7, 8)),
    ('Tailoring', ids('BAG', 12, 13)),
    ('Looting', ids('BAG', 19, 20, 21, 22, 23, 24, 25, 27, 28)),
    ('Mail', ids('BAG', 31)),
    ('Library', ids('BAG', 35, 36)),
    ('Dungeons', span('DUNGEON', 1, 6) | ids('QUEST', 9, 10)),
    ('Training', ids('SKILL', 3, 10) | ids('UI', 60)),
    ('Trainer data', ids('TRAIN', 17)),
    ('Gear weights', ids('GEAR', 10, 13)),
    ('Cooking', ids('PROF', 10) | span('FIELD', 11, 13)),
    ('Recipe data', ids('PROF', 60)),
    ('Crafting', ids('PROF', 65, 70, 71) | ids('JOURNEY', 6)),
    ('Characters', ids('PROF', 2, 3, 72) | ids('OTHER', 9, 10, 15)),
    ('First Aid', ids('SKILL', 6)),
    ('Drops', ids('FARM', 2)),
    ('Gathering', span('FARM', 21, 24) | ids('FARM', 37, 42, 44, 45, 46, 47)),
    ('HUD', ids('FARM', 40, 43)),
    ('Find', ids('UI', 44)),
    ('Gather data', ids('FARM', 30)),
    ('Auction', ids('CITY', 20, 21)),
    ('Leveling', ids('QUEST', 1, 2, 3, 7, 12, 17, 26)),
    ('Pace', ids('QUEST', 4, 28)),
    ('Quest data', ids('QUEST', 5) | ids('DATA', 19, 20)),
    ('Party', ids('QUEST', 13) | ids('OTHER', 13) | ids('JOURNEY', 8)),
    ('Companion', ids('QUEST', 18)),
    ('Travel', ids('QUEST', 19, 24) | ids('ROUTE', 1, 2, 5, 6, 7, 8, 12, 15, 16, 17, 22) | ids('JOURNEY', 9, 13, 16)),
    ('Debug', ids('QUEST', 23) | ids('UI', 42, 46) | ids('DATA', 16, 17)),
    ('Camping', ids('FIELD', 14)),
    ('Wayfinding', span('UI', 22, 27) | ids('UI', 39, 56, 57, 58, 59)),
    ('Big window', ids('UI', 28, 29, 30, 32)),
    ('Settings', ids('UI', 31, 51, 62) | ids('OTHER', 16)),
    ('Tooltip', span('UI', 33, 38) | ids('UI', 48, 50)),
    ('Errands', ids('UI', 40)),
    ('Game adapter', ids('UI', 41, 45) | {'UI-47#1'}),
    ('Prices', span('DATA', 2, 5)),
    ('Saved data', ids('DATA', 15)),
    ('Item data', ids('DATA', 18)),
    ('Dropped on purpose', ids('DATA', 1) | ids('OTHER', 1, 2, 14)),
    ('Updater', ids('OTHER', 3)),
    ('Gear', ids('OTHER', 8)),
    ('Scheduler', ids('OTHER', 11)),
    ('Combat', ids('OTHER', 12)),
    ('Director', ids('JOURNEY', 3, 5)),
    ('Gold', ids('JOURNEY', 4)),
    ('Job board', ids('JOURNEY', 7) | ids('PROF', 23)),
    ('Calendar', set()),
]:
    assert module in NAMES, module
    for k in keys:
        assert k not in OVERRIDE, k
        OVERRIDE[k] = module


def short(text):
    t = re.sub(r'\*\*|`', '', text)
    t = re.split(r'\s[—�]\s|\s—|�', t)[0]           # stop at his quoted words
    t = re.sub(r'\s*\((?:\d\d-\d\d|ours[^)]*)\)\s*$', '', t.strip())
    if len(t) > 110:
        t = t[:110].rsplit(' ', 1)[0] + '...'
    return t.strip().rstrip(':;,')


def rules():
    s = (ROOT / 'RULES.md').read_text(encoding='utf-8', errors='replace')
    s = s[:s.index('## Retired')]
    seen = {}
    for line in s.splitlines():
        m = re.match(r'^- \*\*([A-Z]+)-(\d+)\*\* (.*)', line)
        if not m:
            continue
        rid = f'{m.group(1)}-{int(m.group(2)):02d}'
        seen[rid] = seen.get(rid, 0) + 1
        key = rid if seen[rid] == 1 else f'{rid}#{seen[rid]}'
        if rid == 'UI-47':                                  # two different rules carry this id
            key = f'UI-47#{seen[rid]}'
        yield key, rid, m.group(1), short(m.group(3))


def main():
    placed, used = {}, set()
    for key, rid, area, title in rules():
        module = OVERRIDE.get(key) or AREA.get(area)
        if module not in NAMES:
            sys.exit(f'{rid}: no module for area {area}')
        used.add(key)
        placed.setdefault(module, []).append((rid, title))
    unused = sorted(set(OVERRIDE) - used)
    if unused:
        sys.exit(f'overrides that match no rule: {unused}')
    total = sum(len(v) for v in placed.values())
    out = ['# ForeverSquire job map', '',
           f'Every one of the {total} top-level rules in ArthasForever2\'s RULES.md has one home here, in a ForeverSquire module, '
           'or is dropped on purpose. Sub-rules (06a, 06b...) go with their parent. Generated by jobs_map.py, which fails '
           'when a rule has no home, so nothing is left behind without anyone noticing.', '',
           'A rule listed here is a job the module takes over, not a rule it keeps word for word: in ForeverSquire most become a '
           'setting, a list line (a class kit item) or a need with an urgency.', '']
    group = None
    for g, module, job in MODULES:
        if g != group:
            out += [f'## {g}', '']
            group = g
        rs = placed.get(module, [])
        out += [f'### {module}', '', job, '']
        if rs:
            out += [f'- {rid} {title}' for rid, title in rs]
        else:
            out += ['- (new in ForeverSquire: no ArthasForever2 rule)']
        out.append('')
    (ROOT / 'JOBS.md').write_text('\n'.join(out), encoding='utf-8')
    print(f'{total} rules placed in {len(placed)} of {len(MODULES)} modules')
    for g, module, _ in MODULES:
        print(f'  {module}: {len(placed.get(module, []))}')


if __name__ == '__main__':
    main()
