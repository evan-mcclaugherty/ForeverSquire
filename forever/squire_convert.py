"""ArthasForever2's saved data carried over to ForeverSquire, once (docs/history/REBUILD-DATA.md, squire/spec/foundation.md).

convert(af2db) sorts what is worth keeping into buckets by the ForeverSquire module that will own it; each module takes
its bucket the first time it starts (Saved.takeImported). The rest is dropped on purpose: caches the game answers again,
computed results, plans and read-outs. to_lua() writes the import as the addon's Data/Import.lua; every key keeps its
type (an item key '2589' stays a string, Q-SV-09)."""
import time

from forever import savedvars
from forever.sync import lua_exact

FROM = 'ArthasForever2'

# Fact kinds kept whole, by their new owner (docs/history/REBUILD-DATA.md, "Carry over").
FACTS = {
    'vendor': 'World', 'sells': 'World', 'vendorsIn': 'World', 'trainer': 'World', 'place': 'World',
    'training': 'Training', 'trainerReads': 'Training', 'trainRecord': 'Training',
    'flights': 'Travel', 'flightCosts': 'Travel', 'hearthBind': 'Travel',
    'favorCost': "Merchant's Favor", 'favor': "Merchant's Favor",
    'houseRecord': 'Auction', 'houseCheck': 'Auction', 'houseReset': 'Auction', 'rollName': 'Auction',
    'houseQuirks': 'Auction',
    'skillUps': 'Craft routes', 'bands': 'Craft routes', 'trainerRefused': 'Craft routes',
    'bags': 'Characters', 'bank': 'Characters', 'equipped': 'Characters', 'mailbox': 'Characters',
    'transit': 'Characters', 'spells': 'Characters', 'skills': 'Characters', 'identity': 'Characters',
    'where': 'Characters', 'proficiency': 'Characters', 'gearSpec': 'Characters', 'quests': 'Characters',
    'holdBin': 'Bags', 'deadItems': 'Bags', 'planBuys': 'Bags',
    'gearBought': 'Gear', 'campItems': 'Camping', 'booksDone': 'Library', 'studySpots': 'Library',
    'notHere': 'Quests', 'notOffered': 'Quests', 'questLater': 'Quests',
    'deSeen': 'Enchanting', 'comprehendRefused': 'Library', 'portalLessons': 'Training',
    'dungeonWalk': 'Dungeons', 'dungeonRuns': 'Dungeons',
    'levelPlanLog': 'Pace', 'paceShared': 'Party', 'flipStock': 'Flips',
    'settings': 'Settings',
    'gatherSpots': 'Gathering',      # his own herb and ore finds (FARM-42m)
}
# Top-level parts kept whole.
TOP = {
    'pace': 'Pace', 'walks': 'Travel', 'questsDone': 'Quests', 'npcSeen': 'Quests', 'enchantAsk': 'Enchanting',
    'summary': 'Characters', 'rested': 'Characters', 'restedRates': 'Characters', 'restedMax': 'Characters',
    'shareId': 'Desktop link', 'hud': 'HUD',
    'scanState': 'Auction',          # the install's contributor token and when each house was last asked (Q-AH-05)
}
# Capped logs kept: the gold ledger (the measured gold an hour) and the listings given up on (3 strikes).
LOGS = {'ledger': 'Gold', 'giveup': 'Auction'}   # the farm log (0.76 MB) is dropped: Farming measures spots again (docs/history/REBUILD-DATA.md)
# What the game taught about an item that a tooltip read again would not say (the rest of 'item' is a cache).
ITEM_LEARNED = ('refuse', 'noDisenchant', 'bundles', 'crate', 'camp', 'campProf', 'campSkill', 'scarce', 'bagSlots',
                'open', 'questStart', 'lockSkill', 'locked', 'lure')


def _recipes_known(recipes):
    """Each character's learned recipes by profession, {char = {at, v = {prof = {recipeId = true}}}}: the reagents,
    colours and names come again from Forever's recipe list and the profession windows."""
    out = {}
    for char, rec in (recipes or {}).items():
        if not isinstance(rec, dict):
            continue
        profs = {}
        for prof, list_ in (rec.get('v') or {}).items():
            known = {str(rid): True for rid, r in (list_ or {}).items() if isinstance(r, dict) and r.get('learned')}
            profs[prof] = known
        out[char] = {'at': rec.get('at'), 'src': rec.get('src'), 'v': profs}
    return out


def _items_learned(items):
    out = {}
    for key, rec in (items or {}).items():
        v = rec.get('v') if isinstance(rec, dict) else None
        if not isinstance(v, dict):
            continue
        kept = {f: v[f] for f in ITEM_LEARNED if f in v}
        if kept:
            out[key] = {'at': rec.get('at'), 'src': rec.get('src'), 'v': kept}
    return out


def convert(af2db, now=None):
    """{'stamp', 'from', 'made', 'buckets': {owner: {part: data}}} from ArthasForever2DB as savedvars reads it."""
    buckets = {}

    def put(owner, part, data):
        if data in (None, {}, []):
            return
        buckets.setdefault(owner, {})[part] = data

    facts = af2db.get('facts') or {}
    for kind, owner in FACTS.items():
        put(owner, kind, facts.get(kind))
    put('Craft routes', 'recipesKnown', _recipes_known(facts.get('recipes')))
    put('Item data', 'itemLearned', _items_learned(facts.get('item')))
    for part, owner in TOP.items():
        put(owner, part, af2db.get(part))
    logs = af2db.get('logs') or {}
    for name, owner in LOGS.items():
        put(owner, 'log:' + name, logs.get(name))
    return {'stamp': int(now if now is not None else time.time()), 'from': FROM, 'made': int(time.time()),
            'buckets': buckets}


def to_lua(result):
    return ('-- Written once by the ForeverSquire app: ArthasForever2\'s saved data carried over, by the module that\n'
            '-- will own it (docs/history/REBUILD-DATA.md, forever/squire_convert.py).\n'
            'local _, FS = ...\n'
            'FS.imported = ' + lua_exact(result) + '\n')


EMPTY = ('-- Written by the ForeverSquire app: the carried-over data was taken (ForeverSquireDB.importStamp).\n'
         'local _, FS = ...\nFS.imported = nil\n')


def convert_file(path):
    saved = savedvars.load_file(path)
    db = saved.get('ArthasForever2DB') or {}
    from pathlib import Path
    return convert(db, now=Path(path).stat().st_mtime)


def sizes(result):
    """Bytes of each owner's bucket as written, largest first."""
    out = [(owner, len(lua_exact(b))) for owner, b in result['buckets'].items()]
    return sorted(out, key=lambda x: -x[1])
