"""The journey compiler (squire/spec/leveling.md), the app's answer to a Sync of kind 'journey'.

It plans one character's next two levels (JOURNEY-10) as zone visits, each routed in real yards with flights over the
points he knows, from his own saved state in ForeverSquire's saved file: level, experience and rested pool (Characters),
the quest log and finished quests (Quests), his fights and turn-ins (Pace), the flight points he knows (Travel), his
skills and spells (Characters), the flight prices and rune prices Leveling recorded, his measured Make Money spots
(Farming) and his learned fight cap (Pace). The quest data is read through ForeverSquire's own Quest data plug, run here
in Lua, so QuestieDB has one reader, never two; the dungeons through the Dungeon data plug. The map bounds come from
Shortest Path's Zones.lua, the flight network and the class teleports from ForeverSquire's Data/TaxiData.lua.

The planning is the prototype's (squire/journey/prototype/jc_compile.py, 11-27/28): a beam search over zone visits, each
visit's quests chosen by experience an hour (a quest stays in only at half the visit's middle rate or better), its stops
ordered by cheapest insertion and improved by moving single stops and runs of two or three. On top (11-29):
  * QUEST-02: elite and group quests are planned, priced by his own measured elite kills (three times a kill until then);
  * QUEST-03: a quest's gold counts (his turn-ins' measure, at his farming gold an hour) and a quest is taken only in its
    best-level window (the levels where it pays him at least WINDOW of its best);
  * QUEST-12c: while he is rested, kills count their rested share (his measured share, never past his pool);
  * QUEST-14, 14a: a profession quest of his is always taken, never over his level; a specialization is his choice;
  * QUEST-27, JOURNEY-01a: a background objective is no stop: its step goes to its spawn area nearest the step before it (QUEST-27b), after the visit's
    stay on its map;
  * QUEST-28: a quest whose kills pay him nothing is never planned (a mob 6+ under him, unless his kills say otherwise);
  * JOURNEY-11 (11-29): the fight cap replaces the quest-level cap: a quest qualifies (its required level reached) when
    the hardest mob it makes him fight is at most his level + his own learned cap (Pace's, from +2); no fights, no cap;
  * JOURNEY-01: a dungeon that fits: its prerequisites and pickups on the way (11-29: the run itself is no step of the
    solo journey; Dungeons' ready note keeps it in the list, and Party runs it), and a travel step before each visit;
  * JOURNEY-13: a flight's price and a teleport's rune count as time at his farming gold an hour; a mage's teleports.
  * JOURNEY-20 (11-30): a visit does the quests at or under his level first when that walks at most 15% more.
  * JOURNEY-20c (12-04): a quest's level for the clusters is its hardest fight; a background objective is done with its
    cluster, right after its pickup when it spawns beside the giver. QUEST-20c: only the mobs he can fight lead.
The result goes into Data/Journey.lua for every character the app has planned, which the game reads at the next reload
(Sync 2 of 2).

The journey for two (squire/spec/party.md, a Sync of kind 'journey2' from Party on the leading copy, 11-28): one
journey at any level gap, planned for the lower one's next two levels from where the leader stands: quests the lower one
can take, never above the higher one's level, highest first, a quest both can take before one only the lower one can
(each step says whose it is: 'both' or 'low'). The partner's state is what the leader's copy heard over the party link
and kept in its own saved file (Party link's record); what the link does not carry (the flight points known, the
fights) is the leader's. Kills are priced on the fights the leader fought in a group once enough are measured
(QUEST-13g), else alone. It goes into Data/Journey.lua's FS.journeys2, by the two characters' keys."""
import json
import math
import statistics
import time
from pathlib import Path

RUN = 7.0                     # yd a second at a run (Travel's runYards)
PATH = 1.25                   # the straight line, a quarter more for the way (ROUTE-06c)
FLIGHT_STOP = 20              # s at each end of a flight (JOURNEY-13)
BOAT = 300                    # s the boat Menethil-Auberdine with its wait (the prototype's)
KILLS, ITEMS, ITEM_KILLS, OBJECT = 8, 6, 1.5, 10    # a kill objective's count, an item's, kills an item, s an object
TALK = 8                      # s at a giver or finisher (ours)
SHARE = 0.5                   # a quest stays in only at half the visit's middle rate or better
LEVELS = 2                    # JOURNEY-10: the quests within two levels of his (the outgrown line, the quests ahead)
SPAN = 8                      # JOURNEY-10a: a plan reaches up to eight levels ahead (12-02: was five; made again only when needed)
CAP_START = 2                 # JOURNEY-11 (11-29): the fight cap until his own easy kills move it up (Pace's record)
OUTGROWN = 6                  # a quest 6 levels under him is left (the prototype's)
VISIT_SHARE = 0.25            # a visit worth less than a quarter of a level's bar is not a visit of its own
# JOURNEY-17 (11-30: "in a starting zone, i want to do ALL the quests. not just some, ALL."): a starting zone is a map
# where START_MIN or more of the quests he may take start at level START_LEVEL or under (Northshire, Coldridge, Zephras
# Isle ...).
START_LEVEL, START_MIN = 2, 5
OTHER_CONTINENT = 1.25        # JOURNEY-12: another continent only for 25% more an hour
ZONE_GAIN = 1.25              # JOURNEY-12: another zone only for 25% more an hour than the one he is in
PICK_NEAR = 60                # yd: a dungeon quest's giver this near a stop is a pickup on the way (QUEST-26j)
LEARN_NEAR = 500              # yd: a flight master this near a visit's stop is learned there (JOURNEY-16)
CLUMP = 100                   # JOURNEY-24: yd between a pickup and another giver of the same clump (his)
SIDE_DETOUR = 90              # JOURNEY-25: s of extra walking a side quest may add to the chain path (ours)
LOG_ROOM = 18                 # JOURNEY-24: clump pickups for later stop at this many quests held (the log holds 20; ours)
LOG_SPARE = 2                 # JOURNEY-24a (12-01): ... two short of the log's own limit when the game gave it (Forever: 40)
HUB = 60                      # JOURNEY-12: yd, a stop this near is the same stay at a quest hub (his rule's 60 yd)
BEAM, BRANCH, DEPTH = 5, 4, 12
# JOURNEY-20 (11-30: "do the lower level ones first that were nearby"): a visit does its quests at or under his level
# before the others when that walks at most this much more than the quickest order (ours). JOURNEY-20b (12-03) does it
# always, cluster by cluster: these two are no longer used
LOW_FIRST_EXTRA, LOW_FIRST_SECS = 0.15, 60
# JOURNEY-20b (12-03: "when i say "in order" i mean the clusters of quests that are nearest my level"): a quest one level
# above a cluster whose work lies within CLUSTER_YD of the cluster's is done with it (both ours)
CLUSTER_YD, CLUSTER_UP = 250, 1
# JOURNEY-38a (12-13, Look To The Stars: "all the characters didn't pick up the quest to simply get a bronze tube and turn
# it in for 2K experience"): a quest item the house sold this often in 7 days (our scans) can be bought there (ours)
HOUSE_SALES = 3
AREA_TIE = 15                 # JOURNEY-20d: s; steps this much farther than the nearest are as near: the lowest level first (ours)
FINISH_UP = 2                 # JOURNEY-20h: a quest he holds, its work right where he is, up to two levels over him
FINISH_NEAR = 400             # JOURNEY-20h: yd, "right where he is" (JOURNEY-20f's reach in the game)
SMOOTH_RUN = 6                # JOURNEY-20e: the longest run of a walk's steps moved at once (ours)
ROUTE_RULES = 4               # JOURNEY-10e: raised with each change to how a stay is ordered (1: JOURNEY-20e, 12-11;
                              # 2: JOURNEY-38a, 20g, 12-13, bought quest items; 3: JOURNEY-41, 12-15, ready turn-ins;
                              # 4: JOURNEY-20h, 12-15, finish the area); the
                              # game asks a plan of a lower one again, once (Leveling.lua L.ROUTE, the same number)
DENSE_YD = 150            # QUEST-20d: yd around a spot whose spawns count for where most spawn (Leveling's AREA_LINK)
SPOTS_OTHER = 40          # QUEST-27e: an objective's spots off the quest's own maps the plan reads (all of its own maps')
CAPITALS = {1453, 1454, 1455, 1456, 1457, 1458}
# JOURNEY-31 (12-01: "ESPECIALLY GOING BACK into a LOWER zone than the one i'm in.... that should be banned right?"): each
# zone's level range as his world map shows it (OneForAll's Data/ZoneLevels.lua: the game gives none on Forever,
# C_Map.GetMapLevels is empty), uiMapID -> (min, max). Cities and battlegrounds have none (never a lower zone).
ZONE_LEVELS = {
    1411: (1, 10), 1412: (1, 10), 1438: (1, 10), 1439: (10, 20), 1413: (10, 25), 1442: (15, 27), 1440: (18, 30),
    1441: (25, 35), 1443: (30, 40), 1445: (35, 45), 1444: (40, 50), 1446: (40, 50), 1447: (45, 55), 1448: (48, 55),
    1449: (48, 55), 1451: (55, 60), 1452: (55, 60),
    1429: (1, 10), 1426: (1, 10), 1420: (1, 10), 1436: (10, 20), 1432: (10, 20), 1421: (10, 20), 1433: (15, 25),
    1431: (18, 30), 1437: (20, 30), 1424: (20, 30), 1416: (30, 40), 1417: (30, 40), 1434: (30, 45), 1418: (35, 45),
    1435: (35, 45), 1425: (40, 50), 1427: (43, 50), 1419: (45, 55), 1428: (50, 58), 1422: (51, 58), 1423: (53, 60),
    1430: (55, 60),
    2521: (1, 12), 2665: (1, 12), 2548: (35, 45), 2482: (60, 60),
}


def zone_floor(m):
    """JOURNEY-31: the lowest level of a zone's range (0 for a city or a map with none)."""
    z = ZONE_LEVELS.get(_int(m))
    return z[0] if z else 0


def lower_zone(m, floor):
    """JOURNEY-31: a zone whose whole range lies at or under the floor (the lowest level of the zone he is in, or of
    the highest zone the plan has taken him to): Elwynn Forest (1-10) from Westfall (10-20). Never a city."""
    z = ZONE_LEVELS.get(_int(m))
    return bool(z and floor and z[1] <= floor)
CAPITAL_SIDE = {1453: 'A', 1455: 'A', 1457: 'A', 1454: 'H', 1456: 'H', 1458: 'H'}   # QUEST-10b: an entrance there is its side's
CYCLE_DEFAULT = 45            # s from one kill to the next before his own are measured
QUEST_FACTOR = {6: 0.8, 7: 0.6, 8: 0.4, 9: 0.2}    # a quest's experience by how far under him, before his are measured
PACE_MIN = 5                  # fights (or kills) measured before his own number at a gap stands (ArthasForever2's P.PACE_MIN)
GREY_UNDER = 5                # QUEST-28: a kill pays him only when the mob is at most 5 levels under him, unless measured
ELITE = 3                     # QUEST-02, QUEST-07b: an elite's kill counts three times until his elites are measured
WINDOW = 0.9                  # QUEST-03: a quest's best-level window: the levels it pays at least this share of its best (ours)
WIDE, WIDE_SHARE = 400, 0.8   # QUEST-27: 80% of the spawns more than 400 yd from their middle is a background objective
AREA_SHARE = 0.25             # QUEST-27b: a spawn area is a spot with at least a quarter of the busiest spot's spawns (ours)
FIT_UP = 1                    # QUEST-20c: of an objective's mobs, the ones at most this many levels over him lead (ours)
TELEPORT_MIN = 600            # JOURNEY-09, JOURNEY-13: a teleport only when it saves 10 minutes (the Settings page's later)
FULL = 0.95                   # QUEST-17e: a gap pays full when his turn-ins there paid 95% of QuestieDB's experience
NEW_FROM = 90000              # QUEST-17a: Forever's own quests have ids from 90000
NEW_ABOVE = 2                 # QUEST-17g: a new quest at most this many levels over him is right for his level (ours)
GOLD_LEVEL_MIN = 3            # QUEST-03: turn-ins at a quest level before their median gold stands for one never turned in (ours)
FARM_MINUTES = 10             # QUEST-11b: a Make Money spot counts as measured from 10 minutes (Farming's F.MEASURED_MINUTES)
MENETHIL, AUBERDINE = (1437, 5, 60), (1439, 32.5, 43.5)    # the boat's docks (the prototype's)
# DATA-21 (11-30): a continent of Forever's own (Zephras Isle, its start isle) has no way on or off in any data we have:
# a crossing to or from it counts 15 minutes (ours), so its own quests come first.
CROSSING = 900


def _values(x):
    """A saved list as Python has it: a list, or a dict by number."""
    if isinstance(x, list):
        return x
    if isinstance(x, dict):
        return [x[k] for k in sorted(x, key=lambda k: (not isinstance(k, int), k))]
    return []


def _items(x):
    """A saved table's (key, value) pairs: a dict's, or a list's by number from 1. A Lua table whose keys are 1..n is saved
    as a list (11-30: a new character's Pace xpMax {[1] = 400, [2] = 900} came as [400, 900] and the journey failed with
    "'list' object has no attribute 'items'")."""
    if isinstance(x, dict):
        return list(x.items())
    if isinstance(x, list):
        return [(i + 1, v) for i, v in enumerate(x) if v is not None]
    return []


def _int(x, default=None):
    try:
        return int(x)
    except (TypeError, ValueError):
        return default


def _norm(x):
    """An objective's name as the log and the quest data both give it: 'Kobold Vermin slain' -> 'kobold vermin'."""
    x = ''.join(ch for ch in str(x or '').lower() if ch.isalnum() or ch.isspace())
    x = ' '.join(x.split())
    return x[:-6] if x.endswith(' slain') else x


# --------------------------------------------------------------------------------------------------- the Lua host
class Host:
    """ForeverSquire's data plugs, run in Lua 5.1 as the game runs them: the Quest data plug over Data/QuestieData.lua,
    the Route data plug over Data/TaxiData.lua and the Dungeon data plug over Data/DungeonData.lua (when it is there)."""

    def __init__(self, addon_dir, fixes=True):
        from lupa.lua51 import LuaRuntime
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute('''
            FS = {modules = {}, dataStamps = {}}
            function FS.module(name, def)
                local m = {name = name, def = def or {}, answers = {}}
                function m:answer(ask, fn) self.answers[ask] = fn end
                function m:listen() end
                function m:announce() end
                FS.modules[name] = m
                return m
            end
            function FS.ask(name, ask, ...)
                local m = FS.modules[name]
                local f = m and m.answers[ask]
                if f then return f(...) end
            end
            function load_file(src, name)
                local f = assert(loadstring(src, name))
                setfenv(f, setmetatable({}, {__index = _G}))
                return f('ForeverSquire', FS)
            end
        ''')
        g = self.lua.globals()
        addon_dir = Path(addon_dir)
        # DATA-22: the quest fixes fill what QuestieDB lacks (squire/quest_fixes.py reads QuestieDB alone)
        for rel in ('Data/QuestieData.lua', 'Data/TaxiData.lua', 'Data/QuestFixes.lua', 'Plugs/QuestieData.lua',
                    'Plugs/TaxiData.lua'):
            if rel == 'Data/QuestFixes.lua' and not (fixes and (addon_dir / rel).is_file()):
                continue
            g.load_file((addon_dir / rel).read_text(encoding='utf-8'), rel)
        for rel in ('Data/DungeonData.lua', 'Plugs/DungeonData.lua'):            # JOURNEY-01's dungeon, when present
            if (addon_dir / rel).is_file():
                g.load_file((addon_dir / rel).read_text(encoding='utf-8'), rel)
        if (addon_dir / 'Data/ClassRewards.lua').is_file():                      # QUEST-29g, DATA-25
            g.load_file((addon_dir / 'Data/ClassRewards.lua').read_text(encoding='utf-8'), 'Data/ClassRewards.lua')
        self.FS = g.FS
        self.class_rewards = None

    def class_skip(self, qid, known=()):
        """QUEST-29g (12-04, his rules: "we can skip the class quests entirely if they only offer like a green uncommon
        item. if its for like a class ability then yes stop everything ... if its a rare item and its fits the spec we are
        in then sure"): a class quest whose chain teaches no spell and gives no rare piece (green pieces only, or nothing)
        is skipped. A rare piece keeps it: the game weighs it against his spec (Class kit). Not in the data: kept."""
        if self.class_rewards is None:
            R = self.FS.ClassRewards
            self.class_rewards = self.py(R.quests) if R is not None and R.quests is not None else {}
            if isinstance(self.class_rewards, list):
                self.class_rewards = {i + 1: v for i, v in enumerate(self.class_rewards)}
        R = self.class_rewards

        def worth(i, seen):
            # its own and all its chain leads to (Curing the Sick's green bag, then Power over Poison's Cure Poison)
            r = R.get(i)
            if not isinstance(r, dict):
                return None
            spells = any(s not in known for s in (r.get('s') or []))      # QUEST-29h: one he knows is no reason
            got = [it for it in (r.get('i') or []) if isinstance(it, list) and len(it) > 1 and (it[1] or 0) >= 2]
            for n in r.get('nx') or []:
                if n not in seen:
                    seen.add(n)
                    w = worth(n, seen)
                    if w is None:
                        if not spells:
                            return None                   # it leads where the data does not reach: not known
                    else:
                        spells, got = spells or w[0], got + w[1]
            return spells, got
        w = worth(int(qid), {int(qid)})
        if w is None:
            return False
        return not w[0] and not any((it[1] or 0) >= 3 for it in w[1])

    def py(self, o):
        if type(o).__name__ == '_LuaTable':
            keys = list(o.keys())
            if keys and all(isinstance(k, int) for k in keys) and sorted(keys) == list(range(1, len(keys) + 1)):
                return [self.py(o[k]) for k in sorted(keys)]
            if not keys:
                return []
            return {k: self.py(v) for k, v in o.items()}
        return o

    def ask(self, module, ask, *args):
        return self.py(self.FS.ask(module, ask, *args))

    def field(self, module, name):
        """A plain field of a plug (Quest data's SKILL_NAMES)."""
        m = self.FS.modules[module]
        return self.py(m[name]) if m is not None else None


# ---------------------------------------------------------------------------------------------------- the world
class World:
    """Map bounds in world yards (Shortest Path's Zones.lua) and his flight network (Route data), with the flight
    prices and his teleports (JOURNEY-13)."""

    def __init__(self, host, zones_file, side, extra=None):
        from lupa.lua51 import LuaRuntime
        lua = LuaRuntime(unpack_returned_tuples=True)
        ns = lua.eval('{}')
        lua.eval('function(src) return assert(loadstring(src, "zones")) end')(
            Path(zones_file).read_text(encoding='utf-8'))('SPF', ns)
        self.bounds = {}
        for m, z in ns['Zones'].items():
            if z['minX'] is not None:
                self.bounds[int(m)] = (int(z['map']), float(z['minX']), float(z['minY']), float(z['maxX']), float(z['maxY']))
        # DATA-21 (11-30): the maps Shortest Path has no box for, as the game gave them (Travel's bounds)
        for m, b in _items(extra):
            try:
                c, minX, minY, maxX, maxY = (int(b[0]), float(b[1]), float(b[2]), float(b[3]), float(b[4]))
            except (TypeError, ValueError, IndexError, KeyError):
                continue
            if _int(m) is not None and int(m) not in self.bounds and maxX > minX and maxY > minY:
                self.bounds[int(m)] = (c, minX, minY, maxX, maxY)
        self.nodes = {}
        nodes = host.ask('Route data', 'nodes') or {}
        if isinstance(nodes, list):
            nodes = {i + 1: n for i, n in enumerate(nodes)}
        for nid, n in nodes.items():
            nside = n[4] if len(n) > 4 else None
            if nside in (None, side):
                self.nodes[int(nid)] = {'c': int(n[0]), 'wx': float(n[1]), 'wy': float(n[2]), 'name': str(n[3])}
        self.by_name = {n['name']: i for i, n in self.nodes.items()}
        self.hops = [(int(h[0]), int(h[1]), int(h[2])) for h in (host.ask('Route data', 'paths') or [])]
        self._ft = {}
        self.known = frozenset()
        self.ids, self.ft = [], {}
        self.memo = {}
        self.costs = {}               # JOURNEY-13: {'From>To': copper}, the flight master's prices
        self.cps = None               # copper a second of his farming (none measured: the gold counts nothing)
        self.teleports = []           # his class teleports: {spell, name, w, price, cast}
        self.per_sec = None

    def world(self, m, x, y):
        """A map point (percent) as (continent, world x, world y), as the game's C_Map.GetWorldPosFromMapPos gives it."""
        b = self.bounds.get(int(m))
        if not b:
            return None
        c, minX, minY, maxX, maxY = b
        x, y = x / 100.0, y / 100.0
        return (c, maxX - y * (maxX - minX), maxY - x * (maxY - minY))

    def onmap(self, m, w):
        """A world point as percent x, y on map m."""
        c, minX, minY, maxX, maxY = self.bounds[m]
        return (round((maxY - w[2]) / (maxY - minY) * 100, 2), round((maxX - w[1]) / (maxX - minX) * 100, 2))

    def map_of(self, w):
        """The map a world point falls on, smallest box first (a capital before its zone)."""
        best = None
        for m, (c, minX, minY, maxX, maxY) in self.bounds.items():
            if c == w[0] and minX <= w[1] <= maxX and minY <= w[2] <= maxY:
                area = (maxX - minX) * (maxY - minY)
                if best is None or area < best[0]:
                    best = (area, m)
        return best[1] if best else None

    def set_known(self, names):
        key = frozenset(names)
        if key not in self._ft:
            ids = [i for i, n in self.nodes.items() if n['name'] in key]
            F = {a: {a: 0} for a in ids}
            for a, b, s in self.hops:
                if a in F and b in F and (b not in F[a] or s < F[a][b]):
                    F[a][b] = s
            for k in ids:
                for i in ids:
                    if k in F[i]:
                        for j, kj in F[k].items():
                            if j in F and (j not in F[i] or F[i][k] + kj < F[i][j]):
                                F[i][j] = F[i][k] + kj
            # JOURNEY-13: a flight not priced yet at the copper a second of those priced (his points' flight times)
            cs = ss = 0.0
            for k2, c in self.costs.items():
                a, _, b = str(k2).partition('>')
                ia, ib = self.by_name.get(a), self.by_name.get(b)
                s = F.get(ia, {}).get(ib) if ia in F else None
                if s and s > 0 and isinstance(c, (int, float)) and c > 0:
                    cs, ss = cs + c, ss + s
            self._ft[key] = (ids, F, cs / ss if ss > 0 else None)
        self.ids, self.ft, self.per_sec = self._ft[key]
        self.known = key

    @staticmethod
    def dist(a, b):
        return math.hypot(a[1] - b[1], a[2] - b[2])

    def gold_secs(self, copper):
        """JOURNEY-13: the seconds a price stands for at his farming gold an hour (none measured: nothing)."""
        if not copper or not self.cps:
            return 0.0
        return copper / self.cps

    def price(self, ia, ib):
        """A flight's price (copper): the flight master's, else the copper a second of those priced, else none."""
        c = self.costs.get(self.nodes[ia]['name'] + '>' + self.nodes[ib]['name'])
        if isinstance(c, (int, float)):
            return c
        if self.per_sec:
            return self.ft[ia][ib] * self.per_sec
        return 0

    def _plain(self, a, b):
        """The walk, a flight between his known points (its gold counted), a boat across the sea: (seconds, how)."""
        if a[0] != b[0]:
            if {a[0], b[0]} != {0, 1}:                     # DATA-21: to or from a continent of Forever's own
                return CROSSING, ('crossing',)
            dock_a = self.world(*MENETHIL) if a[0] == 0 else self.world(*AUBERDINE)
            dock_b = self.world(*AUBERDINE) if a[0] == 0 else self.world(*MENETHIL)
            return self.leg(a, dock_a) + BOAT + self.leg(dock_b, b), ('boat',)
        best, how = self.dist(a, b) * PATH / RUN, ('walk',)
        near_a = sorted((self.dist(a, (n['c'], n['wx'], n['wy'])), i) for i in self.ids
                        for n in [self.nodes[i]] if n['c'] == a[0])[:3]
        near_b = sorted((self.dist(b, (n['c'], n['wx'], n['wy'])), i) for i in self.ids
                        for n in [self.nodes[i]] if n['c'] == b[0])[:3]
        for da, ia in near_a:
            for db_, ib in near_b:
                if ia != ib and ib in self.ft[ia]:
                    s = da * PATH / RUN + FLIGHT_STOP + self.ft[ia][ib] + FLIGHT_STOP + db_ * PATH / RUN \
                        + self.gold_secs(self.price(ia, ib))
                    if s < best:
                        best, how = s, ('flight', self.nodes[ia]['name'], self.nodes[ib]['name'], self.ft[ia][ib])
        return best, how

    def land_in(self, a, b, names):
        """JOURNEY-13f: the quickest flight from a to b that lands at one of the named flight points he knows:
        (seconds, how), or None when he knows none of them or none is flown to from near a."""
        if a is None or b is None or a[0] != b[0]:
            return None
        ids = [self.by_name[n] for n in names if n in self.known and self.by_name.get(n) in self.ft]
        if not ids:
            return None
        near_a = sorted((self.dist(a, (n['c'], n['wx'], n['wy'])), i) for i in self.ids
                        for n in [self.nodes[i]] if n['c'] == a[0])[:3]
        best = None
        for da, ia in near_a:
            for ib in ids:
                if ia != ib and ib in self.ft[ia]:
                    n = self.nodes[ib]
                    s = da * PATH / RUN + FLIGHT_STOP + self.ft[ia][ib] + FLIGHT_STOP \
                        + self.dist(b, (n['c'], n['wx'], n['wy'])) * PATH / RUN + self.gold_secs(self.price(ia, ib))
                    if best is None or s < best[0]:
                        best = (s, ('flight', self.nodes[ia]['name'], n['name'], self.ft[ia][ib]))
        return best

    def leg(self, a, b, detail=False):
        """Seconds from a to b (world points): the quickest of the walk, a flight, a boat, and a teleport of his when it
        saves TELEPORT_MIN (its cast, its rune's gold, the way on from where it lands)."""
        if a is None or b is None:
            return (180, ('unknown',)) if detail else 180
        k = (self.known, a, b)
        v = self.memo.get(k)
        if v is None:
            best, how = self._plain(a, b)
            for t in self.teleports:
                if t['w'][0] == b[0]:                     # it lands on b's continent: the way on is never a boat
                    on, _ = self._plain(t['w'], b)
                    s = t['cast'] + self.gold_secs(t['price']) + on
                    if s <= best - TELEPORT_MIN:
                        best, how = s, ('teleport', t['spell'], t['name'])
            v = (best, how)
            self.memo[k] = v
        return v if detail else v[0]


