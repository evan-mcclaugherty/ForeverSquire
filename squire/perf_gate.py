"""The stutter gate (11-29, his "fix it now" after ForeverSquire stuttered in cities on every loot): his own saved file and
his installed price data, logged in in the test game, run through what he does in play (riding, looting in the field
and in a city, the bank, a vendor, a trainer, his profession window, the mailbox, putting gear on). For each: the worst
frame ForeverSquire made and all its work, and the modules behind them. The test game runs several times faster than
his game, so a frame here counts about five times as much there.

    python squire/perf_gate.py [character last name] [--budget MS] [--detail] [--plans Data/Plans.lua]

Exits 1 when any scenario's worst frame is over the budget (ms in the test game)."""
import os
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'squire' / 'tests'))
from harness import Squire, toc_files, py  # noqa: E402

GAME = Path(r'C:\Program Files (x86)\World of Warcraft\_forever_')
SAVED = GAME / 'WTF' / 'Account' / '12345678#1' / 'SavedVariables' / 'ForeverSquire.lua'
DATA = GAME / 'Interface' / 'AddOns' / 'ForeverSquire' / 'Data'
PLUGS = sorted({f.split('/')[1][:-4] for f in toc_files() if f.startswith('Plugs/')})

# 12-02 (OTHER-11u): a fine clock, as the game's debugprofilestop is: os.clock's whole milliseconds hid a bag pass that
# never ended in his game (its "first step of the frame" was "nothing spent yet", always true on a coarse clock)
PROFILE = r"""
local clock0 = HRCLOCK()
NS.game.ms = function() return (HRCLOCK() - clock0) * 1000 end
DEPTH, FR = 0, {}
local orig = NS.guard
NS.guard = function(m, what, fn, ...)
    DEPTH = DEPTH + 1
    local t = HRCLOCK()
    local a, b, c, d, e = orig(m, what, fn, ...)
    DEPTH = DEPTH - 1
    if DEPTH <= 1 then
        local key = (DEPTH == 0 and '' or '  ') .. tostring(m and m.name or '?') .. ' | ' .. tostring(what):gsub('%d+', '#')
        local p = FR[key] or {0, 0}
        p[1], p[2] = p[1] + 1, p[2] + (HRCLOCK() - t) * 1000
        FR[key] = p
    end
    return a, b, c, d, e
end
"""

