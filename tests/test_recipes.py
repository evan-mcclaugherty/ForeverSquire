"""The recipe catalogue: parsing SeeMeta's pages, the Lua data file, and the addon's lookups."""
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from forever import recipes  # noqa: E402

try:
    from lupa.lua51 import LuaRuntime
except ImportError:
    LuaRuntime = None

MOCK = (ROOT / 'tests' / 'wow_mock.lua').as_posix()
PAGES = ROOT / 'data' / 'seemeta'

# Four rows in the page's own markup: a recipe item with reputation, a trainer recipe (three skill
# numbers), a rank recipe, and an enchant (a spell, not an item). Icons and classes trimmed.
PAGE = '''<html><head><title>WoW Forever Alchemy Recipes (Updated October 2026) | SeeMeta</title>
<link rel="canonical" href="https://seemeta.com/en/wow-forever/professions/alchemy"></head><body>
<h2>Recipes by skill <span>4</span></h2><ul>
<li style=""><!--[--><a data-name href="https://www.wowhead.com/forever/item=250339" target="_blank"><span data-ico><img></span><span class="min-w-0"><span class="block break-keep wrap-break-word"><span data-t class="text-wf-q1 font-semibold">Minor Mageblood Elixir</span><b data-new>New</b></span><!----></span></a><ul data-reag><!--[--><li><a data-ico href="https://www.wowhead.com/forever/item=785" title="Mageroyal"><img><b data-n>2</b></a></li><li><a data-ico href="https://www.wowhead.com/forever/item=3371" title="Empty Vial"><img><!----></a></li><!--]--></ul><p data-skill><!--[--><span>25<!----></span><span>30<!----></span><span>33<!----></span><span>35<!----></span><!--]--></p><p data-src><span data-l>Source</span><!--[--><span class="inline-flex"><a data-book href="https://www.wowhead.com/forever/item=250375" target="_blank"><span data-ico><img></span><span data-t class="text-wf-q1">Recipe: Minor Mageblood Elixir</span></a><span>skill 25, Friendly with Nightclaw Druids</span></span><!--]--></p><!--]--></li>
<li style="display:none;"><!--[--><a data-name href="https://www.wowhead.com/forever/item=279962" target="_blank"><span data-ico><img></span><span class="min-w-0"><span class="block break-keep wrap-break-word"><span data-t class="text-wf-q1 font-semibold">Incense Candle</span><b data-new>New</b></span><span class="block text-xs break-keep text-seemeta-1">Craft an Incense Candle.</span></span></a><ul data-reag><!--[--><li><a data-ico href="https://www.wowhead.com/forever/item=2447" title="Peacebloom"><img><!----></a></li><li><a data-ico href="https://www.wowhead.com/forever/item=765" title="Silverleaf"><img><!----></a></li><!--]--></ul><p data-skill><!--[--><span title="Learned from a trainer"><span class="sr-only">Learned from a trainer</span></span><span>20<!----></span><span>23<!----></span><span>25<!----></span><!--]--></p><p data-src><span data-l>Source</span><span>No recipe item, usually learned from a trainer</span></p><!--]--></li>
<li style="display:none;"><!--[--><a data-name href="https://www.wowhead.com/forever/item=5631" target="_blank"><span data-ico><img></span><span class="min-w-0"><span class="block break-keep wrap-break-word"><span data-t class="text-wf-q1 font-semibold">Rage Potion</span><!----></span><!----></span></a><ul data-reag><!--[--><li><a data-ico href="https://www.wowhead.com/forever/item=5635" title="Sharp Claw"><img><!----></a></li><li><a data-ico href="https://www.wowhead.com/forever/item=8836" title="Arthas&#39; Tears"><img><b data-n>3</b></a></li><!--]--></ul><p data-skill><!--[--><span>1<!----></span><span>10<!----></span><span>13<!----></span><span>15<!----></span><!--]--></p><p data-src><span data-l>Source</span><span>Learned automatically with the profession rank</span></p><!--]--></li>
<li style="display:none;"><!--[--><a data-name href="https://www.wowhead.com/forever/spell=7418" target="_blank"><span data-ico><img></span><span class="min-w-0"><span class="block break-keep wrap-break-word"><span data-t class="text-wf-q1 font-semibold">Enchant Bracer - Inferior Stamina</span><!----></span><span class="block text-xs break-keep text-seemeta-1">Permanently enchant bracers.</span></span></a><ul data-reag><!--[--><li><a data-ico href="https://www.wowhead.com/forever/item=247786" title="Mote of Magic"><img><!----></a></li><!--]--></ul><p data-skill><!--[--><span>1<!----></span><span>20<!----></span><span>23<!----></span><span>25<!----></span><!--]--></p><p data-src><span data-l>Source</span><span>Learned automatically with the profession rank</span></p><!--]--></li>
</ul><h2>Frequently asked questions</h2></body></html>'''