# ----------------------------------------------------------------------------------------------- the house
_HOUSE_MEMO = {}


def house_sales(addon_dir, key, side):
    """JOURNEY-38a: what the house of this character's realm and side sold, from the addon's Data/PriceData.lua (the
    app's own feed of our scans): {item id: (auctions seen sold in 7 days, its usual price in copper)}; empty when the
    feed is not written. The realm is the key's ("First Last-Realm"), Forever's filed under its house (DATA-27)."""
    import re
    from forever.store import HOUSE_REALM
    path = Path(addon_dir or '.') / 'Data' / 'PriceData.lua'
    try:
        stamp = path.stat().st_mtime
    except OSError:
        return {}
    realm = str(key).rpartition('-')[2]
    realm = HOUSE_REALM.get(realm, realm)
    faction = 'Horde' if side == 'H' else 'Alliance'
    memo = _HOUSE_MEMO.get((str(path), realm, faction))
    if memo and memo[0] == stamp:
        return memo[1]
    text = path.read_text(encoding='utf-8', errors='replace')
    out = {}
    fm = re.search(r'\["fields"\]=\{([^}]*)\}', text)
    fields = re.findall(r'"([^"]*)"', fm.group(1)) if fm else []
    start = text.find('["markets"]=')
    end = text.find('},["candidates"]=', start)
    body = text[start:end if end > 0 else len(text)] if start >= 0 else ''
    heads = list(re.finditer(r'\["([A-Z]+:[^"]*:(?:Alliance|Horde))"\]=\{', body))
    if fields and 'sales7' in fields:
        i_sales, i_low, i_ref = fields.index('sales7'), fields.index('low7'), fields.index('ref')
        for n, h in enumerate(heads):
            parts = h.group(1).split(':')
            if parts[1] != realm or parts[2] != faction:
                continue
            seg = body[h.end():heads[n + 1].start() if n + 1 < len(heads) else len(body)]
            for m in re.finditer(r'\["(\d+)"\]=\{([^{}]*)\}', seg):
                row = m.group(2).split(',')
                if len(row) <= max(i_sales, i_low, i_ref):
                    continue
                sold = _int(row[i_sales], 0) or 0
                price = _int(row[i_low]) or _int(row[i_ref])
                if sold > 0 and price and price > 0:
                    out[int(m.group(1))] = (sold, price)
    _HOUSE_MEMO[(str(path), realm, faction)] = (stamp, out)
    return out


# ----------------------------------------------------------------------------------------------- his saved state
def char_state(db, key):
    """What the compiler needs of one character, from ForeverSquireDB as savedvars reads it."""
    mods = db.get('modules') or {}

    def chars(name):
        return (mods.get(name) or {}).get('chars') or {}

    def account(name):
        return (mods.get(name) or {}).get('account') or {}

    c = chars('Characters').get(key) or {}
    q = chars('Quests').get(key) or {}
    held = {}                                      # JOURNEY-38: what he holds, bags and bank, by item id
    for cont in (c.get('bags'), c.get('bank')):
        for _, bag in _items(cont):
            for _, e in _items(bag.get('items') if isinstance(bag, dict) else None):
                it = _int(e.get('item')) if isinstance(e, dict) else None
                if it is not None:
                    held[it] = held.get(it, 0) + (_int(e.get('count'), 1) or 1)
    dr = chars('Director').get(key) or {}
    dropped = {int(k) for k, _ in _items(dr.get('dropped')) if _int(k) is not None}      # JOURNEY-15: left out
    # QUEST-21f (12-13, Nek'rosh's Gambit back in a new plan right after his "Here, but no such quest" on it: "didn't i
    # just tell you that the Kek'rosh's Gambit was NOT THERE? why is it showing up again after a new route calculation?"):
    # a quest found not offered (his right-click, or its giver's window, QUEST-21) is left out of the plan as the game
    # leaves it out for him: until his next level
    lvl_now = _int(c.get('level'))
    for k, e in _items(q.get('notOffered')):
        ml = _int(e.get('lvl')) if isinstance(e, dict) else None
        if _int(k) is not None and (lvl_now is None or ml is None or lvl_now <= ml):
            dropped.add(int(k))
    too_hard = {int(k): int(v) for k, v in _items(dr.get('tooHard'))                    # JOURNEY-30: until a level
                if _int(k) is not None and _int(v) is not None}
    p = chars('Pace').get(key) or {}
    t = chars('Travel').get(key) or {}
    bars = {}
    for d in chars('Pace').values():
        for lv, m in _items((d or {}).get('xpMax')):
            try:
                if int(m) > 0:
                    bars[int(lv)] = int(m)
            except (TypeError, ValueError):
                pass
    turnins, gold_q, gold_lv = [], {}, []
    for d in chars('Pace').values():
        for qid, r in _items((d or {}).get('quests')):
            if not isinstance(r, dict):
                continue
            if r.get('xp') and r.get('my') and r.get('ql'):
                turnins.append((int(qid), int(r['my']) - int(r['ql']), float(r['xp'])))
            if r.get('ma') is not None and _int(qid) is not None:          # QUEST-03: what a turn-in paid in gold
                gold_q[int(qid)] = int(r['ma'])
                if r.get('ql'):
                    gold_lv.append((int(r['ql']), int(r['ma'])))
    log = {}
    for e in _values(q.get('log')):
        objs = _values(e.get('objs'))
        need = sum(int(o.get('need') or 1) for o in objs)
        have = sum(min(int(o.get('need') or 1), int(o.get('need') or 1) if o.get('done') else int(o.get('have') or 0))
                   for o in objs)
        left = max(0.0, (need - have) / need) if need else 1.0
        log[int(e['id'])] = {'complete': bool(e.get('complete')), 'left': 0.0 if e.get('complete') else left,
                             'title': str(e.get('title')), 'failed': bool(e.get('failed')),
                             'objs': [{'name': _norm(o.get('name')),                  # QUEST-31: "(Optional)" is done
                                       'done': bool(o.get('done')) or '(optional)' in str(o.get('name') or '').lower(),
                                       'kind': str(o.get('kind') or ''), 'need': _int(o.get('need'), 1) or 1,   # QUEST-30d
                                       'have': _int(o.get('have'), 0) or 0, 'label': str(o.get('name') or '')}
                                      for o in objs]}
    known = {k for k, v in _items(t.get('known')) if v}
    learned = {}                                   # QUEST-30d: objectives the quest data lacks, as a log showed them
    for k, e in _items(account('Quests').get('learned')):
        if _int(k) is None or not isinstance(e, dict):
            continue
        objs = [{'name': _norm(o.get('n')), 'label': str(o.get('n') or ''), 'kind': str(o.get('k') or ''),
                 'need': _int(o.get('need'), 1) or 1}
                for o in _values(e.get('objs')) if isinstance(o, dict)]
        spot = None
        if _int(e.get('map')) and e.get('x') is not None and e.get('y') is not None:
            spot = (int(e['map']), float(e['x']), float(e['y']))
        learned[int(k)] = {'objs': objs, 'spot': spot}
    done_any = set()                               # QUEST-17c: the account's story ledger, every character's finished
    for d in chars('Quests').values():
        done_any |= {int(i) for i in _values(((d or {}).get('done') or {}).get('ids')) if _int(i) is not None}
    skills = {}
    for name, v in _items(c.get('skills')):
        if isinstance(v, dict):
            skills[str(name)] = _int(v.get('rank'), 0)
    spell_ids = {}
    for name, sid in _items((c.get('spells') or {}).get('ids') if isinstance(c.get('spells'), dict) else None):
        if _int(sid) is not None:
            spell_ids[int(sid)] = str(name)
    cps = None                                     # QUEST-11b: his best measured Make Money spot, copper a second
    for e in _values(account('Farming').get('rates')):
        if isinstance(e, dict) and (e.get('minutes') or 0) >= FARM_MINUTES and e.get('copper') is not None:
            v = float(e['copper']) / float(e['minutes']) / 60.0
            if v > 0 and (cps is None or v > cps):
                cps = v
    costs = {}                                     # JOURNEY-13: ArthasForever2's record, then Leveling's own
    carried = (account('Travel').get('carried') or {}).get('flightCosts') or {}
    for rec in _values(carried):
        for k, v in (_items(rec.get('v')) if isinstance(rec, dict) else []):
            if isinstance(v, (int, float)):
                costs[str(k)] = v
    for k, v in _items(account('Leveling').get('flightCosts')):
        if isinstance(v, (int, float)):
            costs[str(k)] = v
    runes = {}
    for k, v in _items(account('Leveling').get('runes')):
        if _int(k) is not None and isinstance(v, (int, float)):
            runes[int(k)] = v
    log_max = _int(q.get('logMax'))                # QUEST-04e: the log's limit as the client gave it (Forever: 40)
    return {'key': key, 'level': c.get('level'), 'xp': c.get('xp') or 0, 'xpMax': c.get('xpMax'), 'logMax': log_max,
            'raceId': c.get('raceId'), 'classId': c.get('classId'), 'class': c.get('class'), 'side': c.get('side') or 'A',
            'map': c.get('map'), 'x': c.get('x'), 'y': c.get('y'),
            'zmap': c.get('zmap'), 'zx': c.get('zx'), 'zy': c.get('zy'), 'zone': c.get('zone'), 'at': c.get('at'),
            'done': set(int(i) for i in _values((q.get('done') or {}).get('ids'))), 'log': log, 'known': known,
            'fights': _values(p.get('fights')), 'bars': bars, 'turnins': turnins,
            'rested': float(c.get('rested') or 0), 'skills': skills, 'spell_ids': spell_ids,
            'reps': {int(k): int(v) for k, v in _items(c.get('reps'))                    # QUEST-07e2: his standings
                     if _int(k) is not None and _int(v) is not None},
            'gold_q': gold_q, 'gold_lv': gold_lv, 'cps': cps, 'flightCosts': costs, 'runes': runes,
            'goldHour': _int(((q.get('pantry') or {}) if isinstance(q.get('pantry'), dict) else {}).get('goldHour')),
            'done_any': done_any, 'dropped': dropped, 'tooHard': too_hard, 'held': held, 'learned': learned,
            'focus': _int(((chars('Leveling').get(key) or {}).get('focus') or {}).get('map')),   # JOURNEY-33
            'skipZones': {int(k) for k, v in _items((chars('Leveling').get(key) or {}).get('skipZones'))   # JOURNEY-33a
                          if _int(k) is not None and v and not zone_back(v, c.get('level'))},
            'cap': _int(((p.get('cap') or {}) if isinstance(p.get('cap'), dict) else {}).get('gap'), CAP_START)}


