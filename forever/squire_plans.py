"""The app plans, the game follows (OTHER-18, 12-01): ForeverSquire's heavy planners run here on the PC, from the saved
file the game wrote at its last /reload or logout, and the game reads their plan at its next load (Data/Plans.lua).

12-01, his lag report: "look the game can't handle it at leasat not on my computer. is there any other way to build this
software?"; then "2. yes ... we move crafting to the app the same way. 3 we need to just stick to the plan unless
something changes." An addon's Lua runs on the game's one drawing thread, so every millisecond of planning in the game is
a millisecond the screen is not drawn; here it costs him nothing.

How: the desk game. ForeverSquire's own files (the copy the game has installed, with its data: the prices the app wrote,
the quest, recipe and guide data) run in Lua 5.1 with the test game standing in for WoW (squire/tests/harness.py and its
fakes), logged in as the character the saved file was last played as, with that character's level, gold, class, race,
spells, skills, bags and place as saved. The planner works exactly as it would in the game (the same code), only all at
once: the desk's clock never moves within a frame, so a planner's slices never pause. What it planned is written as Lua
data: tables met twice are written once (S[n]) so the game gets the same shape back.

Planned here so far: the crafting routes (Craft routes: every profession's route, the pushes, the picks a push keeps)
and every character's bag plan (Bags: what each module keeps; the game takes the other characters', OTHER-18a).
Each account's saved file gets its own entry, kept in the app's folder (squire-plans/<account>.lua) and gathered into
Data/Plans.lua, so two accounts on one PC never overwrite each other's plan."""
import sys
import time
from pathlib import Path

PLANS_FILE = 'Plans.lua'
BUILD_SECONDS = 600            # desk seconds a plan may take at most (the routes take about 10)
BIG = 300                      # a table holding more than this many tables is written as its own piece (Lua's limits)

HEADER = ('-- Written by the ForeverSquire app (forever/squire_plans.py, OTHER-18): the plans it worked out from each '
          "account's saved file.\n-- Empty until the app has planned once; the game plans on its own meanwhile.\n"
          'local _, FS = ...\nFS.appPlans = FS.appPlans or {}\n')


def _harness():
    """squire/tests/harness.py: from the project, or from the app's bundle (build_app.py carries it)."""
    base = Path(getattr(sys, '_MEIPASS', '') or Path(__file__).resolve().parents[1])
    tests = base / 'squire' / 'tests'
    if str(tests) not in sys.path:
        sys.path.insert(0, str(tests))
    import harness
    return harness


# His character as saved, put into the desk game before the load (perf_gate's SETUP, by the exact key).
SETUP = r"""
local c = ForeverSquireDB.modules.Characters.chars[DESK_KEY]
fake.me.level, fake.me.money = c.level or 1, c.money or 0
if c.class then fake.me.class = {c.class:sub(1, 1) .. c.class:sub(2):lower(), c.class, c.classId} end
if c.race then fake.me.race = {c.race, c.race, c.raceId} end
fake.known, fake.book, fake.skillLines = {}, {}, {}
for name, id in pairs(c.spells and c.spells.ids or {}) do fake.known[id] = true; fake.book[#fake.book + 1] = {name, '', id} end
for name, v in pairs(c.skills or {}) do
    if type(v) == 'table' and v.rank then fake.skillLines[#fake.skillLines + 1] = {name, v.rank, v.max or v.rank} end
end
fake.bags = {}
for bag, cont in pairs(c.bags or {}) do
    if type(bag) == 'number' and type(cont) == 'table' then
        local items = {}
        for slot, e in pairs(cont.items or {}) do
            local id = tonumber(tostring(e.item):match('^(%d+)'))
            if id then items[slot] = {id = id, count = e.count or 1} end
        end
        fake.bags[bag] = {size = cont.size or 16, items = items}
    end
end
if c.map and c.x and c.y then fake.pos = {map = c.map, x = c.x / 100, y = c.y / 100} end
-- every item of the addon's list known to the client, as in his game (cached)
local slots = NS.ItemData and NS.ItemData.SLOTS or {}
for line in tostring(NS.ItemData and NS.ItemData.rows or ''):gmatch('[^' .. string.char(10) .. ']+') do
    local f = {}; for x in (line .. ';'):gmatch('([^;]*);') do f[#f + 1] = x end
    local id = tonumber(f[1])
    if id and not fake.items[id] then
        fake.items[id] = {f[10], '|cffffffff|Hitem:' .. id .. '::::::::|h[' .. f[10] .. ']|h|r', tonumber(f[2]), tonumber(f[3]),
            tonumber(f[4]), 'Armor', 'Misc', 20, slots[tonumber(f[7])] or '', 134400, tonumber(f[8]), tonumber(f[5]), tonumber(f[6])}
    end
end
"""

