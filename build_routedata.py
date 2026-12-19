"""Write AddOns/ArthasForever2/Data/Recipes.lua from data/recipes.json (PROF-60).

data/recipes.json is Forever's own profession list (SeeMeta's WoW Forever pages, read by forever/recipes.py): every
recipe's orange, yellow, green and grey skill, its parts, and where it is learned (trainer, auto, book with its item).
The addon gets it as one compact line a recipe, read on first use (Rules/Routes.lua):

    prof|kind|id|name|orange|yellow|green|grey|source|book|parts

kind: i (makes an item, id is the item) or s (a spell, an enchant: id is the spell). A missing number is empty
(a trainer's recipe has no orange here: its learn skill is the trainer's, from the guide). parts: id:qty,id:qty.

    python build_routedata.py
"""
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent
SRC = ROOT / 'data' / 'recipes.json'
OUT = ROOT / 'AddOns' / 'ArthasForever2' / 'Data' / 'Recipes.lua'


def num(v):
    return '' if v is None else str(int(v))


def row(r):
    name = str(r['name']).replace('|', '/').replace('\n', ' ')
    parts = ','.join(f"{int(x['id'])}:{int(x['qty'])}" for x in r.get('reagents') or [] if x.get('id'))
    kind = 'i' if r.get('kind') == 'item' else 's'
    src = {'trainer': 't', 'auto': 'a', 'book': 'b'}.get(r.get('source'), r.get('source') or '')
    return '|'.join([r['profession'], kind, str(int(r['id'])), name, num(r.get('orange')), num(r.get('yellow')),
                     num(r.get('green')), num(r.get('grey')), src, num(r.get('book')), parts])


def lua_str(s):
    return '"' + s.replace('\\', '\\\\').replace('"', '\\"') + '"'


def build(src=SRC, out=OUT):
    d = json.loads(Path(src).read_text(encoding='utf-8'))
    rows = [row(r) for r in d['recipes']]
    lines = [
        '-- Written by build_routedata.py from data/recipes.json: Forever\'s own profession list (PROF-60). Data only;',
        '-- regenerate, do not edit. One line a recipe: prof|kind|id|name|orange|yellow|green|grey|source|book|parts.',
        f"-- Source {d.get('source')} captured {d.get('captured')}. {len(rows)} recipes.",
        'local _, NS = ...',
        f"NS.RecipeData = {{captured = {lua_str(str(d.get('captured')))}, rows = {{",
    ]
    lines += ['    ' + lua_str(x) + ',' for x in rows]
    lines += ['}}', '']
    Path(out).write_text('\n'.join(lines), encoding='utf-8')
    return len(rows)


if __name__ == '__main__':
    n = build()
    print(f'{n} recipes written to {OUT}')
    sys.exit(0)