# ------------------------------------------------------------------------------------------------------ the plan
class Compiler:
    ELITES = True             # QUEST-02 (11-29, "yes"): elite and group quests planned by his measured pace
    DUNGEONS = True           # JOURNEY-01: a dungeon that fits, its prerequisites and pickups on the way (no run, 11-29)

    def __init__(self, host, world, st):
        self.host, self.W, self.st = host, world, st
        self.level = int(st['level'])
        self.bars = dict(st['bars'])
        self.bars.setdefault(self.level, int(st['xpMax'] or 0) or 1)
        for lv in range(self.level, self.level + SPAN + 1):            # JOURNEY-10, 10a: else his bar now
            self.bars.setdefault(lv, self.bars[self.level])
        self.target = self.span_target()
        self.cap = int(st.get('cap') or CAP_START)                      # JOURNEY-11: his own learned fight cap
        self.dropped = set(st.get('dropped') or ())                     # JOURNEY-15: his Drop
        self.known_spells = set((st.get('spell_ids') or {}).values())    # QUEST-29h: the spells he knows
        self.too_hard = dict(st.get('tooHard') or {})                   # JOURNEY-30: his Too hard for now, by level
        self.focus = _int(st.get('focus'))                              # JOURNEY-33: the zone he picked to finish
        self.skip_zones = set(st.get('skipZones') or ())                # JOURNEY-33a: the zones he picked to skip
        self.learned = dict(st.get('learned') or {})                    # QUEST-30d: objectives a log showed
        self.house = dict(st.get('house') or {})                         # JOURNEY-38a: {item: (sales in 7 days, price)}
        self.memo_buy = {}
        # JOURNEY-24a (12-01, his Lakeshire cluster held back: the plan stopped at 18 quests held for a log of 20; his game
        # says 40, C_QuestLog.GetMaxNumQuestsCanAccept): pickups for later stop two short of his own log's limit
        lm = st.get('logMax')
        self.log_room = (int(lm) - LOG_SPARE) if lm and int(lm) > LOG_ROOM + LOG_SPARE else LOG_ROOM
        self.skipped = {}
        self.memo_window, self.memo_grey, self.memo_trip, self.memo_level, self.memo_fight = {}, {}, {}, {}, {}
        self.done_any = set(st.get('done_any') or ()) | set(st['done'])
        names = host.field('Quest data', 'SKILL_NAMES') or {}
        self.skill_names = {int(k): v for k, v in (names.items() if isinstance(names, dict) else [])}
        teach = host.field('Quest data', 'TEACHES_SECONDARY') or {}                   # QUEST-41a
        self.teaches = {str(k): int(v) for k, v in (teach.items() if isinstance(teach, dict) else [])}
        self._pace()
        self._gold()
        self._travel()
        self._quests()
        self._start_zones()
        self._chains()
        self._flight_masters()
        self.mapname = {int(k): v for k, v in (host.ask('Quest data', 'mapNames') or {}).items()}

    # his own pace: kill-to-kill seconds by level gap, kill experience by level gap, quest experience by level gap
    def _pace(self):
        self._pace_from(grouped=False)

    @staticmethod
    def _gap_of(f):
        """The level gap (the mob's level less his) and whether it was an elite, from the target he started on."""
        tg = str(f.get('tg') or '')
        if ':' not in tg or not f.get('lv'):
            return None, False
        part = tg.rsplit(':', 1)[1]
        ml = _int(part.rstrip('e'))
        if ml is None:
            return None, False
        return ml - int(f['lv']), part.endswith('e')

    def _pace_from(self, grouped):
        """QUEST-13g: from his fights alone, or from those fought in a group. QUEST-07h: the rested bonus taken out
        (the kill line's, else the pool it spent, Pace's rb/rp); QUEST-12c: the rested share his rested kills paid."""
        cycles, by_gap, ratio, ratio_e, paid, prev = [], {}, {}, {}, {}, None
        rx = rp = rk = 0.0
        for f in sorted(self.st['fights'], key=lambda f: f.get('t') or 0):
            k = f.get('k') or 0
            if k < 1 or bool(f.get('g')) != grouped:
                continue
            gap, elite = self._gap_of(f)
            if prev is not None and 0 < f['t'] - prev <= 120:
                cycles.append(f['t'] - prev)
                if gap is not None:
                    by_gap.setdefault((gap, elite), []).append(f['t'] - prev)
            prev = f['t']
            x = float(f.get('x') or 0)
            spent = float(f.get('rb') or f.get('rp') or 0)
            plain = x - spent
            if spent > 0 and plain > 0:
                rx, rp, rk = rx + x, rp + plain, rk + k
            if gap is not None and plain > 0:
                lv = int(f['lv'])
                (ratio_e if elite else ratio).setdefault(gap, []).append(plain / (5 * lv + 45) / k)
                paid[(lv, gap, elite)] = paid.get((lv, gap, elite), 0) + k
        self.cycles_measured = len(cycles)
        self.cycle = statistics.median(cycles[-300:]) if cycles else CYCLE_DEFAULT
        self.cycle_by = {g: statistics.median(v[-300:]) for g, v in by_gap.items() if len(v) >= PACE_MIN}
        self.ratio = {g: statistics.median(v) for g, v in ratio.items() if len(v) >= PACE_MIN}
        self.ratio_e = {g: statistics.median(v) for g, v in ratio_e.items() if len(v) >= PACE_MIN}
        self.paid = paid
        self.rf = rx / rp if rk >= PACE_MIN and rp > 0 else None          # QUEST-12c: none measured, none counted
        self.qfactor = {}
        paid_q = {}
        for qid, gap, xp in self.st['turnins']:
            q = self.host.ask('Quest data', 'quest', qid)
            if q and (q.get('x') or 0) > 0:
                s = paid_q.setdefault(gap, [0.0, 0.0, 0])
                s[0] += xp
                s[1] += q['x']
                s[2] += 1
        for gap, (p, b, n) in paid_q.items():
            if n >= 2 and b > 0:
                self.qfactor[gap] = p / b
        self.full_window = 0             # QUEST-17e: the widest gap paying full, below the first that paid less
        for g in range(0, 21):
            if g in self.qfactor:
                if self.qfactor[g] >= FULL:
                    self.full_window = g
                else:
                    break

    def pays(self, lvl, mob, elite=False):
        """QUEST-28: a kill pays him when the mob is at most GREY_UNDER under him, unless his own kills measured at that
        level and gap paid (the pace log, that gap only)."""
        if mob is None:
            return True
        if self.paid.get((int(lvl), int(round(mob - lvl)), bool(elite)), 0) >= PACE_MIN:
            return True
        return lvl - mob <= GREY_UNDER

    def measured_ratio(self, g, elite=False):
        if elite and g in self.ratio_e:
            return self.ratio_e[g]
        return self.ratio.get(g)

    def kill_xp(self, lvl, mob, elite=False):
        """QUEST-07h: what a kill pays him, his own kills at that gap (an elite never measured as a normal kill), the
        nearest gap measured when that one is not; nothing for a kill that pays nothing (QUEST-28)."""
        if mob is None:
            mob = lvl
        if not self.pays(lvl, mob, elite):
            return 0.0
        g = int(round(mob - lvl))
        r = self.measured_ratio(g, elite)
        if r is None:
            r = self.ratio[min(self.ratio, key=lambda k: abs(k - g))] if self.ratio else 1.0
        return max(0.0, r) * (5 * lvl + 45)

    def near_cycle(self, g, elite):
        """His seconds a kill at the nearest gap measured (the harder of two as near), else None."""
        keys = [k for k in self.cycle_by if k[1] == elite]
        if not keys:
            return None
        return self.cycle_by[min(keys, key=lambda k: (abs(k[0] - g), -k[0]))]

    def kill_secs(self, lvl, mob, elite=False):
        """QUEST-07b, JOURNEY-11 (11-29: "cost by his measured kill time at each gap"): his seconds a kill at that gap,
        else at the nearest gap measured, else his cycle; QUEST-02: an elite's own measure, else three of his kills'."""
        g = int(round((mob if mob is not None else lvl) - lvl))
        if elite:
            c = self.cycle_by.get((g, True))
            if c is not None:
                return c
        c = self.cycle_by.get((g, False))
        if c is None:
            c = self.near_cycle(g, False)
        if c is None:
            c = self.cycle
        return c * ELITE if elite else c

    def rested_share(self, kill_xp, pool):
        """QUEST-12c: while rested, the kills' rested share (his measured share), never past his pool."""
        if not (self.rf and pool > 0 and kill_xp > 0):
            return 0.0
        return min(pool, kill_xp * (self.rf - 1))

    def quest_xp(self, q, lvl):
        d = lvl - q['l']
        if d in self.qfactor:
            f = self.qfactor[d]
        else:
            f = 1.0 if d <= 5 else QUEST_FACTOR.get(d, 0.1)
        return q['x'] * f

    # QUEST-03: gold counts as minutes at the gold an hour his best measured Make Money spot pays
    def _gold(self):
        self.gold_q = dict(self.st.get('gold_q') or {})
        by = {}
        for ql, ma in self.st.get('gold_lv') or []:
            by.setdefault(ql, []).append(ma)
        self.gold_lv = {k: statistics.median(v) for k, v in by.items() if len(v) >= GOLD_LEVEL_MIN}
        self.cps = self.st.get('cps')

    def gold_of(self, q):
        """A quest's gold: what a turn-in of it paid on any of his characters, else the middle of what his turn-ins at
        its level paid (GOLD_LEVEL_MIN of them), else none known."""
        g = self.gold_q.get(q['id'])
        if g is None:
            g = self.gold_lv.get(q['l'], 0)
        return g or 0

    def gold_xp(self, copper, lvl):
        """Gold as experience: the minutes of farming it saves him (QUEST-03), at the experience a minute his own kills at
        his level pay (ours: the exchange between his two measures)."""
        if not (copper and self.cps):
            return 0.0
        return copper / self.cps * self.kill_xp(lvl, lvl) / max(1.0, self.kill_secs(lvl, lvl))

    # JOURNEY-13: prices, his farming rate and his teleports in the world's legs
    def _travel(self):
        W, st = self.W, self.st
        W.costs = dict(st.get('flightCosts') or {})
        W.cps = st.get('cps')
        W.teleports = []
        tps = self.host.FS.TaxiData and self.host.FS.TaxiData.teleports
        for spell, t in (self.host.py(tps).items() if tps is not None else []):
            name = (st.get('spell_ids') or {}).get(int(spell))
            if not name:
                continue
            rune = t[3] if len(t) > 3 and t[3] else None
            W.teleports.append({'spell': int(spell), 'name': name, 'w': (int(t[0]), float(t[1]), float(t[2])),
                                'price': (st.get('runes') or {}).get(int(rune), 0) if rune else 0,
                                'cast': float(t[4]) if len(t) > 4 and t[4] else 10.0})
        W.memo, W._ft = {}, {}

    # the quests
    def profession_of(self, q):
        """QUEST-14a: (his profession's name, None) for a quest needing a profession he has at its rank; (None, the
        profession) for a specialization (exclusive to a quest of the same profession by another name that is open to his
        race and class: his choice); (None, None) otherwise. Forever's race variants of one quest are no choice."""
        sk = _values(q.get('sk')) if isinstance(q.get('sk'), (list, dict)) else []
        if not sk:
            return None, None
        name = self.skill_names.get(_int(sk[0], -1))
        rank = (self.st.get('skills') or {}).get(name, 0) if name else 0
        if not name or rank <= 0 or rank < (_int(sk[1], 0) if len(sk) > 1 else 0):
            return None, None
        ask = self.host.ask
        for other in q.get('ex') or []:
            o = ask('Quest data', 'quest', other)
            osk = _values(o.get('sk')) if o and isinstance(o.get('sk'), (list, dict)) else []
            if osk and _int(osk[0]) == _int(sk[0]) and o.get('n') != q.get('n') \
                    and ask('Quest data', 'fits', other, self.st['raceId'], self.st['classId']):
                return None, name
        return name, None

    def _entry(self, qid, q):
        ask = self.host.ask

        def place(npc_id):
            n = npc_id and ask('Quest data', 'npc', npc_id)
            if n and n.get('map') and n.get('x') is not None and n.get('x') >= 0:
                return (int(n['map']), float(n['x']), float(n['y']), n.get('name') or '', int(npc_id))
            return None
        def place_obj(oid):
            # JOURNEY-26 (11-30 later: 188 quests start at an object, a wanted poster or "A half-eaten body", and 150 end
            # at one; the plan only knew NPCs, so each was a dead end): an object's own spot stands for its giver
            o = oid and ask('Quest data', 'object', oid)
            spots = (o or {}).get('sp') or {}
            best = None
            for m, pts in spots.items():
                for pt in pts or []:
                    if best is None or (pt[2] if len(pt) > 2 else 1) > best[3]:
                        best = (int(m), float(pt[0]), float(pt[1]), pt[2] if len(pt) > 2 else 1)
            return (best[0], best[1], best[2], o.get('n') or '', None) if best else None
        sn = (q.get('sn') or [None])[0]
        fn = (q.get('fn') or [None])[0]
        # QUEST-27e (12-07, Thelsamar Blood Sausages in Loch Modan at 12: its Bear Meat and Spider Ichor spots on Loch
        # Modan came after the first 40 of the world's, so the plan put its work in Elwynn and Silverpine and left the
        # zone without it): every spot on the quest's own maps (where it is given and turned in, QUEST-27d), then the
        # first SPOTS_OTHER of the rest
        own_maps = {p[0] for p in (place(sn), place(fn)) if p}
        objs = []
        quick = True                                    # JOURNEY-20g: only things bought, a vendor on its own maps
        for i, o in enumerate(ask('Quest data', 'objectives', qid) or []):
            raw = [s for s in (o.get('spots') or []) if s.get('map')]
            raw = [s for s in raw if int(s['map']) in own_maps] + [s for s in raw if int(s['map']) not in own_maps][:SPOTS_OTHER]
            sp = [(int(s['map']), float(s['x']), float(s['y']), float(s.get('n') or 1), s.get('name') or '')
                  for s in raw]
            # JOURNEY-22 (11-30 later: Desperate Times' "recruit the Windshapers" and "recruit the High Order" are talks the
            # quest data files as kills of level-9999 elites, so the quest was held as too hard and the rest of Zephras
            # Isle's story looked shut): a "monster" that gives or ends quests is someone he talks to, no fight
            talk = o.get('kind') == 'monster' and bool(o.get('ids')) and all(self.quest_npc(m) for m in o['ids'])
            kind, bought = ('talk' if talk else o.get('kind')), False
            if kind == 'item':                                                  # JOURNEY-38a: bought, not farmed
                vend = self.bought_at(_int(o.get('item')), own_maps, sp)
                if vend:
                    kind, sp, bought = 'buy', vend, True
                    quick = quick and vend[0][0] in own_maps
                elif not sp and self.house_buy(_int(o.get('item')), o.get('count'), q):
                    bought = True
            quick = quick and bought
            plain = talk or bought
            objs.append({'kind': kind, 'name': o.get('name') or '', 'lvl': None if plain else o.get('lvl'),
                         'lvlMin': o.get('lvlMin'), 'elite': False if plain else bool(o.get('elite')),
                         'objects': bool(o.get('objects')), 'spots': sp, 'count': 1 if talk else o.get('count'),
                         'fight': None if plain else self.zone_fight(o, sp, own_maps), 'oi': i + 1, 'bought': bought,
                         'lv': {} if plain else self.mob_levels(o)})
        start = place(sn) or place_obj((q.get('so') or [None])[0])
        # QUEST-36 (12-02: "WE JUST KILled killed a lost soldier ghost at a location and it dropped a quest, why are you
        # not having me go to these locations to see if they are there?"): no NPC or object starts it, an item does: who
        # drops it and where they spawn, as an objective
        sitem = None
        if q.get('si') or q.get('src'):
            o = ask('Quest data', 'startItem', qid)
            if o and o.get('spots'):
                sp = [(int(x['map']), float(x['x']), float(x['y']), float(x.get('n') or 1), x.get('name') or '')
                      for x in (o.get('spots') or [])[:40] if x.get('map')]
                # Forever's own quests may name a starter of another zone besides the item (Ira's Dagger: Bath'rah the
                # Windwatcher of Alterac, the Lost Stalker's dagger in Duskwood): where the item drops wins then
                if sp and start and start[0] not in {x[0] for x in sp}:
                    start = None
                if sp and not start:
                    sitem = {'kind': 'item', 'name': o.get('name') or '', 'lvl': o.get('lvl'), 'lvlMin': o.get('lvlMin'),
                             'elite': False, 'objects': bool(o.get('objects')), 'spots': sp, 'count': 1,
                             'fight': o.get('lvlMax') or o.get('lvl'), 'oi': 0, 'item': _int(o.get('item'))}
        return {'id': int(qid), 'n': q.get('n') or '?', 'l': q.get('l') or 0, 'r': q.get('r') or 0, 'x': q.get('x') or 0,
                'start': start, 'sitem': sitem,
                'finish': place(fn) or place_obj((q.get('fo') or [None])[0]), 'objs': objs, 'p1': q.get('p1') or [], 'pg': q.get('pg') or [],
                'ex': q.get('ex') or [], 'bf': q.get('bf'), 'dungeon': bool(ask('Quest data', 'dungeonOf', qid)),
                'bought': bool(objs) and quick,
                'elite': bool(ask('Quest data', 'elite', qid)), 'cls': bool(q.get('c')), 'prof': None,
                'new': int(qid) >= NEW_FROM,
                'stories': [{'finale': int(x['finale']), 'zone': x.get('zone')}
                            for x in ask('Quest data', 'storiesOf', qid) or [] if _int(x.get('finale')) is not None]}

    def bought_at(self, item_id, own_maps, spots):
        """JOURNEY-38a: the spots of the vendors of his side that sell a quest's item (map, x, y, 1, the vendor's name), the
        quest's own maps first, when it is bought rather than farmed: a vendor of his side stands on the quest's own maps,
        or nothing drops it there (Look To The Stars' Bronze Tube: Herble Baubbletump in Darkshire beside its giver, not
        the parts boxes of Westfall and the Barrens); else None."""
        if item_id is None:
            return None
        out = self.memo_buy.get(item_id)
        if out is None:
            it = self.host.ask('Quest data', 'item', item_id) or {}
            out = []
            for n in it.get('v') or []:
                v = self.host.ask('Quest data', 'npc', n)
                if not v or self.st['side'] not in str(v.get('side') or '') or not v.get('map') \
                        or v.get('x') is None or v['x'] < 0:
                    continue
                out.append((int(v['map']), float(v['x']), float(v['y']), 1.0, v.get('name') or ''))
            self.memo_buy[item_id] = out
        if not out:
            return None
        if any(s[0] in own_maps for s in out) or not any(s[0] in own_maps for s in spots):
            return sorted(out, key=lambda s: s[0] not in own_maps)
        return None

    def house_buy(self, item_id, count, q):
        """JOURNEY-38a: whether a quest's item is bought at the house: it sold there HOUSE_SALES times in 7 days (our
        scans) and its price is less than the quest pays him (its experience against the gold at QUEST-03's exchange,
        gold_xp; his gold a minute as the game's pantry last kept it when the app has none); never with no Make Money
        spot measured (the game buys nothing then, QUEST-11b)."""
        h = self.house.get(item_id) if item_id is not None else None
        gh = self.st.get('goldHour')                   # the game's own QUEST-11b gold a minute, as its pantry kept it
        cps = self.cps or (gh / 3600.0 if gh else None)
        if not h or h[0] < HOUSE_SALES or not cps:
            return False
        lvl = self.level
        cost = h[1] * max(1, _int(count, 1) or 1) / cps * self.kill_xp(lvl, lvl) / max(1.0, self.kill_secs(lvl, lvl))
        return cost < (q.get('x') or 0)

    def quest_npc(self, npc_id):
        """JOURNEY-22: whether a creature gives or ends a quest (the quest data's NPC record)."""
        memo = self.__dict__.setdefault('memo_qnpc', {})
        if npc_id not in memo:
            n = self.host.ask('Quest data', 'npc', npc_id)
            memo[npc_id] = bool(n and (n.get('starts') or n.get('ends')))
        return memo[npc_id]

    def mob_levels(self, o):
        """QUEST-20c: the highest level of each mob that drops an objective's item or gives its kill, by name (the spots
        carry the name); empty for one mob, an object or an event."""
        ids = o.get('ids') or []
        if o.get('kind') not in ('monster', 'item') or len(ids) < 2:
            return {}
        out = {}
        for m in ids:
            mob = self.host.ask('Quest data', 'mob', m)
            hi = mob and (mob.get('l2') or mob.get('l1'))
            if hi and mob.get('n'):
                out[mob['n']] = max(out.get(mob['n'], 0), int(hi))
        return out

    # QUEST-20c (12-04, Thumpwell at 13 in Westfall, Murloc Gills led to the coast by the quarry where Murloc Hunters and
    # Warriors of 15 to 17 spawn, while Raiders and Coastrunners of 11 to 13 drop the gills on the north coast: "you have me
    # on the coast killing murlocs that are about 4-5 levels above me"): of the mobs that drop the item (or give the kill),
    # only the ones at most FIT_UP levels over him lead; when none is, the easiest of them (the fight the plan counts,
    # JOURNEY-11's fight_of).
    def fit_cap(self, o, lvl):
        """QUEST-20c: the highest mob level of an objective that may lead at his level, or None when every one may."""
        lv = o.get('lv') or {}
        if len(lv) < 2 or lvl is None:
            return None
        cap = max(int(lvl) + FIT_UP, min(lv.values()))
        return None if cap >= max(lv.values()) else cap

    def fit_spots(self, o, cap):
        """QUEST-20c: the objective's spots of the mobs at most `cap` (an object's spot is kept); all of them when no
        mob fits there."""
        if cap is None:
            return o['spots']
        lv = o.get('lv') or {}
        keep = [s for s in o['spots'] if lv.get(s[4] if len(s) > 4 else None, 0) <= cap]
        return keep or o['spots']

    # QUEST-20g (12-18, Brightwell at 33 in Stranglethorn for Singing Blue Shards: sent to four Stone Maw Basilisks, the
    # easiest that drop the shards, while the map's blue zones held camps of 7 to 21: "at first when i get the quest i
    # should be going to the biggest zone if there are multiple", then "quests go by biggest zone mob level")
    def zones(self, o, spots, homes=()):
        """QUEST-20g: an objective's spawn areas on one map (its quest's own where they spawn there, else where most
        spawn): spots within DENSE_YD of one another make one area (the game's Leveling.areasOf), weighed by its busiest
        spot (its spawns within DENSE_YD, QUEST-20e). [{'n', 'pts': [(w, s)], 'best': (w, s)}], the biggest first."""
        homes = tuple(sorted(h for h in homes if h))
        memo = o.setdefault('zones', {})
        key = (homes, tuple(spots))
        if key in memo:
            return memo[key]
        weight = {}
        for sp in spots:
            weight[sp[0]] = weight.get(sp[0], 0) + sp[3]
        out = []
        if weight:
            own = [m for m in homes if m in weight]
            main = max(own or weight, key=lambda m: weight[m])
            pts = []
            for sp in spots:
                if sp[0] == main:
                    w = self.W.world(sp[0], sp[1], sp[2])
                    if w:
                        pts.append((w, sp))
            root = list(range(len(pts)))

            def find(i):
                while root[i] != i:
                    root[i] = root[root[i]]
                    i = root[i]
                return i
            for i in range(len(pts)):
                for j in range(i + 1, len(pts)):
                    if pts[i][0][0] == pts[j][0][0] and World.dist(pts[i][0], pts[j][0]) <= DENSE_YD:
                        root[find(i)] = find(j)
            groups = {}
            for i in range(len(pts)):
                groups.setdefault(find(i), []).append(pts[i])
            for g in groups.values():
                top = None
                for a in g:
                    n = sum(b[1][3] for b in g if World.dist(a[0], b[0]) <= DENSE_YD)
                    if top is None or n > top[0]:
                        top = (n, a)
                out.append({'n': top[0], 'pts': g, 'best': top[1]})
            out.sort(key=lambda z: (-z['n'], z['best'][1][1], z['best'][1][2]))
        memo[key] = out
        return out

    def zone_fight(self, o, sp, homes=()):
        """QUEST-20g: an objective several kinds of mob give (an item they drop, a kill any of them counts for) is fought
        at the level of its biggest zone's mobs: the highest level of the one that spawns most there (was: the easiest
        that drops it, JOURNEY-11). One kind of mob, an object or an event: as fight_of."""
        lv = self.mob_levels(o)
        zs = self.zones(o, sp, homes) if len(lv) >= 2 and not o.get('objects') else []
        if not zs:
            return self.fight_of(o)
        count = {}
        for _, s in zs[0]['pts']:
            if len(s) > 4 and s[4] in lv:
                count[s[4]] = count.get(s[4], 0) + s[3]
        if not count:
            return self.fight_of(o)
        main = max(count, key=lambda n: (count[n], lv[n]))
        return lv[main]

    def fight_of(self, o):
        """JOURNEY-11 (11-29): the hardest level an objective makes him fight: a mob to kill at its highest level; for an
        item, the easiest mob that drops it (the lowest of their highest levels); none for an object, an event, or an item
        an object gives."""
        if o.get('kind') == 'monster':
            return o.get('lvlMax') or o.get('lvl')
        if o.get('kind') == 'item' and not o.get('objects'):
            best = None
            for m in o.get('ids') or []:
                mob = self.host.ask('Quest data', 'mob', m)
                lv = mob and (mob.get('l2') or mob.get('l1'))
                if lv and (best is None or lv < best):
                    best = lv
            return best or o.get('lvlMax')
        return None

    def hardest(self, q):
        """The hardest fight of a quest (its objectives' fight levels). JOURNEY-11a (11-30: "if there are no levels of mobs
        on quests we have to go by the quest level itsself ... you had her pick up a quest that was SEVEN LEVELS ABOVE
        HER": My Little Friends, level 35, its specimens level-1 critters): a mob more than GREY_UNDER under the quest's
        own level is no fight of it (QUEST-28b); with no fight left, the quest's own level is its hardest; None only for a
        quest with no level."""
        v = self.memo_fight.get(q['id'], False)
        if v is False:
            ql = q.get('l') or 0
            fights = [o['fight'] for o in q['objs'] if o.get('fight') and not (ql > 0 and ql - o['fight'] > GREY_UNDER)]
            v = max(fights) if fights else (ql if ql > 0 else None)
            # JOURNEY-20g (12-13, Look To The Stars, level 25, offered at 20: "simply get a bronze tube and turn it in"): a
            # quest that asks only for things bought (JOURNEY-38a) has no fight at all: the level the game offers it at
            if q['objs'] and all(o.get('bought') for o in q['objs']) and (q.get('r') or 0) > 0:
                v = min(v or q['r'], q['r'])
            self.memo_fight[q['id']] = v
        return v

    def fight_limit(self, lvl):
        """JOURNEY-11: the hardest mob a quest may make him fight: his level and his learned cap."""
        return lvl + self.cap

    # JOURNEY-30 (11-30 later: "what if we just picked up ALL the quests we can pick up natually, in order, and then if i
    # get to a quest i can't do i can like right click it and say 'too hard for now'"; "Everything the game gives";
    # "Everyone, Lenna too"): no fight cap; every quest the game gives him is planned, and his Too hard for now puts one
    # off to the level he picks. JOURNEY-11, 11a's cap is kept here, off.
    FIGHT_CAP = False

    def fights_ok(self, q, lvl):
        """JOURNEY-11 (11-29): a quest whose hardest fight is at most his level + his cap; JOURNEY-11a: one with no fights
        by its own level. JOURNEY-30: off (every quest the game gives)."""
        if not self.FIGHT_CAP:
            return True
        h = self.hardest(q)
        return h is None or h <= self.fight_limit(lvl)

    def level_ok(self, level):
        """A quest level the plan may hold at all (the journey for two: never above the higher one's)."""
        return True

    # JOURNEY-33 (12-02, before his party with Lenna in Duskwood: "i'd like to finish all of duskwood which includes
    # killing Mor'Ladim"): the zone he picked to finish keeps him as his starting zone does (JOURNEY-17): every quest
    # starting there is taken whatever it pays and as soon as it opens, the plan's next stop is there while one is open to
    # him (it comes back when a level opens more), and for two the higher one's level gives way there.
    def in_focus(self, q):
        return bool(self.focus) and bool(q.get('start')) and q['start'][0] == self.focus

    def in_focus_raw(self, qid, q):
        if not self.focus:
            return False
        try:
            return self.in_focus(self._entry(qid, q))
        except Exception:
            return False

    # JOURNEY-33a (12-13, the Wetlands at 33 with Lenna: "we are stuck with you sending us to wetlands why do we not have
    # OPTIONS, there is nothing in wetlands"): a zone he picked to skip is no visit, and no quest with a step there is
    # planned, as a zone under his floor (JOURNEY-31)
    def shut_zone(self, m, floor):
        return lower_zone(m, floor) or (bool(self.skip_zones) and _int(m) in self.skip_zones)

    def span_target(self):
        """JOURNEY-10a: the level the plan reaches, up to SPAN levels ahead."""
        return min(60, self.level + SPAN)

    def pvp(self, qid):
        """QUEST-42 (12-08, Refuge Pointe: "and no PVP quests you just had us pick a couple up"): a battleground's quest
        (the quest data's own test: a battleground's zone or faction) is never planned, in a log or not."""
        memo = self.__dict__.setdefault('_pvp', {})
        if qid not in memo:
            memo[qid] = bool(self.host.ask('Quest data', 'isPvp', qid))
        return memo[qid]

    def rep_ok(self, qid, who, q=None):
        """QUEST-07e, 07e2 (12-08, Lenna sent to Samuel Hawke for a quest asking the League of Arathor's Friendly): the
        reputation a quest asks, at least (rep) or at most (xrep), held where the character's standing is known."""
        reps = (who or {}).get('reps') or {}
        if not reps:
            return True
        q = q if q is not None else self.host.ask('Quest data', 'quest', qid)
        if not q:
            return True
        memo = self.__dict__.setdefault('_standing', {})
        for key in ('rep', 'xrep'):
            r = [v for _, v in _items(q.get(key))]
            if len(r) < 2 or _int(r[0]) is None or _int(r[1]) is None:
                continue
            have = reps.get(int(r[0]))
            if have is None:
                continue
            v = int(r[1])
            if v not in memo:
                memo[v] = _int(self.host.ask('Quest data', 'repStanding', v), 4)
            if (key == 'rep' and have < memo[v]) or (key == 'xrep' and have > memo[v]):
                return False
        return True

    def _quests(self):
        ask = self.host.ask
        race, cls = self.st['raceId'], self.st['classId']
        self.Q, self.raw = {}, []
        self.low_starts = {}                       # JOURNEY-17d: quests of his that start at level 2 or under, by map
        # JOURNEY-17d: a race list the quest data says is not his, on a quest he finished or holds, is his after all
        # (Farstride, race 95 on Zephras Isle, finished The Supreme Magister the data gives other races only)
        his_ra = set()
        for qid in set(self.st['done']) | set(self.st['log']):
            q0 = ask('Quest data', 'quest', qid)
            if q0 and q0.get('ra') and race and cls and not ask('Quest data', 'fits', qid, race, cls):
                his_ra.add(int(q0['ra']))

        def class_ok(q1):
            c = int(q1.get('c') or 0)
            return c == 0 or not cls or (c >> (int(cls) - 1)) & 1 == 1
        for qid in ask('Quest data', 'allIds') or []:
            q = ask('Quest data', 'quest', qid)
            # a repeatable quest is never planned; JOURNEY-17f's Merchant's Favor quest in his log is his all the same
            # (12-14: QuestieDB 1.1.14 marks Crate Return repeatable)
            if not q or (q.get('rp') and not (qid in self.st['log'] and ask('Quest data', 'favorQuest', qid))):
                continue
            if self.pvp(qid):                                                    # QUEST-42: in his log too
                continue
            if qid not in self.st['log'] and not self.rep_ok(qid, self.st, q):  # QUEST-07e2
                continue
            # JOURNEY-17a (11-30: the plan sent a level 5 across the Eastern Kingdoms for the Lunar Festival's Elders, its
            # level 60 quests): a holiday's quest is never planned unless it is in his log already
            if ask('Quest data', 'isEvent', qid) and qid not in self.st['log']:
                continue
            # QUEST-07o (12-10, "darkmoon fair is here just not in gold shire"): a Darkmoon Faire quest is never planned, in
            # his log too: the Faire moves (Goldshire or Mulgore) and only the game sees where; its turn-in row leads once
            # one of its people was seen
            if ask('Quest data', 'isFaire', qid):
                continue
            # JOURNEY-17f (12-03, Lenna in Party mode: "not sure why you are having her pick up crate return? she doesn't
            # have one either"): a quest that takes a Merchant's Favor item is Merchant's Favor's (CRATE-16), never planned
            # unless it is in his log
            if qid not in self.st['log'] and ask('Quest data', 'favorQuest', qid):
                continue
            # JOURNEY-17d (11-30: "sitting next to a s*** ton of quest turn ins ... with ALL quests in the starting zone, and
            # you are having me go to the god dam barens"): a quest in his log is his whatever the data's race list says
            # QUEST-41a (12-07, Corwin Grimsby at Kharanos led to "Learn cooking from Gremlock Pilsnor": "you're still having me learn cooking. we already settled this, no forced professsions"): a quest
            # that teaches a secondary profession he lacks is never planned, in his log or not
            sec = None if q.get('sk') else self.teaches.get(q.get('n') or '')
            if sec and (self.st.get('skills') or {}).get(self.skill_names.get(sec) or '', 0) <= 0:
                continue
            if race and cls and qid not in self.st['log'] and not ask('Quest data', 'fits', qid, race, cls) \
                    and not (q.get('ra') and int(q['ra']) in his_ra and class_ok(q)):
                continue
            # QUEST-29g (12-04, "i just ran all over the map for a dumb green weapon and barely any experience"): a class
            # quest giving only green pieces, or no spell and no gear, is never planned unless it is in his log
            if q.get('c') and qid not in self.st['log'] and getattr(self.host, 'class_skip', None) \
                    and self.host.class_skip(qid, self.known_spells):
                continue
            # QUEST-29i (12-07: "i'm HUMAN. class quests that START outside of Stormwind at the priest trainers are PROBABLY
            # NOT FOR ME"): another race's copy of a class quest (Forever's, at that race's own trainer) is never planned
            if q.get('c') and qid not in self.st['log'] and race and ask('Quest data', 'otherRaceCopy', qid, race):
                continue
            if 0 < (q.get('r') or 0) <= START_LEVEL and q.get('sn'):
                n = ask('Quest data', 'npc', (q.get('sn') or [None])[0])
                sm = n and n.get('map')
                if sm:
                    self.low_starts[int(sm)] = self.low_starts.get(int(sm), 0) + 1
            prof = None
            if q.get('sk'):                                    # QUEST-14, 14a: a profession quest when he has it
                prof, special = self.profession_of(q)
                if special and int(qid) not in self.st['done']:
                    self.skipped[int(qid)] = {'q': int(qid), 'title': q.get('n') or '?',
                                              'why': 'a specialization (' + special + '): your choice'}
                if not prof:
                    continue
            level = q.get('l') or 0
            inlog = qid in self.st['log']
            if prof:
                if level > self.target and not inlog:                         # never over his level
                    continue
            elif (q.get('r') or 0) > self.target or (level and self.level - level >= OUTGROWN + LEVELS) \
                    or (not self.level_ok(level) and not self.in_focus_raw(qid, q)):     # JOURNEY-33
                if not inlog:                                                 # the game's gate, the low end
                    continue
            e = self._entry(qid, q)
            e['prof'] = prof
            # JOURNEY-38 (12-05, Corwin and Lenna at Elwynn's Applejack Still: An Apple Treat planned as "Pick up" then "Turn in"
            # with nothing between, its Thunder Applejack placed nowhere in the quest data (the still, a repeatable quest, makes it from
            # 4 Shiny Red Apples): "is there anyway you could have determined this before hand so we didn't just waste our time?"):
            # a quest needing what nothing in the data places is never planned unless he holds it or it is in his log
            if not inlog and not prof and not e['dungeon']:
                lacks = self.nowhere(qid, q)
                if lacks:
                    self.skipped[int(qid)] = {'q': int(qid), 'title': q.get('n') or '?',
                                              'why': 'no place known to get ' + lacks + ' (JOURNEY-38)'}
                    continue
            if not prof and not inlog and not self.fights_ok(e, self.target):
                continue                                                      # JOURNEY-11: its fights over his cap
            self.Q[e['id']] = e
            self.raw.append(e)
        # JOURNEY-17e (11-30: Farstride's The Missing Scholar, 92850, done in his log, is in no quest list; the plan never
        # turned it in, so Fillion's Mission and the Zephras chain after it stayed shut and the plan left for the Barrens):
        # a finished quest of his log the quest list lacks is turned in at the NPC whose own record ends it.
        for qid, lq in (self.st['log'] or {}).items():
            if int(qid) in self.Q or not (lq or {}).get('complete') or ask('Quest data', 'quest', qid):
                continue
            enders = ask('Quest data', 'endersOf', qid) or []
            if not enders:
                continue
            e = self._entry(qid, {'n': (lq or {}).get('title') or '?', 'l': self.level, 'r': 0, 'fn': [enders[0]]})
            if e['finish']:
                self.Q[e['id']] = e
                self.raw.append(e)

    def nowhere(self, qid, q):
        """JOURNEY-38: the name of a quest's first objective nothing in the quest data places (no spot of its mob or
        object, or of the mobs and objects an item comes from, and no vendor selling the item), unless it is an item he
        holds (or his partner, for two) or the one the quest hands over; None when each has a place."""
        ask = self.host.ask
        objs = ask('Quest data', 'objectives', qid) or []
        if all(o.get('spots') for o in objs):
            return None
        items = list(q.get('i') or [])
        first_item = len(q.get('k') or []) + len(q.get('o') or [])          # the plug's order: kills, objects, items
        held = dict(self.st.get('held') or {})
        for k, v in ((getattr(self, 'high', None) or {}).get('held') or {}).items():
            held[k] = held.get(k, 0) + v
        for j, o in enumerate(objs):
            if o.get('spots') or o.get('kind') not in ('item', 'monster', 'object'):
                continue
            if o.get('kind') == 'item':
                it_id = _int(o.get('item'))
                if it_id is None and 0 <= j - first_item < len(items):
                    it_id = _int(items[j - first_item])
                if it_id is not None and (it_id == _int(q.get('src')) or held.get(it_id)):
                    continue
                it = ask('Quest data', 'item', it_id) if it_id is not None else None
                if it and it.get('v'):
                    continue
                if self.house_buy(it_id, o.get('count'), q):                    # JOURNEY-38a: the house sells it
                    continue
            return o.get('name') or 'its objective'
        return None

    def _chains(self):
        """JOURNEY-23 (11-30 later: "quests have a beginning, they have an end ... if the quest giver has ANOTHER quest
        that means you FOLLOW it. that is called a chain"): the quests of a chain, each one that needs an earlier quest and
        each one a later quest needs; the rest are side quests."""
        ch = set()
        for e in self.raw:
            pre = list(e['pg']) + list(e['p1'])
            if pre:
                ch.add(e['id'])
                ch.update(int(x) for x in pre)
        self.chain = ch

    def _start_zones(self):
        """JOURNEY-17: the starting zones among the maps his quests start on, and his own: the one he has finished most
        quests on (else the one he stands on)."""
        low, done_on = dict(getattr(self, 'low_starts', {}) or {}), {}
        counted = not low                          # JOURNEY-17d: the count from all his quests (the low ones are long
        for e in self.raw:                         # gone from the plan's own list at level 13)
            m = e['start'][0] if e['start'] else None
            if m is None:
                continue
            if counted and 0 < (e['r'] or 0) <= START_LEVEL:
                low[m] = low.get(m, 0) + 1
            if e['id'] in self.st['done']:
                done_on[m] = done_on.get(m, 0) + 1
        self.start_maps = {m for m, n in low.items() if n >= START_MIN}
        mine = [m for m in self.start_maps if done_on.get(m)]
        here = _int(self.st.get('map'))
        self.home_start = max(mine, key=lambda m: done_on[m]) if mine else (here if here in self.start_maps else None)

    def order_key(self, q, inlog):
        """The order a zone's quests are tried in: his log's first, then the ones always taken, then the most experience."""
        return (not inlog, not q.get('prof'), -q['x'])

    def step_extra(self, s, step):
        """What a laid-out step carries besides its place (the journey for two adds whose it is)."""

    def _flight_masters(self):
        self.fms = []
        for n in self.host.ask('Quest data', 'serving', 'FLIGHT_MASTER', self.st['side']) or []:
            if not (n.get('map') and n.get('x') is not None):
                continue
            w = self.W.world(n['map'], n['x'], n['y'])
            best = None
            for i, node in self.W.nodes.items():
                if w and node['c'] == w[0]:
                    d = self.W.dist(w, (node['c'], node['wx'], node['wy']))
                    if d <= 150 and (best is None or d < best[0]):
                        best = (d, node['name'])
            self.fms.append({'npc': n['id'], 'name': n.get('name'), 'map': int(n['map']), 'w': w,
                             'node': best[1] if best else None})
        self.zone_fms = {}
        for f in self.fms:
            if f['node']:
                self.zone_fms.setdefault(f['map'], set()).add(f['node'])

    # availability
    def prereq_ok(self, q, finished, log):
        if q['pg'] and not all(p in finished for p in q['pg']):
            return False
        if q['p1'] and not any(p in finished for p in q['p1']):
            return False
        if q['ex'] and any(e in finished for e in q['ex']):
            return False
        if q['bf'] and (q['bf'] in finished or q['bf'] in log):
            return False
        return True

    # JOURNEY-37 (12-04, "yes to all your recommendations": breadcrumbs in the leveling plan, "skip them, except when both
    # the pickup and the turn-in are stops the path makes anyway. Then it's free XP with no extra walking."): a
    # breadcrumb (the quest data's `bf`: it only sends him to another quest's giver) is planned only where both its ends
    # are stops of other quests the visit makes anyway; a class quest's apart (QUEST-29: the route always takes it)
    def crumb(self, q):
        return bool(q.get('bf')) and not q.get('cls')

    def skip_crumb(self, q, lvl):
        """JOURNEY-37: a breadcrumb no rule of his takes whatever it pays. A starting zone's (JOURNEY-17), the zone he
        picked (JOURNEY-33), the higher one's where they stand (JOURNEY-34), a story's (QUEST-17), Forever's new one
        (QUEST-17g), a profession's (QUEST-14a) and a chain's (JOURNEY-23) are taken as before: his "ALL" rules stand."""
        if not self.crumb(q):
            return False
        if self.own(q):
            return True                                                   # JOURNEY-36b's own: no rule takes it
        return q['id'] not in getattr(self, 'chain', set()) and not self.forced_why(q, lvl)

    def free_crumb(self, order, st, target=None):
        """JOURNEY-37: the order with a breadcrumb's pickup right after a stop at its giver and its turn-in right before a
        later stop at its finisher, both stops of other quests the visit makes anyway; None when either is not. Never
        picked up after the quest it leads to (the game offers it no more then)."""
        if not st or any(s['kind'] not in ('pick', 'turn') or s.get('startItem') for s in st):
            return None

        def at(s):
            return [i for i, x in enumerate(order) if x['kind'] in ('pick', 'turn') and x.get('q') != s['q']
                    and s.get('npc') and x.get('npc') == s['npc']]
        pick = next((s for s in st if s['kind'] == 'pick'), None)
        turn = next((s for s in st if s['kind'] == 'turn'), None)
        tj = at(turn) if turn else []
        if not tj:
            return None
        if pick is None:                                                # in his log: its turn-in alone
            return order[:tj[0]] + [turn] + order[tj[0]:]
        for i in at(pick):
            if target and any(x['kind'] == 'pick' and x.get('q') == target for x in order[:i + 1]):
                break
            later = [j for j in tj if j > i]
            if later:
                j = later[0]
                return order[:i + 1] + [pick] + order[i + 1:j] + [turn] + order[j:]
        return None

    def own(self, q):
        """JOURNEY-36b: one of each one's own quests (the journey for two, together), only where it adds little."""
        return bool(q.get('own'))

    OWN_ADD = 180             # JOURNEY-36b: s each one's own quest may add to a visit for two (JOURNEY-01e's 3 minutes)

    def wpt(self, p):
        return self.W.world(p[0], p[1], p[2]) if p else None

    @staticmethod
    def done_in(lq, name, oi=None):
        """Whether his log's entry has this objective done (its name, as the log gives it; JOURNEY-22: else its place in
        the log, as the quest data orders them: "recruit the windshapers" is Ayessa Dawnsinger's)."""
        n = _norm(name)
        objs = (lq or {}).get('objs') or []
        for o in objs:
            if n and o['name'] and (o['name'] == n or n in o['name'] or o['name'] in n):
                return o['done']
        if oi and 0 < oi <= len(objs):
            return bool(objs[oi - 1].get('done'))
        return False

    def is_elite(self, q, o):
        """QUEST-02: an elite's objective (a mob of it elite, or the quest an elite's), when elites are planned."""
        return self.ELITES and (bool(o.get('elite')) or q['elite']) and o['kind'] in ('monster', 'item')

    def background(self, o, home=None, cap=None):
        """QUEST-27: an objective whose mobs or objects spawn spread wide on the map: 80% of their spawns more than WIDE
        yd from their middle (the spots in real yards). Its densest spot and its mob, or None (kept on the objective).
        QUEST-27d: the map is the quest's own (home, where it is given) when they spawn there; else where most spawn.
        QUEST-20c: only the spots of the mobs up to `cap` (fit_cap) count."""
        memo = o.setdefault('bgvs', {})
        if cap in memo:
            return memo[cap]
        memo[cap] = None
        spots = self.fit_spots(o, cap)
        if o['kind'] not in ('monster', 'item', 'object') or len(spots) < 2:
            return None
        weight = {}
        for s in spots:
            weight[s[0]] = weight.get(s[0], 0) + s[3]
        main = home if home in weight else max(weight, key=lambda m: weight[m])
        pts, total, cx, cy = [], 0.0, 0.0, 0.0
        for s in spots:
            if s[0] == main:
                w = self.W.world(s[0], s[1], s[2])
                if w:
                    pts.append((w, s))
                    total, cx, cy = total + s[3], cx + w[1] * s[3], cy + w[2] * s[3]
        if total <= 0 or len(pts) < 2:
            return None
        cx, cy = cx / total, cy / total
        acc, spread = 0.0, 0.0
        for w, s in sorted(pts, key=lambda p: math.hypot(p[0][1] - cx, p[0][2] - cy)):
            acc += s[3]
            spread = math.hypot(w[1] - cx, w[2] - cy)
            if acc >= total * WIDE_SHARE:
                break
        if spread > WIDE:
            # QUEST-27b: where most of them spawn. QUEST-20d (12-07: Spider Ichor's spot a square of two Forest Lurkers,
            # 293 yd from him among the rest): the spot with the most spawns within DENSE_YD of it (was: the one square
            # with most)
            w, s = max(pts, key=lambda p: (sum(q[1][3] for q in pts
                                               if math.hypot(q[0][1] - p[0][1], q[0][2] - p[0][2]) <= DENSE_YD), p[1][3]))
            memo[cap] = {'w': w, 'spot': s, 'who': s[4], 'spread': round(spread)}
        return memo[cap]

    def count_of(self, o):
        kind = o['kind']
        if kind == 'talk':
            return 1
        if kind == 'item':
            return (o.get('count') or ITEMS) * ITEM_KILLS
        if kind == 'monster':
            return KILLS
        return o.get('count') or ITEMS

    def objective_points(self, q, near, lvl, lq=None):
        pts = []
        home = (q.get('start') or q.get('finish') or (None,))[0]          # QUEST-27d: the quest's own map
        for o in q['objs']:
            if lq and self.done_in(lq, o['name'], o.get('oi')):
                continue
            cap = self.fit_cap(o, lvl)                                      # QUEST-20c: the mobs he can fight
            spots = self.fit_spots(o, cap)
            bg = self.background(o, home, cap)
            best = None
            zs = None if bg else self.zones(o, spots, (home,))
            if bg:
                best = (0, bg['w'], bg['spot'])
            elif zs and len(zs) >= 2:                                       # QUEST-20g: the biggest zone first
                best = (0, zs[0]['best'][0], zs[0]['best'][1])
            else:
                for s in spots:
                    w = self.W.world(s[0], s[1], s[2])
                    if w and near and w[0] == near[0]:
                        d = self.W.dist(w, near)
                        if best is None or d < best[0]:
                            best = (d, w, s)
                    elif w and best is None:
                        best = (1e9, w, s)
            if best:
                kind = o['kind']
                mob = o.get('lvl') or q['l']
                elite = self.is_elite(q, o)
                n = self.count_of(o)
                secs = n * self.kill_secs(lvl, mob, elite) if kind in ('monster', 'item') else \
                    (TALK if kind in ('talk', 'buy') else n * OBJECT)
                kills = n if kind in ('monster', 'item') else 0
                who = bg['who'] if bg else ((best[2][4] or None) if kind == 'buy' and len(best[2]) > 4 else None)
                pts.append({'w': best[1], 'spot': best[2], 'name': o['name'], 'kind': kind, 'secs': secs, 'kills': kills,
                            'mob': mob, 'elite': elite, 'bg': bool(bg), 'who': who, 'oi': o.get('oi'),
                            'spots': spots if bg else None})
        return pts

    def unlisted(self, q, lq, lvl):
        """QUEST-30d (12-13, From the Ashes: "you know all the quests, you know their pre requisites, why didn't we know
        this for all quests in the game?": the quest data has no objectives for 322 of Forever's own 823 quests, so the
        plan turned From the Ashes in the moment it was picked up and opened Old Habits and Nek'rosh's Gambit after it):
        a quest whose objectives the quest data lacks but a log shows (his, or one the addon saw it in: `learned`) is one
        objective step at the game's own marker for it, its work by what is left (a kill or a loot a kill, an object
        OBJECT s); in his log with objectives left and no marker known, False: it is not planned (nor turned in), and what
        needs it first waits. None when the log names none (a talk quest): as before."""
        le = self.learned.get(q['id']) or {}
        if lq is not None:
            left = [o for o in lq.get('objs') or [] if not o['done']]
            if not left:
                return None
        else:
            left = [dict(o, have=0) for o in le.get('objs') or []]
            if not left:
                return None
        spot = le.get('spot')
        w = spot and spot[0] in self.W.bounds and self.W.world(spot[0], spot[1], spot[2])
        if not w:
            return False if lq is not None else None
        secs, kills = 0.0, 0.0
        for o in left:
            n = max(1, int(o.get('need') or 1) - int(o.get('have') or 0))
            if o.get('kind') in ('monster', 'item'):
                secs += n * self.kill_secs(lvl, q['l'] or lvl)
                kills += n
            else:
                secs += n * OBJECT
        return {'q': q['id'], 'kind': 'obj', 'w': w, 'work': secs, 'title': q['n'], 'what': left[0].get('label') or left[0]['name'],
                'kills': kills, 'mob': q['l'] or lvl, 'map': spot[0], 'elite': False, 'bg': False,
                'okind': left[0].get('kind') or 'object', 'mobName': None, 'oi': None, 'bgSpots': None}

    def stops_for(self, q, start_pt, inlog, log, lvl=None):
        lvl = self.level if lvl is None else lvl
        out = []
        s = self.wpt(q['start'])
        if not inlog and not s and q.get('sitem'):
            # QUEST-36: the item that starts it first, where what drops it spawns; the game starts the quest from the
            # bags (BAG-06's "Start quest" on the Quick button), then its objectives and turn-in as for one in the log
            sit = dict(q['sitem'], spots=q['sitem']['spots'])
            for o in self.objective_points(dict(q, objs=[sit]), start_pt, lvl, None):
                spot = o['spot'] if not o['bg'] else sit['spots'][0]          # the densest spawn when it is all over
                w = o['w'] if not o['bg'] else (self.W.world(spot[0], spot[1], spot[2]) or o['w'])
                who = spot[4] if len(spot) > 4 else None
                # the pickup itself: looted, the item starts it (its kind keeps it before the quest's other stops)
                out.append({'q': q['id'], 'kind': 'pick', 'w': w, 'work': o['secs'], 'title': q['n'],
                            'what': o['name'], 'kills': o['kills'], 'mob': o['mob'], 'map': spot[0],
                            'elite': o['elite'], 'okind': 'item', 'who': who, 'mobName': who,
                            'startItem': q['sitem'].get('item') or True})
            if not out:
                return None
            inlog = True
            s = out[-1]['w']
        if not inlog:
            if not s:
                return None
            pick = {'q': q['id'], 'kind': 'pick', 'w': s, 'work': TALK, 'title': q['n'], 'who': q['start'][3],
                    'npc': q['start'][4], 'map': q['start'][0], 'elite': q['elite'] and self.ELITES, 'prof': q.get('prof')}
            why = self.forced_why(q, lvl)
            if why == 'story':                                        # QUEST-17: the story's finale names the step
                pick['story'] = self.finale_title(self.open_story(q, lvl)['finale'])
            elif why == 'new':
                pick['new'] = True                                    # QUEST-17g: Forever new, never played
            out.append(pick)
        near = s or start_pt
        lq = log.get(q['id'])
        if not (lq and lq['complete']):
            share = lq['left'] if lq else 1.0
            for o in self.objective_points(q, near, lvl, lq):
                out.append({'q': q['id'], 'kind': 'obj', 'w': o['w'], 'work': o['secs'] * share, 'title': q['n'],
                            'what': o['name'], 'kills': o['kills'] * share, 'mob': o['mob'], 'map': o['spot'][0],
                            'elite': o['elite'], 'bg': o['bg'], 'okind': o['kind'], 'mobName': o['who'], 'oi': o.get('oi'),
                            'bgSpots': o.get('spots')})
            if not q['objs']:
                un = self.unlisted(q, lq, lvl)                                # QUEST-30d
                if un is False:
                    return None
                if un:
                    out.append(un)
        f = self.wpt(q['finish'])
        if f:
            out.append({'q': q['id'], 'kind': 'turn', 'w': f, 'work': TALK, 'title': q['n'], 'who': q['finish'][3],
                        'npc': q['finish'][4], 'map': q['finish'][0]})
        return out

    # a visit's route; a background objective (QUEST-27a) is no stop: its work counts, no detour is charged
    def total(self, order, start):
        t, at, leg = 0.0, start, self.W.leg
        for s in order:
            if s.get('bg'):
                t += s['work']
                continue
            t += leg(at, s['w']) + s['work']
            at = s['w']
        return t

    RANK = {'pick': 0, 'obj': 1, 'turn': 2}

    @classmethod
    def valid(cls, order):
        """Each quest's pickup before its objectives, they before its turn-in: one pass, no stop of a quest after one
        of a later kind."""
        seen, rank = {}, cls.RANK
        for s in order:
            r = 0 if s.get('startItem') else rank.get(s['kind'])            # QUEST-36: the item that starts it first
            if r is None:
                continue
            q = s['q']
            if seen.get(q, -1) > r:
                return False
            if r > seen.get(q, -1):
                seen[q] = r
        return True

    @staticmethod
    def _ends(order, start):
        """For each place a stop can go in (0..len): the point of the stop before it and of the stop after it, background
        objectives passed over."""
        n = len(order)
        before, after = [None] * (n + 1), [None] * (n + 1)
        at = start
        for i in range(n + 1):
            before[i] = at
            if i < n and not order[i].get('bg'):
                at = order[i]['w']
        nxt = None
        for i in range(n, -1, -1):
            if i < n and not order[i].get('bg'):
                nxt = order[i]['w']
            after[i] = nxt
        return before, after

    def _delta(self, s, a, b):
        """What putting stop s between the points a and b adds to a route: its detour and its work."""
        if s.get('bg'):
            return s['work']
        leg = self.W.leg
        d = leg(a, s['w']) + s['work']
        if b is not None:
            d += leg(s['w'], b) - leg(a, b)
        return d

    def insert_quest(self, order, stops, start):
        """A quest's stops put in where each adds least (its pickup anywhere, the rest in order after it): the new order
        and its total. The cost is counted on what each insertion adds, never by walking the whole route again."""
        base = self.total(order, start)
        before, after = self._ends(order, start)
        best = None
        for first in range(len(order) + 1):
            cost = self._delta(stops[0], before[first], after[first])
            trial = order[:first] + [stops[0]] + order[first:]
            at = first + 1
            for s in stops[1:]:
                b2, a2 = self._ends(trial, start)
                bi, bc = None, None
                for i in range(at, len(trial) + 1):
                    c = self._delta(s, b2[i], a2[i])
                    if bc is None or c < bc:
                        bi, bc = i, c
                trial = trial[:bi] + [s] + trial[bi:]
                cost += bc
                at = bi + 1
            if best is None or cost < best[0]:
                best = (cost, trial)
        return best[1], base + best[0]

    def needs_first(self, stop):
        """JOURNEY-28: the quests whose turn-in a pickup waits on: its quest's earlier quests, and a dungeon pickup's own
        `after`."""
        if stop.get('kind') != 'pick':
            return set()
        q = self.Q.get(stop.get('q')) or (self._load(stop['q']) if (stop.get('q') or 0) > 0 else None)
        out = set(q.get('p1') or ()) | set(q.get('pg') or ()) if q else set()
        if stop.get('after'):
            out.add(stop['after'])
        return out

    def _room(self, block, rest):
        """Where a block may go back into the rest of a route (lo..hi, a place before rest[j]): after every stop of its
        quests of an earlier kind, before every one of a later kind. JOURNEY-28 (11-30 later: "Alba Fairmoon doesn't have
        Destruction in Deadmines ... you are asking me to pick it up but i haven't done her prior quest"): a pickup stays
        after the turn-in of every earlier quest it waits on, and a turn-in before the pickups that wait on it."""
        rank = self.RANK
        qs = {s['q'] for s in block if s['kind'] in rank}
        pos = {}
        for idx, s in enumerate(rest):
            r = rank.get(s['kind'])
            if r is not None and s['q'] in qs:
                pos.setdefault(s['q'], []).append((idx, r))
        lo, hi = 0, len(rest)
        for s in block:
            r = rank.get(s['kind'])
            if r is None:
                continue
            for idx, r2 in pos.get(s['q'], ()):
                if r2 < r:
                    lo = max(lo, idx + 1)
                elif r2 > r:
                    hi = min(hi, idx)
        needs = set()
        for s in block:
            needs |= self.needs_first(s)
        turns = {s['q'] for s in block if s['kind'] == 'turn'}
        for idx, s in enumerate(rest):
            if s['kind'] == 'turn' and s['q'] in needs:
                lo = max(lo, idx + 1)                                  # after the turn-in its pickup waits on
            if turns and s['kind'] == 'pick' and self.needs_first(s) & turns:
                hi = min(hi, idx)                                      # before the pickups that wait on it
        return lo, hi

    def hub_order(self, order, m, lvl, held, start=None):
        """JOURNEY-12b (12-01, Farstride at Lakeshire, his: "i'm surrounded by quests and you aren't having me pick them up.
        instead just f***ing flyiong to stormwind"; "i distinctly remember telling you to pick the CLUSTER of quests"): in
        one stay in a zone, (1) a stop in another zone (a turn-in in Stormwind) comes after the zone's own stops, unless one
        of them waits on it; (2) every pickup and turn-in at a hub is done at the plan's first stop there (JOURNEY-12's
        "each quest hub is stood at once", HUB yd): a pickup after the turn-ins it waits on (JOURNEY-28) and only at his
        level then (QUEST-21d), a turn-in after its quest's other stops, the log's room kept (LOG_ROOM); where he starts
        the stay counts as its first stop (JOURNEY-24, 29: "or where he starts it")."""
        rank = self.RANK

        def zone(x):
            return (x.get('map') or m) == m

        def waits(t, x):
            """t, later in the order, needs x before it."""
            if x['q'] > 0 and t['q'] == x['q']:
                return True
            return x['kind'] == 'turn' and x['q'] in self.needs_first(t)

        keep, moved = [], []
        for x in reversed(order):                                        # (1) another zone's stops last
            if not zone(x) and not x.get('bg') and x['kind'] in rank \
                    and any(zone(t) and not t.get('bg') for t in keep) and not any(waits(t, x) for t in keep):
                moved.append(x)
            else:
                keep.append(x)
        order = list(reversed(keep)) + list(reversed(moved))

        def count_at(o):
            c, out = held, []
            for x in o:
                if x['kind'] == 'pick':
                    c += 1
                elif x['kind'] == 'turn':
                    c -= 1
                out.append(c)
            return out

        limit = max([self.log_room] + count_at(order))                    # the log: no fuller than the plan holds it
        for _ in range(4):                                                # (2) the first stay at each hub, until
            order, again = self._hub_pass(order, lvl, held, start, count_at, limit)   # a pass moves nothing
            if not again:
                break
        return order

    def _hub_pass(self, order, lvl, held, start, count_at, limit):
        W = self.W
        moved = False
        j = 0
        while j < len(order):
            x = order[j]
            if x['kind'] not in ('pick', 'turn') or x.get('bg') or not x.get('w'):
                j += 1
                continue
            q = (self.Q.get(x['q']) or self._load(x['q'])) if x['q'] > 0 else None
            if x['kind'] == 'pick' and q and (q.get('r') or 0) > lvl:
                j += 1
                continue
            need = self.needs_first(x) if x['kind'] == 'pick' else set()
            ready = -1                                                    # the last stop it must come after
            for i in range(j):
                y = order[i]
                if (x['kind'] == 'pick' and y['kind'] == 'turn' and y['q'] in need) or \
                        (x['kind'] == 'turn' and y['q'] == x['q']):
                    ready = i
            to = None
            if ready < 0 and start and start[0] == x['w'][0] and W.dist(start, x['w']) <= HUB:
                to = -1                                                   # where he starts: first of all
            for i in range(ready + 1 if ready >= 0 else 0, j if to is None else 0):
                y = order[i]
                if y.get('bg') or not y.get('w') or y['w'][0] != x['w'][0]:
                    continue
                if W.dist(y['w'], x['w']) <= HUB:
                    to = i
                    break
            if to is not None:                                            # after what stands at that hub already
                while to + 1 < j and not order[to + 1].get('bg') and order[to + 1].get('w')                         and order[to + 1]['w'][0] == x['w'][0] and W.dist(order[to + 1]['w'], x['w']) <= HUB:
                    to += 1
            if to is not None and to + 1 < j:
                trial = order[:to + 1] + [x] + order[to + 1:j] + order[j + 1:]
                if x['kind'] == 'turn' or max(count_at(trial)[to + 1:j + 1]) <= limit:
                    order = trial
                    moved = True
            j += 1
        return order, moved

    def low_first(self, order, start, lvl, cur=0, pool=0.0):
        """JOURNEY-20 (11-30: "look at my quest log, you are going out of order, do the lower level ones first that were
        nearby, you had me run all the way up to the NE part of the map for level 13 quests when i was down in the SW
        part of the map already with quests to do"); JOURNEY-20b (12-03, Thumpwell at 5 in Kharanos led to Frosthowl and The
        Perfect Stout, level 9, among quests of 5 to 7, the stay planned from level 1 as one and routed quickest:
        "always do the quests in order you are having me do a level 9 quest when there are many many lower level quests
        in this zone"; "when i say "in order" i mean the clusters of quests that are nearest my level"): always, the
        clusters nearest his level first. A cluster: the quests of one level (one at or under his level counted at his),
        with each quest one level above (CLUSTER_UP) whose work lies within CLUSTER_YD of theirs and whose earlier quests
        are done by then; each cluster routed among itself from where the one before ended, the lowest first. A quest
        never comes before the quests it waits on (it takes their level when higher). A step of no quest goes with the
        first cluster. Since 12-09 the clusters only mark each step (JOURNEY-20c); the order is JOURNEY-20d's walk."""
        def level(q):
            # JOURNEY-20c (12-04, "you have me on the coast killing murlocs that are about 4-5 levels above me when there
            # are quests i can do that are my level"): a quest's level is its hardest fight (JOURNEY-11a's: the quest's
            # own level when it has none; was: the quest's own level always)
            d = self.Q.get(q) if q > 0 else None
            if not d:
                return 0
            f = self.hardest(d) if 'objs' in d and hasattr(self, 'memo_fight') else None
            return f if f is not None else (d.get('l') or 0)

        quests = []
        for s in order:
            if s['q'] > 0 and s['q'] not in quests:
                quests.append(s['q'])
        if len(quests) < 2:
            for s in order:
                if s['q'] > 0:
                    s['band'] = 0                                      # JOURNEY-20c: one cluster
            return self.area_walk(order, start, lvl, cur, pool, level)
        inset = set(quests)
        eff = {q: max(level(q), lvl) for q in quests}
        pre = {q: set() for q in quests}
        for s in order:
            if s['q'] > 0:
                pre[s['q']] |= {p for p in self.needs_first(s) if p in inset and p != s['q']}
        for _ in range(len(quests)):                                   # never before the quests it waits on
            changed = False
            for q in quests:
                for p in pre[q]:
                    if eff[p] > eff[q]:
                        eff[q], changed = eff[p], True
            if not changed:
                break
        work = {}                                                      # where each quest's work is
        for q in quests:
            mine = [s for s in order if s['q'] == q]
            work[q] = ([s['w'] for s in mine if s['kind'] == 'obj' and not s.get('bg')]
                       or [s['w'] for s in mine if s['kind'] == 'turn']
                       or [s['w'] for s in mine])

        def yards(a, b):
            if a is None or b is None or a[0] != b[0]:
                return float('inf')
            return ((a[1] - b[1]) ** 2 + (a[2] - b[2]) ** 2) ** 0.5

        def beside(a, b):
            return any(yards(x, y) <= CLUSTER_YD for x in work[a] for y in work[b])

        bands, taken = [], set()
        for L in sorted(set(eff.values())):
            band = [q for q in quests if q not in taken and eff[q] <= L]
            if not band:
                continue
            taken |= set(band)
            more = True
            while more:
                more = False
                for q in quests:
                    if q not in taken and eff[q] <= L + CLUSTER_UP and pre[q] <= taken and any(beside(q, b) for b in band):
                        band.append(q)
                        taken.add(q)
                        more = True
            bands.append(set(band))
        for i, band in enumerate(bands):                               # JOURNEY-20c: each step knows its cluster
            for s in order:
                if s['q'] in band:
                    s['band'] = i
        return self.area_walk(order, start, lvl, cur, pool, level)

    def area_walk(self, order, start, lvl, cur, pool, level):
        """JOURNEY-20d (12-09, Loch Modan: "there are quests.... right when you come in... that are doable... that lead to
        more quests... right where you come in..... and you have been telling me to run 1600 yards across the lake?";
        "when the quests are all relatively in one portion of the map then you do all the quests the are relatively close
        to each other ... you do them in order, you do them by level"): a stay walked as he would, from where he comes
        in: next, always the nearest step he can take now: a pickup whose earlier quests are turned in, the next
        objective of a quest he holds, a turn-in. An objective, a pickup or an errand's turn-in (a quest picked up here
        with nothing to do but hand it in) more than one level (CLUSTER_UP) under its quest's hardest fight (JOURNEY-20c; for two, the higher one's level counts, JOURNEY-34h) waits until the plan
        reaches that level, unless nothing else is left (a pickup where he stands is taken anyway, JOURNEY-24); of the
        steps within AREA_TIE seconds of the nearest, the lowest level first. So the quests where he comes in, and the
        ones they open there, are done before he crosses to another part of the map."""
        seq, keys = {}, []
        for i, x in enumerate(order):
            k = x['q'] if x['q'] > 0 else ('step', i)
            if k not in seq:
                seq[k] = []
                keys.append(k)
            seq[k].append(x)
        turns = {k for k in keys if any(x['kind'] == 'turn' for x in seq[k])}
        need = {k: set().union(*(self.needs_first(x) for x in seq[k])) & turns - {k} for k in keys}
        lev = {k: (level(k) if not isinstance(k, tuple) else 0) for k in keys}
        errand = {k for k in keys if any(x['kind'] == 'pick' for x in seq[k]) and not any(x['kind'] == 'obj' for x in seq[k])}
        high = getattr(self, 'high_level', 0)
        leg, W = self.W.leg, self.W
        nxt = {k: 0 for k in keys}
        turned, out, at, now = set(), [], start, lvl
        while len(out) < len(order):
            cands = []
            for k in keys:
                if nxt[k] >= len(seq[k]):
                    continue
                x = seq[k][nxt[k]]
                if x['kind'] == 'pick' and not need[k] <= turned:
                    continue
                cands.append((k, x))
            if not cands:                                          # never: what it waits on is not in this stay
                out += [x for k in keys for x in seq[k][nxt[k]:]]
                break

            def cost(c):
                x = c[1]
                return 0.0 if x.get('bg') or not x.get('w') or at is None else leg(at, x['w'])

            def ready(c):
                k, x = c
                if (x['kind'] == 'turn' and k not in errand) or lev[k] <= max(now, high) + CLUSTER_UP:
                    return True
                # JOURNEY-20h (12-15, Grimsby at 27 in Whelgar's Excavation Site, Ormer's Revenge's Sarltooth and its
                # turn-in beside him left for later: "FINISH the area, FINISH the quest, FINISH the turn in if its RIGHT
                # THERE"): a quest he holds, its next step within FINISH_NEAR of where the walk stands, goes up to
                # FINISH_UP levels over him
                if x['kind'] != 'pick' and lev[k] <= max(now, high) + FINISH_UP and at is not None \
                        and x.get('w') is not None and at[0] == x['w'][0] and W.dist(at, x['w']) <= FINISH_NEAR:
                    return True
                return x['kind'] == 'pick' and at is not None and x.get('w') is not None and at[0] == x['w'][0] \
                    and W.dist(at, x['w']) <= CLUMP
            pool_ = [c for c in cands if ready(c)]
            if pool_:
                best = min(cost(c) for c in pool_)
                k, x = min((c for c in pool_ if cost(c) <= best + AREA_TIE), key=lambda c: (lev[c[0]], cost(c)))
            else:
                low = min(lev[c[0]] for c in cands)
                k, x = min((c for c in cands if lev[c[0]] == low), key=cost)
            out.append(x)
            nxt[k] += 1
            if x['kind'] == 'turn':
                turned.add(k)
            if not x.get('bg') and x.get('w'):
                at = x['w']
            now = self.simulate(out, lvl, cur, pool)[1]
        return self.finish_area(self.smooth_walk(out, start, lvl, cur, pool, lev, errand), lvl, cur, pool, lev, errand)

    def finish_area(self, out, lvl, cur, pool, lev, errand):
        """JOURNEY-20h (12-15, Grimsby at 27 in Whelgar's Excavation Site: Ormer's Revenge's turn-in, beside him once
        Sarltooth was dead, moved by the smoothing (JOURNEY-20e) to a later pass by Ormer: "FINISH the area, FINISH the
        quest, FINISH the turn in if its RIGHT THERE!?!?!?"): where the walk leaves a place (its next step more than
        FINISH_NEAR away), every later step of a quest he holds by then within FINISH_NEAR of that place comes before he
        leaves: a turn-in once its objectives are done (not one waiting on a background objective, QUEST-27), an
        objective up to FINISH_UP levels over him then (JOURNEY-20h's walk), nearest first."""
        W, out = self.W, list(out)
        high = getattr(self, 'high_level', 0)
        bgq = {x['q'] for x in out if x.get('bg')}

        def near(a, b):
            return a.get('w') is not None and b.get('w') is not None and a['w'][0] == b['w'][0] \
                and W.dist(a['w'], b['w']) <= FINISH_NEAR
        i, moves = 0, 0
        while i < len(out) - 1 and moves < 200:
            a, b = out[i], out[i + 1]
            if not a.get('w') or a.get('bg') or b.get('bg') or near(a, b):
                i += 1
                continue
            now = None
            best = None
            for j in range(i + 2, len(out)):
                x = out[j]
                k = x['q']
                if k <= 0 or x.get('bg') or x['kind'] not in ('obj', 'turn') or not near(a, x):
                    continue
                if any(out[m]['q'] == k for m in range(i + 1, j)):
                    continue                                   # a step of its own comes first
                if not any(out[m]['q'] == k for m in range(0, i + 1)) and k not in self.st.get('log', {}):
                    continue                                   # not his yet
                if x['kind'] == 'turn' and (k in bgq):
                    continue                                   # its background objective may not be done
                if x['kind'] == 'obj' or k in errand:
                    if now is None:
                        now = self.simulate(out[:i + 1], lvl, cur, pool)[1]
                    if lev.get(k, 0) > max(now, high) + FINISH_UP:
                        continue
                d = W.dist(a['w'], x['w'])
                if best is None or d < best[0]:
                    best = (d, j)
            if best is None:
                i += 1
                continue
            out.insert(i + 1, out.pop(best[1]))
            moves += 1
            i += 1
        return out

    def smooth_walk(self, out, start, lvl, cur, pool, lev, errand, passes=8):
        """JOURNEY-20e (12-11, Lenna in Stranglethorn Vale: "its very awkward you should be starting out at the north end of
        the zone, lowest level quests first... lenna is having a hard time"; her walk ran between Booty Bay and the north
        29 times, about 102,000 yd): once a stay is walked (JOURNEY-20d), each step, and each run of up to SMOOTH_RUN, is
        tried at every other place the quests allow (JOURNEY-14's: a pickup before its objectives, they before its
        turn-in, a pickup after the turn-ins it waits on), the quickest such place taken while it saves a second. A move
        is kept only when, where it lands, every step that waits for a level in the walk (an objective, a pickup, an
        errand's turn-in) is done at no lower a level than the walk had it, or at its quest's hardest fight less one
        (CLUSTER_UP), and at no higher one than the walk had it, or that fight plus one: the lowest quests still come
        first and none is done under his rule. Her stay: 19 crossings, about 70,000 yd."""
        if len(out) < 4:
            return out
        leg = self.W.leg
        high = getattr(self, 'high_level', 0)
        sim = self.simulate(out, lvl, cur, pool)[0]
        if len(sim) != len(out):                                       # no level for each step: as walked
            return out
        bounds = {}
        for i, x in enumerate(out):
            k = x['q']
            if k <= 0 or k not in lev or (x['kind'] == 'turn' and k not in errand):
                continue
            was = max(lvl if i == 0 else sim[i - 1]['lvl'], high)
            bounds[id(x)] = (min(was, lev[k] - CLUSTER_UP), max(was, lev[k] + CLUSTER_UP))

        def fits(order):
            now = lvl
            for x, r in zip(order, self.simulate(order, lvl, cur, pool)[0]):
                b = bounds.get(id(x))
                if b is not None and not b[0] <= max(now, high) <= b[1]:
                    return False
                now = r['lvl']
            return True

        order, total = list(out), self.total(out, start)
        for _ in range(passes):
            gained = False
            for size in range(1, SMOOTH_RUN + 1):
                i = 0
                while i + size <= len(order):
                    block = order[i:i + size]
                    p = [s['w'] for s in block if not s.get('bg')]
                    if p:
                        rest = order[:i] + order[i + size:]
                        lo, hi = self._room(block, rest)
                        inside = sum(leg(a, b) for a, b in zip(p, p[1:]))
                        before, after = self._ends(rest, start)

                        def put(j):
                            a, b = before[j], after[j]
                            return leg(a, p[0]) + inside + (leg(p[-1], b) - leg(a, b) if b is not None else 0)
                        base = total - put(i)
                        for c, j in sorted((base + put(j), j) for j in range(lo, hi + 1) if j != i):
                            if c >= total - 1:
                                break
                            moved = rest[:j] + block + rest[j:]
                            if fits(moved):
                                order, total, gained = moved, self.total(moved, start), True
                                break
                    i += 1
            if not gained:
                break
        return order

    @staticmethod
    def worked_here(order):
        """JOURNEY-24b (12-09): a pickup for later (JOURNEY-24, 29, 34j) of a quest whose work is in this same stay is
        that quest's own pickup: routed with it, never "for later"."""
        worked = {x['q'] for x in order if x['q'] > 0 and not x.get('pickOnly')}
        out = []
        for x in order:
            if x.get('pickOnly') and x['q'] in worked:
                x = {k: v for k, v in x.items() if k != 'pickOnly'}
            out.append(x)
        return out

    def later_along(self, order, picks, start, ahead=()):
        """JOURNEY-24b (12-09, his Thelsamar: "why are you having me pick up quests on the other side of the map "for
        later""; the stay's parts merged and ordered by cluster, JOURNEY-12b and 20b, had moved Daryl the Youngling's
        quests after the pickups for later beside him, Marek Ironheart's, which then made a trip of their own): a pickup
        for later is never a stop of its own. `order` is the stay ordered (its clusters, its hubs) without them; each of
        `picks` goes right after its first stop within CLUMP yd of its giver (where he starts it counts; a turn-in it
        waits on counts), after the pickups and turn-ins standing there (JOURNEY-34j). With none it is not made in this
        stay, unless a later stay works its quest (`ahead`): then it goes in where it adds least, as before."""
        W = self.W
        rest = list(order)

        def near(a, b):
            return a is not None and b is not None and a[0] == b[0] and W.dist(a, b) <= CLUMP
        for p in picks:
            need = self.needs_first(p)
            lo = 0
            for i, x in enumerate(rest):
                if x['kind'] == 'turn' and x['q'] in need:
                    lo = i + 1
            at = None
            if lo == 0 and near(start, p.get('w')):
                at = 0
            else:
                for i in range(max(lo - 1, 0), len(rest)):
                    x = rest[i]
                    if not x.get('bg') and near(x.get('w'), p.get('w')):
                        at = i + 1
                        break
            if at is None:
                if p['q'] in ahead and p.get('w'):
                    before, after = self._ends(rest, start)
                    at = min(range(lo, len(rest) + 1), key=lambda i: self._delta(p, before[i], after[i]))
                    rest.insert(at, p)
                continue
            while at < len(rest) and rest[at]['kind'] in ('pick', 'turn') and not rest[at].get('bg')                     and near(rest[at].get('w'), p.get('w')):
                at += 1
            rest.insert(at, p)
        return rest

    def improve(self, order, start, passes=8):
        """JOURNEY-14: each stop, and each run of two or three, tried at every other place the order allows, while that
        makes the route quicker. A move is priced by the legs at its two ends only (the work is the same anywhere)."""
        leg = self.W.leg
        cur = self.total(order, start)
        for _ in range(passes):
            gained = False
            for k in (1, 2, 3):
                i = 0
                while i + k <= len(order):
                    block = order[i:i + k]
                    rest = order[:i] + order[i + k:]
                    p = [s['w'] for s in block if not s.get('bg')]
                    lo, hi = self._room(block, rest)
                    best = None
                    if p:
                        inside = sum(leg(a, b) for a, b in zip(p, p[1:]))
                        before, after = self._ends(rest, start)

                        def put(j):
                            a, b = before[j], after[j]
                            return leg(a, p[0]) + inside + (leg(p[-1], b) - leg(a, b) if b is not None else 0)
                        base = cur - put(i)
                        for j in range(lo, hi + 1):
                            if j == i:
                                continue
                            c = base + put(j)
                            if c < cur - 1 and (best is None or c < best[0]):
                                best = (c, j)
                    if best:
                        order = rest[:best[1]] + block + rest[best[1]:]
                        cur = self.total(order, start)
                        gained = True
                    i += 1
            if not gained:
                break
        return order, cur

    def simulate(self, order, lvl, cur, pool=0.0, real_bg=False):
        """The route walked: each stop's time, his level then and what it paid (QUEST-12c: the kills' rested share while
        his pool lasts). A background objective costs no walk until it is placed (real_bg)."""
        t, at, out = 0.0, None, []
        for s in order:
            free = s.get('bg') and not real_bg
            tl = 0 if (at is None or free) else self.W.leg(at, s['w'])
            t += tl
            gain = 0
            q = self.Q.get(s['q'])
            if q is not None and s['kind'] == 'obj':
                gain = s.get('kills', 0) * self.kill_xp(lvl, s.get('mob') or q['l'], s.get('elite'))
                bonus = self.rested_share(gain, pool)
                gain, pool = gain + bonus, pool - bonus
            elif q is not None and s['kind'] == 'turn' and not s.get('high'):        # JOURNEY-34: hers pays him nothing
                gain = self.quest_xp(q, lvl)
            cur += gain
            while lvl < 60 and cur >= self.bars.get(lvl, 50000):
                cur -= self.bars.get(lvl, 50000)
                lvl += 1
            t += s['work']
            out.append({'t': t, 'travel': tl, 'lvl': lvl, 'gain': gain})
            if not free:
                at = s['w']
        return out, lvl, cur, pool

    def anchor_of(self, q, inlog, lq):
        if not inlog and q['start']:
            return q['start'][0]
        if not inlog and q.get('sitem'):                              # QUEST-36: where what drops it spawns
            return q['sitem']['spots'][0][0]
        if inlog:
            if lq and lq['complete'] and q['finish']:
                return q['finish'][0]
            if q['objs'] and q['objs'][0]['spots']:
                return q['objs'][0]['spots'][0][0]
            if q['finish']:
                return q['finish'][0]
        return None

    OPENS_BELOW = 5          # QUEST-28e: QUEST-15a's "at most i would do is 5 levels below where i am"
    OPENS_ABOVE = 3          # QUEST-28e: a next step he can take within 3 levels (JOURNEY-34a's)

    def opens_for_me(self, qid, lvl):
        """QUEST-28e (12-09, The State of the Mines out at 18, its Kobold Diggers paying nothing, and Moonbrook Espionage
        and Explosive Consultation with it: "are the follow ups apropriate level and experience for us? then yes we keep
        it and do it and pick it up"): whether a next step of a quest (a quest that needs it first) is one of the right
        level and experience for him at lvl: not done, offered within OPENS_ABOVE levels, at most OPENS_BELOW levels under
        him, its kills paying him (QUEST-28). Its own next steps only: a chain of quests that pay nothing to reach one far
        down never counts (Kobold Camp Cleanup at 9). A dungeon's or a class quest never counts (JOURNEY-01e, QUEST-29k)."""
        done = self.st.get('done') or ()
        for e in self.next_steps(qid):
            if e['id'] in done:
                continue
            el = e['l'] if (e['l'] or 0) > 0 else lvl
            if (not e['dungeon'] and not e.get('cls') and (e['r'] or 0) <= lvl + self.OPENS_ABOVE
                    and lvl - el <= self.OPENS_BELOW and not self.grey(e, lvl)):
                return True
        return False

    def next_steps(self, qid):
        """The quests that need this one first (the quest data's earlier steps: p1, pg)."""
        nxt = self.__dict__.get('next_of')
        if nxt is None:
            nxt = {}
            for e in self.raw:
                for pq in list(e['p1']) + list(e['pg']):
                    nxt.setdefault(int(pq), []).append(e)
            self.next_of = nxt
        return nxt.get(int(qid), ())

    DUE = True               # QUEST-28f: the journey for two keeps its own rules (JOURNEY-36)
    DUE_AHEAD = 10           # QUEST-28f: how many levels ahead a quest's kills are checked for paying nothing

    def due_quests(self, lvl, finished, inplan, log):
        """QUEST-28f (12-09, to "Should the plan always do a quest in your log before its kills stop paying you, even if
        that means coming back to a zone?": "only if the quest chain as a whole is relevent for rhe character, yes"): the
        quests in his log, not complete, whose kills pay him now and stop paying at a level ahead, {quest: that level}.
        Only a quest whose chain is right for him: no next step (a dungeon's or a class quest apart), or a next step of the
        right level and experience for him (QUEST-28e's test). Never a dungeon's, a class or a profession quest, one he
        dropped or holds as too hard, or one over his fight cap (JOURNEY-11a). Only quests in his log when the plan is
        made: one the plan picks up for later is weighed by the plan made when it is in his log."""
        out = {}
        real = self.st.get('log') or {}
        for qid, lq in log.items():
            q = self.Q.get(qid)
            if q is None or qid not in real or qid in finished or qid in inplan or (lq or {}).get('complete'):
                continue
            if q['dungeon'] or q.get('cls') or q.get('prof') or qid in self.dropped or self.too_hard.get(qid, 0) > lvl:
                continue
            if not self.ELITES and (q['elite'] or any(o.get('elite') for o in q['objs'])):
                continue
            if self.forced_why(q, lvl) != 'story' and not self.fights_ok(q, lvl):
                continue
            if self.grey(q, lvl, lq):
                continue                     # paying nothing already: QUEST-28, 28e decide
            steps = [e for e in self.next_steps(qid) if not e['dungeon'] and not e.get('cls')]
            if steps and not self.opens_for_me(qid, lvl):
                continue                     # its chain goes on to nothing right for him
            for at in range(lvl + 1, min(60, lvl + self.DUE_AHEAD) + 1):
                if self.grey(q, at, lq):
                    out[qid] = at
                    break
        return out

    @staticmethod
    def late(due, order, sim, lvl):
        """QUEST-28f: the due quests a visit leaves past their level: one whose objective the visit does at or past it, or
        one the visit does nothing of while taking him to it."""
        bad, did, before = set(), set(), lvl
        for x, r in zip(order, sim):
            q = x.get('q')
            if q in due and not x.get('pickOnly') and x['kind'] in ('obj', 'turn'):
                did.add(q)
                if x['kind'] == 'obj' and before >= due[q]:
                    bad.add(q)
            before = r['lvl']
        for q, at in due.items():
            if q not in did and before >= at:
                bad.add(q)
        return bad

    def grey(self, q, lvl, lq=None):
        """QUEST-28: the first objective (not done) whose mobs' lowest level pays him nothing (for an item every mob that
        drops it: the highest of their lowest levels), else None; an object's item apart."""
        key = (q['id'], lvl, lq is not None)
        if lq is None and key in self.memo_grey:
            return self.memo_grey[key]
        found = None
        if not (lq and lq['complete']):
            for o in q['objs']:
                if o['kind'] not in ('monster', 'item') or o.get('objects'):
                    continue
                if lq and self.done_in(lq, o['name']):
                    continue
                low = o.get('lvlMin') or o.get('lvl')
                # QUEST-28b (11-30, Among the Faithful's level-1 Wardrobe on a level-8 quest): a mob more than GREY_UNDER
                # under the quest's own level is no fight of it (a thing to look at, talk to or click)
                if low and q.get('l') and q['l'] - low > GREY_UNDER:
                    continue
                if low and not self.pays(lvl, low, self.is_elite(q, o)):
                    found = {'name': o['name'], 'lvl': low}
                    break
        if lq is None:
            self.memo_grey[key] = found
        return found

    def trip_secs(self, q):
        """A quest's own walk, giver to objectives to finisher in straight lines (QUEST-03's window, the same at any level)."""
        v = self.memo_trip.get(q['id'])
        if v is None:
            pts = [self.wpt(q['start'])]
            for o in q['objs']:
                pts.append(self.W.world(o['spots'][0][0], o['spots'][0][1], o['spots'][0][2]) if o['spots'] else None)
            pts.append(self.wpt(q['finish']))
            pts = [p for p in pts if p]
            v = 0.0
            for a, b in zip(pts, pts[1:]):
                v += self.W.dist(a, b) * PATH / RUN if a[0] == b[0] else 180
            self.memo_trip[q['id']] = v
        return v

    def level_rate(self, q, L, ref):
        """QUEST-03: what a quest pays him an hour at level L, its walk and work. Only what his own measures say changes
        with the level (a gap's seconds a kill and its experience, QuestieDB's experience by his turn-ins, a kill that pays
        nothing); what is not measured stays as at ref."""
        secs, xp = 2 * TALK + self.trip_secs(q), self.quest_xp(q, L) + self.gold_xp(self.gold_of(q), ref)
        for o in q['objs']:
            if o['kind'] not in ('monster', 'item'):
                secs += (o.get('count') or ITEMS) * OBJECT
                continue
            mob, elite, n = o.get('lvl') or q['l'], self.is_elite(q, o), self.count_of(o)
            secs += n * self.kill_secs(L, mob, elite)
            if not self.pays(L, mob, elite):
                continue
            r = self.measured_ratio(int(round(mob - L)), elite)
            xp += n * (r * (5 * L + 45) if r is not None else self.kill_xp(ref, mob, elite))
        return xp / max(1.0, secs)

    def in_window(self, q, lvl):
        """QUEST-03: a quest is done at the levels where it pays him most an hour: at lvl only when it pays at least
        WINDOW of its best over the levels it still gives him (before it is outgrown)."""
        key = (q['id'], lvl)
        v = self.memo_window.get(key)
        if v is None:
            top = min(60, (q['l'] or lvl) + OUTGROWN - 1)
            now = self.level_rate(q, lvl, lvl)
            best = max([now] + [self.level_rate(q, L, lvl) for L in range(lvl + 1, top + 1)])
            v = now >= WINDOW * best
            self.memo_window[key] = v
        return v

    # QUEST-17 (11-29: the story part, Auto only): each zone's big chains to their finale, Forever's new quests once
    def finale_level(self, fid):
        v = self.memo_level.get(fid)
        if v is None:
            q = self.Q.get(fid) or self.host.ask('Quest data', 'quest', fid)
            v = (q or {}).get('l') or 0
            self.memo_level[fid] = v
        return v

    def finale_title(self, fid):
        q = self.Q.get(fid)
        return q['n'] if q else str((self.host.ask('Quest data', 'quest', fid) or {}).get('n') or fid)

    def open_story(self, q, lvl):
        """QUEST-17c, 17f: the story of a quest still to experience: no character has finished its finale (the account's
        ledger), and he has not outgrown the finale (his level inside its full-experience window, QUEST-17e). An
        outgrown story is a leftover for the next character."""
        for s in q.get('stories') or []:
            f = s['finale']
            if f in self.done_any:
                continue
            fl = self.finale_level(f)
            if fl and lvl - fl <= self.full_window:
                return s
        return None

    def forced_why(self, q, lvl):
        """Why a quest is taken whatever it pays: 'prof' (QUEST-14a), 'story' (QUEST-17: a step of a story to
        experience), 'new' (QUEST-17g: Forever's new quest none of his characters has finished, its level inside his
        full-experience window); else None."""
        if q.get('prof'):
            return 'prof'
        if q.get('stories') and self.open_story(q, lvl):
            return 'story'
        # QUEST-17g: "only while it is right for his level": within his full-experience window below him and no more than
        # NEW_ABOVE over him (11-30: a level 60 Legacy Reward was taken whatever it paid at level 5)
        ql = q['l'] if q['l'] > 0 else lvl
        if q.get('new') and q['id'] not in self.done_any and -NEW_ABOVE <= lvl - ql <= self.full_window:
            return 'new'
        # JOURNEY-17 (11-30: "in a starting zone, i want to do ALL the quests. not just some, ALL."): a starting zone's
        # quest is taken whatever it pays and whenever it opens (QUEST-03's best-level window gives way; the game's gate,
        # the fight cap and being outgrown still count)
        if q['start'] and q['start'][0] in getattr(self, 'start_maps', ()):
            return 'start'
        if self.in_focus(q):                                                       # JOURNEY-33
            return 'focus'
        # JOURNEY-20g (12-13, Look To The Stars: "simply get a bronze tube and turn it in for 2K experience. why has this
        # NEVER been done on my characters"): a quest that asks only for things bought, at a vendor on its own maps or at
        # the house (JOURNEY-38a), is taken whenever the game offers it (QUEST-03's best-level window gives way, as for a
        # starting zone's)
        if q.get('bought'):
            return 'bought'
        return None

    def doable_now(self, lvl, finished, inplan, log, soon=None):
        """The quests he can do now; `soon` (a list) gets those only their best-level window holds back (JOURNEY-29)."""
        out = []
        for q in self.raw:
            qid = q['id']
            if qid in finished or qid in inplan or q['dungeon']:
                continue
            if qid in self.dropped or self.too_hard.get(qid, 0) > lvl:
                continue                     # JOURNEY-15 his Drop; JOURNEY-30 too hard until the level he picked
            inlog = qid in log
            # QUEST-29k (12-07: "from now on just work in class quests as picking them up. i'll do them on my own"): a class
            # quest is only picked up where a stop of the plan passes its giver (JOURNEY-29's for later, JOURNEY-24's
            # clump); its work and its turn-in are his, from its Class Quest row in the game, never the plan's
            if q.get('cls') and not q.get('prof'):
                if not inlog and soon is not None and q['r'] <= lvl and self.prereq_ok(q, finished, log):
                    soon.append(q)
                continue
            if not self.ELITES and (q['elite'] or any(o.get('elite') for o in q['objs'])):
                continue                     # the journey for two keeps an elite's quest out (11-28)
            prof = q.get('prof')
            why = self.forced_why(q, lvl)
            if not inlog:
                if q['r'] > lvl or not self.prereq_ok(q, finished, log):
                    continue
                if prof:
                    if q['l'] > lvl:         # QUEST-14a: whatever it pays, under the 5-level line too, never over his level
                        continue
                elif why == 'story':
                    if not self.fights_ok(q, lvl):    # QUEST-17: its finale inside his window, every step, low ones too
                        continue
                elif lvl - q['l'] >= OUTGROWN or not self.fights_ok(q, lvl):
                    continue                  # JOURNEY-11 (11-29): the fight cap, not the quest's level
            opener = False
            if not prof and self.grey(q, lvl, log.get(qid) if inlog else None):
                opener = self.opens_for_me(qid, lvl)          # QUEST-28e: kept when it opens a quest right for him
                if not opener:
                    continue                 # QUEST-28: its kills pay him nothing, whatever else would take it
            if inlog and not prof and why != 'story' and not (log.get(qid) or {}).get('complete')                     and not self.fights_ok(q, lvl):
                continue                     # JOURNEY-11a (11-30): in his log, over his cap: its work waits for his level
            if not inlog and not why and not opener and not self.in_window(q, lvl):
                if soon is not None:
                    soon.append(q)           # JOURNEY-29: picked up for later when its giver stands by a stop
                continue                     # QUEST-03: not yet (or no longer) in its best-level window
            out.append((q, inlog))
        return out

    def guard(self, order, chosen, lvl, cur, pool):
        """QUEST-17b, 17e: the finale is never outgrown: a visit that turns in a story's finale holds back its side quests,
        the least a minute first, while his projected level at the finale would be past its full-experience window."""
        held = []
        for c in [c for c in chosen if c['why'] == 'story']:
            s = self.open_story(c['q'], lvl)
            fid = s and s['finale']
            if not fid or not any(x['q'] == fid and x['kind'] == 'turn' for x in order):
                continue                     # its finale is another visit's: guarded there (QUEST-17f, the map's story)
            limit = self.finale_level(fid) + self.full_window
            while True:
                sim, _, _, _ = self.simulate(order, lvl, cur, pool)
                at, before = lvl, lvl
                for x, r in zip(order, sim):
                    if x['q'] == fid and x['kind'] == 'turn':
                        at = before
                        break
                    before = r['lvl']
                side = [d for d in chosen if not d['why']]
                if at <= limit or not side:
                    break
                worst = min(side, key=lambda d: d['rate'])
                chosen.remove(worst)
                order = [x for x in order if x['q'] != worst['q']['id']]
                held.append({'q': worst['q']['id'], 'title': worst['q']['n'],
                             'why': 'would outgrow %s (level %d) before it' % (self.finale_title(fid), limit - self.full_window)})
        return order, chosen, held

    def offers_from(self, here, lvl, finished, inplan, log, pool=0.0, cur=0, floor=0, due=None):
        due = due or {}
        byzone, soon, soonby = {}, [], {}
        for q, inlog in self.doable_now(lvl, finished, inplan, log, soon):
            m = self.anchor_of(q, inlog, log.get(q['id']))
            if m and m in self.W.bounds and m not in CAPITALS and m not in self.skip_zones:      # JOURNEY-33a
                byzone.setdefault(m, []).append((q, inlog))
        for q in soon:
            if self.skip_crumb(q, lvl):
                continue                      # JOURNEY-37: never picked up for later
            m = self.anchor_of(q, False, None)
            if m and m in byzone:
                soonby.setdefault(m, []).append(q)
        offers = []
        chain = getattr(self, 'chain', set())
        for m, items in byzone.items():
            order, rates, chosen, later = [], [], [], []
            own, crumbs = [], []                                          # JOURNEY-36b, JOURNEY-37: after the rest
            # JOURNEY-23: a zone with a chain open follows its chains: every chain quest open there is taken, whatever it
            # pays; JOURNEY-25: its side quests only on the chain path (the chains laid first, the side quests after)
            chain_here = any(q['id'] in chain for q, _ in items)

            def first(it):
                lead = 0 if (it[0]['id'] in chain or it[0]['id'] in due or self.forced_why(it[0], lvl)) else 1
                return (lead,) + tuple(self.order_key(it[0], it[1]))
            for q, inlog in sorted(items, key=first if chain_here else (lambda it: self.order_key(it[0], it[1]))):
                if self.skip_crumb(q, lvl):
                    crumbs.append((q, inlog))
                    continue
                if self.own(q):
                    own.append((q, inlog))
                    continue
                st = self.stops_for(q, here, inlog, log, lvl)
                if not st:
                    continue
                if any(self.shut_zone(s.get('map'), floor) for s in st):
                    continue                  # JOURNEY-31: never back into a lower zone, for any of its steps
                # JOURNEY-32 (12-02, a plan from Stormwind at 24: Kharanos for Search for Incendicite, its ore in the
                # Wetlands, back to Kharanos to turn it in, then Redridge, then the Wetlands for ten hours): a quest taken
                # at a giver whose work is in another zone is no part of the giver zone's visit: it is picked up there only
                # on the way (JOURNEY-24) and done with the visit of the zone its work is in
                if not inlog and not q.get('dungeon') and any(x['kind'] == 'obj' and x.get('map') and x['map'] != m
                                                              for x in st):
                    later.append((q, inlog, st))
                    continue
                base = self.total(order, here) if order else 0
                trial, c = self.insert_quest(order, st, here)
                kx = sum(s.get('kills', 0) * self.kill_xp(lvl, s.get('mob') or q['l'], s.get('elite'))
                         for s in st if s['kind'] == 'obj')
                g = self.quest_xp(q, lvl) + kx + self.rested_share(kx, pool)             # QUEST-12c
                v = g + self.gold_xp(self.gold_of(q), lvl)                               # QUEST-03: its gold
                rate = v / max(30, c - base) * 3600
                why = self.forced_why(q, lvl)                                             # QUEST-14a, 17, 17g; JOURNEY-17
                if not why and q['id'] in due:
                    why = 'due'                                                           # QUEST-28f: before it pays nothing
                if chain_here:
                    if not why and q['id'] in chain:
                        why = 'chain'
                    if why:
                        take = True
                    else:
                        walk = (c - base) - sum(x.get('work', 0) for x in st)             # JOURNEY-25: the detour alone
                        take = walk <= SIDE_DETOUR
                        if not take:
                            later.append((q, inlog, st))
                else:
                    take = bool(why) or not rates or rate >= SHARE * statistics.median(rates)
                    if not take:
                        later.append((q, inlog, st))      # JOURNEY-30: still picked up when he stands by its giver
                if take:
                    order = trial
                    chosen.append({'q': q, 'why': why, 'rate': rate, 'g': g, 'v': v})
                    if not why:
                        rates.append(rate)
            # JOURNEY-36b (12-04, "yes to all your recommendations": for two, "mix in each one's own quests when they add at
            # most 3 minutes to the path, the same limit dungeon pickups use. Most of the speed comes back, and you stay
            # together."): together, each one's own quest is put into the visit both make where it adds least, and kept
            # only when that adds at most OWN_ADD (JOURNEY-01e's measure: the visit's time with it less without); never a
            # visit of its own
            for q, inlog in (own if order else ()):
                st = self.stops_for(q, here, inlog, log, lvl)
                if not st or any(self.shut_zone(s.get('map'), floor) for s in st):                # JOURNEY-31
                    continue
                base = self.total(order, here)
                trial, _ = self.insert_quest(order, st, here)
                if self.total(trial, here) - base > self.OWN_ADD:
                    continue
                kx = sum(s.get('kills', 0) * self.kill_xp(lvl, s.get('mob') or q['l'], s.get('elite'))
                         for s in st if s['kind'] == 'obj')
                g = self.quest_xp(q, lvl) + kx + self.rested_share(kx, pool)
                order = trial
                chosen.append({'q': q, 'why': 'own', 'rate': 0.0, 'g': g, 'v': g + self.gold_xp(self.gold_of(q), lvl)})
            # JOURNEY-24 (his: "when this occurs you have to get ALLLLLLll the quests in the area, at once"): a side quest
            # whose giver stands within CLUMP yd of a pickup of the visit is picked up there too; not on the way, it waits
            # in his log for a later visit that passes it. JOURNEY-29 (11-30 later: "why didn't we pick up Red Leather
            # Bandanas from Scout Galiaan? i manually had to pick it up just now"): by a turn-in of the visit, or where he
            # starts it, too; and the zone's quests only their best level holds back (QUEST-03) are picked up the same way
            carried = len(log) + sum(1 for x in order if x['kind'] == 'pick') - sum(1 for x in order if x['kind'] == 'turn')
            cands = [(q, st) for q, inlog, st in later if not inlog]
            for q in soonby.get(m, ()):
                st = self.stops_for(q, here, False, log, lvl)
                if st and not any(self.shut_zone(s.get('map'), floor) for s in st):            # JOURNEY-31
                    cands.append((q, st))
            taken = {x['q'] for x in order}
            for q, st in cands:
                if st[0]['kind'] != 'pick' or carried >= self.log_room or q['id'] in taken:
                    continue
                pk = st[0]
                if here and here[0] == pk['w'][0] and self.W.dist(here, pk['w']) <= CLUMP:
                    # JOURNEY-34j: after the visit's own pickups and turn-ins standing there (a breadcrumb's turn-in
                    # before the quest it leads to: Mountaineer Stormpike's Task, then Stormpike's Order)
                    i = 0
                    while i < len(order) and order[i]['kind'] in ('pick', 'turn') and order[i]['w'][0] == pk['w'][0] \
                            and self.W.dist(order[i]['w'], pk['w']) <= CLUMP:
                        i += 1
                    order = order[:i] + [dict(pk, pickOnly=True)] + order[i:]
                    carried += 1
                    taken.add(q['id'])
                    continue
                for i, x in enumerate(order):
                    if x['kind'] in ('pick', 'turn') and not x.get('pickOnly') and x['w'][0] == pk['w'][0] \
                            and self.W.dist(x['w'], pk['w']) <= CLUMP:
                        order = order[:i + 1] + [dict(pk, pickOnly=True)] + order[i + 1:]
                        carried += 1
                        taken.add(q['id'])
                        break
            for q, inlog in (crumbs if order else ()):                       # JOURNEY-37: only where it is free
                if not inlog and carried >= self.log_room:
                    continue
                trial = self.free_crumb(order, self.stops_for(q, here, inlog, log, lvl), q.get('bf'))
                if trial is None:
                    continue
                g = self.quest_xp(q, lvl)
                order = trial
                chosen.append({'q': q, 'why': 'crumb', 'rate': 0.0, 'g': g, 'v': g + self.gold_xp(self.gold_of(q), lvl)})
            held = []
            if any(c['why'] == 'story' for c in chosen):
                order, chosen, held = self.guard(order, chosen, lvl, cur, pool)
            if order:
                secs = self.total(order, here)
                worth = sum(c['v'] for c in chosen)
                offers.append({'score': worth / max(60, secs) * 3600, 'm': m, 'order': order,
                               'xp': sum(c['g'] for c in chosen), 'secs': secs, 'cont': self.W.bounds[m][0], 'held': held,
                               'chain': sum(1 for c in chosen if c['why'] == 'chain' or c['q']['id'] in chain)})
            # QUEST-28f: a visit of the zone's quests due first (the soonest level they stop paying at), for when the zone's
            # whole visit would reach that level before them; weighed only then (run)
            mine = [(q, inlog) for q, inlog in items if q['id'] in due]
            if mine:
                first_at = min(due[q['id']] for q, _ in mine)
                alone, gain, worth = [], 0.0, 0.0
                for q, inlog in mine:
                    st = due[q['id']] == first_at and self.stops_for(q, here, inlog, log, lvl)
                    if not st or any(self.shut_zone(x.get('map'), floor) for x in st):
                        continue                                                  # JOURNEY-31 stands
                    alone, _ = self.insert_quest(alone, st, here)
                    kx = sum(s.get('kills', 0) * self.kill_xp(lvl, s.get('mob') or q['l'], s.get('elite'))
                             for s in st if s['kind'] == 'obj')
                    g = self.quest_xp(q, lvl) + kx + self.rested_share(kx, pool)
                    gain += g
                    worth += g + self.gold_xp(self.gold_of(q), lvl)
                if alone:
                    secs = self.total(alone, here)
                    offers.append({'score': worth / max(60, secs) * 3600, 'm': m, 'order': [dict(x, due=True) for x in alone],
                                   'xp': gain, 'secs': secs, 'cont': self.W.bounds[m][0], 'held': [], 'chain': 0,
                                   'dueOnly': True})
            # JOURNEY-41 (12-15, Sparkwright in Ironforge with four Wetlands quests ready to turn in, about 7k experience, the
            # plan Duskwood's: "should the plan fly you to the Wetlands first for those 4 ready turn-ins?" "yes"): a stop of
            # the zone's ready turn-ins alone; weighed in run against the best visit an hour
            ready = [(q, inlog) for q, inlog in items if inlog and (log.get(q['id']) or {}).get('complete')]
            alone, gain, worth = [], 0.0, 0.0
            for q, inlog in ready:
                st = self.stops_for(q, here, inlog, log, lvl)
                if not st or any(x['kind'] != 'turn' for x in st) or any(self.shut_zone(x.get('map'), floor) for x in st):
                    continue                                                      # JOURNEY-31 stands
                alone, _ = self.insert_quest(alone, st, here)
                g = self.quest_xp(q, lvl)
                gain += g
                worth += g + self.gold_xp(self.gold_of(q), lvl)
            if alone:
                secs = self.total(alone, here)
                offers.append({'score': worth / max(60, secs) * 3600, 'm': m, 'order': alone, 'xp': gain, 'secs': secs,
                               'cont': self.W.bounds[m][0], 'held': [], 'chain': 0, 'readyOnly': True})
        return offers

    def to_target(self, lvl, cur):
        return sum(self.bars.get(lv, 50000) for lv in range(lvl, self.target)) - cur

    def learn_flights(self, order, m, known):
        added = []
        for f in self.fms:
            if not f['node'] or f['node'] in known or not f['w'] or f['map'] != m:
                continue
            best = None
            for i, s in enumerate(order):
                if s['w'][0] == f['w'][0]:
                    d = self.W.dist(s['w'], f['w'])
                    if d <= LEARN_NEAR and (best is None or d < best[0]):
                        best = (d, i)
            if best is None:
                continue
            order.insert(best[1] + 1, {'q': -1, 'kind': 'learn', 'w': f['w'], 'work': TALK, 'title': 'the flight path',
                                       'who': f['name'], 'npc': f['npc'], 'node': f['node'], 'map': m})
            known.add(f['node'])
            added.append(f['node'])
        return added

    @staticmethod
    def zone_first(offers, big, cur_map):
        """JOURNEY-12 (11-30: "you are having her leave the zone she's in where there are still plenty of quests. stop doing
        that"): while the zone he is in has quests worth anything left, it is the visit, however small; another zone comes
        in only when it pays ZONE_GAIN (25%) more an hour than the best the zone he is in still pays."""
        here = [o for o in offers if o['m'] == cur_map and o['score'] > 0]
        if not here:
            return big
        best = max(o['score'] for o in here)
        return here + [o for o in big if o['m'] != cur_map and o['score'] >= ZONE_GAIN * best]

    def start_point(self):
        st = self.st
        if st.get('map') and st.get('x') is not None:
            w = self.W.world(st['map'], st['x'], st['y'])
            if w:
                return w, int(st['map'])
        if st.get('map') and int(st['map']) in self.W.bounds:
            return self.W.world(st['map'], 50, 50), int(st['map'])
        # DATA-23 (11-30 later: "Not planned: ValueError: no position for this character yet", Farstride on map 1463 in
        # Elwynn Forest, a map no box is known for): his place on the zone map above it, as the game read it; else the
        # zone he is in, by its name, at its middle
        if st.get('zmap') and st.get('zx') is not None:
            w = self.W.world(st['zmap'], st['zx'], st['zy'])
            if w:
                return w, int(st['zmap'])
        name = st.get('zone')
        if name:
            for mid, mname in self.mapname.items():
                if mname == name and mid in self.W.bounds:
                    return self.W.world(mid, 50, 50), mid
        return None, None

    def run(self):
        W = self.W
        here, here_map = self.start_point()
        if here is None:
            raise ValueError('no position for this character yet')
        known = set(self.st['known'])
        W.set_known(known)
        xp = int(self.st['xp'] or 0)
        start = {'t': 0.0, 'lvl': self.level, 'cur': xp, 'here': here, 'map': here_map, 'floor': zone_floor(here_map) or zone_floor(self.st.get('zmap')),
                 'finished': set(self.st['done']), 'inplan': set(),
                 'log': dict(self.st['log']), 'known': set(known), 'path': [], 'gained': 0.0,
                 'pool': float(self.st.get('rested') or 0), 'held': []}
        beam, done_states = [start], []
        for _ in range(DEPTH):
            children = []
            for st in beam:
                W.set_known(st['known'])
                due = self.due_quests(st['lvl'], st['finished'], st['inplan'], st['log']) if self.DUE else {}
                offers = self.offers_from(st['here'], st['lvl'], st['finished'], st['inplan'], st['log'], st['pool'],
                                          st['cur'], floor=st.get('floor', 0), due=due)
                alone = [o for o in offers if o.get('dueOnly')]                 # QUEST-28f: weighed last
                ready = [o for o in offers if o.get('readyOnly')]               # JOURNEY-41
                offers = [o for o in offers if not o.get('dueOnly') and not o.get('readyOnly')]
                if not offers and not alone:
                    continue
                # JOURNEY-17b (11-30: Legacy Rewards and a Special Gift, worth nothing to him, made visits of their own
                # across the world once his zone had nothing open): a visit worth nothing is no visit. Weighed before the
                # zone he is held to (11-30 later: a worthless offer in his home zone emptied the plan: "no quest to plan")
                offers = [o for o in offers if o['score'] > 0]
                if not offers and not alone:
                    continue
                every = offers
                home = [o for o in offers if self.focus and o['m'] == self.focus]          # JOURNEY-33: his pick first
                home = home or [o for o in offers if o['m'] == self.home_start]           # JOURNEY-17: ALL of it first
                stay = [o for o in offers if o['m'] == st.get('map') and o.get('chain')]
                if home:
                    offers = home
                elif stay:                    # JOURNEY-23: a zone's chains to their end before another zone
                    offers = stay
                big = [o for o in offers if o['xp'] >= VISIT_SHARE * self.bars.get(st['lvl'], 30000)] or offers
                big = self.zone_first(offers, big, st.get('map'))                   # JOURNEY-12: the zone he is in
                same = [o for o in big if o['cont'] == st['here'][0]]
                if same and len(same) < len(big):                 # JOURNEY-12: across the sea only for 25% more an hour
                    best_same = max(o['score'] for o in same)
                    big = same + [o for o in big if o['cont'] != st['here'][0] and o['score'] >= OTHER_CONTINENT * best_same]
                picked = sorted(big, key=lambda o: -o['score'])[:BRANCH]
                # JOURNEY-41: another zone's ready turn-ins, a stop before the visit, where they pay more an hour than the
                # best visit picked (JOURNEY-12's 25% more while the zone he is in holds him, across the sea 25% more);
                # never past a zone his pick or his start holds him to (JOURNEY-33, 17), nor a chain to its end (23)
                if picked and ready and not home and not stay:
                    top = max(o['score'] for o in picked)
                    for o in ready:
                        need = top * (ZONE_GAIN if any(p['m'] == st.get('map') for p in picked) else 1.0)
                        if o['cont'] != st['here'][0]:
                            need = max(need, OTHER_CONTINENT * top)
                        if o['m'] != st.get('map') and o['score'] > need:
                            picked.append(o)
                # QUEST-28f: a zone holding him (JOURNEY-12's zone he is in while it has quests, 17, 23, 33) holds him;
                # leaving it, a quest of his log due before its kills stop paying is done first, back in its zone if need
                # be, where a visit from here does its work in time (never a lower zone: JOURNEY-31)
                held = bool(home) or bool(stay) or any(o['m'] == st.get('map') and o['score'] > 0 for o in offers)
                force = {} if held else due
                if force:
                    can = set()
                    for o in every + alone:
                        mine = {x['q'] for x in o['order'] if x['q'] in force and not x.get('pickOnly')} - can
                        if mine:
                            sim, _, _, _ = self.simulate(o['order'], st['lvl'], st['cur'], st['pool'])
                            can |= mine - self.late({q: force[q] for q in mine}, o['order'], sim, st['lvl'])
                    force = {q: at for q, at in force.items() if q in can}
                if force:
                    seen = {id(o) for o in picked}
                    picked += [o for o in every if id(o) not in seen
                               and any(x['q'] in force and not x.get('pickOnly') for x in o['order'])]

                def child(o):
                    sim, l2, c2, p2 = self.simulate(o['order'], st['lvl'], st['cur'], st['pool'])
                    fin = st['finished'] | {x['q'] for x in o['order'] if x['kind'] == 'turn'}
                    held_up = {x['q'] for x in o['order'] if x.get('pickOnly')}                # JOURNEY-24: in his log now
                    log2 = {k: v for k, v in st['log'].items() if k not in fin}
                    for qid in held_up:
                        log2[qid] = {'complete': False, 'objs': [], 'left': 1.0, 'title': self.Q[qid]['n'] if qid in self.Q else ''}
                    stop = o.get('readyOnly')                         # JOURNEY-41: a stop, not the zone he quests in
                    ch = {'t': st['t'] + o['secs'], 'lvl': l2, 'cur': c2, 'here': o['order'][-1]['w'],
                          'map': st.get('map') if stop else o['m'],
                          'floor': st.get('floor', 0) if stop else max(st.get('floor', 0), zone_floor(o['m'])),  # JOURNEY-31
                          'finished': fin,
                          'inplan': st['inplan'] | {x['q'] for x in o['order'] if not x.get('pickOnly')},
                          'log': log2,
                          'known': st['known'] | self.zone_fms.get(o['m'], set()), 'path': st['path'] + [(o['m'], o['order'])],
                          'gained': st['gained'] + sum(r['gain'] for r in sim), 'pool': p2,
                          'held': st['held'] + o['held']}
                    return ch, bool(force) and bool(self.late(force, o['order'], sim, st['lvl']))
                kids = [child(o) for o in picked]
                if force and all(bad for _, bad in kids):
                    kids += [child(o) for o in alone]          # QUEST-28f: back for the quests due first alone
                # QUEST-28f: a visit leaving a due quest past its level is dropped while another visit keeps it
                if any(not bad for _, bad in kids):
                    kids = [k for k in kids if not k[1]]
                for ch, _ in kids:
                    (done_states if ch['lvl'] >= self.target else children).append(ch)
            if not children:
                break
            for ch in children:
                rate = ch['gained'] / max(600, ch['t'])
                ch['proj'] = ch['t'] + self.to_target(ch['lvl'], ch['cur']) / max(rate, 1e-6)
            beam = sorted(children, key=lambda c: c['proj'])[:BEAM]
            if done_states and min(d['t'] for d in done_states) <= beam[0]['proj']:
                break
        best = min(done_states, key=lambda d: d['t']) if done_states else (beam[0] if beam[0]['path'] else None)
        if best is None:
            raise ValueError('no quest to plan for this character')
        j = self.lay_out(best, here, here_map, known, xp)
        if self.focus:
            # JOURNEY-33: the level his zone opens more at, past this plan (the game asks a new plan there)
            fin = best['finished'] | best['inplan'] | set(self.st['done'])
            later = [q['r'] for q in self.raw if self.in_focus(q) and q['id'] not in fin and (q['r'] or 0) > best['lvl']]
            j['focus'] = {'map': self.focus, 'zone': self.mapname.get(self.focus), 'next': min(later) if later else None}
        return j

    # ------------------------------------------------------------------------------------------- JOURNEY-01: dungeons
    def _class_ok(self, cls):
        mine = str(self.st.get('class') or '')
        if not cls or not mine:
            return True
        return mine in cls if isinstance(cls, list) else cls == mine

    def _offered(self, e, finished, log, lvl):
        return (e['id'] not in finished and e['id'] not in log and e['r'] <= lvl and self.prereq_ok(e, finished, log)
                and not self.grey(e, lvl))

    def _open_step(self, e, finished, log, lvl):
        """QUEST-10h: the earlier step of a dungeon quest that is next for him (one in his log, or one offered now with a
        giver in the world), or None."""
        ask = self.host.ask
        ids = []
        chain = ask('Dungeon data', 'chain', e['id']) or []
        for i in chain:
            if i not in finished:
                ids.append(i)
                break
        ids += [p for p in e['pg'] if p not in finished]
        if e['p1'] and not any(p in finished for p in e['p1']):
            ids += list(e['p1'])
        for i in ids:
            if i in log:
                return self.Q.get(i) or self._load(i)
        for i in ids:
            p = self.Q.get(i) or self._load(i)
            if p and not p['dungeon'] and p['start'] and p['start'][0] in self.W.bounds and self._offered(p, finished, log, lvl):
                return p
        return None

    def _load(self, qid):
        q = self.host.ask('Quest data', 'quest', qid)
        if not q or not self.host.ask('Quest data', 'fits', qid, self.st['raceId'], self.st['classId']):
            return None
        e = self._entry(qid, q)
        self.Q[e['id']] = e
        return e

    def dungeon_plan(self, finished, log, path_quests, path_maps):
        """JOURNEY-01: the dungeon that fits his plan's levels (his side's, its range over them) with the most quests he
        can carry into it on the way: its quests in his log, the ones he can pick up now from a giver on a map the plan
        visits, the earlier step each other one waits on (on such a map, or a step the plan does). The run is no step of
        the solo journey (11-29: "i want to do these with lenna mostly in partner mode"): Dungeons' ready note keeps it in
        the list, and Party runs it. {name, ent, quests, extras = {map: [{q, stops, then, after}]}}."""
        ask = self.host.ask
        side, lvl = self.st['side'], self.target
        here = self.start_point()[0]
        best = None
        for name in ask('Dungeon data', 'names') or []:
            d = ask('Dungeon data', 'dungeon', name)
            ent = _values(d.get('ent')) if d else []
            if len(ent) < 3 or _int(ent[0]) not in self.W.bounds:
                continue
            if not ((d.get('lo') or 0) <= self.target and self.level <= (d.get('hi') or 60)):
                continue
            if CAPITAL_SIDE.get(_int(ent[0])) not in (None, side):
                continue
            carried, picks, steps = [], [], []
            for jq in _values(d.get('quests')):
                qid = _int(jq.get('id'))
                if not qid or qid in finished or (jq.get('side') and jq['side'] != side) or not self._class_ok(jq.get('cls')):
                    continue
                e = self.Q.get(qid) or self._load(qid)
                if not e:
                    continue
                if qid in log:
                    carried.append(e)
                    continue
                if jq.get('crumb') or self.crumb(e):
                    continue                  # JOURNEY-37, JOURNEY-08c: a dungeon's breadcrumb is never picked up for it
                inside = not (e['start'] and e['start'][0] in self.W.bounds and e['start'][0] != d.get('map'))
                if inside:
                    continue
                if self._offered(e, finished, log, lvl):
                    if e['start'][0] in path_maps:                            # on the way, never a trip of its own
                        picks.append(e)
                elif not self.grey(e, lvl):
                    # JOURNEY-01e (12-02, "keep dungeon quests separate ... travel for like 20 minutes just to pick up a
                    # dungeon quest is entirely not worth it"): an earlier step counts only when the plan does it anyway;
                    # it is never a quest of its own for the dungeon's sake
                    p = self._open_step(e, finished, log, lvl)
                    if p and p['id'] in path_quests:
                        steps.append((p, e))
            n = len(carried) + len(picks) + len(steps)
            ew = self.W.world(_int(ent[0]), float(ent[1]), float(ent[2]))
            key = (bool(here and ew and ew[0] == here[0]), n, -(d.get('lo') or 0))    # JOURNEY-12: his continent first
            if n and (best is None or key > best[0]):
                best = (key, name, d, ent, carried, picks, steps)
        if not best:
            return None
        _, name, d, ent, carried, picks, steps = best
        extras = {}

        def pick_stop(e):
            return {'q': e['id'], 'kind': 'pick', 'w': self.wpt(e['start']), 'work': TALK, 'title': e['n'],
                    'who': e['start'][3], 'npc': e['start'][4], 'map': e['start'][0], 'dungeon': name,
                    'elite': e['elite'] and self.ELITES, 'after': None}
        for e in picks:
            extras.setdefault(e['start'][0], []).append({'q': e['id'], 'stops': [pick_stop(e)]})
        quests = carried + picks
        for p, e in steps:
            # JOURNEY-28: the dungeon quest is picked up right after this step's turn-in only when that step is the
            # last it waits on (11-30 later: Destruction in Deadmines after Murloc Gills, eight steps early); else the
            # step is done on the way and the dungeon quest waits for its own chain
            direct = p['id'] in e['p1'] or (e['pg'] and p['id'] in e['pg']
                                           and all(x == p['id'] or x in finished for x in e['pg']))
            then = dict(pick_stop(e), after=p['id']) if direct else None
            if then:                                   # the plan does the earlier step: the pickup after its turn-in
                extras.setdefault('after', []).append({'q': e['id'], 'after': p['id'], 'then': then})
                quests.append(e)
        return {'name': name, 'ent': (int(ent[0]), float(ent[1]), float(ent[2])), 'quests': [e['id'] for e in quests],
                'carried': len(carried), 'extras': extras, 'lo': d.get('lo'), 'hi': d.get('hi')}

    def _level_ok(self, e, lvl):
        """JOURNEY-01d: whether every quest an extra picks up is offered at this level."""
        ids = [st['q'] for st in e.get('stops') or [] if st.get('kind') == 'pick']
        if e.get('then'):
            ids.append(e['then']['q'])
        for qid in ids:
            q = self.Q.get(qid)
            if q and (q.get('r') or 0) > lvl:
                return False
        return True

    DUNGEON_ADD = 180         # JOURNEY-01e: s a dungeon's pickup may add to the visit it is taken in (a local one)

    def _take_extras(self, order, entries, here):
        """A dungeon's pickups put into a visit's order where they add least; a pickup that waits on an earlier step goes
        right after its turn-in. JOURNEY-01e: one that adds more than DUNGEON_ADD to the visit is left out."""
        for e in entries:
            base = self.total(order, here)
            trial = list(order)
            if e.get('stops'):
                trial, _ = self.insert_quest(trial, e['stops'], here)
            if e.get('then'):
                at = [i for i, s in enumerate(trial) if s['q'] == e['after'] and s['kind'] == 'turn']
                trial.insert(at[-1] + 1 if at else len(trial), e['then'])
            if self.total(trial, here) - base <= self.DUNGEON_ADD:
                order = trial
        return order

    def stories_of(self, journey):
        """QUEST-17: the stories the journey plays, each finale with its title and whether the plan turns it in."""
        out, seen = [], set()
        turned = {s.get('q') for v in journey for s in v['steps'] if s['kind'] == 'turn'}
        for v in journey:
            for s in v['steps']:
                q = self.Q.get(s.get('q'))
                st = q and s['kind'] == 'pick' and s.get('story') and self.open_story(q, s['lvl'])
                if st and st['finale'] not in seen:
                    seen.add(st['finale'])
                    out.append({'finale': st['finale'], 'title': s['story'], 'level': self.finale_level(st['finale']),
                                'finished': st['finale'] in turned})
        return out

    # --------------------------------------------------------------------------------------------- laying it out
    def nearest_area(self, s, before):
        """QUEST-27b (12-03, his pick "3.A.": Duskwood, a background step led across the map to where most of it spawns
        while quests and a turn-in waited where he stood): the spawn area of a background objective nearest the step
        before it, on its map: a spot with at least AREA_SHARE of the busiest spot's spawns. The step itself when
        nothing comes before it or no spot is known."""
        spots = [p for p in (s.get('bgSpots') or []) if p[0] == s.get('map')]
        if not spots or not before or not before.get('w'):
            return s
        top = max(p[3] for p in spots)
        best = None
        for p in spots:
            if p[3] < top * AREA_SHARE:
                continue
            w = self.W.world(p[0], p[1], p[2])
            if not w:
                continue
            d = self.W.dist(w, before['w'])
            if best is None or d < best[0]:
                best = (d, w, p)
        if not best:
            return s
        s = dict(s)
        s['w'] = best[1]
        if len(best[2]) > 4 and best[2][4]:
            s['mobName'] = best[2][4]
        return s

    def place_background(self, order):
        """JOURNEY-01a: a background objective's step goes after the visit's first stay on its map after its pickup
        (never on that map: where its turn-in is, else at the end), at its spawn area nearest the step before it
        (QUEST-27b), and its turn-in after it."""
        out = [s for s in order if not s.get('bg')]
        for s in [s for s in order if s.get('bg')]:
            q = s['q']
            ip = max([i for i, x in enumerate(out) if x['q'] == q and x['kind'] == 'pick'] or [-1])
            after = ip
            on = after >= 0 and out[after].get('map') == s['map']
            if not on:
                for i in range(ip + 1, len(out)):
                    if out[i].get('map') == s['map']:
                        after, on = i, True
                        break
            turn = [i for i, x in enumerate(out) if x['q'] == q and x['kind'] == 'turn' and i > ip]
            if on:
                while after + 1 < len(out) and out[after + 1].get('map') == s['map']:
                    after += 1
                pos = after + 1
            else:
                pos = turn[0] if turn else len(out)
            early = self.band_pos(out, s, ip)                          # JOURNEY-20c: with its cluster
            if early is not None and early < pos:
                pos = early
            s = dict(s)
            s['placed'] = True
            # JOURNEY-28: the turn-in never moves past a pickup that waits on it; the objective goes before it then
            waited = turn and any(out[turn[0]]['q'] in self.needs_first(x) for x in out[turn[0] + 1:pos])
            if turn and turn[0] < pos and waited:
                at = turn[0]
            elif turn and turn[0] < pos:
                at = pos - 1                                          # the turn-in comes out from before it
            else:
                at = pos
            rest = [x for i, x in enumerate(out) if not (turn and turn[0] < pos and not waited and i == turn[0])]
            s = self.nearest_area(s, rest[at - 1] if at > 0 else None)              # QUEST-27b
            if turn and turn[0] < pos and waited:
                out.insert(turn[0], s)
            elif turn and turn[0] < pos:
                t = out.pop(turn[0])
                pos -= 1
                out[pos:pos] = [s, t]
            else:
                out.insert(pos, s)
        return out

    def band_pos(self, out, s, ip):
        """JOURNEY-20c (12-04: "if there are quests todo right when i pick them up, my level, right next to the quest giver
        and nearby, again that are my level, we should do those first and foremost. it should be as much of a gradual
        progression through the quest levels as possible"): where a background objective of a cluster (JOURNEY-20b) goes
        in `out` (the stay's other steps): right after its pickup's stop (the pickups and turn-ins standing there first)
        when it spawns within CLUSTER_YD of the giver and its cluster is the one under way there (a higher one's pickup
        at a hub, JOURNEY-12b, waits for its cluster); else before the first objective of a higher cluster after its
        pickup on its map. None when neither is (JOURNEY-01a's place stands: after the stay)."""
        b = s.get('band')
        if b is None:
            return None
        W = self.W
        under_way = next((x['band'] for x in reversed(out[:max(ip, 0)]) if x['kind'] == 'obj' and x.get('band') is not None),
                         0)
        if ip >= 0 and b <= under_way and out[ip].get('map') == s.get('map') and out[ip].get('w'):
            giver = out[ip]['w']
            near = self.nearest_area(s, out[ip])
            if near.get('w') and near['w'][0] == giver[0] and W.dist(near['w'], giver) <= CLUSTER_YD:
                j = ip
                while j + 1 < len(out) and out[j + 1]['kind'] in ('pick', 'turn') and out[j + 1].get('w') \
                        and out[j + 1]['w'][0] == giver[0] and W.dist(out[j + 1]['w'], giver) <= HUB:
                    j += 1
                return j + 1
        for i in range(ip + 1, len(out)):
            x = out[i]
            if x.get('map') == s.get('map') and x['kind'] == 'obj' and x.get('band') is not None and x['band'] > b:
                return i
        return None

    def travel_step(self, here, prev_map, m, first, secs, how, lvl):
        """JOURNEY-01: the leg to a visit as a step of its own: a flight from his flight master, the boat, a teleport, or
        the walk to another map. None when he is on its map already and walks."""
        W = self.W
        zone = self.mapname.get(m, str(m))
        step = {'kind': 'travel', 'how': how[0], 'title': 'Travel to ' + zone, 'to': zone, 'toMap': m, 't': 0,
                'lvl': lvl, 'secs': round(secs)}
        if how[0] == 'flight':
            node = W.nodes.get(W.by_name.get(how[1]))
            fm = next((f for f in self.fms if f['node'] == how[1] and f['w']), None)
            if fm:
                step['map'], (step['x'], step['y']) = fm['map'], W.onmap(fm['map'], fm['w'])
                step['who'], step['npc'] = fm['name'], fm['npc']
            elif node:
                w = (node['c'], node['wx'], node['wy'])
                mm = W.map_of(w)
                if mm:
                    step['map'], (step['x'], step['y']) = mm, W.onmap(mm, w)
            step['node'], step['dest'] = how[1], how[2]
        elif how[0] == 'boat':
            dock = MENETHIL if here and here[0] == 0 else AUBERDINE
            step['map'], step['x'], step['y'] = dock
        elif how[0] == 'teleport':
            step['spell'], step['spellName'] = how[1], how[2]
        elif prev_map == m or secs < 60:
            return None
        else:
            sm = first.get('map') or m
            if sm in W.bounds:
                step['map'], (step['x'], step['y']) = sm, W.onmap(sm, first['w'])
        return step

    STEP_KEYS = ('who', 'what', 'npc', 'node', 'elite', 'prof', 'dungeon', 'okind', 'mobName', 'story', 'new', 'oi',
                 'pickOnly', 'startItem')

    def _visit(self, m, order, here, prev_map, lvl, cur, pool, known, finished, inplan, log, journey):
        """One visit laid out: its flight paths, the dungeon quests on the way, its background steps, the leg to it and
        each step's place, time and level."""
        W = self.W
        before = set(known)
        learned = self.learn_flights(order, m, known)
        if learned:
            W.set_known(known)
        carry = []                     # dungeon quests whose giver stands within 60 yd of a stop: picked up on the way
        for q in self.raw:
            if q['id'] in self.dropped or self.too_hard.get(q['id'], 0) > lvl:
                continue                     # JOURNEY-15, 30
            if q['dungeon'] and q['id'] not in finished and q['id'] not in log and q['id'] not in inplan and q['start'] \
                    and q['r'] <= lvl and lvl - q['l'] < OUTGROWN and self.prereq_ok(q, finished, log):
                # QUEST-21d (12-01, his "Pick up [30] Gyrodrillmatic Excavationators" at 18 at Shoni the Shilent: the
                # game offers it from 20; was his level + 3): a dungeon quest on the way once the game gives it to him
                s = self.wpt(q['start'])
                for i, stp in enumerate(order):
                    if s and stp['w'][0] == s[0] and W.dist(stp['w'], s) <= PICK_NEAR:
                        carry.append((i, q))
                        break
        for i, q in sorted(carry, key=lambda c: -c[0]):
            order.insert(i + 1, {'q': q['id'], 'kind': 'pick', 'w': self.wpt(q['start']), 'work': TALK, 'title': q['n'],
                                 'who': q['start'][3], 'npc': q['start'][4], 'dungeon': True, 'map': q['start'][0]})
        order = self.place_background(order)
        # JOURNEY-13b (12-01, his "Fly to Lakeshire, Redridge · Dungar Longdrink": "i don't even [have] a flight path
        # lakeshire"): the way into a visit takes only the flight paths he knows before it; the ones the visit learns
        # (its "learn the flight path" steps) serve after them
        if learned:
            W.set_known(before)
        first_leg, how = W.leg(here, order[0]['w'], detail=True)
        # JOURNEY-13f (12-13, the plan for two "Fly to Thelsamar, Loch Modan, on to Wetlands": "LIKE TELLing me to go to
        # loch modan, then wetlands is outrageous. its completely out of the way"): a flight into a visit lands at a flight
        # point of the visit's own zone he knows, when the quickest one landed outside it
        own = self.zone_fms.get(m) or set()
        if how[0] == 'flight' and own and how[2] not in own:
            landed = W.land_in(here, order[0]['w'], own)
            if landed:
                first_leg, how = landed
        if learned:
            W.set_known(known)
        sim, lvl2, cur2, pool2 = self.simulate(order, lvl, cur, pool, real_bg=True)
        steps = []
        tr = self.travel_step(here, prev_map, m, order[0], first_leg, how, lvl)
        if tr:
            steps.append(tr)
        for s, r in zip(order, sim):
            sm = s.get('map') or m
            x, y = W.onmap(sm, s['w']) if sm in W.bounds else W.onmap(m, s['w'])
            step = {'kind': s['kind'], 'title': s['title'], 'map': sm, 'x': x, 'y': y, 't': round(r['t'] + first_leg),
                    'lvl': r['lvl']}
            if s['q'] > 0:
                step['q'] = s['q']
            for k in self.STEP_KEYS:
                if s.get(k):
                    step[k] = s[k]
            if s.get('bg'):
                step['bg'] = True                                     # QUEST-27, JOURNEY-01a
            self.step_extra(s, step)
            steps.append(step)
        span = (sim[-1]['t'] if sim else 0) + first_leg
        gained = sum(r['gain'] for r in sim)
        v = {'map': m, 'zone': self.mapname.get(m, str(m)), 'lvlIn': lvl, 'lvlOut': lvl2, 'mins': round(span / 60),
             'arrive': {'secs': round(first_leg), 'how': list(how)}, 'xp': round(gained),
             'xpHour': round(gained / max(1, span) * 3600), 'steps': steps, 'learned': learned}
        if journey and journey[-1]['map'] == m and not tr:          # the same zone again: one visit
            prev = journey[-1]
            off = prev['steps'][-1]['t'] if prev['steps'] else 0     # JOURNEY-28: its times go on from the visit's
            for x in steps:
                x['t'] += off
            prev['steps'] += steps
            prev['lvlOut'], prev['xp'] = lvl2, prev['xp'] + v['xp']
            prev['mins'] = round(prev['steps'][-1]['t'] / 60) if prev['steps'] else prev['mins']
        else:
            journey.append(v)
        for s in order:
            if s['q'] > 0:
                inplan.add(s['q'])
                if s['kind'] == 'turn':
                    finished.add(s['q'])
                    log.pop(s['q'], None)
        return order[-1]['w'], lvl2, cur2, pool2, m

    def lay_out(self, best, here, here_map, known, xp):
        W = self.W
        W.set_known(known)
        journey, finished, inplan = [], set(self.st['done']), set()
        log = dict(self.st['log'])
        lvl, cur, pool = self.level, xp, float(self.st.get('rested') or 0)
        path = list(best['path'])
        path_quests = {s['q'] for _, order in path for s in order if s['q'] > 0}
        path_maps = {m for m, _ in path}
        dun = self.dungeon_plan(set(finished), log, path_quests, path_maps) if self.DUNGEONS else None
        extras = dict(dun['extras']) if dun else {}
        after = extras.pop('after', [])
        if dun:
            inplan |= set(dun['quests'])
        prev_map = here_map
        # JOURNEY-12b (12-01): the parts of the path in one zone one after another (each level's) are one stay, ordered
        # as one, so a hub is stood at once and another zone's stop waits for the zone's end
        merged = []
        for m, order in path:
            # JOURNEY-30: a stay with a quest he put off as too hard (until a level past where the plan starts) is not
            # merged into the stay before it, so its steps never move ahead of the level he picked
            held = any(self.too_hard.get(x['q'], 0) > self.level for x in order if x['q'] > 0)
            # QUEST-28f: a visit back for quests due before their kills stop paying stays a visit of its own, first
            held = held or any(x.get('due') for x in order) or (merged and any(x.get('due') for x in merged[-1][1]))
            if merged and merged[-1][0] == m and not held:
                merged[-1] = (m, merged[-1][1] + list(order))
            else:
                merged.append((m, list(order)))
        for k, (m, order) in enumerate(merged):
            if lvl >= self.target:
                break
            order = self.worked_here([dict(x) for x in order])       # JOURNEY-24b: picked up for its work, not later
            order, _ = self.improve(order, here)
            order = [x for x in order if x['q'] < 0 or x.get('high') or x['q'] not in finished]   # JOURNEY-34: hers
            later = [x for x in order if x.get('pickOnly')]           # JOURNEY-24b: put back once the stay is ordered
            order = [x for x in order if not x.get('pickOnly')]
            order = self.low_first(order, here, lvl, cur, pool)       # JOURNEY-20, 20d
            if m in extras:                                       # JOURNEY-01: the dungeon's pickups on the way
                # JOURNEY-01d (12-02, plans reaching eight levels: The Stockade's What Comes Around..., a level 22 quest,
                # picked up at 17): a dungeon's pickup or earlier step goes into a visit only from its own level on; the
                # rest wait for a later visit to that map
                ready = [e for e in extras[m] if self._level_ok(e, lvl)]
                wait = [e for e in extras[m] if not self._level_ok(e, lvl)]
                if wait:
                    extras[m] = wait
                else:
                    extras.pop(m)
                order = self._take_extras(order, ready, here)
            mine = [e for e in after if any(s['q'] == e['after'] for s in order) and self._level_ok(e, lvl)]
            if mine:
                order = self._take_extras(order, mine, here)
                after = [e for e in after if e not in mine]
            order = self.hub_order(order, m, lvl, len(log), here)         # JOURNEY-12b
            ahead = {x['q'] for _, o in merged[k + 1:] for x in o}
            order = self.later_along(order, later, here, ahead)       # JOURNEY-24b
            if any(x['kind'] != 'learn' for x in order):
                here, lvl, cur, pool, prev_map = self._visit(m, order, here, prev_map, lvl, cur, pool, known,
                                                             finished, inplan, log, journey)
        held, seen = [], set()
        for h in best.get('held') or []:                           # QUEST-17e: held back for a finale, unless planned
            if h['q'] not in inplan and h['q'] not in seen:
                seen.add(h['q'])
                held.append(h)
        letgo = []
        for qid, lq in self.st['log'].items():                    # QUEST-28a: his log's quests whose kills pay nothing
            q = self.Q.get(qid)
            g = q and not q.get('prof') and not q['cls'] and self.grey(q, self.level, lq)
            if g and not self.opens_for_me(qid, self.level):                        # QUEST-28e: kept for what it opens
                letgo.append({'q': qid, 'title': q['n'], 'why': 'its kills pay you nothing: %s (level %d; your kills pay '
                              'from level %d)' % (g['name'], g['lvl'], self.level - GREY_UNDER)})
        # JOURNEY-18a (12-01: "i was not in elywnn forest when that plan was made"; "the desktop app always thinks i'm one
        # level lower"): where and when the plan starts as the saved file had it, so the game can tell a plan made from
        # an older save from one made from where he stands
        return {'from': {'level': self.level, 'xp': xp, 'map': here_map, 'zone': self.mapname.get(here_map),
                         'at': self.st.get('at')}, 'to': self.target, 'visits': journey,
                'cycle': round(self.cycle), 'known': sorted(known),
                'skipped': sorted(self.skipped.values(), key=lambda s: s['q']) + letgo + held,
                'dungeon': {'name': dun['name'], 'quests': len(dun['quests']), 'carried': dun['carried'],
                            'planned': sum(1 for v in journey for x in v['steps'] if x.get('dungeon') == dun['name'])}
                if dun else None,
                'stories': self.stories_of(journey), 'fullWindow': self.full_window,
                'pace': {'cycle': round(self.cycle), 'gaps': len(self.cycle_by), 'elites': len(self.ratio_e),
                         'cap': self.cap,
                         'rested': round(self.rf, 2) if self.rf else None, 'pool': round(self.st.get('rested') or 0)},
                'travel': {'known': len(known), 'priced': len(W.costs),
                           'perSec': round(W.per_sec, 2) if W.per_sec else None,
                           'goldHour': round(self.cps * 3600) if self.cps else None,
                           'teleports': [t['name'] for t in W.teleports]}}