SETUP = r"""
local c
for key, x in pairs(ForeverSquireDB.modules.Characters.chars) do
    if key:find(fake.last, 1, true) then c = x; fake.realm = key:match('^[^-]+%-(.+)$') or fake.realm end  -- his own realm
end
-- OTHER-11am (12-14): his client gives no realm name (GetRealmName is empty); ForeverSquire finds it from his saved file
-- or files him under the fallback, as in his game. A realm given here hid ~0.2 ms on every ask of who he is.
fake.realm = ''
fake.me.level, fake.me.money = c.level, c.money
fake.me.class = {c.class:sub(1, 1) .. c.class:sub(2):lower(), c.class, c.classId}
fake.me.race = {c.race, c.race, c.raceId}
fake.known, fake.book, fake.skillLines = {}, {}, {}
for name, id in pairs(c.spells and c.spells.ids or {}) do fake.known[id] = true; fake.book[#fake.book + 1] = {name, '', id} end
for name, v in pairs(c.skills or {}) do
    if type(v) == 'table' and v.rank then fake.skillLines[#fake.skillLines + 1] = {name, v.rank, v.max or v.rank} end
end
-- his bags and bank as saved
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
-- 12-02: his bank as saved, on Forever's tab bank (C_Bank's tabs), read while the bank window shows
fake.bank = {}
local tabs = {}
for bag, cont in pairs(c.bank or {}) do
    if type(bag) == 'number' and type(cont) == 'table' then
        local items = {}
        for slot, e in pairs(cont.items or {}) do
            local id = tonumber(tostring(e.item):match('^(%d+)'))
            if id then items[slot] = {id = id, count = e.count or 1} end
        end
        fake.bank[bag] = {size = cont.size or 28, items = items}
        tabs[#tabs + 1] = bag
    end
end
table.sort(tabs)
if #tabs > 0 then
    Enum.BankType = Enum.BankType or {Character = 0}
    C_Bank = C_Bank or {}
    C_Bank.FetchPurchasedBankTabData = function()
        local out = {}
        for _, id in ipairs(tabs) do out[#out + 1] = {ID = id} end
        return out
    end
end
-- 12-01 (his Duskwood ride, a 60-100 ms hitch every 3 s): his quest log and finished quests as saved, and where he stood
local ckey
for key, x in pairs(ForeverSquireDB.modules.Characters.chars) do if x == c then ckey = key end end
local qs = ForeverSquireDB.modules.Quests and ForeverSquireDB.modules.Quests.chars and ForeverSquireDB.modules.Quests.chars[ckey]
fake.questLog, fake.completed = {}, {}
for _, e in ipairs(qs and qs.log or {}) do
    local objs = {}
    for _, o in ipairs(e.objs or {}) do
        local text = tostring(o.name or '')
        if o.need and o.need > 1 then text = text .. ': ' .. tostring(o.have or 0) .. '/' .. tostring(o.need) end
        objs[#objs + 1] = {type = o.kind or 'monster', text = text, numRequired = o.need or 1, numFulfilled = o.have or 0,
                           finished = o.done == true}
    end
    fake.questLog[#fake.questLog + 1] = {id = e.id, title = e.title, level = e.level, complete = e.complete, objs = objs}
end
for _, id in ipairs(qs and qs.done and qs.done.ids or {}) do fake.completed[#fake.completed + 1] = id end
HOME = c.map and {map = c.map, x = (c.x or 50) / 100, y = (c.y or 50) / 100} or nil
-- every item of the list known to the client, as in his game (cached)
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

FIELD = {'map': 1440, 'x': 0.40, 'y': 0.50}        # Ashenvale
TOWN = {'map': 1455, 'x': 0.30, 'y': 0.60}         # Ironforge


class Gate:
    def __init__(self, who, plans=None):
        text = SAVED.read_text(encoding='utf-8-sig').lstrip()
        self.s = Squire(plugs=PLUGS, ui=True, saved=text[len('ForeverSquireDB = '):], start=None)   # his own mode (12-01)
        # Journey: the app's quest path (12-01); ClassRewards: QUEST-29g's (12-04), the repo's until one is installed
        for f in ('PriceData.lua', 'FromApp.lua', 'Journey.lua', 'ClassRewards.lua'):
            src = DATA / f if (DATA / f).exists() else Path(__file__).resolve().parent.parent / 'AddOns' / 'ForeverSquire' / 'Data' / f
            if f in ('PriceData.lua', 'FromApp.lua', 'Journey.lua') and not (DATA / f).exists():
                continue
            if src.exists():
                self.s.lua.globals().fake.load(src.as_posix(), 'restricted', 'Data/' + f)
        # OTHER-18: the app's plan as the game reads it (--plans FILE, else the installed one when there is one)
        plans = Path(plans) if plans else DATA / 'Plans.lua'
        if plans.exists():
            self.s.lua.globals().fake.load(plans.as_posix(), 'restricted', 'Data/Plans.lua')
        self.s.run(f"fake.first = 'Corwin'; fake.last = '{who}'; fake.realm = 'CAMWOW US2 Realm 3 PvE'")
        self.s.run(SETUP)
        self.s.lua.globals().HRCLOCK = time.perf_counter
        self.s.run(PROFILE)
        # every map's box as Shortest Path keeps it, so yards and the 25 yd steps are his game's (12-01)
        zones = GAME / 'Interface' / 'AddOns' / 'ShortestPathForever' / 'Data' / 'Zones.lua'
        if zones.exists():
            ns = self.s.lua.eval('{}')
            self.s.lua.eval('function(src, ns) local f = assert(loadstring(src)); f("SPF", ns) end')(
                zones.read_text(encoding='utf-8'), ns)
            self.s.lua.eval('''function(ns) for m, z in pairs(ns.Zones or {}) do
                if z.minX and not fake.maps[m] then fake.maps[m] = {z.map, z.minX, z.minY, z.maxX, z.maxY} end end end''')(ns)
        self.place(TOWN)
        t0 = time.time()
        self.s.login()
        self.s.advance(30, dt=0.1)
        self.login_s = time.time() - t0
        self.results = []

    def place(self, p):
        self.s.run('fake.pos = {map = %d, x = %f, y = %f}' % (p['map'], p['x'], p['y']))

    def frames(self, n, dt=0.05):
        worst, total, by = 0.0, 0.0, {}
        for _ in range(n):
            self.s.run('FR = {}')
            self.s.advance(dt, dt=dt)
            fr = py(self.s.lua.eval('FR')) or {}
            top = sum(v[1] for k, v in fr.items() if not k.startswith(' '))
            worst, total = max(worst, top), total + top
            for k, v in fr.items():
                by[k] = by.get(k, 0) + v[1]
        return worst, total, by

    def acted(self, act):
        # 12-02: what the act itself does (a press, an event's own listeners) runs in its frame, before the frames after
        self.s.run('FR = {}')
        t0 = self.s.lua.eval('NS.game.now()')
        act()
        if self.s.lua.eval('NS.game.now()') != t0:      # a walk spans frames of its own: not one frame
            return 0.0, {}
        fr = py(self.s.lua.eval('FR')) or {}
        top = sum(v[1] for k, v in fr.items() if not k.startswith(' '))
        return top, {k: v[1] for k, v in fr.items()}

    def scenario(self, name, act, n=60):
        self.frames(40)                                  # settle before
        first, by0 = self.acted(act)
        worst, total, by = self.frames(n)
        worst, total = max(worst, first), total + first
        for k, v in by0.items():
            by[k] = by.get(k, 0) + v
        self.results.append((name, worst, total, by))

    def ride_scenario(self):
        home = py(self.s.lua.eval('HOME'))
        if not home:
            return
        self.place(home)
        self.s.fire('ZONE_CHANGED_NEW_AREA')
        self.frames(60)
        self.s.fire('PLAYER_STARTED_MOVING')
        worst, total, by = 0.0, 0.0, {}
        # 12-01, his Duskwood session's own pace: about 7 yd a second, a power tick and a cooldown each half second, a
        # stop and a start each second (a hunter fighting on the move), an arrow gone from the bags each 4 s
        for i in range(40):                                                        # 20 s
            self.s.run('fake.pos.x = fake.pos.x + 0.0013')
            self.s.fire('UNIT_POWER_UPDATE', 'player', 'MANA')
            self.s.fire('SPELL_UPDATE_COOLDOWN')
            if i % 2 == 1:
                self.s.fire('PLAYER_STOPPED_MOVING')
                self.s.fire('PLAYER_STARTED_MOVING')
            if i % 8 == 7:
                self.s.run("for _, b in pairs(fake.bags) do for _, it in pairs(b.items) do "
                           "if it.count and it.count > 20 then it.count = it.count - 1; break end end end")
                self.s.fire('UNIT_INVENTORY_CHANGED', 'player')
                self.s.fire('BAG_UPDATE_DELAYED')
            w, t, b = self.frames(5, dt=0.1)
            worst, total = max(worst, w), total + t
            for k, v in b.items():
                by[k] = by.get(k, 0) + v
        self.s.fire('PLAYER_STOPPED_MOVING')
        w, t, b = self.frames(20)
        worst, total = max(worst, w), total + t
        for k, v in b.items():
            by[k] = by.get(k, 0) + v
        self.results.append(('ride on his quest path (20 s)', worst, total, by))

    def fight_scenario(self, seconds=10):
        worst, total, by = 0.0, 0.0, {}

        def tick(n):
            nonlocal worst, total
            w, t, b = self.frames(n, dt=0.05)
            worst, total = max(worst, w), total + t
            for k, v in b.items():
                by[k] = by.get(k, 0) + v
        self.fight(seconds, tick)
        tick(20)
        self.results.append((f'a hunter fight in the field ({seconds} s)', worst, total, by))

    def fight(self, seconds=10, tick=None):
        # 12-02: a hunter's fight out in the field as his session runs: power, health, cooldowns, casts and auras, his pet,
        # an arrow gone from the bags each second; then its end
        # Q-SEC-14: the game says the fight begins just before its lock (fake.enterCombat's order); the other way round
        # a button the addon sets as the fight begins (the To do key, UI-61b) read as blocked (12-06)
        self.s.fire('PLAYER_REGEN_DISABLED')
        self.s.run('fake.combat = true')
        for i in range(int(seconds * 10)):
            for e, a in (('UNIT_POWER_UPDATE', ('player', 'MANA')), ('UNIT_POWER_UPDATE', ('pet', 'FOCUS')),
                         ('UNIT_HEALTH', ('player',)), ('UNIT_HEALTH', ('pet',)), ('SPELL_UPDATE_COOLDOWN', ())):
                self.s.fire(e, *a)
            if i % 3 == 0:
                self.s.fire('UNIT_SPELLCAST_SUCCEEDED', 'player', 'Cast-1', 75)
                self.s.fire('UNIT_AURA', 'player')
            if i % 10 == 9:
                self.s.run("local b = fake.bags[0]; for _, it in pairs(b and b.items or {}) do "
                           "if it.count and it.count > 20 then it.count = it.count - 1; break end end")
                self.s.fire('BAG_UPDATE_DELAYED')
                self.s.fire('UNIT_INVENTORY_CHANGED', 'player')
            if tick:
                tick(2)
            else:
                self.s.advance(0.1, dt=0.05)
        self.s.run('fake.combat = false')
        self.s.fire('PLAYER_REGEN_ENABLED')

    # what he does
    def walk(self, p, steps=8):
        self.place(p)
        self.s.fire('ZONE_CHANGED_NEW_AREA')
        self.frames(40)
        self.s.fire('PLAYER_STARTED_MOVING')
        for i in range(steps):
            self.s.run('fake.pos.x = fake.pos.x + 0.004')
            self.s.advance(0.5, dt=0.1)
        self.s.fire('PLAYER_STOPPED_MOVING')

    def loot(self, item=2589, n=3):
        self.s.run("local b = fake.bags[0] or {size = 16, items = {}}; fake.bags[0] = b; "
                   "for s = 1, b.size do if not b.items[s] then b.items[s] = {id = %d, count = %d}; break end end" % (item, n))
        self.s.fire('BAG_UPDATE_DELAYED')

    def fill_bags(self):
        self.s.run("for _, b in pairs(fake.bags) do for s = 1, b.size or 16 do "
                   "if not b.items[s] then b.items[s] = {id = 2589, count = 1} end end end")
        self.s.fire('BAG_UPDATE_DELAYED')

    def full_loot(self):
        # OTHER-11g (11-30 later): bags full in the field, an auto loot says "Inventory is full" per item, then closes
        self.s.run("fake.loot = {{id = 4306, name = 'Silk Cloth', count = 3}, {id = 2592, name = 'Wool Cloth', count = 2}}")
        self.s.run("fake.windows.loot = true")
        self.s.fire('UI_ERROR_MESSAGE', 3, 'Inventory is full.')
        self.s.fire('LOOT_OPENED')
        for _ in range(3):
            self.s.fire('UI_ERROR_MESSAGE', 3, 'Inventory is full.')       # its checks run in the frames measured

    def run_all(self):
        self.ride_scenario()
        self.scenario('ride in the field (8 steps)', lambda: self.walk(FIELD), n=40)
        self.place(FIELD)
        self.frames(40)
        self.fight_scenario()
        self.scenario('loot in the field: cloth', lambda: self.loot(2589))
        self.scenario('loot in the field: grey junk', lambda: self.loot(4865))
        self.scenario('fill the bags in the field', self.fill_bags)
        self.scenario('loot in the field, bags full', self.full_loot)
        self.scenario('close that loot, bags full', lambda: self.s.fire('LOOT_CLOSED'))
        self.scenario('loot in the field, bags full, again', self.full_loot)
        self.scenario('close that loot again', lambda: self.s.fire('LOOT_CLOSED'))
        self.scenario('walk in a city (8 steps)', lambda: self.walk(TOWN), n=40)
        self.place(TOWN)
        self.scenario('loot in a city: cloth', lambda: self.loot(2589))
        self.scenario('open the bank', lambda: (self.s.run('fake.windows.bank = true'), self.s.fire('BANKFRAME_OPENED')))
        self.scenario('press the bank row', lambda: self.s.run("NS.bus.publish('Director.pressed', 'Bank', 'bank')"))
        self.scenario('close the bank', lambda: (self.s.run('fake.windows.bank = false'), self.s.fire('BANKFRAME_CLOSED')))
        self.scenario('open a vendor', lambda: (self.s.run('fake.windows.merchant = true'), self.s.fire('MERCHANT_SHOW')))
        self.scenario('close the vendor', lambda: (self.s.run('fake.windows.merchant = false'), self.s.fire('MERCHANT_CLOSED')))
        self.scenario('open the mailbox', lambda: (self.s.run('fake.windows.mail = true'), self.s.fire('MAIL_SHOW')))
        self.scenario('close the mailbox', lambda: (self.s.run('fake.windows.mail = false'), self.s.fire('MAIL_CLOSED')))
        self.scenario('trainer open and close', lambda: (self.s.fire('TRAINER_SHOW'), self.s.fire('TRAINER_CLOSED')))
        self.scenario('put gear on', lambda: (self.s.fire('PLAYER_EQUIPMENT_CHANGED', 5), self.s.fire('BAG_UPDATE_DELAYED')))
        self.scenario('profession window', lambda: (self.s.fire('TRADE_SKILL_SHOW'), self.s.fire('TRADE_SKILL_CLOSE')))
        return self.results


def main(argv):
    plans = argv[argv.index('--plans') + 1] if '--plans' in argv else None
    args = [a for i, a in enumerate(argv) if not (i > 0 and argv[i - 1] in ('--plans', '--budget'))]
    who = next((a for a in args if not a.startswith('--')), 'Sparkwright')
    budget = float(argv[argv.index('--budget') + 1]) if '--budget' in argv else 4.0
    detail = '--detail' in argv
    g = Gate(who, plans)
    print("the app's plan:", 'taken' if g.s.lua.eval("NS.ask('Craft routes', 'fromApp') ~= nil") else 'none')
    errors = py(g.s.lua.eval('NS.errors')) or []
    print(f'{who}: login {g.login_s:.1f} s, errors {errors}')
    bad = 0
    for name, worst, total, by in g.run_all():
        flag = 'OVER' if worst > budget else 'ok'
        bad += worst > budget
        print(f'{flag:4} {name:34} worst {worst:6.1f} ms   all {total:7.1f} ms')
        if detail or worst > budget:
            for k, v in sorted(by.items(), key=lambda kv: -kv[1])[:(18 if detail else 8)]:
                if v >= 1:
                    print(f'        {k[:76]:76} {v:6.1f}')
    errors = py(g.s.lua.eval('NS.errors')) or []
    if errors:
        print('errors', errors)
    return 1 if bad or errors else 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