# A Lua value as Lua source: numbers exact, strings in plain ASCII (every other byte as \ddd), a table met twice written
# once as S[n] (before the tables holding it), and a table holding more than BIG tables written as its own piece (its own
# function), so no function outgrows Lua 5.1's limits. Returns the source of a function body ending in `return <root>`.
DUMP = r"""
return function(root, big)
    local refs, below = {}, {}
    local function count(t)
        refs[t] = (refs[t] or 0) + 1
        if refs[t] > 1 then return 0 end
        local n = 0
        for k, v in pairs(t) do
            if type(k) == 'table' then error('a table as a key') end
            if type(v) == 'table' then n = n + 1 + count(v) end
        end
        below[t] = n
        return n
    end
    count(root)
    local KEYWORDS = {}
    for w in ('and break do else elseif end false for function if in local nil not or repeat return then true until while'):gmatch('%a+') do
        KEYWORDS[w] = true
    end
    local function str(s)
        return '"' .. s:gsub('[%c"\\\128-\255]', function(c) return string.format('\\%03d', c:byte()) end) .. '"'
    end
    local function num(v)
        if v ~= v then return '0/0' end
        if v == math.huge then return '1/0' end
        if v == -math.huge then return '-1/0' end
        if v == math.floor(v) and math.abs(v) < 2^53 then return string.format('%.0f', v) end
        return string.format('%.17g', v)
    end
    local function scalar(v)
        local t = type(v)
        if t == 'string' then return str(v) end
        if t == 'number' then return num(v) end
        if t == 'boolean' then return tostring(v) end
        return nil                                                    -- functions, userdata: not data, left out
    end
    local id, pieces, n = {}, {}, 0
    local named
    local function body(t, out)
        out[#out + 1] = '{'
        local list = #t
        for i = 1, list do
            local v = t[i]
            local s = type(v) == 'table' and named(v, out) or scalar(v)
            out[#out + 1] = (s or 'nil') .. ','
        end
        for k, v in pairs(t) do
            if not (type(k) == 'number' and k >= 1 and k <= list and k == math.floor(k)) then
                local ks
                if type(k) == 'string' then
                    ks = (k:match('^[%a_][%w_]*$') and not KEYWORDS[k]) and k or ('[' .. str(k) .. ']')
                else
                    ks = scalar(k) and ('[' .. scalar(k) .. ']')
                end
                local s = type(v) == 'table' and named(v, out) or scalar(v)
                if ks and s then out[#out + 1] = ks .. '=' .. s .. ',' end
            end
        end
        out[#out + 1] = '}'
    end
    -- a table: its own piece S[n] when met twice or big, else written in place
    named = function(t, out)
        if id[t] then return 'S[' .. id[t] .. ']' end
        if refs[t] > 1 or below[t] > big or t == root then
            local mine = {}
            body(t, mine)
            n = n + 1
            id[t] = n
            pieces[#pieces + 1] = 'S[' .. n .. ']=(function() return ' .. table.concat(mine) .. ' end)()'
            return 'S[' .. n .. ']'
        end
        local mine = {}
        body(t, mine)
        return table.concat(mine)
    end
    local top = named(root, {})
    return 'local S = {}\n' .. table.concat(pieces, '\n') .. '\nreturn ' .. top .. '\n'
end
"""


def last_played(db):
    """The key of the character the saved file was last played as (Characters' newest 'at')."""
    chars = (((db or {}).get('modules') or {}).get('Characters') or {}).get('chars') or {}
    best = None
    for key, c in (chars.items() if isinstance(chars, dict) else []):
        if isinstance(c, dict) and c.get('level') and (best is None or (c.get('at') or 0) > (chars[best].get('at') or 0)):
            best = key
    return best


def account_keys(db):
    chars = (((db or {}).get('modules') or {}).get('Characters') or {}).get('chars') or {}
    return sorted(str(k) for k in chars) if isinstance(chars, dict) else []