# ------------------------------------------------------------------------------------------- the journey for two
GROUPED_MIN = 10              # QUEST-13g: grouped kill cycles measured before they price the kills (else alone; ours)


def _standing(st):
    return int(st['level']) + float(st.get('xp') or 0) / max(1.0, float(st.get('xpMax') or 1))


def partner_state(db, leader):
    """The partner as the leader's copy heard it over the party link (Party link's record in the leader's saved file),
    in char_state's shape. What the link does not carry (the flight points, the fights, the bars) is the leader's."""
    mods = db.get('modules') or {}
    rec = ((((mods.get('Party link') or {}).get('chars') or {}).get(leader) or {}).get('partner')) or {}
    if not rec.get('level'):
        raise ValueError('the partner has not been heard over the party link yet')
    lead = char_state(db, leader)
    raw = rec.get('log') or {}
    pairs = raw.items() if isinstance(raw, dict) else ((i + 1, st) for i, st in enumerate(raw))   # a dense table: a list
    log = {}
    for k, st in pairs:
        try:
            qid = int(k)
        except (TypeError, ValueError):
            continue
        if st == 'f':
            continue
        log[qid] = {'complete': st == 'c', 'left': 0.0 if st == 'c' else 1.0, 'title': '', 'objs': []}
    return {'key': rec.get('key') or rec.get('name'), 'level': int(rec['level']), 'xp': rec.get('xp') or 0,
            'xpMax': rec.get('xpMax'), 'raceId': rec.get('raceId'), 'classId': rec.get('classId'), 'side': lead['side'],
            'class': None, 'map': rec.get('map') or lead['map'],
            'x': rec.get('x') if rec.get('x') is not None else lead['x'],
            'y': rec.get('y') if rec.get('y') is not None else lead['y'],
            'done': set(int(i) for i in _values(rec.get('done'))), 'log': log, 'known': lead['known'],
            'fights': lead['fights'], 'bars': lead['bars'], 'turnins': lead['turnins'],
            'rested': 0.0, 'skills': {}, 'spell_ids': {}, 'gold_q': lead['gold_q'], 'gold_lv': lead['gold_lv'],
            'cps': lead['cps'], 'flightCosts': lead['flightCosts'], 'runes': lead['runes'], 'cap': lead['cap']}


