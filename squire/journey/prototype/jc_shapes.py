"""The game's own zone shapes (Shortest Path's Data/ZoneCells.lua: the client's C_Map answers in 64-yard squares) for each
visit of the compiled journey, as rectangles on that visit's map (0-1), neighbours included, and their names."""
import json
import sys
from pathlib import Path

sys.path.insert(0, r'C:\Users\you\Documents\ArthasForever')
import replay
from lupa.lua51 import LuaRuntime

SP = Path(r'C:\Users\you\AppData\Local\Temp\scratch')
SPF = Path(r'C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\ShortestPathForever\Data')
CELL = 64.0

def load(file, key):
    L = LuaRuntime(unpack_returned_tuples=True)
    ns = L.eval('{}')
    L.eval('function(src) return assert(loadstring(src, "x")) end')((SPF / file).read_text(encoding='utf-8'))('SPF', ns)
    return ns[key]

Z = load('Zones.lua', 'Zones')
ZB = {int(m): (int(z['map']), float(z['minX']), float(z['minY']), float(z['maxX']), float(z['maxY']))
      for m, z in Z.items() if z['minX'] is not None}
ZC = load('ZoneCells.lua', 'ZoneCells')
grid = {}
for cont, rec in ZC.items():
    i0, j0 = int(rec['i0']), int(rec['j0'])
    cols = {}
    for k, col in rec['columns'].items():
        nums = [int(t) for t in str(col).split()]
        runs, j = [], j0
        for a in range(0, len(nums) - 1, 2):
            runs.append((j, nums[a + 1], nums[a]))
            j += nums[a + 1]
        cols[i0 + int(k) - 1] = runs
    grid[int(cont)] = cols

def zone_at(cont, wx, wy):
    i, j = int(wx // CELL), int(wy // CELL)
    for (j1, n, z) in grid.get(cont, {}).get(i, []):
        if j1 <= j < j1 + n:
            return z
    return 0

lua = replay.core_runtime(quest_data=True, strict=False)
names = {int(k): v for k, v in lua.eval('''(function() local out = {}
    for id in pairs(NS.QuestieData.zones) do
        local z = NS.QData.zone(id)
        if z and z.map and z.name and (not out[z.map] or #z.name < #out[z.map]) then out[z.map] = z.name end
    end
    return out end)()''').items()}

import re
for line in (SPF / 'Zones.lua').read_text(encoding='utf-8').splitlines():
    m = re.match(r'\s*\[(\d+)\]\s*=\s*\{.*\},\s*--\s*(.+?)\s*$', line)
    if m:
        names[int(m.group(1))] = m.group(2)                    # the map's own name (Shortest Path's zone list)

# the check: Darkshire's flight master (Duskwood 77.5, 44.3) must stand in Duskwood's own cells
c, minX, minY, maxX, maxY = ZB[1431]
wx, wy = maxX - 0.443 * (maxX - minX), maxY - 0.775 * (maxY - minY)
print('Darkshire flight master stands in zone', zone_at(c, wx, wy), '(Duskwood is 1431)')

CONTINENTS = {1414, 1415, 947, 0}
def shapes(m, pad=0.06):
    c, minX, minY, maxX, maxY = ZB[m]
    W, H = maxY - minY, maxX - minX           # map x runs along world y, map y along world x
    out, cent = {}, {}
    xlo, xhi = minX - pad * H, maxX + pad * H
    ylo, yhi = minY - pad * W, maxY + pad * W
    for i, runs in grid.get(c, {}).items():
        if not (xlo <= i * CELL <= xhi):
            continue
        my0 = (maxX - (i + 1) * CELL) / H
        my1 = (maxX - i * CELL) / H
        for (j1, n, z) in runs:
            if z in CONTINENTS or z == 0:
                continue
            ya, yb = j1 * CELL, (j1 + n) * CELL
            if yb < ylo or ya > yhi:
                continue
            ya, yb = max(ya, ylo), min(yb, yhi)
            mx0, mx1 = (maxY - yb) / W, (maxY - ya) / W
            out.setdefault(z, []).append([round(mx0, 4), round(my0, 4), round(mx1 - mx0, 4), round(my1 - my0, 4)])
            cx, cy, a = cent.get(z, (0.0, 0.0, 0.0))
            area = (mx1 - mx0) * (my1 - my0)
            cent[z] = (cx + (mx0 + mx1) / 2 * area, cy + (my0 + my1) / 2 * area, a + area)
    res = []
    for z, rects in out.items():
        cx, cy, a = cent[z]
        res.append({'z': z, 'name': names.get(z, ''), 'self': z == m, 'rects': rects,
                    'cx': round(cx / a, 3) if a else 0.5, 'cy': round(cy / a, 3) if a else 0.5, 'area': round(a, 4)})
    return res

slim = json.loads((SP / 'jc_slim.json').read_text(encoding='utf-8'))
full = json.loads((SP / 'jc_journey.json').read_text(encoding='utf-8'))
total = 0
for v, fv in zip(slim['journey'], full['journey']):
    sh = shapes(fv['map'])
    v['shapes'] = sh
    total += sum(len(s['rects']) for s in sh)
    print(v['zone'], len(sh), 'zones drawn,', sum(len(s['rects']) for s in sh), 'rectangles; neighbours:',
          ', '.join(s['name'] for s in sh if not s['self'] and s['area'] > 0.01))
(SP / 'jc_slim.json').write_text(json.dumps(slim, separators=(',', ':')), encoding='utf-8')
print('rectangles in all', total, 'bytes', (SP / 'jc_slim.json').stat().st_size)