class ParserTests(unittest.TestCase):
    def test_rows(self):
        profession, url, stated, rows = recipes.parse_page(PAGE)
        self.assertEqual((profession, stated, len(rows)), ('Alchemy', 4, 4))
        self.assertEqual(url, 'https://seemeta.com/en/wow-forever/professions/alchemy')
        book, trainer, auto, enchant = rows
        self.assertEqual((book['id'], book['kind'], book['name'], book['new'], book['quality']), (250339, 'item', 'Minor Mageblood Elixir', True, 1))
        self.assertEqual([(g['id'], g['qty']) for g in book['reagents']], [(785, 2), (3371, 1)])
        self.assertEqual((book['orange'], book['yellow'], book['green'], book['grey']), (25, 30, 33, 35))
        self.assertEqual((book['source'], book['book'], book['bookName'], book['bookSkill'], book['rep']),
                         ('book', 250375, 'Recipe: Minor Mageblood Elixir', 25, 'Friendly with Nightclaw Druids'))
        self.assertEqual((trainer['source'], trainer['orange'], trainer['yellow'], trainer['description']), ('trainer', None, 20, 'Craft an Incense Candle.'))
        self.assertEqual((auto['source'], auto['new'], auto['reagents'][1]['name'], auto['reagents'][1]['qty']), ('auto', False, "Arthas' Tears", 3))
        self.assertEqual((enchant['kind'], enchant['id'], enchant['reagents'][0]['id']), ('spell', 7418, 247786))

    def test_folder_catalogue_and_lua(self):
        with tempfile.TemporaryDirectory() as tmp:
            tmp = Path(tmp)
            (tmp / 'alchemy.html').write_text(PAGE, encoding='utf-8')
            (tmp / 'unrelated.html').write_text('<html><title>Something else</title></html>', encoding='utf-8')
            cat = recipes.parse_folder(tmp)
        self.assertEqual(list(cat['professions']), ['Alchemy'])
        self.assertEqual(cat['problems'], [])
        self.assertEqual(cat['items']['250375'], 'Recipe: Minor Mageblood Elixir')
        self.assertEqual(cat['items']['8836'], "Arthas' Tears")
        lua = recipes.to_lua(cat)
        self.assertIn('{p="Alchemy", id=250339, k="item", n="Minor Mageblood Elixir", q=1, new=true, o=25, y=30, g=33, gr=35, s="book", b=250375, rep="Friendly with Nightclaw Druids", r={{785,2}, {3371,1}}},', lua)
        self.assertIn('{p="Alchemy", id=279962, k="item", n="Incense Candle", q=1, new=true, y=20, g=23, gr=25, s="trainer", r={{2447,1}, {765,1}}},', lua)
        self.assertIn('[8836] = "Arthas\' Tears",', lua)
        self.assertTrue(lua.isascii())

    def test_lua_string_keeps_utf8_bytes(self):
        self.assertEqual(recipes.lua_string('Gnome "x" \\ é'), '"Gnome \\"x\\" \\\\ \\195\\169"')

    @unittest.skipUnless(PAGES.is_dir(), 'saved SeeMeta pages are not in data/seemeta')
    def test_saved_pages_match_their_stated_totals(self):
        cat = recipes.parse_folder(PAGES)
        self.assertEqual(cat['problems'], [])
        self.assertEqual(len(cat['professions']), 11)
        self.assertEqual(sum(p['count'] for p in cat['professions'].values()), len(cat['recipes']))
        self.assertTrue(all(r['orange'] is not None or r['source'] == 'trainer' for r in cat['recipes']))
        self.assertTrue(all(r['source'] in ('auto', 'trainer', 'book') for r in cat['recipes']))
        self.assertTrue(all(r['reagents'] for r in cat['recipes']))


if __name__ == '__main__':
    unittest.main()