class PairCompiler(Compiler):
    """The journey for two: planned for the lower one (its levels, its log, its finished quests, its race and class),
    never above the higher one's level, both-quests first and the highest first; each step says whose it is."""
    ELITES = True             # QUEST-02 for two (11-29, "yes"): priced on the pair's grouped elite kills (QUEST-13g)
    DUNGEONS = False          # the party's dungeons are Party's (JOURNEY-08)
    DUE = False               # QUEST-28f is the journey alone's

    def __init__(self, host, world, low, high):
        self.high = high
        self.high_level = int(high['level'])
        # JOURNEY-36 (12-03, Duskwood, 29 and 32: "we are in party mode and have been doing quests for me on my druid for
        # QUITE some time... don't you think we are close enough level now that we can actually do the same quests? isn't
        # that the point of party mode? we'd like to do stuff and quests together and move on"): under TOGETHER_GAP
        # levels apart the plan takes the quests both can take, and hers there he helps with (JOURNEY-34); his own that
        # she has finished wait for him alone, but a turn-in of one complete in his log
        self.together = self.high_level - int(low['level']) < self.TOGETHER_GAP
        self._both = {}
        self.both_later = set()            # JOURNEY-34g: quests both take once their earlier ones are turned in together
        self.together_ids = set()          # JOURNEY-34g: quests the plan has both do (its steps 'both')
        hm = _int(low.get('map'))
        home = hm if hm and hm not in CAPITALS and hm in world.bounds else None
        # JOURNEY-34i (12-07, asked "when you two start in different places, should the plan for two compare zones and
        # pick the better one for both ... instead of holding the leader's zone?": "compare the 2 zones"): standing
        # apart (her map told and not his), no zone holds them; the plan weighs the zones for both as its own pick does
        if low.get('apart'):
            home = None
        self.picked = _int(low.get('focus'))                # JOURNEY-33: a zone he picked (the level cap gives way there)
        if home and not low.get('focus'):
            low = dict(low, focus=home)                     # JOURNEY-34: the zone they stand in, before its quests load
        super().__init__(host, world, low)
        # JOURNEY-34 (12-02, Duskwood with Lenna at 29: "why are you having us leave when lenna is igh enough to do these
        # quests here, and now"; his own word of 12-01: "if in an area where i have quests todo.... those are the ones that
        # get done first, don't have me leave the zone"): the zone they stand in (a city apart) keeps them as a zone he
        # picked to finish does (JOURNEY-33), and the higher one's quests there that the lower one cannot take are planned
        # too, hers ('for' = 'high': the lower one helps), paying him only their kills
        self.pair_home = home
        self.high_ras = self._races_of(high)
        self.high_pool = self._high_pool()

    def _races_of(self, who):
        """JOURNEY-17d for the higher one: a race list on a quest it finished or holds is its own."""
        ask, out = self.host.ask, set()
        race, cls = who.get('raceId'), who.get('classId')
        if not (race and cls):
            return out
        for qid in set(who.get('done') or ()) | set(who.get('log') or {}):
            q0 = ask('Quest data', 'quest', qid)
            if q0 and q0.get('ra') and not ask('Quest data', 'fits', qid, race, cls):
                out.add(int(q0['ra']))
        return out

    def high_fits(self, qid):
        memo = self.__dict__.setdefault('_high_fits', {})
        if qid not in memo:
            h = self.high
            ok = bool(self.host.ask('Quest data', 'fits', qid, h.get('raceId'), h.get('classId')))
            if not ok:
                q0 = self.host.ask('Quest data', 'quest', qid)
                ok = bool(q0 and q0.get('ra') and int(q0['ra']) in self.high_ras
                          and self.host.ask('Quest data', 'fits', qid, None, h.get('classId')))
            memo[qid] = ok
        return memo[qid]

    def _high_pool(self):
        """JOURNEY-34: the higher one's quests of the zone they stand in: starting there, or in its log and ended there."""
        if not self.pair_home:
            return []
        ask, out, seen = self.host.ask, [], set()
        hl = self.high.get('log') or {}
        for e in self.raw:
            if e['start'] and e['start'][0] == self.pair_home                     and (e['id'] in hl or self.rep_ok(e['id'], self.high)):                  # QUEST-07e2: hers
                out.append(e)
                seen.add(e['id'])
        for qid in hl:
            if qid in seen or self.pvp(qid):                                                # QUEST-42
                continue
            e = self.Q.get(qid)
            if e is None:
                q0 = ask('Quest data', 'quest', qid)
                if not q0:
                    continue
                try:
                    e = self._entry(qid, q0)
                except Exception:
                    continue
            ends = e['finish'] and e['finish'][0] == self.pair_home
            starts = e['start'] and e['start'][0] == self.pair_home
            if ends or starts:
                out.append(e)
                seen.add(qid)
        return out

    def high_wide(self):
        """JOURNEY-36b: the higher one's own quests elsewhere than the zone they stand in (JOURNEY-34's): starting on a
        map, not finished by it, at its level and not too far under it; its log's too."""
        if self.__dict__.get('_high_wide') is None:
            home = {e['id'] for e in self.high_pool}
            hd, hl = set(self.high.get('done') or ()), self.high.get('log') or {}
            out = []
            for e in self.raw:
                if e['id'] in home or e['id'] in hd or not e['start'] or e['dungeon']:
                    continue
                if e['id'] not in hl and ((e['r'] or 0) > self.high_level
                                          or self.high_level - (e['l'] or 0) > self.HER_BELOW
                                          or not self.rep_ok(e['id'], self.high)):            # QUEST-07e2
                    continue
                out.append(e)
            seen = {e['id'] for e in out} | home
            for qid in hl:
                if qid in seen or self.pvp(qid):                                            # QUEST-42
                    continue
                e = self.Q.get(qid)
                if e is None:
                    q0 = self.host.ask('Quest data', 'quest', qid)
                    if not q0:
                        continue
                    try:
                        e = self._entry(qid, q0)
                    except Exception:
                        continue
                if e['start'] or e['finish']:
                    out.append(e)
            self._high_wide = out
        return self._high_wide

    def high_doable(self, finished, inplan, pool=None, lvl=None):
        h = self.high
        hl, hd = h.get('log') or {}, set(h.get('done') or ())
        turned = set(finished) - set(self.st['done'])          # what the plan turned in; his own finished are not hers
        seen = self.__dict__.setdefault('high_seen', set())
        # her chains move on only with her own turn-ins: hers, or one they both took (his own next parts stay his)
        done = hd | {qid for qid in turned if qid in seen or qid in self.both_later
                     or (qid in self.Q and self.both(self.Q[qid]))}
        out = []
        for e in (self.high_pool if pool is None else pool):
            qid = e['id']
            if qid in turned or qid in inplan or qid in hd or e['dungeon'] or qid in self.dropped:
                continue
            if e.get('cls') and not e.get('prof'):
                continue                     # QUEST-29k: her class quests are hers to do, never the plan's
            hin = qid in hl
            if not hin:
                if (e['r'] or 0) > self.high_level or not self.prereq_ok(e, done, hl) or not self.high_fits(qid):
                    continue
            # JOURNEY-34a (12-02: "both the quests you had me pick up for lenna in party mode are too low level, you have
            # her pick them up and then immediately get the todo for her to abandom them ... i'm fine doing the low level
            # quests if they catch her up for higher level quests"): one too low for her (QUEST-15a's 5 levels, or its
            # kills pay her nothing, QUEST-28) only when it opens a quest at her level
            if self.too_low_for_her(e, hl.get(qid) if hin else None) and not self.leads_on(qid):
                continue
            if lvl is not None and self.over_them(e, lvl, hl.get(qid) if hin else None):
                continue                     # JOURNEY-34h: hers wait for their level too
            seen.add(qid)
            out.append((dict(e, high=True), hin))
        return out

    def in_picked(self, q):
        return bool(self.picked) and bool(q.get('start')) and q['start'][0] == self.picked

    def in_home(self, q):
        """JOURNEY-34c1 (12-07, Loch Modan, both at 12: "why does everything say "Help Lenna" when i don't even have the
        quest myself?": Mountaineer Stormpike's Task, Bingles' Missing Supplies, A Hunter's Boast and the rest, quests of
        15 to 17 he can take at 12, were left out of his for being over her level and planned as hers only): the zone they
        stand in keeps them as a zone he picked does (JOURNEY-34, 33), so the higher one's level gives way there for his
        quests too; one both can take is planned for both."""
        return bool(self.pair_home) and bool(q.get('start')) and q['start'][0] == self.pair_home

    def over_them(self, q, lvl, entry=None):
        """JOURNEY-34h (12-07, Loch Modan, both at 12, sent to A Hunter's Boast's level-16 Mountain Buzzards on the zone's
        far east side: "didn't we say do the clusters that are our level in a natural progression of the zone? you had us
        jump so many levels and for what reason?"): where the plan for two takes a quest whatever it pays (the zone they
        stand in, JOURNEY-34, 34f; the higher one's quests), one whose hardest fight (JOURNEY-20c) is more than one level
        (CLUSTER_UP, QUEST-20c's cut) over the two then (the higher one's level, or the lower one's planned level when
        higher) waits for that level. In a zone he picked to finish (JOURNEY-33) the level still gives way; the turn-in of
        one complete in the log goes."""
        if self.in_picked(q) or (entry or {}).get('complete'):
            return False
        h = self.hardest(q)
        return h is not None and h > max(self.high_level, lvl) + CLUSTER_UP

    HER_BELOW = 5             # JOURNEY-34a: QUEST-15a's "at most i would do is 5 levels below where i am"

    def too_low_for_her(self, e, lq=None):
        if self.high_level - (e['l'] or 0) > self.HER_BELOW:
            return True
        try:
            return bool(self.grey(e, self.high_level, lq))
        except Exception:
            return False

    def leads_on(self, qid, depth=0):
        """JOURNEY-34a: whether a quest opens (through its next steps) one that is not too low for her."""
        nxt = self.__dict__.get('next_of')
        if nxt is None:
            nxt = {}
            for e in self.raw:
                for pq in list(e['p1']) + list(e['pg']):
                    nxt.setdefault(int(pq), []).append(e)
            self.next_of = nxt
        if depth > 6:
            return False
        for e in nxt.get(int(qid), ()):
            if (e['r'] or 0) <= self.high_level + 3 and not self.too_low_for_her(e):
                return True
            if self.leads_on(e['id'], depth + 1):
                return True
        return False

    def forced_why(self, q, lvl):
        if q.get('high'):
            return 'focus'                                                          # JOURNEY-34: hers, here
        return super().forced_why(q, lvl)

    def quest_xp(self, q, lvl):
        if q.get('high'):
            return 0                                                                # JOURNEY-34: hers pays him nothing
        return super().quest_xp(q, lvl)

    def stops_for(self, q, start_pt, inlog, log, lvl=None):
        if q.get('pairBoth'):                                                       # JOURNEY-34g: for both
            st = super().stops_for(q, start_pt, inlog, log, lvl)
            for x in st or []:
                x['pairBoth'] = True
            return st
        if not q.get('high'):
            return super().stops_for(q, start_pt, inlog, log, lvl)
        hl = self.high.get('log') or {}
        st = super().stops_for(q, start_pt, q['id'] in hl, hl, lvl)
        for x in st or []:
            x['high'] = True
        return st

    def level_ok(self, level):
        return level <= max(self.high_level, self.level)          # never above the higher one's level (11-28)

    def span_target(self):
        """JOURNEY-10a for two: the lower one catches up to the higher one's level, never past it (two levels when they
        are even)."""
        return min(60, self.level + SPAN, max(self.high_level, self.level + LEVELS))

    def fight_limit(self, lvl):
        """Two fight what the higher one can: his level, else the lower one's level and cap (JOURNEY-11)."""
        return max(self.high_level, lvl + self.cap)

    def _travel(self):
        """JOURNEY-13d: for two, no class teleport (the other one cannot follow it)."""
        super()._travel()
        self.W.teleports = []

    def _pace(self):
        self._pace_from(grouped=True)                     # QUEST-13g: the two kill together
        if self.cycles_measured < GROUPED_MIN:
            self._pace_from(grouped=False)

    def both(self, q, finished=None):
        """Whether the higher one can take this quest too: not finished, offered to it by the quest's own rules.
        JOURNEY-34g: with `finished` (the plan's state), also one whose earlier quests the two have turned in together by
        then in the plan."""
        qid = q['id']
        if qid not in self._both:
            h = self.high
            ok = qid in h['log'] or (
                qid not in h['done'] and (q.get('r') or 0) <= self.high_level
                and self.high_fits(qid)                                             # JOURNEY-34: her race lists too
                and self.rep_ok(qid, h)                                             # QUEST-07e2: her standing
                and self.prereq_ok(q, h['done'], h['log']))
            self._both[qid] = ok
        if self._both[qid] or finished is None:
            return self._both[qid]
        h = self.high
        if qid in h['done'] or (q.get('r') or 0) > self.high_level or not self.high_fits(qid)                 or not self.rep_ok(qid, h):                                         # QUEST-07e2
            return False
        together = (set(finished) - set(self.st['done'])) & self.together_ids     # turned in by both in the plan
        if not together:
            return False
        ok = bool(self.prereq_ok(q, set(h['done']) | together, h['log']))
        if ok:
            self.both_later.add(qid)
        return ok

    def order_key(self, q, inlog):
        return (not inlog, not self.both(q), -(q.get('l') or 0), -q['x'])       # both first, the highest first

    TOGETHER_GAP = 5          # JOURNEY-36: QUEST-15a's "at most i would do is 5 levels below where i am"

    def shared(self, q, inlog, log, finished=None):
        """JOURNEY-36: whether the plan for two takes this quest of the lower one's while they are together: one both can
        take (a new one not too low for her, JOURNEY-34a), or a turn-in of one complete in his log."""
        if not self.together:
            return True
        if inlog and (log.get(q['id']) or {}).get('complete'):
            return True
        if not self.both(q, finished):
            return False
        return inlog or not self.too_low_for_her(q) or self.leads_on(q['id'])

    def doable_now(self, lvl, finished, inplan, log, soon=None):
        """The lower one's quests (its required level reached), their fights at most what the higher one fights, never
        above the higher one's level; together, the ones both can take (JOURNEY-36), and each one's own only where they
        add little (JOURNEY-36b, `own`)."""
        mine = [] if soon is not None else None
        out, own = [], []
        for q, inlog in super().doable_now(lvl, finished, inplan, log, mine):
            if not (inlog or (q.get('l') or 0) <= self.high_level or self.in_picked(q) or self.in_home(q)) \
                    or self.prof_quest(q):
                continue                                                                    # JOURNEY-33, 34c1, 36a
            if self.in_home(q) and self.over_them(q, lvl, log.get(q['id']) if inlog else None):
                # JOURNEY-34j (12-07, "why isn't the quest filthy paws picked up here at mountaineer stormpike"): only
                # its work waits for their level; it is still picked up for later where its giver stands by a stop of
                # the visit or where he starts it (JOURNEY-29, 30), as the one alone's plan does
                if soon is not None and not inlog and self.shared(q, False, log, finished):
                    soon.append(q)
                continue                                                                    # JOURNEY-34h: its level
            if self.shared(q, inlog, log, finished):                                        # JOURNEY-36, 34g
                # JOURNEY-34g: one whose earlier quests the two turn in together in the plan is for both
                both_now = self.both(q, finished)
                if both_now:
                    self.together_ids.add(q['id'])
                out.append((dict(q, pairBoth=True) if both_now and not self.both(q) else q, inlog))
            else:
                own.append((dict(q, own=True), inlog))                                     # JOURNEY-36b: his own
        if soon is not None:
            soon.extend(q for q in mine if ((q.get('l') or 0) <= self.high_level or self.in_picked(q) or self.in_home(q))
                         and self.shared(q, q['id'] in log, log, finished) and not self.prof_quest(q))
        have = {q['id'] for q, _ in out}
        for q, hin in self.high_doable(finished, inplan, lvl=lvl):                              # JOURNEY-34, 34h
            if q['id'] not in have and not self.prof_quest(q):
                out.append((q, hin))
                have.add(q['id'])
        for q, inlog in own:                            # JOURNEY-36b: never in place of one JOURNEY-34 plans for her
            if q['id'] not in have:
                out.append((q, inlog))
                have.add(q['id'])
        if self.together:
            for q, hin in self.high_doable(finished, inplan, self.high_wide(), lvl):            # JOURNEY-36b, 34h
                if q['id'] not in have and not self.prof_quest(q):
                    out.append((dict(q, own=True), hin))
        return out

    def prof_quest(self, q):
        """JOURNEY-36a (12-03: "this is the 2nd time in party mode where you are telling us to pick up camping 101
        quests, that is not supposed to be in party mode"): a profession quest (the quest data asks a skill: Camping 101)
        is each one's own, for playing alone: never in the plan for two."""
        if q.get('prof'):
            return True
        memo = self.__dict__.setdefault('_prof', {})
        if q['id'] not in memo:
            q0 = self.host.ask('Quest data', 'quest', q['id'])
            memo[q['id']] = bool(q0 and q0.get('sk'))
        return memo[q['id']]

    def step_extra(self, s, step):
        if s.get('high'):
            step['for'] = 'high'                                                    # JOURNEY-34: hers, he helps
            return
        if s.get('pairBoth'):
            step['for'] = 'both'                                                    # JOURNEY-34g
            return
        q = self.Q.get(s.get('q')) if (s.get('q') or 0) > 0 else None
        step['for'] = 'low' if (q is not None and not self.both(q)) else 'both'


