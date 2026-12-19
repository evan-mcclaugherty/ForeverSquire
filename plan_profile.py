"""Where the plan's time goes, on his saved data (OTHER-14, the stutter finder's other half).

    python plan_profile.py                         # 3 builds: each rule's longest piece between pauses, the longest slice
    python plan_profile.py --lines AH-56 BAG-07    # inside pieces over 2 ms: the lines running, by rule
    python plan_profile.py --char "Corwin Sparkwright-CAMWOW US2 Realm 3 PvE"

The planner runs here as in the game: a coroutine resumed slice by slice, P.deepTick pausing it. Lua here is about 6-8
times quicker than his game (11-27: 6 ms here was 36-48 ms there), so a piece over 3 ms here is a hitch there. The
cure for a long piece is a pause in its loop (NS.Planner.deepTick, never under a plain pcall: NS.Planner.protect) or
not asking the same question thousands of times (an index made once a plan, keyed by the view).
"""
import argparse
import sys
import time
from pathlib import Path

import replay

DEFAULT_CHAR = 'Corwin Sparkwright-CAMWOW US2 Realm 3 PvE'


def runtime(path, char, hook_ms=None):
    lua = replay.core_runtime(quest_data=True, strict=False)
    env = replay.load_saved(lua, path)
    lua.globals().SAVED = env['ArthasForever2DB']
    lua.execute(f"""
        local now = {int(time.time())}
        S = NS.Store.new(SAVED, function() return now end)
        NS.Planner.clock = function() return os.clock() * 1000 end
        NS.Planner.TRACE = false
    """)
    lua.globals().CHAR = char
    if hook_ms is not None:
        lua.execute(f"""
            HITS = {{}}
            PIECE_START = os.clock()
            local function hook()
                if (os.clock() - PIECE_START) * 1000 < {hook_ms} then return end
                local r = NS.Planner.curRule or '-'
                local stack = {{}}
                for lvl = 2, 10 do
                    local i = debug.getinfo(lvl, 'Sl')
                    if not i then break end
                    local src = tostring(i.short_src):match('([^/\\\\]+)$') or i.short_src
                    stack[#stack + 1] = src .. ':' .. tostring(i.currentline)
                end
                local k = r .. ' | ' .. table.concat(stack, ' < ')
                HITS[k] = (HITS[k] or 0) + 1
            end
            local create = coroutine.create
            coroutine.create = function(f)
                local co = create(f)
                debug.sethook(co, hook, '', 200)
                return co
            end
        """)
    return lua


BUILD = """
    NS.Planner.ruleMs = {}
    local view = S:view()
    local co = coroutine.create(function() return NS.Planner.build(view, CHAR) end)
    T_slices, T_n = 0, 0
    local t0 = os.clock()
    while coroutine.status(co) ~= 'dead' do
        local s = os.clock()
        PIECE_START = s
        local ok, err = coroutine.resume(co)
        if not ok then error(err) end
        local d = (os.clock() - s) * 1000
        T_n = T_n + 1
        if d > T_slices then T_slices = d end
    end
    T_total = (os.clock() - t0) * 1000
"""


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--file', default=str(replay.SAVED))
    ap.add_argument('--char', default=DEFAULT_CHAR)
    ap.add_argument('--runs', type=int, default=3)
    ap.add_argument('--lines', nargs='*', help='rules whose long pieces to break down by line')
    args = ap.parse_args(argv)
    if not Path(args.file).exists():
        print(f'No saved file at {args.file}')
        return 2
    if args.lines is not None:
        lua = runtime(args.file, args.char, hook_ms=2)
        lua.execute(BUILD)
        rows = lua.eval("""(function() local l = {} for k, v in pairs(HITS) do l[#l + 1] = {k, v} end
            table.sort(l, function(a, b) return a[2] > b[2] end) return l end)()""")
        rows = [(rows[i][1], rows[i][2]) for i in range(1, len(rows) + 1)]
        tot = {}
        for k, v in rows:
            r = k.split(' | ')[0]
            tot[r] = tot.get(r, 0) + v
        print('samples inside pieces over 2 ms, by rule:', sorted(tot.items(), key=lambda x: -x[1])[:12])
        for r in args.lines or [k for k, _ in sorted(tot.items(), key=lambda x: -x[1])[:4]]:
            print(f'\n== {r} ({tot.get(r, 0)} samples)')
            n = 0
            for k, v in rows:
                if k.startswith(r + ' | '):
                    print(f'  {v:4d}  {k[len(r) + 3:][:230]}')
                    n += 1
                    if n >= 8:
                        break
        return 0
    lua = runtime(args.file, args.char)
    for run in range(args.runs):
        lua.execute(BUILD)
        print(f"build {run + 1}: {lua.eval('T_total'):.0f} ms in {lua.eval('T_n')} slices, "
              f"longest slice {lua.eval('T_slices'):.1f} ms")
        top = lua.eval("""(function() local l = {} for k, v in pairs(NS.Planner.ruleMs) do l[#l + 1] = {k, v} end
            table.sort(l, function(a, b) return a[2] > b[2] end)
            local o = {} for i = 1, math.min(12, #l) do o[#o + 1] = string.format('%s %.1f', l[i][1], l[i][2]) end
            return table.concat(o, ', ') end)()""")
        print('  longest pieces:', top)
    return 0


if __name__ == '__main__':
    sys.exit(main())
