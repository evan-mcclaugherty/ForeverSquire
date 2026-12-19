"""R.compute (the old quest router) and the other unlabeled weighers, timed in the full-addon mock with his real quest log,
level 23 in Duskwood."""
import sys, time
sys.path.insert(0, r'C:\Users\you\Documents\ArthasForever\tests2')
sys.path.insert(0, r'C:\Users\you\Documents\ArthasForever')
import unittest
import replay
from test_journey import JourneyCase


def his_log():
    lua = replay.core_runtime(quest_data=False, strict=False)
    env = replay.load_saved(lua, str(replay.SAVED))
    q = env['ArthasForever2DB']['facts']['quests']['Corwin Sparkwright-CAMWOW US2 Realm 3 PvE']['v']
    return q


class D(JourneyCase):
    def test_x(self):
        q = his_log()
        # rebuild his log in this runtime: id, title, level, complete, objs
        parts = []
        for e in q['quests'].values():
            objs = []
            for o in (e['objs'] or {}).values():
                objs.append("{kind = %r, name = %r, have = %s, need = %s, done = %s}" % (
                    str(o['kind'] or 'monster'), str(o['name'] or ''), o['have'] or 0, o['need'] or 1, 'true' if o['done'] else 'false'))
            parts.append("{id = %d, title = %r, level = %s, complete = %s, objs = {%s}}" % (
                int(e['id']), str(e['title']), e['level'] or 'nil', 'true' if e['complete'] else 'false', ', '.join(objs)))
        self.run_lua("T_level = 23; T_xpMax = 29000; M.mapID = 1431; M.px, M.py = 0.75, 0.47")
        self.run_lua("NS2.store:set('quests', NS2.Game.charKey(), {quests = {" + ', '.join(parts) + "}})")
        print('log', self.ev("#NS2.store:get('quests', NS2.Game.charKey()).quests"))
        for name, code in [('R.compute', 'NS2.QuestRoute.compute()'),
                           ('R.compute again', 'NS2.QuestRoute.compute()'),
                           ('Travel net', 'NS2.Travel.fresh(); NS2.Travel.net()')]:
            self.run_lua(f"""collectgarbage('collect'); collectgarbage('stop')
                local m0, t0 = collectgarbage('count'), os.clock()
                {code}
                T_mb, T_ms = (collectgarbage('count') - m0) / 1024, (os.clock() - t0) * 1000
                collectgarbage('restart')""")
            print(f"{name}: {self.ev('T_ms'):.0f} ms, {self.ev('T_mb'):.1f} MB")
        # the map weigher (questNext) run to its end
        self.run_lua("""collectgarbage('collect'); collectgarbage('stop')
            local m0, t0 = collectgarbage('count'), os.clock()
            local co = coroutine.create(NS2.QuestRoute.weighMaps)
            while coroutine.status(co) ~= 'dead' do local ok, e = coroutine.resume(co); if not ok then error(e) end end
            T_mb, T_ms = (collectgarbage('count') - m0) / 1024, (os.clock() - t0) * 1000
            collectgarbage('restart')""")
        print(f"weighMaps (sliced): {self.ev('T_ms'):.0f} ms, {self.ev('T_mb'):.1f} MB")


if __name__ == '__main__':
    unittest.main(argv=['x', 'D.test_x'])
