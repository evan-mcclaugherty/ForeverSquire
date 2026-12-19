"""The recipe catalogue: SeeMeta's WoW Forever profession pages, parsed into JSON and Catalog.lua.

Forever hides recipe data in game until a character learns the recipe, and there is no Blizzard
API. SeeMeta (https://seemeta.com/en/wow-forever/professions/<profession>) lists every recipe of
every profession from the beta client: product, reagents with counts, the four skill colours, and
where it comes from (learned with the rank, a trainer, or a recipe item with its skill and any
reputation needed). Saving each page from a browser and running

  python -m forever.recipes <folder with the saved .html pages>

writes data/recipes.json (the desktop's copy) and data/Catalog.lua (the same as Lua data, which
build_farmdata.py reads). Pages are server-rendered: every recipe is a <li> holding <a data-name> (the product,
a wowhead item or spell link), <ul data-reag> (reagents, <b data-n> for a count over one),
<p data-skill> (orange yellow green grey, or a trainer marker in place of orange) and <p data-src>.
"""
import html
import json
import re
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SOURCE = 'https://seemeta.com/en/wow-forever/professions/'
SCHEMA = 1

RE_TITLE = re.compile(r'<title>WoW Forever (.+?) Recipes', re.I)
RE_CANONICAL = re.compile(r'rel="canonical" href="([^"]+)"')
RE_STATED = re.compile(r'Recipes by skill\D{0,40}?(\d+)')
RE_ROW = re.compile(r'<a data-name href="https://www\.wowhead\.com/forever/(item|spell)=(\d+)"')
RE_NAME = re.compile(r'<span data-t class="text-wf-q(\d)[^"]*">(.*?)</span>', re.S)
RE_DESC = re.compile(r'<span class="block text-xs[^"]*">(.*?)</span>', re.S)
RE_REAG_LIST = re.compile(r'<ul data-reag>(.*?)</ul>', re.S)
RE_REAG = re.compile(r'<li>(.*?)</li>', re.S)
RE_REAG_ITEM = re.compile(r'item=(\d+)"[^>]*title="([^"]*)"')
RE_REAG_N = re.compile(r'<b data-n>(\d+)</b>')
RE_SKILL = re.compile(r'<p data-skill>(.*?)</p>', re.S)
RE_NUM = re.compile(r'<span>(\d+)<')
RE_SRC = re.compile(r'<p data-src>(.*?)</p>', re.S)
RE_BOOK = re.compile(r'<a data-book href="https://www\.wowhead\.com/forever/item=(\d+)"[^>]*>.*?<span data-t[^>]*>(.*?)</span>', re.S)
RE_BOOK_SKILL = re.compile(r'</a><span>skill (\d+)(?:, ([^<]+))?</span>')
RE_TAGS = re.compile(r'<[^>]+>')

SOURCES = {
    'Learned automatically with the profession rank': 'auto',
    'No recipe item, usually learned from a trainer': 'trainer',
}


def text(fragment):
    return html.unescape(RE_TAGS.sub('', fragment)).strip()


def parse_page(page):
    """One saved page -> (profession name, url, stated count, [recipe dict])."""
    title = RE_TITLE.search(page)
    if not title:
        raise ValueError('not a SeeMeta WoW Forever profession page')
    profession = html.unescape(title.group(1)).strip()
    canonical = RE_CANONICAL.search(page)
    body = page[page.find('<body'):]
    body = re.sub(r'<script.*?</script>', '', body, flags=re.S)
    stated = RE_STATED.search(RE_TAGS.sub('', body))
    starts = [m.start() for m in RE_ROW.finditer(body)]
    recipes = []
    for i, start in enumerate(starts):
        row = body[start:starts[i + 1] if i + 1 < len(starts) else len(body)]
        recipes.append(parse_row(row, profession))
    return profession, canonical.group(1) if canonical else None, int(stated.group(1)) if stated else None, recipes


def parse_row(row, profession):
    kind, pid = RE_ROW.match(row).groups()
    head, _, rest = row.partition('<ul data-reag>')
    quality, name = RE_NAME.search(head).groups()
    desc = RE_DESC.search(head)
    reagents = []
    reag_list = RE_REAG_LIST.search(row)
    for li in RE_REAG.findall(reag_list.group(1) if reag_list else ''):
        item = RE_REAG_ITEM.search(li)
        if not item:
            continue
        n = RE_REAG_N.search(li)
        reagents.append({'id': int(item.group(1)), 'name': html.unescape(item.group(2)), 'qty': int(n.group(1)) if n else 1})
    skill = RE_SKILL.search(row).group(1)
    nums = [int(x) for x in RE_NUM.findall(skill)]
    trainer = 'Learned from a trainer' in skill
    if trainer and len(nums) == 3:
        orange, (yellow, green, grey) = None, nums
    elif len(nums) == 4:
        orange, yellow, green, grey = nums
    else:
        raise ValueError(f'{profession}: {name}: unexpected skill row {nums!r}')
    src = RE_SRC.search(row)
    src = src.group(1) if src else ''
    rec = {
        'profession': profession, 'kind': kind, 'id': int(pid), 'name': html.unescape(name), 'quality': int(quality),
        'new': '<b data-new>' in head, 'description': text(desc.group(1)) if desc else '',
        'orange': orange, 'yellow': yellow, 'green': green, 'grey': grey,
        'reagents': reagents, 'source': 'other', 'sourceText': '',
    }
    book = RE_BOOK.search(src)
    if book:
        rec['source'] = 'book'
        rec['book'] = int(book.group(1))
        rec['bookName'] = html.unescape(book.group(2))
        bs = RE_BOOK_SKILL.search(src)
        if bs:
            rec['bookSkill'] = int(bs.group(1))
            if bs.group(2):
                rec['rep'] = html.unescape(bs.group(2)).strip()
            if rec['orange'] is None:  # a trainer marker next to a recipe item: the item's skill is the learn skill
                rec['orange'] = rec['bookSkill']
    else:
        plain = text(src.replace('<span data-l>Source</span>', ''))
        rec['source'] = SOURCES.get(plain, 'other')
        if rec['source'] == 'other':
            rec['sourceText'] = plain
    if trainer and rec['source'] == 'other' and not rec['sourceText']:
        rec['source'] = 'trainer'
    return rec


