"""Shared setup for the new addon's tests (ArthasForever2). The core runs in a Lua 5.1 with no game:
reading any game global there is an error (replay.STRICT)."""
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

try:
    import lupa.lua51  # noqa: F401
    from replay import core_runtime, load_saved, ADDON
except ImportError:  # pragma: no cover
    core_runtime = None

# Test helpers, in Lua, made before the strict guard goes on.
HELPERS = r"""
T = {now = 1000}
T.clock = function() return T.now end
function T.fresh()
    NS.Rules.reset()
    T.now = 1000
    T.s = NS.Store.new({}, T.clock)
    return T.s
end
-- A container fact from a list of {item, count, bound}, slots 1.. of bag 0.
function T.container(list)
    local items = {}
    for i, it in ipairs(list or {}) do items[i] = {item = it[1], count = it[2] or 1, bound = it[3]} end
    return {[0] = {size = 16, family = 0, items = items}}
end
function T.char(name, money, bags, bank, settings)
    local key = name .. '-R'
    T.s:set('identity', key, {name = name, money = money or 0, level = 20})
    T.s:set('bags', key, T.container(bags))
    if bank then T.s:set('bank', key, T.container(bank)) end
    if settings then T.s:set('settings', key, settings) end
    return key
end
function T.plan(current)
    T.view = T.s:view()
    T.p = NS.Planner.build(T.view, current or 'A-R')
    return T.p
end
-- A stack's parts in short: "count fate [move] [to]; ...".
function T.parts(id)
    local s = T.p.stacks[id]
    if not s then return '' end
    local out = {}
    for _, p in ipairs(s.parts) do
        out[#out + 1] = p.count .. ' ' .. p.fate .. (p.move and (' ' .. p.move) or '') .. (p.to and (' ' .. p.to) or '')
    end
    return table.concat(out, '; ')
end
function T.want(i)
    local w = T.p.wants[i]
    return w.status .. ' ' .. w.have .. '/' .. w.count
end
function T.source(i)
    local w = T.p.wants[i]
    local out = {}
    for _, s in ipairs(w.sources) do out[#out + 1] = s.kind .. (s.waiting and ' waiting' or '') end
    return table.concat(out, ', ')
end
"""


@unittest.skipIf(core_runtime is None, 'lupa (Lua 5.1) is required')
class CoreCase(unittest.TestCase):
    def setUp(self):
        self.lua = core_runtime(prelude=HELPERS)
        self.lua.execute('T.fresh()')

    def run_lua(self, code):
        return self.lua.execute(code)

    def ev(self, expr):
        return self.lua.eval(expr)
