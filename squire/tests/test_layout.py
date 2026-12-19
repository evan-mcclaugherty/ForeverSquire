"""The addon's layout: every file in the .toc, and only the game adapter touches the game."""
import unittest

from harness import ADDON, SquireCase, toc_field, toc_files


class LayoutTests(SquireCase):
    def test_every_lua_file_is_in_the_toc_and_every_toc_line_is_a_file(self):
        on_disk = sorted(p.relative_to(ADDON).as_posix() for p in ADDON.rglob('*.lua'))
        self.assertEqual(sorted(toc_files()), on_disk)

    def test_it_runs_on_the_same_client_as_arthasforever2(self):
        af2 = (ADDON.parent / 'ArthasForever2' / 'ArthasForever2.toc').read_text(encoding='utf-8')
        self.assertIn('## Interface: ' + toc_field('Interface'), af2)

    def test_a_module_that_reaches_for_the_game_fails(self):
        s = self.make()
        with self.assertRaises(Exception) as caught:
            s.module("local f = CreateFrame('Frame')", name='Modules/Sneaky.lua')
        self.assertIn('Modules/Sneaky.lua reached for the global CreateFrame', str(caught.exception))

    def test_a_module_that_sets_a_global_fails(self):
        s = self.make()
        with self.assertRaises(Exception) as caught:
            s.module("Leaky = 1", name='Modules/Leaky.lua')
        self.assertIn('set the global Leaky', str(caught.exception))


if __name__ == '__main__':
    unittest.main()
