"""The application's non-window parts: the addon installing itself, the update helper, version compare."""
import os
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))


class AppTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.old = os.environ.get('LOCALAPPDATA')
        os.environ['LOCALAPPDATA'] = self.tmp.name          # the app's config, db and log go here
        from forever import app
        self.app = app
        self.game = Path(self.tmp.name) / '_forever_'
        (self.game / 'Interface' / 'AddOns').mkdir(parents=True)
        (self.game / 'WTF').mkdir()
        self.logged = []
        # The real game may be running on this machine (the player plays while tests run): these tests ask
        # about a temporary folder, never the live client.
        import install_addon
        self.install_addon = install_addon
        self.real_running = install_addon.game_running
        install_addon.game_running = lambda: False

    def tearDown(self):
        self.install_addon.game_running = self.real_running
        if self.old is None:
            os.environ.pop('LOCALAPPDATA', None)
        else:
            os.environ['LOCALAPPDATA'] = self.old
        self.tmp.cleanup()

    def test_the_update_check_says_what_the_game_folder_holds_and_what_the_game_loaded(self):
        # The player (2026-11-15): "i think even though you see her updated i don't think hers is installing
        # correctly". The update check's line (kept in the server's log) says the addon's version in the
        # folder, an install error, another copy, a redirected install.
        addons = self.game / 'Interface' / 'AddOns'
        (addons / 'ForeverSquire').mkdir()
        (addons / 'ForeverSquire' / 'ForeverSquire.toc').write_text('## Title: ForeverSquire\n## Version: 0.7.1\n')
        r = self.app.addon_report(self.game, 'PermissionError:13')
        self.assertEqual((r['n'], r['e']), ('0.7.1', 'PermissionError:13'))
        self.assertNotIn('dup', r)
        self.assertNotIn('vs', r)
        # A second copy of the addon in another folder, and a copy Windows redirected into its VirtualStore.
        (addons / 'ArthasForever-old').mkdir()
        (addons / 'ArthasForever-old' / 'ArthasForever-old.toc').write_text('## Title: Arthas Forever\n## Version: 0.11.2\n')
        rel = Path(*addons.parts[1:]) if addons.drive else addons
        (Path(os.environ['LOCALAPPDATA']) / 'VirtualStore' / rel / 'ForeverSquire').mkdir(parents=True)
        r = self.app.addon_report(self.game)
        self.assertEqual((r.get('dup'), r.get('vs')), ('ArthasForever-old', '1'))
        self.assertEqual(self.app.addon_report(None), {'g': 'none'})

    def test_the_addon_installs_at_once_even_into_a_running_game(self):
        # The player (2026-11-13): "why can't you just install the addons again every time the desktop app
        # updates?" It was held until the game closed (2026-11-10, the crashes, never shown to come from
        # an install), and his partner's game kept the old addon through updates. Now it goes in at once and
        # says to /reload. The command line still refuses a running game unless told to go ahead.
        a = self.agent()
        self.install_addon.game_running = lambda: True
        self.assertTrue(a.auto_install_addon())
        self.assertTrue((self.game / 'Interface' / 'AddOns' / 'ForeverSquire' / 'ForeverSquire.toc').exists())
        self.assertTrue(any('Type /reload' in line for line in self.logged))
        self.assertFalse(a.install_waiting)
        self.assertFalse(a.install_if_waiting())                 # nothing waits
        self.assertEqual(self.install_addon.main(['install_addon.py', str(self.game / 'Interface' / 'AddOns')]), 3)
        # An install that fails (a file held open) is tried again on the next look.
        real = a.install
        a.install = lambda *names: (_ for _ in ()).throw(OSError('file in use'))
        (self.game / 'Interface' / 'AddOns' / 'ForeverSquire' / 'ForeverSquire.toc').unlink()
        self.assertFalse(a.auto_install_addon())
        self.assertTrue(a.install_waiting)
        a.install = real
        self.assertTrue(a.install_if_waiting())
        self.assertFalse(a.install_waiting)

    def agent(self):
        a = self.app.Agent(self.logged.append)
        self.assertTrue(a.set_game(self.game))
        return a

    def test_addon_installs_itself_once_then_only_when_newer(self):
        a = self.agent()
        self.assertTrue(a.auto_install_addon())
        installed = self.app.addon_version(self.game / 'Interface' / 'AddOns')
        self.assertEqual(installed, self.app.addon_version(ROOT / 'AddOns'))
        self.assertTrue(any('Type /reload' in l for l in self.logged), self.logged)
        self.assertFalse(a.auto_install_addon())              # same version: nothing to do
        toc = self.game / 'Interface' / 'AddOns' / 'ForeverSquire' / 'ForeverSquire.toc'
        toc.write_text(toc.read_text().replace(f'## Version: {installed}', '## Version: 0.0.1'))
        self.assertTrue(a.auto_install_addon())               # older: installed over
        self.assertEqual(self.app.addon_version(self.game / 'Interface' / 'AddOns'), installed)
        toc.write_text(toc.read_text().replace(f'## Version: {installed}', '## Version: 99.0.0'))
        self.assertFalse(a.auto_install_addon())              # newer than the app: left alone

    def test_an_update_goes_over_a_copy_it_put_there_after_its_file_list_grew(self):
        # 11-21 ("my partner's computer is AGAIN telling her to sell her arclight spanner"): her game ran the addon from
        # 11-20 morning through every update since. UI/HudMask.tga joined the fingerprinted files at 12:23 that day,
        # so each newer app found her copy's fingerprint changed and left it as one it never put there.
        a = self.agent()
        self.assertTrue(a.auto_install_addon())
        addons = self.game / 'Interface' / 'AddOns'
        mine = addons / 'ForeverSquire'
        key = f'{a.game}|ForeverSquire'
        # her copy: an older build (one file different, no HUD mask yet), its fingerprint taken over the 11-20 list
        util = mine / 'Foundation' / 'Core.lua'
        util.write_text(util.read_text(encoding='utf-8') + '\n-- an older build\n', encoding='utf-8')
        (mine / 'UI' / 'HudMask.tga').unlink()
        named = {'ForeverSquire.toc', *self.install_addon.toc_files(mine / 'ForeverSquire.toc')}
        old_list = (named | {'Bindings.xml'}) - {'Data/Feed.lua', 'Data/Import.lua'}          # an earlier list (EARLIER_KEPT)
        a.cfg['newAddonInstalled'] = {key: self.app.digest_of(addons, 'ForeverSquire', old_list)}
        a.cfg.pop('newAddonFiles', None)
        self.assertNotEqual(a.cfg['newAddonInstalled'][key], self.app.addon_digest(addons))   # what the bug saw
        self.assertTrue(a.put_there_by_me())
        self.assertTrue(a.auto_install_addon())
        self.assertTrue(any('new files' in line for line in self.logged), self.logged)
        self.assertEqual(self.app.addon_digest(addons), self.app.addon_digest(ROOT / 'AddOns'))
        self.assertTrue((mine / 'UI' / 'HudMask.tga').is_file())
        # the files are kept with the fingerprint now: one more file in the app's list leaves it the app's own
        real = list(self.install_addon.AUTOLOADED)
        try:
            self.install_addon.AUTOLOADED.append('UI/SomethingNew.tga')
            self.assertTrue(a.put_there_by_me())
        finally:
            self.install_addon.AUTOLOADED[:] = real
        # a copy changed by hand (his, from the source) is still never replaced at the same version
        util.write_text(util.read_text(encoding='utf-8') + '\n-- his own edit\n', encoding='utf-8')
        self.assertFalse(a.put_there_by_me())
        self.assertFalse(a.auto_install_addon())

    def test_the_old_addon_is_deleted_from_the_game(self):
        # OTHER-02c (11-20: "completely delete the old one from all record, remove it as an option as well from the
        # desktop app"): whatever is left of it goes at the next look, with nothing to install
        a = self.agent()
        self.assertTrue(a.auto_install_addon())
        old = self.game / 'Interface' / 'AddOns' / 'ArthasForever'
        old.mkdir()
        (old / 'ArthasForever.toc').write_text('## Version: 0.14.137\n')
        sv = self.game / 'WTF' / 'Account' / 'X' / 'SavedVariables'
        sv.mkdir(parents=True)
        (sv / 'ArthasForeverCraft.lua').write_text('x = 1\n')
        (sv / 'ArthasForever2.lua').write_text('ArthasForever2DB = {}\n')
        self.assertFalse(a.auto_install_addon())                                   # nothing to install
        self.assertFalse(old.exists())
        self.assertFalse((sv / 'ArthasForeverCraft.lua').exists())
        self.assertTrue((sv / 'ArthasForever2.lua').is_file())                      # the new addon's data stays
        self.assertTrue(any('Deleted the old Arthas Forever' in l for l in self.logged), self.logged)

    def test_the_probe_is_taken_out_of_the_game_into_the_backups(self):
        # The launch-day probe asked the house for a full scan once a session; the house answers one
        # in fifteen minutes, so it could take the addon's turn (2026-11-08). The player: "Do we still
        # need the slow check addon installed or can we get rid of that?"
        a = self.agent()
        self.assertTrue(a.auto_install_addon())
        self.assertFalse(a.auto_install_addon())                                   # nothing to do
        probe = self.game / 'Interface' / 'AddOns' / 'ArthasForeverProbe'
        probe.mkdir()
        (probe / 'ArthasForeverProbe.toc').write_text('## Version: 0.2.2\nProbe.lua\n')
        (probe / 'Probe.lua').write_text('-- probe')
        self.assertTrue(a.auto_install_addon())                                    # the probe alone is reason enough
        self.assertFalse(probe.exists())
        kept = list((Path(self.tmp.name) / 'ArthasForever' / 'addon-backups' / 'ArthasForeverProbe').glob('retired-*/Probe.lua'))
        self.assertEqual(len(kept), 1, kept)
        self.assertTrue(any('ArthasForeverProbe removed' in l for l in self.logged), self.logged)
        self.assertFalse(a.auto_install_addon())
        self.assertTrue((self.game / 'Interface' / 'AddOns' / 'ForeverSquire' / 'ForeverSquire.toc').is_file())

    def test_arthasforever2_is_taken_out_of_the_game_into_the_backups(self):
        # OTHER-02d (12-03: "get rid of arthasforever2 please we don't use it"): taken out at the next look, kept in the
        # backups; its saved file stays (the app still reads what it saved)
        a = self.agent()
        self.assertTrue(a.auto_install_addon())
        af2 = self.game / 'Interface' / 'AddOns' / 'ArthasForever2'
        af2.mkdir()
        (af2 / 'ArthasForever2.toc').write_text('## Title: Arthas Forever 2\n## Version: 2.0.0\nA.lua\n')
        (af2 / 'A.lua').write_text('-- af2')
        sv = self.game / 'WTF' / 'Account' / 'X' / 'SavedVariables'
        sv.mkdir(parents=True)
        (sv / 'ArthasForever2.lua').write_text('ArthasForever2DB = {}\n')
        self.assertTrue(a.auto_install_addon())
        self.assertFalse(af2.exists())
        kept = list((Path(self.tmp.name) / 'ArthasForever' / 'addon-backups' / 'ArthasForever2').glob('retired-*/A.lua'))
        self.assertEqual(len(kept), 1, kept)
        self.assertTrue((sv / 'ArthasForever2.lua').is_file())
        self.assertTrue(any('ArthasForever2 removed' in l for l in self.logged), self.logged)
        self.assertNotIn('ArthasForever2', self.install_addon.ADDONS)
        self.assertFalse(a.auto_install_addon())                                   # never put back

    def test_forevertogether_is_taken_out_of_the_game_into_the_backups(self):
        # OTHER-02e (12-03: "i like the party icons on the maps can we fit that in somewhere else?"): its portraits are
        # ForeverSquire's now; the addon goes into the backups at the next look and is never put back
        a = self.agent()
        self.assertTrue(a.auto_install_addon())
        ft = self.game / 'Interface' / 'AddOns' / 'ForeverTogether'
        ft.mkdir()
        (ft / 'ForeverTogether.toc').write_text('## Title: Forever Together\n## Version: 0.3.4\nTogether.lua\n')
        (ft / 'Together.lua').write_text('-- ft')
        self.assertTrue(a.auto_install_addon())
        self.assertFalse(ft.exists())
        kept = list((Path(self.tmp.name) / 'ArthasForever' / 'addon-backups' / 'ForeverTogether').glob('retired-*/Together.lua'))
        self.assertEqual(len(kept), 1, kept)
        self.assertNotIn('ForeverTogether', self.install_addon.ADDONS)
        self.assertFalse(a.auto_install_addon())                                   # never put back

    def test_update_helper_waits_swaps_and_starts(self):
        script = self.app.update_script(4242, Path('C:/x/ArthasForever.new.exe'), Path('C:/x/ArthasForever.exe'))
        self.assertIn('tasklist /FI "PID eq 4242"', script)
        self.assertNotIn('waitparent', script)
        self.assertIn('move /y "C:\\x\\ArthasForever.new.exe" "C:\\x\\ArthasForever.exe"', script)
        self.assertIn('start "" "C:\\x\\ArthasForever.exe"', script)
        self.assertIn('del "%~f0"', script)
        self.assertTrue(script.endswith('\r\n'))

    def test_update_check_and_download_guard(self):
        a = self.agent()
        self.assertIsNone(a.check_update())                   # no server address: no check
        a.update = {'version': '9.9.9', 'url': 'http://127.0.0.1:9/x.exe'}
        with self.assertRaises(RuntimeError):                 # not frozen: never self-updates from source
            a.download_update()

    def test_install_self_and_autostart_in_temp_folders(self):
        home = Path(self.tmp.name) / 'Documents' / 'Arthas Forever'
        dirs = {k: Path(self.tmp.name) / k for k in ('desktop', 'programs', 'startup')}
        fake_exe = Path(self.tmp.name) / 'ArthasForever.exe'
        fake_exe.write_bytes(b'not a real program; the shell refuses shortcuts to a malformed PE, so this must not start with MZ')
        cfg = {'contributor': 'abc'}
        target = self.app.install_self(fake_exe, home=home, dirs=dirs, autostart=True, cfg=cfg)
        self.assertEqual(target, home / 'ArthasForever.exe')
        self.assertTrue(target.is_file())
        self.assertTrue((home / 'CONTRIBUTOR-GUIDE.md').is_file())
        for k in ('desktop', 'programs', 'startup'):
            self.assertTrue((dirs[k] / 'ForeverSquire.lnk').is_file(), k)
        self.assertEqual(cfg['autostart'], True)
        self.assertEqual(cfg['closeToTray'], True)
        self.app.set_autostart(False, target, dirs)
        self.assertFalse((dirs['startup'] / 'ForeverSquire.lnk').exists())
        self.assertTrue((dirs['desktop'] / 'ForeverSquire.lnk').exists())
        # Installing again over itself is fine.
        self.app.install_self(target, home=home, dirs=dirs, autostart=False, cfg=cfg)
        self.assertEqual(cfg['autostart'], False)

    def test_the_folder_and_the_program_keep_their_names_for_the_self_update(self):
        # 11-28: renamed to ForeverSquire where you see it; the update swaps the new program into the same path
        self.assertEqual(self.app.APP_NAME, 'ForeverSquire')
        self.assertEqual(self.app.install_dir().name, 'Arthas Forever')

    def test_old_shortcuts_are_made_again_under_the_new_name(self):
        dirs = {k: Path(self.tmp.name) / k for k in ('desktop', 'programs', 'startup')}
        for d in dirs.values():
            d.mkdir(parents=True, exist_ok=True)
        fake_exe = Path(self.tmp.name) / 'ArthasForever.exe'
        fake_exe.write_bytes(b'not a real program; the shell refuses shortcuts to a malformed PE, so this must not start with MZ')
        for k in ('desktop', 'startup'):                          # her startup shortcut too: it must keep starting
            self.app.make_shortcut(dirs[k] / 'Arthas Forever.lnk', fake_exe)
        self.assertEqual(self.app.rename_shortcuts(fake_exe, dirs), ['desktop', 'startup'])
        for k in ('desktop', 'startup'):
            self.assertFalse((dirs[k] / 'Arthas Forever.lnk').exists(), k)
            self.assertTrue((dirs[k] / 'ForeverSquire.lnk').is_file(), k)
        self.assertFalse((dirs['programs'] / 'ForeverSquire.lnk').exists())   # none was there: none is made
        self.assertEqual(self.app.rename_shortcuts(fake_exe, dirs), [])        # once is enough

    def test_update_helper_can_relaunch_minimized(self):
        script = self.app.update_script(1, Path('C:/x/a.new.exe'), Path('C:/x/a.exe'), '--minimized', parent_pid=2)
        self.assertIn('start "" "' + str(Path('C:/x/a.exe')) + '" --minimized', script)
        self.assertIn('tasklist /FI "PID eq 1"', script)
        self.assertIn('tasklist /FI "PID eq 2"', script)          # the launcher, which holds the .exe after the program exits
        self.assertIn('if %tries% GEQ 60 goto giveup', script)      # the swap is retried for a minute
        self.assertIn(':giveup', script)
        self.assertIn('tasklist /FI "IMAGENAME eq ArthasForever.exe"', script)   # the new copy must come up within ten seconds
        self.assertIn('update-blocked.txt', script)                              # and a note is left when it does not
        self.assertIn('move /y "' + str(Path('C:/x/a.exe')) + '.old" "' + str(Path('C:/x/a.exe')) + '"', script)   # or the old one goes back
        self.assertIn('set "_PYI_APPLICATION_HOME_DIR="', script)   # the launcher's variables never reach the new copy

    def test_clean_env_drops_the_launcher_variables(self):
        os.environ['_PYI_APPLICATION_HOME_DIR'] = 'x'; os.environ['_MEIPASS2'] = 'y'; os.environ['KEEP_ME'] = 'z'
        try:
            env = self.app.clean_env()
            self.assertNotIn('_PYI_APPLICATION_HOME_DIR', env)
            self.assertNotIn('_MEIPASS2', env)
            self.assertEqual(env['KEEP_ME'], 'z')
        finally:
            for k in ('_PYI_APPLICATION_HOME_DIR', '_MEIPASS2', 'KEEP_ME'):
                os.environ.pop(k, None)

    def test_download_verification(self):
        import hashlib
        p = Path(self.tmp.name) / 'dl.exe'
        good = b'MZ' + bytes(self.app.MIN_EXE)
        p.write_bytes(good)
        digest = hashlib.sha256(good).hexdigest()
        self.assertIsNone(self.app.verify_download(p, len(good), len(good), digest))
        self.assertIn('stopped early', self.app.verify_download(p, len(good) + 5, None, None))
        self.assertIn('wrong size', self.app.verify_download(p, 0, len(good) + 1, None))
        self.assertIn('did not match', self.app.verify_download(p, 0, None, 'deadbeef'))
        p.write_bytes(b'MZ' + bytes(10))
        self.assertIn('not a program file', self.app.verify_download(p))
    def test_defaults_apply_invite_and_server_once(self):
        cfg = {'contributor': 'random000000000000000000'}
        self.app.bundled_defaults = lambda: {'feed': 'http://h/s/api', 'invite': 'invite00000000000000000a', 'name': 'Robin'}
        try:
            self.assertTrue(self.app.apply_defaults(cfg))
            self.assertEqual((cfg['contributor'], cfg['inviteName'], cfg['feed']), ('invite00000000000000000a', 'Robin', 'http://h/s/api'))
            cfg['contributor'] = 'typed000000000000000000b'          # the user typed another code later
            self.assertFalse(self.app.apply_defaults(cfg))            # the build's invite is not re-applied
            self.assertEqual(cfg['contributor'], 'typed000000000000000000b')
            # An update build carries a moved server address: followed only when the old one came from a build.
            self.app.bundled_defaults = lambda: {'feed': 'http://h/new/api'}
            self.assertTrue(self.app.apply_defaults(cfg))
            self.assertEqual(cfg['feed'], 'http://h/new/api')
            cfg['feed'] = 'http://mine/api'                          # a hand-set address is left alone
            self.app.bundled_defaults = lambda: {'feed': 'http://h/newer/api'}
            self.app.apply_defaults(cfg)
            self.assertEqual(cfg['feed'], 'http://mine/api')
            old = {'contributor': 'k', 'feed': 'http://h/old/forever'}   # a config from before 0.5.0 follows the build once
            self.assertTrue(self.app.apply_defaults(old))
            self.assertEqual(old['feed'], 'http://h/newer/api')
        finally:
            del self.app.bundled_defaults
            import importlib; importlib.reload(self.app)
    def test_stagger_is_stable_and_within_the_interval(self):
        a = self.app.stagger('abc'); b = self.app.stagger('abc'); c = self.app.stagger('xyz')
        self.assertEqual(a, b)
        self.assertTrue(0 <= a < self.app.INTERVAL and 0 <= c < self.app.INTERVAL)
    def test_second_copy_hands_off_to_the_first(self):
        import socket, threading
        first = self.app.instance_lock(port=47399)
        self.assertIsNotNone(first)
        self.assertIsNone(self.app.instance_lock(port=47399))
        got = []
        def accept():
            conn, _ = first.accept()
            with conn:
                got.append(conn.recv(16))
        th = threading.Thread(target=accept); th.start()
        self.assertTrue(self.app.signal_existing(port=47399))
        th.join(3)
        self.assertEqual(got, [b'show'])
        first.close()
        self.assertFalse(self.app.signal_existing(port=47399))

    def test_the_window_says_what_happened_in_plain_words(self):
        # The player (2026-11-06): the window was crowded; tell me what happened and when, readable.
        import datetime
        app = self.app
        noon = datetime.datetime(2026, 11, 6, 12, 0, 0).timestamp()
        self.assertEqual(app.clock(noon - 3600 * 8 - 60 * 33, noon), '3:27 am')
        self.assertEqual(app.clock(noon + 3600 * 3 + 60 * 5, noon), '3:05 pm')
        self.assertEqual(app.clock(noon - 86400 * 2, noon), 'Nov 4 12:00 pm')
        self.assertEqual(app.clock(None), 'never')
        self.assertEqual(app.ago(noon - 30, noon), 'just now')
        self.assertEqual(app.ago(noon - 60 * 48, noon), '48 min ago')
        # Routine every-pass lines stay in the file; the rest is reworded with a readable time.
        self.assertIsNone(app.pretty_log_line('2026-11-06 15:27:48  feed US:CAMWOW: 2637 items from 2 contributor(s), 15 scans in 48 h', noon))
        self.assertIsNone(app.pretty_log_line('2026-11-06 15:27:48  wrote C:\\x\\Data.lua (2637 prices, 0 candidates in 1 markets)', noon))
        self.assertEqual(app.pretty_log_line('2026-11-06 14:07:03  imported C:\\x\\ArthasForever.lua: 1 scans known, ledger seq 2023', noon),
                         "2:07 pm  read the game's saved data: 1 scan(s) waiting, ledger at 2023")
        self.assertEqual(app.pretty_log_line('2026-11-06 14:07:04  uploaded 1 scan(s), 0 already known', noon), '2:07 pm  sent 1 scan(s) to the server')
        self.assertEqual(app.pretty_log_line('2026-11-06 09:05:00  Arthas Forever 0.7.23 started. Data in C:\\x.', noon), '9:05 am  Arthas Forever 0.7.23 started. Data in C:\\x.')
        self.assertEqual(app.pretty_log_line('no stamp at all', noon), 'no stamp at all')
        # The addon line: an older copy in the app is installed at the next start; a newer one in the game is kept.
        self.assertEqual(app.addon_line('2.0.1', '2.0.0'), "ForeverSquire 2.0.1 in the game, newer than this app's copy (2.0.0); kept as it is.")
        self.assertEqual(app.addon_line('2.0.0', '2.0.1'), 'ForeverSquire 2.0.0 in the game. This app carries 2.0.1: it installs at once.')
        self.assertEqual(app.addon_line('2.0.0', '2.0.0'), 'ForeverSquire 2.0.0 in the game, current.')
        self.assertTrue(app.addon_line(None, '2.0.0', game_found=False).startswith('Not installed yet.'))

    def test_versions(self):
        self.assertTrue(self.app.newer('0.3.0', '0.2.9'))
        self.assertFalse(self.app.newer('0.3.0', '0.3.0'))
        self.assertTrue(self.app.newer('0.10.0', '0.9.0'))

    def test_every_15s_toggle_is_saved(self):
        a = self.agent()
        a.set_option('auto', False)
        from forever import sync
        self.assertFalse(sync.load_config().get('auto'))


