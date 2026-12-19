"""Replay a snapshot from his game through the new addon's planner (ArthasForever2, docs/history/FACTS.md principle 7).

    python replay.py                      # the newest snapshot in his saved file
    python replay.py --n 2                # the second newest
    python replay.py --file path/to/ArthasForever2.lua --why 6948

The planner runs here in a plain Lua 5.1 with no game at all, as in the tests: the same facts must give
the same plan. A different plan prints what changed.
"""
import argparse
import sys
from pathlib import Path

from lupa.lua51 import LuaRuntime

ROOT = Path(__file__).resolve().parent
ADDON = ROOT / 'AddOns' / 'ArthasForever2'
SAVED = Path('C:/Program Files (x86)/World of Warcraft/_forever_/WTF/Account/12345678#1/SavedVariables/ArthasForever2.lua')

# Reading a global that does not exist, or making a new one, is an error: the core never touches
# the game, and a rule that tries fails loudly here.
STRICT = """
setmetatable(_G, {
    __index = function(_, k) error('the core read a game global: ' .. tostring(k), 2) end,
    __newindex = function(_, k) error('the core made a global: ' .. tostring(k), 2) end,
})
"""

# A Lua value as the client writes it into a saved file.
TO_LUA = """
function toLua(v, indent)
    indent = indent or ''
    local t = type(v)
    if t == 'string' then return string.format('%q', v) end
    if t ~= 'table' then return tostring(v) end
    local out, inner = {'{'}, indent .. '\\t'
    for k, x in pairs(v) do
        local key = type(k) == 'string' and string.format('[%q]', k) or ('[' .. tostring(k) .. ']')
        out[#out + 1] = inner .. key .. ' = ' .. toLua(x, inner) .. ','
    end
    out[#out + 1] = indent .. '}'
    return table.concat(out, '\\n')
end
"""


def toc_files(prefixes=('Core', 'Rules')):
    """The addon's files in load order, those under the given folders."""
    out = []
    for line in (ADDON / 'ArthasForever2.toc').read_text(encoding='utf-8').splitlines():
        line = line.strip().replace('\\', '/')
        if line.endswith('.lua') and line.split('/')[0] in prefixes:
            out.append(line)
    return out


QUEST_DATA = ADDON / 'Data' / 'QuestieData.lua'
DUNGEON_DATA = ADDON / 'Data' / 'DungeonData.lua'     # QUEST-10a: Forever's dungeon journal


def core_runtime(strict=True, prelude='', quest_data=False):
    """A Lua 5.1 with the core and the rules loaded into NS, and nothing of the game.
    `prelude` runs before the strict guard goes on (test helpers that need globals). `quest_data` loads QuestieDB's
    quest data too (QUEST-05), so a replay's quest rows (QUEST-06b) are the game's; the tests leave it out (its size)."""
    lua = LuaRuntime(unpack_returned_tuples=True)
    lua.execute('NS = {}')
    lua.execute(TO_LUA)
    for rel in toc_files():
        path = (ADDON / rel).as_posix()
        lua.execute(f'assert(loadfile("{path}"))("ArthasForever2", NS)')
    if quest_data and QUEST_DATA.exists():
        lua.execute(f'assert(loadfile("{QUEST_DATA.as_posix()}"))("ArthasForever2", NS)')
    if quest_data and DUNGEON_DATA.exists():
        lua.execute(f'assert(loadfile("{DUNGEON_DATA.as_posix()}"))("ArthasForever2", NS)')
    if prelude:
        lua.execute(prelude)
    if strict:
        lua.execute(STRICT)
    return lua


def load_saved(lua, path):
    """Run a saved file in the runtime; its globals (ArthasForever2DB) become readable."""
    text = Path(path).read_text(encoding='utf-8', errors='replace')
    fn = lua.eval('function(src) local f, err = loadstring(src); if not f then error(err) end; '
                  'local env = {}; setfenv(f, env); f(); return env end')
    return fn(text)


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--file', default=str(SAVED))
    ap.add_argument('--n', type=int, default=1, help='1 = the newest snapshot')
    ap.add_argument('--why', help='print the why-trace of this item key')
    args = ap.parse_args(argv)
    if not Path(args.file).exists():
        print(f'No saved file at {args.file}')
        return 2
    lua = core_runtime(quest_data=True)
    env = load_saved(lua, args.file)
    db = env['ArthasForever2DB']
    snaps = db and db['snaps']
    if not snaps or not snaps[args.n]:
        print('No snapshot there; take one in the game with /af snap, then /reload.')
        return 2
    snap = snaps[args.n]
    run = lua.eval('''function(snap)
        local plan, same, d = NS.Snapshot.replay(snap)
        return plan, same, d
    end''')
    plan, same, decisions = run(snap)
    print(f"snapshot {args.n}: {snap['reason']} at {snap['now']} on {snap['char']} (addon {snap['v']})")
    if same:
        print('Same plan: the planner decides as it did in the game.')
    else:
        print('Different plan. What changed:')
        diff = lua.eval('''function(a, b)
            local out = {}
            local U = NS.U
            for _, part in ipairs({'wants', 'stacks', 'reminders', 'errors'}) do
                local ka = {}
                for k in pairs(a[part] or {}) do ka[k] = true end
                for k in pairs(b[part] or {}) do ka[k] = true end
                for _, k in ipairs(U.keys(ka)) do
                    local x, y = a[part] and a[part][k], b[part] and b[part][k]
                    if not U.deepEqual(x, y) then
                        out[#out + 1] = part .. ' ' .. tostring(k) .. ': was ' .. U.serialize(x) .. ' now ' .. U.serialize(y)
                    end
                end
            end
            return table.concat(out, '\\n')
        end''')
        print(diff(snap['decisions'], decisions))
    if args.why:
        lines = lua.eval('function(plan, item) return table.concat(NS.Why.item(plan, item), "\\n") end')
        print(lines(plan, args.why))
    return 0 if same else 1


if __name__ == '__main__':
    sys.exit(main())