def parse_folder(folder):
    folder = Path(folder)
    pages = sorted(p for p in folder.glob('*.html') if RE_TITLE.search(p.read_text(encoding='utf-8', errors='replace')[:4000]))
    if not pages:
        raise FileNotFoundError(f'no SeeMeta profession pages in {folder}')
    professions, recipes, problems = {}, [], []
    for p in pages:
        name, url, stated, rows = parse_page(p.read_text(encoding='utf-8', errors='replace'))
        if name in professions:
            problems.append(f'{p.name}: {name} already read from another file; skipped')
            continue
        if stated is not None and stated != len(rows):
            problems.append(f'{p.name}: page says {stated} recipes, parsed {len(rows)}')
        professions[name] = {'url': url, 'file': p.name, 'count': len(rows)}
        recipes.extend(rows)
    items = {}
    for r in recipes:
        if r['kind'] == 'item':
            items[r['id']] = r['name']
        for g in r['reagents']:
            items[g['id']] = g['name']
        if r.get('book'):
            items[r['book']] = r['bookName']
    return {
        'schema': SCHEMA, 'captured': time.strftime('%Y-%m-%d'), 'source': SOURCE,
        'professions': professions, 'recipes': recipes, 'items': {str(k): v for k, v in sorted(items.items())},
        'problems': problems,
    }


def lua_string(s):
    """A Lua string literal that reproduces the UTF-8 bytes exactly; only printable ASCII is left bare."""
    out = []
    for b in str(s).encode('utf-8'):
        if b == 0x5c:
            out.append('\\\\')
        elif b == 0x22:
            out.append('\\"')
        elif 0x20 <= b <= 0x7e:
            out.append(chr(b))
        else:
            out.append('\\%03d' % b)
    return '"' + ''.join(out) + '"'


def to_lua(catalog):
    """Catalog.lua: data only. Recipes keep short keys; the addon's Recipes module indexes them."""
    L = ['-- Written by forever/recipes.py from SeeMeta\'s WoW Forever profession pages. Data only; regenerate, do not edit.',
         f'-- Source {catalog["source"]} captured {catalog["captured"]}. {len(catalog["recipes"])} recipes, {len(catalog["items"])} items.',
         'ArthasForeverCatalog = {',
         f'  schema = {catalog["schema"]}, captured = {lua_string(catalog["captured"])}, source = {lua_string(catalog["source"])},',
         '  professions = {' + ', '.join(lua_string(p) for p in catalog['professions']) + '},',
         '  items = {']
    for k, v in catalog['items'].items():
        L.append(f'    [{int(k)}] = {lua_string(v)},')
    L.append('  },')
    L.append('  recipes = {')
    for r in catalog['recipes']:
        f = [f'p={lua_string(r["profession"])}', f'id={r["id"]}', f'k={lua_string(r["kind"])}', f'n={lua_string(r["name"])}', f'q={r["quality"]}']
        if r['new']:
            f.append('new=true')
        if r['orange'] is not None:
            f.append(f'o={r["orange"]}')
        f += [f'y={r["yellow"]}', f'g={r["green"]}', f'gr={r["grey"]}', f's={lua_string(r["source"])}']
        if r.get('book'):
            f.append(f'b={r["book"]}')
        if r.get('rep'):
            f.append(f'rep={lua_string(r["rep"])}')
        if r['sourceText']:
            f.append(f'st={lua_string(r["sourceText"])}')
        f.append('r={' + ', '.join(f'{{{g["id"]},{g["qty"]}}}' for g in r['reagents']) + '}')
        L.append('    {' + ', '.join(f) + '},')
    L.append('  },')
    L.append('}')
    return '\n'.join(L) + '\n'


def write(catalog, json_path, lua_path):
    json_path = Path(json_path)
    json_path.parent.mkdir(parents=True, exist_ok=True)
    json_path.write_text(json.dumps(catalog, indent=1, ensure_ascii=False), encoding='utf-8')
    lua_path = Path(lua_path)
    tmp = lua_path.with_suffix('.lua.new')
    tmp.write_text(to_lua(catalog), encoding='ascii')
    tmp.replace(lua_path)


def main(argv=None):
    argv = list(sys.argv[1:] if argv is None else argv)
    folder = Path(argv[0]) if argv else ROOT / 'data' / 'seemeta'
    catalog = parse_folder(folder)
    json_path = ROOT / 'data' / 'recipes.json'
    lua_path = ROOT / 'data' / 'Catalog.lua'           # OTHER-02c: no longer in the old addon (build_farmdata.py reads it)
    write(catalog, json_path, lua_path)
    for name, p in catalog['professions'].items():
        print(f'{name:16} {p["count"]:4} recipes  ({p["file"]})')
    print(f'{len(catalog["recipes"])} recipes, {len(catalog["items"])} items -> {json_path} and {lua_path}')
    for p in catalog['problems']:
        print('PROBLEM: ' + p)
    return 1 if catalog['problems'] else 0


if __name__ == '__main__':
    sys.exit(main())
