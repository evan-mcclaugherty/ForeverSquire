"""DATA-20: the addon's data follows QuestieDB, ForeverDungeonJournal and GatherMate2_Data: what changed on disk is
built again (QuestieDB first, then the farm mobs and the dungeons), what did not is left alone."""
import shutil
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))
import data_sources as DS  # noqa: E402


class FakeSource:
    """A builder: its stamp on disk, the stamp its built file names, and the builds it was asked for."""
    def __init__(self, tmp, name, have):
        self.have, self.built = have, []
        self.OUT = tmp / f'{name}.lua'
        self.KEPT = tmp / 'kept' / name
        self.OUT.write_text(f'-- Source: {have} -- rebuilt on install when it changes (DATA-20)\n', encoding='utf-8')

    def source_stamp(self, folder):
        return self.have

    def source_files(self, folder):
        return [f for f in Path(folder).rglob('*') if f.is_file()]

    def main(self, argv):
        self.built.append(argv[1])
        self.OUT.write_text(f'-- Source: {self.have} -- rebuilt\n', encoding='utf-8')
        return 0


class FakeGather:
    def __init__(self):
        self.msg = None

    def refresh(self, addons, saved):
        return self.msg


class RefreshAllTests(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp())
        self.addons = self.tmp / 'AddOns'
        (self.addons / 'QuestieDB').mkdir(parents=True)
        (self.addons / 'QuestieDB' / 'QuestieDB_Forever.toc').write_text('## Version: 1.1.6\n', encoding='utf-8')
        (self.addons / 'ForeverDungeonJournal').mkdir(parents=True)
        (self.addons / 'ForeverDungeonJournal' / 'ForeverDungeonJournal.toc').write_text('## Version: 2.1.5\n', encoding='utf-8')
        self.Q = FakeSource(self.tmp, 'Q', 'QuestieDB 1.1.6 (aaa)')
        self.D = FakeSource(self.tmp, 'D', 'ForeverDungeonJournal 2.1.5 (bbb)')
        self.G = FakeGather()
        self.farmed, self.said = [], []

    def tearDown(self):
        shutil.rmtree(self.tmp, ignore_errors=True)

    def run_all(self):
        return DS.refresh_all(self.addons, log=self.said.append, Q=self.Q, D=self.D, G=self.G, farm=self.farmed.append)

    def test_nothing_changed_builds_nothing(self):
        self.assertEqual(self.run_all(), [])
        self.assertEqual((self.Q.built, self.D.built, self.farmed), ([], [], []))
        self.assertIn('unchanged', self.said[-1])

    def test_a_new_questiedb_builds_quests_then_farm_mobs_and_dungeons(self):
        self.Q.have = 'QuestieDB 1.1.7 (ccc)'
        self.assertEqual(self.run_all(), ['QuestieDB', 'ForeverDungeonJournal'])
        self.assertEqual(len(self.Q.built), 1)
        self.assertEqual(len(self.farmed), 1)
        self.assertEqual(len(self.D.built), 1)                         # the dungeons read the new quest data
        self.assertTrue((self.Q.KEPT / 'QuestieDB_Forever.toc').exists())  # the kept copy follows
        self.assertEqual(self.run_all(), [])                           # built once

    def test_a_new_journal_builds_only_the_dungeons(self):
        self.D.have = 'ForeverDungeonJournal 2.1.6 (ddd)'
        self.assertEqual(self.run_all(), ['ForeverDungeonJournal'])
        self.assertEqual((self.Q.built, self.farmed), ([], []))
        self.assertTrue((self.D.KEPT / 'ForeverDungeonJournal.toc').exists())

    def test_a_source_not_on_disk_changes_nothing(self):
        shutil.rmtree(self.addons / 'QuestieDB')
        shutil.rmtree(self.addons / 'ForeverDungeonJournal')
        self.Q.have = self.D.have = 'something else'
        self.assertEqual(self.run_all(), [])

    def test_the_gathering_spots_go_with_them(self):
        self.G.msg = 'gathering spots rebuilt: GatherMate2_Data v1 -> v2'
        self.assertEqual(self.run_all(), ['GatherMate2_Data'])
        self.assertIn(self.G.msg, self.said)

    def test_a_new_gathermate2_data_is_built_with_gathermate2_itself_gone(self):
        # 11-28: GatherMate2 was taken out and only GatherMate2_Data kept; the refresh then skipped every new
        # GatherMate2_Data in silence. The node names now come from the kept copy of its Constants.lua.
        import build_gatherdata as BG
        kept = self.tmp / 'kept'
        (kept / 'AddOns' / 'GatherMate2').mkdir(parents=True)
        (kept / 'AddOns' / 'GatherMate2' / 'Constants.lua').write_text('-- names\n', encoding='utf-8')
        data = self.addons / 'GatherMate2_Data'
        (data / 'Forever').mkdir(parents=True)
        (data / 'GatherMate2_Data_Classic.toc').write_text('## Version: v2026-12-01\nForever\\GatherMateData.lua\n', encoding='utf-8')
        built = []
        real = BG.build
        BG.build = lambda addons, saved, out=None, gm=None: built.append(Path(gm)) or 0
        try:
            msg = BG.refresh(self.addons, self.tmp / 'SavedVariables', out=self.tmp / 'GatherData.lua', kept=kept)
        finally:
            BG.build = real
        self.assertEqual(built, [kept / 'AddOns' / 'GatherMate2'])
        self.assertIn('v2026-12-01', msg)
        self.assertTrue((kept / 'AddOns' / 'GatherMate2' / 'Constants.lua').exists())   # the kept names stay

    def test_the_built_files_name_their_sources(self):
        data = ROOT / 'AddOns' / 'ArthasForever2' / 'Data'
        self.assertTrue(DS.stamp_of(data / 'QuestieData.lua').startswith('QuestieDB '))
        self.assertTrue(DS.stamp_of(data / 'DungeonData.lua').startswith('ForeverDungeonJournal '))
        self.assertTrue(DS.stamp_of(data / 'GatherData.lua').startswith('GatherMate2_Data '))


if __name__ == '__main__':
    unittest.main()
