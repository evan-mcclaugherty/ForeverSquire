"""Snapshots keep the facts a plan read; a snapshot written to a saved file and read back replays to
the same plan (docs/history/FACTS.md principle 7: "replay your game")."""
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

from base import CoreCase, ROOT, core_runtime, load_saved, HELPERS

RULES = """
NS.Rules.add{id = 'T-KIT', title = 'The field kit stays in the bags',
    wants = function(ctx) ctx:keep{item = '6948', where = 'bags', tier = 'fight'} end}
NS.Rules.add{id = 'T-SELL', title = 'The house pays more', fate = function(ctx, st)
    local price = ctx:ref('prices', st.item)
    if price then ctx:offer{fate = 'sell', value = price * st.count} end end}
NS.Rules.add{id = 'T-NEED', title = 'Thread', wants = function(ctx)
    if ctx.char == 'A-R' then ctx:want{item = '2320', count = 5, tier = 'gear'} end end}
"""

SETUP = RULES + """
T.char('A', 5000, {{'2589', 20}}, {{'6948', 1}}); T.char('B', 0, {{'2320', 10}})
T.s:set('vendor', 190, {items = {1, 2, 3}})          -- never read by these rules
T.s:addRef('prices', {['2589'] = 120, ['9999'] = 5}, 'feed-1')
T.s:observe('postage', 30)
T.plan('A-R')
T.snap = NS.Snapshot.capture(T.view, T.p, 'test', '2.0.0')
"""


class SnapshotTests(CoreCase):
    def test_it_keeps_only_what_the_plan_read(self):
        self.run_lua(SETUP)
        self.assertIsNone(self.ev('T.snap.facts.vendor'))
        self.assertIsNotNone(self.ev("T.snap.facts.identity['B-R']"))      # every identity was listed
        self.assertEqual(self.ev("T.snap.refs.prices.data['2589']"), 120)
        self.assertIsNone(self.ev("T.snap.refs.prices.data['9999']"))       # a price nobody asked for
        self.assertEqual(self.ev('T.snap.refs.prices.stamp'), 'feed-1')
        self.assertEqual(self.ev('T.snap.observed.postage.v'), 30)
        self.assertEqual(self.ev('T.snap.char'), 'A-R')

    def test_it_replays_to_the_same_plan(self):
        self.run_lua(SETUP + 'T.plan2, T.same = NS.Snapshot.replay(T.snap)')
        self.assertTrue(self.ev('T.same'))

    def test_a_changed_fact_replays_differently(self):
        self.run_lua(SETUP + """
            T.snap.facts.bags['B-R'].v[0].items[1].count = 2
            T.plan2, T.same = NS.Snapshot.replay(T.snap)
        """)
        self.assertFalse(self.ev('T.same'))

    def test_only_the_newest_is_kept(self):
        # UI-46 (11-17): each is several MB of tables in memory
        self.run_lua(SETUP + """
            for i = 1, 5 do local s = NS.U.copy(T.snap); s.reason = 'n' .. i; NS.Snapshot.save(T.s, s) end
        """)
        self.assertEqual(self.ev('#T.s.db.snaps'), 1)
        self.assertEqual(self.ev('T.s.db.snaps[1].reason'), 'n5')

    def test_through_a_saved_file_and_back(self):
        """What the client writes at /reload, read back in a fresh Lua, replays the same."""
        self.run_lua(SETUP + 'NS.Snapshot.save(T.s, T.snap)')
        text = 'ArthasForever2DB = ' + self.ev('toLua(T.s.db)') + '\n'
        with tempfile.TemporaryDirectory() as d:
            path = Path(d) / 'ArthasForever2.lua'
            path.write_text(text, encoding='utf-8')
            # a fresh runtime with the same rules, as replay.py would have
            lua = core_runtime(prelude=HELPERS + RULES)
            env = load_saved(lua, path)
            replay = lua.eval('function(snap) local _, same = NS.Snapshot.replay(snap); return same end')
            self.assertTrue(replay(env['ArthasForever2DB']['snaps'][1]))

    def test_the_replay_command(self):
        """replay.py on a saved file: exit 0 when the planner decides as it did. (No rules are
        registered in the addon yet, so this snapshot holds a plan of no rules.)"""
        lua = core_runtime(prelude=HELPERS)
        lua.execute("""
            T.fresh(); T.char('A', 5000, {{'2589', 20}}); T.plan('A-R')
            NS.Snapshot.save(T.s, NS.Snapshot.capture(T.view, T.p, 'cli', '2.0.0'))
        """)
        text = 'ArthasForever2DB = ' + lua.eval('toLua(T.s.db)') + '\n'
        with tempfile.TemporaryDirectory() as d:
            path = Path(d) / 'ArthasForever2.lua'
            path.write_text(text, encoding='utf-8')
            r = subprocess.run([sys.executable, str(ROOT / 'replay.py'), '--file', str(path), '--why', '2589'],
                               capture_output=True, text=True)
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertIn('Same plan', r.stdout)
        self.assertIn('spare at A bags 0/1', r.stdout)


if __name__ == '__main__':
    unittest.main()