class Desk:
    """ForeverSquire run on the PC from a saved file (the desk game), logged in as `key`."""

    def __init__(self, saved_text, key, addon_dir, now=None):
        h = _harness()
        plugs = sorted({f.split('/')[1][:-4] for f in h.toc_files(addon_dir) if f.startswith('Plugs/')})
        self.s = h.Squire(plugs=plugs, before=saved_text, start=None, addon=addon_dir)
        self.py = h.py
        name, _, realm = key.partition('-')
        first, _, last = name.partition(' ')
        g = self.s.lua.globals()
        g.fake.first, g.fake.last, g.fake.realm = first, (last or None), realm
        g.fake.epoch = int(now or time.time())                    # his clock: the house's days, the visit's hour
        g.DESK_KEY = key
        self.s.run(SETUP)
        self.s.run('NS.desk = true')                               # Core's FS.fieldRest: never resting here
        self.version = self.s.lua.eval('NS.game and NS.game.version and NS.game.version()')
        self.s.login()

    def until(self, check, seconds=BUILD_SECONDS):
        """Frames of a second until `check` (a Lua expression) holds; whether it did."""
        for _ in range(int(seconds)):
            if self.s.lua.eval(check):
                return True
            self.s.advance(1, dt=0.5)
        return bool(self.s.lua.eval(check))

    def errors(self):
        return self.py(self.s.lua.eval('NS.errors')) or []


def plan_account(saved_path, db, addon_dir, account, now=None, log=print):
    """One account's plan as a Lua chunk for Data/Plans.lua (`FS.appPlans[account] = ...`), else None with the reason
    logged."""
    key = last_played(db)
    if not key:
        return None
    t0 = time.time()
    text = Path(saved_path).read_text(encoding='utf-8-sig')
    desk = Desk(text, key, addon_dir, now=now)
    if not desk.until("NS.ask('Craft routes', 'built') == true"):
        log(f'ForeverSquire: the crafting plan for {key} did not finish')
        return None
    craft = desk.s.lua.eval("(NS.ask('Craft routes', 'forApp'))")
    bags = desk.s.lua.eval("(NS.ask('Bags', 'forApp'))")                          # OTHER-18a
    chunk = plan_text(desk.s.lua, account, {
        'version': desk.version, 'stamp': int(now or time.time()), 'saved': int(Path(saved_path).stat().st_mtime),
        'me': key, 'keys': account_keys(db), 'craft': craft, 'bags': bags})
    log(f'ForeverSquire: planned crafting and bags for {account} as {key} in {time.time() - t0:.1f} s '
        f'({len(chunk) // 1024} KB, errors {len(desk.errors())})')
    return chunk


def plan_text(lua, account, fields, big=BIG):
    """An account's chunk of Data/Plans.lua, `FS.appPlans[account] = {...}`, from a Lua runtime holding the plan's
    tables. fields: the plan's own (version, stamp, saved, me), 'keys' the account's characters (a list), and each
    planner's tables (craft: Craft routes' forApp)."""
    f = dict(fields)
    f['keys'] = lua.table_from({k: True for k in f.get('keys') or []})
    body = lua.execute(DUMP)(lua.table_from(f), big)
    return f'FS.appPlans[{_lua_str(account)}] = (function()\n' + body + 'end)()\n'


def _lua_str(s):
    out = ['"']
    for ch in str(s).encode('utf-8'):
        out.append(chr(ch) if 32 <= ch < 127 and ch not in (34, 92) else '\\%03d' % ch)
    out.append('"')
    return ''.join(out)


def write_plans(addon_dir, base, account, chunk):
    """Keep this account's chunk (squire-plans/<account>.lua) and write Data/Plans.lua from every account's."""
    folder = Path(base) / 'squire-plans'
    folder.mkdir(parents=True, exist_ok=True)
    safe = ''.join(ch if ch.isalnum() else '_' for ch in account)
    (folder / f'{safe}.lua').write_text(chunk, encoding='ascii')
    text = HEADER + ''.join(p.read_text(encoding='ascii') for p in sorted(folder.glob('*.lua')))
    target = Path(addon_dir) / 'Data' / PLANS_FILE
    target.parent.mkdir(parents=True, exist_ok=True)
    tmp = target.with_suffix('.lua.new')
    tmp.write_text(text, encoding='ascii')
    tmp.replace(target)
    return target
