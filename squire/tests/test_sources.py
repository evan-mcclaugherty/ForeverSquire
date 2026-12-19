"""The data sources (forever/squire_sources.py) and the data plugs on the real data (squire/spec/data-plugs.md):
the newest data each time a source addon updates, never an older copy over newer data, and every plug's contract."""
import os
import re
import shutil
import struct
import sys
import tempfile
import time
import unittest
from pathlib import Path

from harness import ADDON, ROOT, Squire, SquireCase

sys.path.insert(0, str(ROOT))
from forever import squire_sources as SS  # noqa: E402

TAILORING = '''local _, FLT = ...
FLT.PROFESSION_RECIPES = FLT.PROFESSION_RECIPES or {}
FLT.PROFESSION_RECIPES["Tailoring"] = {
  {s=2963, i=2996, n="Bolt of Linen Cloth", q=1, cat="Reagents", req=1, y=25, g=37, gr=50, r={{2589,2,"Linen Cloth"}}, start=true},
  {s=2389, i=2572, n="Red Linen Robe", q=2, cat="Robes", req=25, y=50, g=67, gr=85, r={{2996,3,"Bolt of Linen Cloth"}}, ri=2598, rn="Pattern: Red Linen Robe"},
}
'''


def dbcache(records, other=True):
    """A hotfix cache as the game writes it (DATA-31): records (push, record, status, spell, ((item, count), ...))."""
    b = b'XFTH' + struct.pack('<II', 9, 71346) + bytes(32)
    if other:                                                       # another table's record first
        b += b'XFTH' + struct.pack('<iiIIIIB3x', 0, 1, 0, 0x46C66698, 2389, 4, 1) + b'Robe'
    for push, rid, status, spell, mats in records:
        mats = list(mats) + [(0, 0)] * (8 - len(mats))
        data = struct.pack('<i8i8h', spell, *[m[0] for m in mats], *[m[1] for m in mats]) + bytes(24)
        b += b'XFTH' + struct.pack('<iiIIIIB3x', 0, push, 0, SS.SPELL_REAGENTS, rid, len(data), status) + data
    return b


class SourceFolders:
    def __init__(self, version='6.3.0'):
        self.tmp = tempfile.TemporaryDirectory()
        root = Path(self.tmp.name)
        self.addons, self.data = root / 'Interface' / 'AddOns', root / 'Data'
        self.cache = root / 'Cache' / 'ADB' / 'enUS' / 'DBCache.bin'
        self.ofa = self.addons / 'OneForAll'
        (self.ofa / 'Data' / 'Professions').mkdir(parents=True)
        self.set_version(version)
        (self.ofa / 'Data' / 'Professions' / 'Tailoring.lua').write_text(TAILORING, encoding='utf-8')
        self.said = []

    def set_version(self, v):
        (self.ofa / 'OneForAll.toc').write_text(f'## Title: OneForAll\n## Version: {v}\n', encoding='utf-8')

    def touch(self, extra):
        f = self.ofa / 'Data' / 'Professions' / 'Tailoring.lua'
        f.write_text(TAILORING + extra, encoding='utf-8')
        t = time.time() + 5
        os.utime(f, (t, t))

    def refresh(self, state=None):
        return SS.refresh(self.addons, self.data, self.said.append, state)

    def hotfix(self, records, other=True):
        self.cache.parent.mkdir(parents=True, exist_ok=True)
        self.cache.write_bytes(dbcache(records, other))
        t = time.time() + 10
        os.utime(self.cache, (t, t))

    def robe(self):
        from lupa import LuaRuntime
        lua = LuaRuntime()
        lua.execute('FS = {}')
        f = lua.eval('function(s) local fn = assert((loadstring or load)(s)); local S = {}; fn("ForeverSquire", S); return S.RecipeData end')
        d = f((self.data / 'RecipeData.lua').read_text(encoding='utf-8'))
        for _, r in d['profs']['Tailoring'].items():
            if r['s'] == 2389:
                return [(m[1], m[2], m[3]) for _, m in sorted(r['r'].items())]


