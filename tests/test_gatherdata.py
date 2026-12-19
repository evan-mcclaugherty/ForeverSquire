"""FARM-42n: the addon's gathering spots (Data/GatherData.lua) are rebuilt when GatherMate2_Data on disk is a new
version, and the kept copy in sources/gathermate2 goes with it."""
import shutil
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))
import build_gatherdata as B  # noqa: E402


class RefreshTests(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp())
        shutil.copytree(B.KEPT / 'AddOns', self.tmp / 'AddOns')
        shutil.copytree(B.KEPT / 'SavedVariables', self.tmp / 'SavedVariables')
        self.out = self.tmp / 'GatherData.lua'
        self.kept = self.tmp / 'kept'
        self.addons, self.saved = self.tmp / 'AddOns', self.tmp / 'SavedVariables'

    def tearDown(self):
        shutil.rmtree(self.tmp, ignore_errors=True)

    def refresh(self):
        return B.refresh(self.addons, self.saved, self.out, self.kept)

    def set_version(self, v):
        for toc in (self.addons / 'GatherMate2_Data').glob('*.toc'):
            text = toc.read_text(encoding='utf-8')
            toc.write_text(__import__('re').sub(r'## Version: \S+', '## Version: ' + v, text), encoding='utf-8')

    def test_a_new_version_rebuilds_once_and_names_its_version(self):
        self.set_version('v2026-11-21')
        self.assertIn('-> v2026-11-21', self.refresh())
        self.assertEqual(B.built_version(self.out), B.data_version(self.addons))
        self.assertIsNone(self.refresh())                       # the same version: nothing to do
        self.set_version('v2026-12-05')
        self.assertIn('v2026-11-21 (578) -> v2026-12-05 (578)', self.refresh())
        # the kept copy follows, so a build never needs the game's folders
        self.assertEqual(B.data_version(self.kept / 'AddOns'), 'v2026-12-05 (578)')

    def test_no_gathermate2_on_disk_changes_nothing(self):
        shutil.rmtree(self.addons / 'GatherMate2_Data')
        self.assertIsNone(self.refresh())
        self.assertFalse(self.out.exists())

    def test_the_addons_file_names_the_version_it_was_built_from(self):
        self.assertIsNotNone(B.built_version())


if __name__ == '__main__':
    unittest.main()