def pair_key(a, b):
    """The two characters' keys, in order: how Data/Journey.lua's FS.journeys2 files the journey for two."""
    return ' + '.join(sorted([str(a), str(b)]))


def compile_pair(db, leader, addon_dir, zones_file, host=None):
    lead = char_state(db, leader)
    if not lead['level']:
        raise ValueError('this character has not been read yet')
    mate = partner_state(db, leader)
    low, high = (lead, mate) if _standing(lead) <= _standing(mate) else (mate, lead)
    low = dict(low)
    low['map'], low['x'], low['y'] = lead['map'], lead['x'], lead['y']          # they start together, where he stands
    low['focus'] = lead.get('focus')                                            # JOURNEY-33: the leader's pick
    low['skipZones'] = set(lead.get('skipZones') or ()) | set(mate.get('skipZones') or ())  # JOURNEY-33a: either one's
    low['dropped'] = set(low.get('dropped') or ()) | set(lead.get('dropped') or ())   # QUEST-21f: his marks, either side
    # JOURNEY-34i: apart when her copy told a map and it is not his (a city counts as a place of its own)
    rec = ((((db.get('modules') or {}).get('Party link') or {}).get('chars') or {}).get(leader) or {}).get('partner') or {}
    told = _int(rec.get('map'))
    low['apart'] = bool(told and _int(lead.get('map')) and told != _int(lead.get('map')))
    low['house'] = house_sales(addon_dir, leader, lead['side'])                  # JOURNEY-38a: one house for both
    host = host or Host(addon_dir)
    world = World(host, zones_file, lead['side'], map_bounds(db))
    j = PairCompiler(host, world, low, high).run()
    j['low'], j['high'] = low['key'], high['key']
    j['pair'] = sorted([leader, str(mate['key'])])
    j['from']['high'] = {'level': high['level'], 'xp': high['xp']}
    j['stamp'] = int(time.time())
    j['made'] = j['stamp']
    j['route'] = ROUTE_RULES                       # JOURNEY-10e
    return j