class RefreshTests(unittest.TestCase):
    def setUp(self):
        self.f = SourceFolders()
        self.addCleanup(self.f.tmp.cleanup)

    def test_a_source_is_built_once_and_names_itself(self):
        self.assertEqual(self.f.refresh(), ['OneForAll'])
        name, version, fp = SS.read_stamp(self.f.data / 'RecipeData.lua')
        self.assertEqual((name, version), ('OneForAll', '6.3.0'))
        self.assertEqual(self.f.refresh(), [])                      # nothing changed: nothing built

    def test_an_update_is_built_again(self):
        state = {}
        self.f.refresh(state)
        self.f.set_version('6.3.1')
        self.f.touch('-- a new recipe\n')
        self.assertEqual(self.f.refresh(state), ['OneForAll'])
        self.assertEqual(SS.read_stamp(self.f.data / 'RecipeData.lua')[1], '6.3.1')

    def test_an_older_copy_never_replaces_newer_data(self):
        self.f.set_version('6.4.0')
        self.f.refresh()
        self.f.set_version('6.3.0')                                  # another PC's older OneForAll
        self.f.touch('-- older\n')
        self.assertEqual(self.f.refresh(), [])
        self.assertEqual(SS.read_stamp(self.f.data / 'RecipeData.lua')[1], '6.4.0')
        self.assertIn('older than the data', self.f.said[-1])

    def test_a_source_not_on_this_pc_leaves_the_data(self):
        self.f.refresh()
        before = (self.f.data / 'RecipeData.lua').read_text(encoding='ascii')
        shutil.rmtree(self.f.ofa)
        self.assertEqual(self.f.refresh(), [])
        self.assertEqual((self.f.data / 'RecipeData.lua').read_text(encoding='ascii'), before)

    def test_the_cheap_look_spares_the_fingerprint(self):
        state = {}
        self.f.refresh(state)
        calls = []
        src = SS.OneForAllRecipes()
        real = src.fingerprint
        src.fingerprint = lambda folder: calls.append(1) or real(folder)
        SS.refresh(self.f.addons, self.f.data, self.f.said.append, state, sources=[src])
        self.assertEqual(calls, [])

    def test_a_data_file_an_install_put_back_is_built_again(self):          # DATA-20a (12-14)
        # the app built OneForAll 6.15.0 into the game; the next install put the project's 6.9.0 back, and the app's
        # pass saw OneForAll unchanged: the game ran on 6.9.0's recipes until OneForAll updated again
        state = {}
        self.f.set_version('6.4.0')
        self.f.refresh(state)
        out = self.f.data / 'RecipeData.lua'
        out.write_text(re.sub(r'OneForAll 6\.4\.0 \(\w+\)', 'OneForAll 6.3.0 (4b542826a142)', out.read_text(encoding='utf-8'),
                              count=1), encoding='utf-8')
        t = time.time() + 20
        os.utime(out, (t, t))
        self.assertEqual(self.f.refresh(state), ['OneForAll'])
        self.assertEqual(SS.read_stamp(out)[1], '6.4.0')
        self.assertEqual(self.f.refresh(state), [])                 # and once only

    def test_the_games_hotfixes_give_a_recipe_its_materials(self):          # DATA-31 (12-14)
        # "they completely reduced the cost of merchants favor items to craft" (12-14): the 12-08 hotfixes live in the
        # game's cache, OneForAll still lists the old materials
        self.f.hotfix([(5, 40, 1, 2389, ((2996, 3), (2321, 1))),     # an older push of the robe's record
                       (9, 40, 1, 2389, ((2996, 2), (2589, 1))),     # the newest: 2 bolts and a Linen Cloth
                       (9, 41, 2, 2963, ((2589, 1),))])              # a record taken back: OneForAll's stays
        self.assertEqual(self.f.refresh(), ['OneForAll'])
        self.assertEqual(self.f.robe(), [(2996, 2, 'Bolt of Linen Cloth'), (2589, 1, 'Linen Cloth')])
        text = (self.f.data / 'RecipeData.lua').read_text(encoding='utf-8')
        self.assertIn("2 recipes, 1 with the materials of the game's hotfixes", text)

    def test_a_new_hotfix_builds_the_recipes_again_and_a_login_alone_does_not(self):
        state = {}
        self.f.hotfix([(9, 40, 1, 2389, ((2996, 2),))])
        self.assertEqual(self.f.refresh(state), ['OneForAll'])
        self.f.hotfix([(9, 40, 1, 2389, ((2996, 2),))], other=False)   # the cache rewritten at a login, same materials
        self.assertEqual(self.f.refresh(state), [])
        self.f.hotfix([(12, 40, 1, 2389, ((2996, 1),))])
        self.assertEqual(self.f.refresh(state), ['OneForAll'])
        self.assertEqual(self.f.robe(), [(2996, 1, 'Bolt of Linen Cloth')])

    def test_no_cache_or_a_broken_one_leaves_oneforalls_materials(self):
        self.f.cache.parent.mkdir(parents=True)
        self.f.cache.write_bytes(b'XFTH' + bytes(10))
        self.assertEqual(self.f.refresh(), ['OneForAll'])
        self.assertEqual(self.f.robe(), [(2996, 3, 'Bolt of Linen Cloth')])
        self.assertEqual(SS.hotfix_reagents(None), {})
        self.assertEqual(SS.hotfix_reagents(self.f.cache.parent / 'missing.bin'), {})

    def test_the_versions_compare_as_numbers(self):
        self.assertGreater(SS.version_key('6.10.0'), SS.version_key('6.9.9'))
        self.assertGreater(SS.version_key('v2026-12-01'), SS.version_key('v2026-11-21'))


