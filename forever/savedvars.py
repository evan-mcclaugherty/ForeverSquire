"""Read a WoW SavedVariables file into Python values.

The file is Lua written by the game: a few top-level assignments of nested tables with strings,
numbers and booleans. It is executed in a Lua 5.1 runtime with no libraries at all (no os, io,
require, loadstring), so the only thing it can do is build tables.
"""
from pathlib import Path

try:
    from lupa.lua51 import LuaRuntime
except ImportError:  # pragma: no cover
    LuaRuntime = None

SANDBOX = """
local env = {}
local chunk, err = loadstring(SOURCE, '=savedvars')
if not chunk then error(err) end
setfenv(chunk, env)
chunk()
return env
"""


def _convert(value, lua_type):
    t = lua_type(value)
    if t != 'table':
        return value
    keys = list(value.keys())
    if keys and all(isinstance(k, (int, float)) for k in keys):
        ints = sorted(int(k) for k in keys)
        if ints == list(range(1, len(ints) + 1)):
            return [_convert(value[i], lua_type) for i in ints]
    out = {}
    for k in keys:
        key = k
        if isinstance(k, float) and k.is_integer():
            key = int(k)
        out[key] = _convert(value[k], lua_type)
    return out


def load_text(text):
    if LuaRuntime is None:
        raise RuntimeError('lupa is required: pip install lupa')
    lua = LuaRuntime(unpack_returned_tuples=True, register_eval=False, register_builtins=False)
    lua.globals().SOURCE = text
    env = lua.execute(SANDBOX)
    lua_type = lua.globals().type
    return _convert(env, lua_type)


def load_file(path):
    return load_text(Path(path).read_text(encoding='utf-8', errors='replace'))