# --------------------------------------------------------------------------------------------------- the answer
def map_bounds(db):
    """DATA-21: the map boxes the game read (Travel's account 'bounds', {map: [continent, minX, minY, maxX, maxY]})."""
    return (((db or {}).get('modules') or {}).get('Travel') or {}).get('account', {}).get('bounds') or {}


def compile_journey(db, key, addon_dir, zones_file, host=None):
    st = char_state(db, key)
    if not st['level']:
        raise ValueError('this character has not been read yet')
    st['house'] = house_sales(addon_dir, key, st['side'])            # JOURNEY-38a
    host = host or Host(addon_dir)
    world = World(host, zones_file, st['side'], map_bounds(db))
    c = Compiler(host, world, st)
    j = c.run()
    j['startMaps'] = sorted(c.start_maps)          # JOURNEY-17c: the game takes every quest offered him there
    j['stamp'] = int(time.time())
    j['made'] = j['stamp']
    j['route'] = ROUTE_RULES                       # JOURNEY-10e
    return j


def store_path(base, pairs=False):
    return Path(base) / ('squire-journeys2.json' if pairs else 'squire-journeys.json')


def load_store(base, pairs=False):
    try:
        return json.loads(store_path(base, pairs).read_text(encoding='utf-8'))
    except (OSError, ValueError, TypeError):
        return {}