GAME_ADDONS = Path(r'C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns')


@unittest.skipUnless((GAME_ADDONS / 'ShortestPathForever').is_dir() and (GAME_ADDONS / 'WhatsTraining').is_dir(),
                     'Shortest Path and WhatsTraining are on his PC only')
class Lua51Tests(unittest.TestCase):
    def test_the_builders_run_in_the_apps_lua_5_1_as_they_do_here(self):          # 11-30
        # the app's own lupa is Lua 5.1, whose load() takes no string: "ShortestPathForever not built: bad argument #1
        # to 'load' (function expected, got string)" on every pass since 11-28 (2625 times)
        import lupa
        import lupa.lua51
        import build_taxidata
        import build_trainingdata
        with tempfile.TemporaryDirectory() as tmp:
            outs = {}
            for name, runtime in (('51', lupa.lua51.LuaRuntime), ('new', lupa.LuaRuntime)):
                was = lupa.LuaRuntime
                lupa.LuaRuntime = runtime
                try:
                    for mod, src, out in ((build_taxidata, 'ShortestPathForever', 'TaxiData.lua'),
                                          (build_trainingdata, 'WhatsTraining', 'TrainingData.lua')):
                        f = Path(tmp) / (name + out)
                        self.assertEqual(mod.build(GAME_ADDONS / src, f), 0)
                        outs[name + out] = f.read_bytes()
                finally:
                    lupa.LuaRuntime = was
            self.assertEqual(outs['51TaxiData.lua'], outs['newTaxiData.lua'])
            self.assertEqual(outs['51TrainingData.lua'], outs['newTrainingData.lua'])


class RecipePlugTests(SquireCase):
    """The Recipe data plug on the data the project carries (built from his OneForAll by squire/build_data.py)."""
    def test_its_stamp_names_its_source(self):
        s = Squire(plugs=['RecipeData'])
        s.login()
        self.assertTrue(s.ev("NS.ask('Recipe data', 'stamp')").startswith('OneForAll '))

    def test_it_answers_from_the_forever_client_recipes(self):
        s = Squire(plugs=['RecipeData'])
        s.login()
        bolt = s.pyev("NS.ask('Recipe data', 'recipe', 2963)")
        self.assertEqual((bolt['n'], bolt['y'], bolt['g'], bolt['gr'], bolt['prof']), ('Bolt of Linen Cloth', 25, 37, 50, 'Tailoring'))
        self.assertEqual(s.ev("NS.ask('Recipe data', 'taughtBy', 2598).n"), 'Red Linen Robe')
        made = s.pyev("NS.ask('Recipe data', 'madeBy', 2996)")
        self.assertIn(2963, [r['s'] for r in made])
        profs = s.pyev("NS.ask('Recipe data', 'professions')")
        for prof in ('Alchemy', 'Blacksmithing', 'Cooking', 'Enchanting', 'Engineering', 'First Aid', 'Leatherworking', 'Tailoring'):
            self.assertIn(prof, profs)
        self.assertTrue(any(r.get('fav') for r in s.pyev("NS.ask('Recipe data', 'recipes', 'Blacksmithing')")))

    def test_what_its_data_lacks_is_nothing_never_an_error(self):
        s = Squire(plugs=['RecipeData'])
        s.login()
        for ask in ("'recipe', 999999999", "'madeBy', 'x'", "'taughtBy', nil", "'recipes', 'Underwater Basket Weaving'", "'bossDrops', 1"):
            self.assertIsNone(s.ev(f"NS.ask('Recipe data', {ask})"), ask)
        self.assertEqual(s.ev("NS.state('Recipe data')"), 'ready')

    def test_the_merchants_favor_recipes_cost_what_the_games_hotfixes_say(self):   # DATA-31 (12-14)
        if SS.hotfix_cache(GAME_ADDONS) is None:
            self.skipTest('the hotfix cache is on his PC only')
        s = Squire(plugs=['RecipeData'])
        s.login()
        bag = s.pyev("NS.ask('Recipe data', 'recipe', 1257443)")         # Mageweave Reagent Bag: 4 bolts until 12-08
        self.assertEqual({m[0]: m[1] for m in bag['r']}.get(4339), 2)

    def test_the_carried_data_is_what_his_oneforall_builds(self):
        live = SS.OneForAllRecipes().folder(Path(r'C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns'))
        if live is None:
            self.skipTest('OneForAll is on his PC only')
        src = SS.OneForAllRecipes()
        built = SS.read_stamp(ADDON / 'Data' / 'RecipeData.lua')
        self.assertEqual(built[2], src.fingerprint(live), 'run python squire/build_data.py: OneForAll updated')


if __name__ == '__main__':
    unittest.main()