def keypair():
    import base64
    from cryptography.hazmat.primitives import serialization
    from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
    key = Ed25519PrivateKey.generate()
    pub = base64.b64encode(key.public_key().public_bytes(serialization.Encoding.Raw, serialization.PublicFormat.Raw)).decode('ascii')
    pem = key.private_bytes(serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8, serialization.NoEncryption())
    return key, pub, pem


class SignedUpdateTests(unittest.TestCase):
    """The announcement is signed by build_app.py --publish and checked by the app against the key
    baked into defaults.json; /app.json is asked every five minutes, not every pass."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.old = os.environ.get('LOCALAPPDATA')
        os.environ['LOCALAPPDATA'] = self.tmp.name
        from forever import app
        self.app = app
        self.info = {'version': '9.9.9', 'url': 'http://x/ArthasForever.exe', 'size': 123456, 'sha256': 'ab' * 32}

    def tearDown(self):
        if self.old is None:
            os.environ.pop('LOCALAPPDATA', None)
        else:
            os.environ['LOCALAPPDATA'] = self.old
        self.tmp.cleanup()

    def signed(self, key, info=None):
        import base64
        info = dict(info or self.info)
        info['sig'] = base64.b64encode(key.sign(self.app.announcement_message(info).encode('utf-8'))).decode('ascii')
        return info

    def test_verify_announcement(self):
        key, pub, _ = keypair()
        _, other, _ = keypair()
        good = self.signed(key)
        self.assertIsNone(self.app.verify_announcement(good, pub))
        self.assertIsNone(self.app.verify_announcement(self.info, None))                 # no key baked in (older builds): anything goes
        self.assertIn('not signed', self.app.verify_announcement(self.info, pub))
        self.assertIn('bad signature', self.app.verify_announcement(dict(good, url='http://evil/a.exe'), pub))
        self.assertIn('bad signature', self.app.verify_announcement(dict(good, size=1), pub))
        self.assertIn('bad signature', self.app.verify_announcement(dict(good, sig='AAAA'), pub))
        self.assertIn('bad signature', self.app.verify_announcement(dict(good, sig='not base64!'), pub))
        self.assertIn('bad signature', self.app.verify_announcement(good, other))
        self.assertEqual(self.app.announcement_message(self.info), '9.9.9|http://x/ArthasForever.exe|123456|' + 'ab' * 32)

    def test_build_signs_what_the_app_verifies(self):
        import build_app
        key, pub, pem = keypair()
        path = Path(self.tmp.name) / 'update.key'
        path.write_bytes(pem)
        cfg = {'sign_key': str(path)}
        self.assertEqual(build_app.public_key_b64(cfg), pub)
        self.assertEqual(build_app.public_key_b64({}), '')
        info = dict(self.info)
        info['sig'] = build_app.sign_announcement(cfg, info)
        self.assertIsNone(self.app.verify_announcement(info, pub))
        with self.assertRaises(SystemExit):
            build_app.sign_announcement({}, info)                                       # no key: nothing is published unsigned

    def test_publish_always_goes_to_owner_and_release_adds_stable(self):
        # --publish is the dev channel (the player's copy); --publish --release sends the same build on to
        # stable in the same run; --channel stable alone is a hotfix for everyone (the player, 2026-11-06).
        import build_app
        calls = []
        old_build, old_publish, old_bump = build_app.build, build_app.publish, build_app.bump_version
        old_stamp = build_app.stamp_squire_version
        build_app.build = lambda: Path('ArthasForever.exe')
        build_app.publish = lambda exe, channel='dev': calls.append(channel)
        build_app.bump_version = lambda path=None: calls.append('bump')
        build_app.stamp_squire_version = lambda version: None          # OTHER-17: never the real .toc in a test
        try:
            build_app.main(['--publish']);                        self.assertEqual(calls, ['bump', 'dev']); calls.clear()
            build_app.main(['--publish', '--release']);           self.assertEqual(calls, ['bump', 'dev', 'stable']); calls.clear()
            build_app.main(['--publish', '--channel', 'stable']); self.assertEqual(calls, ['bump', 'stable']); calls.clear()
            build_app.main(['--publish', '--keep-version']);      self.assertEqual(calls, ['dev']); calls.clear()
            build_app.main(['--release']);                        self.assertEqual(calls, [])
        finally:
            build_app.build, build_app.publish, build_app.bump_version = old_build, old_publish, old_bump
            build_app.stamp_squire_version = old_stamp
        # The bump itself: the patch number in forever/app.py goes up by one (a release that only
        # changed the addon reached nobody on 2026-11-07, because 0.7.23 was not newer than 0.7.23).
        tmp = Path(self.tmp.name) / 'app.py'
        tmp.write_text("x = 1\nAPP_VERSION = '0.7.23'\ny = 2\n", encoding='utf-8')
        was = build_app.APP_VERSION
        try:
            self.assertEqual(build_app.bump_version(tmp), '0.7.24')
            self.assertIn("APP_VERSION = '0.7.24'", tmp.read_text(encoding='utf-8'))
            self.assertEqual(build_app.APP_VERSION, '0.7.24')
        finally:
            build_app.APP_VERSION = was

    def test_agent_refuses_an_unsigned_update_and_checks_every_five_minutes(self):
        import json
        import threading
        from forever import server
        key, pub, _ = keypair()
        server.Handler.quiet = True
        httpd = server.serve(Path(self.tmp.name) / 'srv', '127.0.0.1', 0)
        threading.Thread(target=httpd.serve_forever, daemon=True).start()
        announce = Path(self.tmp.name) / 'srv' / 'app.json'
        try:
            logged = []
            a = self.app.Agent(logged.append)
            a.cfg['feed'] = 'http://127.0.0.1:%d' % httpd.server_address[1]
            self.app.bundled_defaults = lambda: {'update_key': pub}
            announce.write_text(json.dumps(self.info))
            self.assertIsNone(a.check_update(force=True))
            self.assertIn('not signed', a.update_problem)
            self.assertTrue(any('refused' in l for l in logged), logged)
            announce.write_text(json.dumps(self.signed(key)))
            self.assertIsNone(a.check_update(now=a.update_checked + 10))                 # too soon: the last answer stands
            self.assertEqual(a.check_update(now=a.update_checked + self.app.UPDATE_CHECK_EVERY + 1)['version'], '9.9.9')
            self.assertIsNone(a.update_problem)
            announce.write_text(json.dumps(dict(self.signed(key), url='http://evil/a.exe', sig='AAAA')))
            self.assertEqual(a.check_update()['version'], '9.9.9')                      # not asked again yet
            self.assertIsNone(a.check_update(force=True))
            self.assertIn('bad signature', a.update_problem)
            # Without a baked key (an older build) the same announcement is taken on its sha256 alone.
            self.app.bundled_defaults = lambda: {}
            self.assertEqual(a.check_update(force=True)['version'], '9.9.9')
        finally:
            httpd.shutdown()
            httpd.server_close()
            del self.app.bundled_defaults
            import importlib
            importlib.reload(self.app)


class AnalysisTests(unittest.TestCase):
    """The desktop's buy list: swing candidates on a dip under the usual price, flips on a wide
    ladder, every gate from the retail rules, sizing against sales and liquid gold."""

    def setUp(self):
        from forever import analysis
        self.an = analysis

    def rec(self, **kw):
        base = {'p5': 700, 'p20': 800, 'low7': 1000, 'normal': 1100, 'lastday': 1000, 'trend': 5, 'qty': 300, 'listings': 12,
                'c': 2, 'sellers': 4, 'v': 1000, 'h': '0:1000:300:900;1:1050:300:950;2:1100:300:1000', 'ref': 1000, 'at': 1}
        base.update(kw)
        return base

    def one(self, liquid=1_000_000, holdings=None, **kw):
        out = self.an.candidates({'2589': self.rec(**kw)}, holdings or {}, liquid)
        return out[0] if out else None

    def test_swing_candidate_sizing_and_forecast(self):
        c = self.one()
        self.assertEqual((c['key'], c['horizon'], c['maxUnit'], c['target']), ('2589', 'swing', 700, 1000))
        # 10 an hour is 240 a day; at 64% of normal the dip may take 25% of a day: 60 units, under 20% of 100g at 7s each.
        self.assertEqual(c['qty'], 60)
        self.assertEqual(c['expect'], (950 - 700) * 60)
        self.assertEqual((c['depth'], c['atUnits']), (300, 5))
        self.assertIn('70% of the usual', c['why'])
        self.assertIn('25% of 240/day', c['why'])
        self.assertEqual(self.one(liquid=100_000)['qty'], 28)              # 20% of 10g at 7s a unit
        self.assertEqual(self.one(liquid=None, v=100000)['qty'], 200)       # no gold known, a thousand an hour: the unit cap alone
        self.assertEqual(self.one(normal=2000, lastday=2000)['qty'], 120)   # at 35% of normal: half a day's sales

    def test_swing_gates(self):
        self.assertIsNone(self.one(p5=750))                                  # 75% of usual is not a dip
        self.assertIsNone(self.one(lastday=900))                             # a new price: the last day under 85% of normal
        self.assertIsNotNone(self.one(normal=None, lastday=None))            # no normal yet: the dip rule alone
        self.assertIsNone(self.one(trend=-25))                               # no recovery in sight
        self.assertIsNotNone(self.one(trend=None))
        self.assertIsNotNone(self.one(c=1))                                  # AH-59b: one person's scans are enough
        self.assertIsNone(self.one(sellers=2))
        self.assertIsNotNone(self.one(sellers=0))                            # 0 is "unknown" (the scan names no owners): the 12 listings stand in
        self.assertIsNone(self.one(sellers=0, listings=2))
        self.assertIsNone(self.one(h='0:1000:300:900;1:1050:300:950'))       # two days of history
        self.assertIsNone(self.one(v=None))                                  # no sales speed: no sizing, no buy
        self.assertIsNone(self.one(holdings={'2589': 60}))                   # already held enough
        self.assertIsNotNone(self.one(holdings={'2589': 10}))
        self.assertIsNone(self.one(liquid=100_000_000))                      # 10,000g: 0.2% is 20g, more than this trade makes
        self.assertEqual(self.an.min_profit(None), 100)          # a silver (2026-11-09: 22 silver on the account)
        self.assertEqual(self.an.min_profit(100_000_000), 200_000)

    def test_flip_candidate(self):
        c = self.one(liquid=None, low7=800, p20=1000)                        # 700 is 88% of usual: no swing; 1000 x 0.95 is 36% over 700
        self.assertEqual((c['horizon'], c['qty'], c['maxUnit'], c['target'], c['expect'], c['atUnits']), ('flip', 5, 700, 1000, 1250, 5))
        self.assertIsNone(self.one(liquid=None, low7=800, p20=900))          # 855 after the cut: 22% over, under the 25% spread
        self.assertIsNone(self.one(liquid=None, low7=800, p20=1000, holdings={'2589': 5}))

    def test_ordering_and_gold_text(self):
        prices = {'2589': self.rec(), '2770': self.rec(p5=500, low7=1000), '1234:-17': self.rec(sellers=2)}   # two sellers: no market
        out = self.an.candidates(prices, {}, 1_000_000)
        self.assertEqual([c['key'] for c in out], ['2770', '2589'])          # the deeper dip first
        self.assertEqual((self.an.gold(12345), self.an.gold(2300), self.an.gold(7)), ('1.23g', '23s', '7c'))

    def test_candidates_reach_the_feed(self):
        from forever import savedvars, sync
        with tempfile.TemporaryDirectory() as tmp:
            game = Path(tmp) / '_forever_'
            (game / 'Interface' / 'AddOns' / 'ArthasForever2').mkdir(parents=True)
            (game / 'Interface' / 'AddOns' / 'ArthasForever2' / 'ArthasForever2.toc').write_text('## Version: 2.0.0\n')
            cands = {'M': self.an.candidates({'2589': self.rec()}, {}, 1_000_000)}
            prices = {'M': {'2589': dict(self.rec(), src='feed', scans=3, last=700), '1234:-17': {'ref': 5000, 'last': 5000, 'qty': 1, 'scans': 1, 'at': 1, 'c': 1, 'src': 'local', 'lvl': 20, 'q': 2}}}
            sync.write_data(game, ['M:1'], 3, prices, {'M': {'at': 1, 'newest': 1, 'scans': 1, 'contributors': 1}}, cands, {'P-1': 3, 'P-2': 7})
            data = savedvars.load_text((game / 'Interface' / 'AddOns' / 'ArthasForever2' / 'Data' / 'Feed.lua').read_text())['ArthasForever2Data']
            self.assertEqual(data['schema'], 2)
            c = data['candidates']['M'][0]
            self.assertEqual((c['key'], c['qty'], c['maxUnit'], c['target'], c['horizon'], c['expect'], c['depth'], c['atUnits']), ('2589', 60, 700, 1000, 'swing', 15000, 300, 5))
            self.assertIn('usual', c['why'])
            p = data['prices']['M']['2589']
            self.assertEqual((p['low7'], p['normal'], p['lastday'], p['trend'], p['p20'], p['listings'], p['v'], p['s'], p['sellers']), (1000, 1100, 1000, 5, 800, 12, 1000, 4, 4))
            self.assertEqual(data['prices']['M']['1234:-17']['lvl'], 20)
            self.assertNotIn('low7', data['prices']['M']['1234:-17'])
            self.assertEqual(data['ackLedgerSeqBy'], {'P-1': 3, 'P-2': 7})


    def test_the_game_folder_is_written_only_when_something_changed(self):
        # The game crashed three times inside its own loader (Wow_loader.dll) on 2026-11-07/08, each
        # within minutes of Data.lua being replaced under it; the feed came back the same every five
        # minutes and the file was rewritten each time. Nothing ties the two, but the same data is
        # not written again, and an install writes only the files that differ.
        import os
        import install_addon
        from forever import sync
        with tempfile.TemporaryDirectory() as tmp:
            game = Path(tmp) / '_forever_'
            (game / 'Interface' / 'AddOns' / 'ArthasForever2').mkdir(parents=True)
            (game / 'Interface' / 'AddOns' / 'ArthasForever2' / 'ArthasForever2.toc').write_text('## Version: 2.0.0\nA.lua\nB.lua\n')
            prices = {'M': {'2589': dict(self.rec(), src='feed', scans=3, last=700)}}
            meta = {'M': {'at': 1, 'newest': 1, 'scans': 1, 'contributors': 1}}
            first = sync.write_data(game, ['M:1'], 3, prices, meta)
            self.assertIsNotNone(first)
            stamp = os.stat(first).st_mtime_ns
            self.assertIsNone(sync.write_data(game, ['M:1'], 3, prices, meta))           # the same data: left alone
            self.assertEqual(os.stat(first).st_mtime_ns, stamp)
            self.assertIsNotNone(sync.write_data(game, ['M:1'], 4, prices, meta))        # an acknowledgement moved: written
            # An install over the same files writes nothing and keeps no backup.
            src = Path(tmp) / 'src'
            fs = src / 'AddOns' / 'ForeverSquire'
            (fs / 'Data').mkdir(parents=True)
            (fs / 'ForeverSquire.toc').write_text('## Version: 1\nA.lua\nB.lua\nData/PriceData.lua\n')
            (fs / 'A.lua').write_text('a = 1')
            (fs / 'B.lua').write_text('b = 1')
            (fs / 'Data' / 'PriceData.lua').write_text('-- placeholder')
            addons, backups = game / 'Interface' / 'AddOns', Path(tmp) / 'backups'
            (addons / 'ForeverSquire' / 'Data').mkdir(parents=True)
            (addons / 'ForeverSquire' / 'Data' / 'PriceData.lua').write_text('-- the app\'s prices')
            install_addon.install(src, addons, backups)
            before = {n: os.stat(addons / 'ForeverSquire' / n).st_mtime_ns for n in ('A.lua', 'B.lua')}
            (_, backup), = [r for r in install_addon.install(src, addons, backups) if r[0].name == 'ForeverSquire']
            self.assertIsNone(backup)
            self.assertEqual({n: os.stat(addons / 'ForeverSquire' / n).st_mtime_ns for n in ('A.lua', 'B.lua')}, before)
            (fs / 'B.lua').write_text('b = 2')
            (_, backup), = [r for r in install_addon.install(src, addons, backups) if r[0].name == 'ForeverSquire']
            self.assertIsNotNone(backup)
            self.assertEqual(os.stat(addons / 'ForeverSquire' / 'A.lua').st_mtime_ns, before['A.lua'])   # only B was written
            self.assertEqual((addons / 'ForeverSquire' / 'B.lua').read_text(), 'b = 2')
            self.assertEqual((addons / 'ForeverSquire' / 'Data' / 'PriceData.lua').read_text(), "-- the app's prices")   # never touched by an install

    def test_each_addon_says_the_version_its_toc_says(self):
        # The window said "Forever 0.11.66" on 0.11.68 (2026-11-08): the string in the code fell
        # behind the .toc. The code reads the .toc now; its fallback is kept equal to it.
        import re
        for toc, src in (('ArthasForever2/ArthasForever2.toc', 'ArthasForever2/Game/Env.lua'),):
            v = re.search(r'## Version: (\S+)', (ROOT / 'AddOns' / toc).read_text(encoding='utf-8')).group(1)
            self.assertIn("NS.VERSION = '%s'" % v, (ROOT / 'AddOns' / src).read_text(encoding='utf-8'), src)

    def test_the_key_bindings_are_installed_though_the_toc_does_not_name_them(self):
        # Bindings.xml (the big button and the window toggle under Key Bindings > AddOns) was in the
        # addon from 10-29 and never reached the game: the install copied only the files the .toc
        # names, and the game reads Bindings.xml from the addon's folder by itself (2026-11-08).
        import install_addon
        with tempfile.TemporaryDirectory() as tmp:
            src, addons, backups = Path(tmp) / 'src', Path(tmp) / 'AddOns', Path(tmp) / 'backups'
            (src / 'AddOns' / 'ForeverSquire').mkdir(parents=True)
            (src / 'AddOns' / 'ForeverSquire' / 'ForeverSquire.toc').write_text('## Version: 1\nA.lua\n')
            (src / 'AddOns' / 'ForeverSquire' / 'A.lua').write_text('a = 1')
            (src / 'AddOns' / 'ForeverSquire' / 'Bindings.xml').write_text('<Bindings/>')
            install_addon.install(src, addons, backups)
            self.assertEqual((addons / 'ForeverSquire' / 'Bindings.xml').read_text(), '<Bindings/>')
            (_, backup), = [r for r in install_addon.install(src, addons, backups) if r[0].name == 'ForeverSquire']
            self.assertIsNone(backup)                                                                 # the same again: nothing written
            (src / 'AddOns' / 'ForeverSquire' / 'Bindings.xml').write_text('<Bindings></Bindings>')
            (_, backup), = [r for r in install_addon.install(src, addons, backups) if r[0].name == 'ForeverSquire']
            self.assertIsNotNone(backup)
            self.assertEqual((addons / 'ForeverSquire' / 'Bindings.xml').read_text(), '<Bindings></Bindings>')


if __name__ == '__main__':
    unittest.main()