def journey_lua(store, pairs=None):
    from forever.sync import lua_exact
    text = ('-- Written by the ForeverSquire app (forever/squire_journey.py): each character\'s compiled journey, by\n'
            '-- "First Last-Realm" (squire/spec/leveling.md), and each party\'s journey for two by both keys\n'
            '-- (squire/spec/party.md). Read by the game at a reload.\n'
            'local _, FS = ...\n'
            'FS.journeys = ' + lua_exact(store) + '\n')
    if pairs:
        text += 'FS.journeys2 = ' + lua_exact(pairs) + '\n'
    return text


FRESH_SAVE = 900             # JOURNEY-18b: the game's L.FRESH_SAVE, s between a save and a plan made from it


def set_aside(j, level, dr, qs=None):
    """JOURNEY-30d (12-15, Grimsby at 28 in the Wetlands, Death to the Dragonmaw and Forced Disarmament put off to 30 on
    a plan made at 28 that counted on them: "when is it going to move me out of wetlands"): the title of a quest he set
    aside after this plan was made, as Leveling.lua's L.asideWhy reads it: a step of the plan that it does under the level
    he put the quest off to (Director's tooHard, while he is under it), or any step of a quest he dropped; a quest done
    apart. None when there is none. `dr` the character's Director record, `qs` its Quests record."""
    dr = dr if isinstance(dr, dict) else {}
    hard = {int(k): int(v) for k, v in _items(dr.get('tooHard')) if _int(k) is not None and _int(v) is not None}
    dropped = {int(k) for k, _ in _items(dr.get('dropped')) if _int(k) is not None}
    if not hard and not dropped:
        return None
    done = set()
    if isinstance(qs, dict) and isinstance(qs.get('done'), dict):
        done = {int(i) for i in _values(qs['done'].get('ids')) if _int(i) is not None}
    for v in j.get('visits') or []:
        for s in (v or {}).get('steps') or []:
            q = _int(s.get('q'))
            if not q or s.get('kind') == 'travel' or q in done:
                continue
            n = hard.get(q)
            if q in dropped or (n and (level or 0) < n and (_int(s.get('lvl')) or 0) < n):
                return str(s.get('title') or 'quest %d' % q)
    return None


def zone_back(v, level):
    """JOURNEY-33b (12-16: "change 'skip this zone' for 'come back to this zone, too hard' and ask when i want to come
    back"): a zone he put off as too hard ({zone, til}) is skipped only while he is under the level he picked; a mark of
    before 12-16 (the zone's name alone) stays till he takes it back."""
    til = _int(v.get('til')) if isinstance(v, dict) else None
    return bool(til and _int(level) and _int(level) >= til)


def zones_back(j, level, lv):
    """JOURNEY-33b: the name and level of a zone he put off as too hard whose level he has reached since this plan was
    made (still marked, or already back: Leveling.lua's zoneBack), as L.needsJourney reads it; None when none."""
    f = j.get('from') if isinstance(j.get('from'), dict) else {}
    made = _int(f.get('level')) or 0
    for _, v in _items(lv.get('skipZones')) + _items(lv.get('zoneBack')):
        til = _int(v.get('til')) if isinstance(v, dict) else None
        if til and _int(level) and _int(level) >= til and til > made:
            return str(v.get('zone') or 'a zone'), til
    return None


def out_of_date(j, c, lv, dr=None, qs=None):
    """JOURNEY-18d (12-14: "i don't want to have to make a new leveling path every, single, time, i login or switch
    characters that's rediculous"): why the game would ask this character's plan again at its next load, judged from its
    saved file as Leveling.lua's needsJourney judges it at a login: its last level reached; made from an older save at its
    first load (JOURNEY-18a, 18b), while the game has not loaded it yet; made under older route rules (JOURNEY-10e); the
    zone he finishes opens more (JOURNEY-33); a quest he set aside after it was made (JOURNEY-30d); a zone he
    put off as too hard reached its level after it was made (JOURNEY-33b). None when it would be
    kept (or there is none: a character never planned is asked for in the game as before). `j` the plan, `c` the
    character's Characters record, `lv` its Leveling record, `dr` its Director record, `qs` its Quests record."""
    if not isinstance(j, dict) or not isinstance(c, dict):
        return None
    lv = lv if isinstance(lv, dict) else {}
    level, to = _int(c.get('level')), _int(j.get('to'))
    if level and to and level >= to:
        return 'the plan reached level %d' % to
    aside = set_aside(j, level, dr, qs)
    if aside:
        return 'you set %s aside after it was made' % aside
    back = zones_back(j, level, lv)                    # JOURNEY-33b
    if back:
        return '%s is back at level %d' % back
    f = j.get('from') if isinstance(j.get('from'), dict) else {}
    if not _int(f.get('map')):
        return None                                   # an older app's plan: the game does not judge it either
    stamp = _int(j.get('stamp'))
    if stamp and lv.get('judged') != '%d|b' % stamp:
        made = _int(f.get('level'))
        if level and made and level > made:
            return 'it was made from an older save (level %d); this character is level %d' % (made, level)
        fresh = _int(f.get('at')) and stamp - _int(f['at']) < FRESH_SAVE
        here = [m for m in (_int(c.get('map')), _int(c.get('zmap'))) if m]
        if not fresh and here and _int(f['map']) not in here and not c.get('instance'):
            return 'it was made from an older save (%s); this character is in %s' % (f.get('zone') or f['map'],
                                                                                    c.get('zone') or 'another zone')
    if (_int(j.get('route')) or 0) < ROUTE_RULES:
        return "it was made before the planner's latest route fixes"
    focus, mine = j.get('focus'), lv.get('focus')
    at = _int(focus.get('next')) if isinstance(focus, dict) else None
    if at and level and level >= at and isinstance(mine, dict) and _int(mine.get('map')) == _int(focus.get('map')):
        return '%s opens more at level %d' % (focus.get('zone') or mine.get('zone') or 'the zone', at)
    return None


def answer(request, db, ctx):
    """A Sync of kind 'journey': this character's journey compiled, kept and written into Data/Journey.lua."""
    key = str(request.get('id') or '').rsplit('#', 1)[0]
    addon_dir = ctx.get('addon_dir')
    zones = Path(ctx.get('game') or '') / 'Interface' / 'AddOns' / 'ShortestPathForever' / 'Data' / 'Zones.lua'
    if not addon_dir or not zones.is_file():
        return {'error': 'Shortest Path Forever or ForeverSquire is not installed here'}
    t0 = time.time()
    try:
        j = compile_journey(db, key, addon_dir, zones)
    except Exception as exc:                       # an answer still goes back, so the game does not wait for ever
        return {'error': f'{type(exc).__name__}: {exc}'}
    base = ctx.get('base')
    store = load_store(base) if base else {}
    store[key] = j
    if base:
        store_path(base).write_text(json.dumps(store), encoding='utf-8')
    target = Path(addon_dir) / 'Data' / 'Journey.lua'
    target.write_text(journey_lua(store, load_store(base, pairs=True) if base else None), encoding='utf-8')
    return {'stamp': j['stamp'], 'visits': len(j['visits']), 'steps': sum(len(v['steps']) for v in j['visits']),
            'seconds': round(time.time() - t0, 1)}


def answer_pair(request, db, ctx):
    """A Sync of kind 'journey2' from Party on the leading copy: the journey for him and his partner compiled, kept and
    written into Data/Journey.lua's FS.journeys2 (the solo journeys kept beside it)."""
    leader = str(request.get('id') or '').rsplit('#', 1)[0]
    addon_dir = ctx.get('addon_dir')
    zones = Path(ctx.get('game') or '') / 'Interface' / 'AddOns' / 'ShortestPathForever' / 'Data' / 'Zones.lua'
    if not addon_dir or not zones.is_file():
        return {'error': 'Shortest Path Forever or ForeverSquire is not installed here'}
    t0 = time.time()
    try:
        j = compile_pair(db, leader, addon_dir, zones)
    except Exception as exc:                       # an answer still goes back, so the game does not wait for ever
        return {'error': f'{type(exc).__name__}: {exc}'}
    base = ctx.get('base')
    pairs = load_store(base, pairs=True) if base else {}
    key = pair_key(*j['pair'])
    pairs[key] = j
    if base:
        store_path(base, pairs=True).write_text(json.dumps(pairs), encoding='utf-8')
    target = Path(addon_dir) / 'Data' / 'Journey.lua'
    target.write_text(journey_lua(load_store(base) if base else {}, pairs), encoding='utf-8')
    steps = [s for v in j['visits'] for s in v['steps']]
    return {'stamp': j['stamp'], 'pair': key, 'visits': len(j['visits']), 'steps': len(steps),
            'both': sum(1 for s in steps if s.get('for') == 'both'), 'seconds': round(time.time() - t0, 1)}
