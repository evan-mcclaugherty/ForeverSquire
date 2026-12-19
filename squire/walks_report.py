"""What his recorded walks show (ROUTE-27): per map, the chunks, points, minutes walked, the heights the game gave (a
spread of zero means it gives none worth having), indoors and swimming; with --draw, a PNG of one map's trails, coloured
by height when there are heights, the places he was led to as crosses.

    python squire/walks_report.py                     # every account's kept walks (the app's squire-walks folder)
    python squire/walks_report.py --saved FILE        # the chunks still in a saved file (a copy, never the live one)
    python squire/walks_report.py --draw 1437 --out wetlands.png
"""
import argparse
import os
import sys
from collections import defaultdict
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from forever import savedvars, walks  # noqa: E402


def app_base():
    return Path(os.environ.get('LOCALAPPDATA', '')) / 'ArthasForever'


def gather(args):
    chunks = []
    if args.saved:
        db = savedvars.load_file(Path(args.saved)).get('ForeverSquireDB') or {}
        chunks += walks.from_saved(db)
    else:
        for f in sorted((app_base() / 'squire-walks').glob('*.txt')):
            chunks += walks.load(f)
    return chunks


def summary(chunks):
    by = defaultdict(lambda: {'chunks': 0, 'pts': 0, 'secs': 0.0, 'zmin': None, 'zmax': None, 'i': 0, 's': 0,
                              'who': set()})
    for ch in chunks:
        r = by[ch['map']]
        r['chunks'] += 1
        r['pts'] += len(ch['pts'])
        r['secs'] += ch['pts'][-1][0] if ch['pts'] else 0
        r['who'].add(ch['key'].split('-')[0])
        for _, _, _, z, fl in ch['pts']:
            if z is not None:
                r['zmin'] = z if r['zmin'] is None else min(r['zmin'], z)
                r['zmax'] = z if r['zmax'] is None else max(r['zmax'], z)
            r['i'] += 'i' in fl
            r['s'] += 's' in fl
    for m, r in sorted(by.items(), key=lambda kv: -kv[1]['pts']):
        z = 'no heights' if r['zmin'] is None else f"heights {r['zmin']:.1f}..{r['zmax']:.1f}"
        print(f"map {m}: {r['chunks']} chunks, {r['pts']} points, {r['secs'] / 60:.1f} min, {z}, "
              f"{r['i']} indoors, {r['s']} swimming; {', '.join(sorted(r['who']))}")


def draw(chunks, map_id, out, size=1400):
    from PIL import Image, ImageDraw
    mine = [ch for ch in chunks if ch['map'] == map_id]
    if not mine:
        print(f'no walks on map {map_id}')
        return
    xs = [p[1] for ch in mine for p in ch['pts']]
    ys = [p[2] for ch in mine for p in ch['pts']]
    zs = [p[3] for ch in mine for p in ch['pts'] if p[3] is not None]
    lo_x, hi_x, lo_y, hi_y = min(xs) - 20, max(xs) + 20, min(ys) - 20, max(ys) + 20
    scale = size / max(hi_x - lo_x, hi_y - lo_y, 1)
    w, h = int((hi_y - lo_y) * scale) + 1, int((hi_x - lo_x) * scale) + 1

    def px(x, y):                                     # north up, east right (x north, y west)
        return (hi_y - y) * scale, (hi_x - x) * scale

    def colour(z):
        if z is None or not zs or max(zs) == min(zs):
            return (40, 90, 200)
        f = (z - min(zs)) / (max(zs) - min(zs))
        return (int(255 * f), int(80 + 100 * (1 - abs(f - 0.5) * 2)), int(255 * (1 - f)))

    img = Image.new('RGB', (w, h), (250, 248, 240))
    d = ImageDraw.Draw(img)
    for ch in mine:
        pts = ch['pts']
        for a, b in zip(pts, pts[1:]):
            d.line([px(a[1], a[2]), px(b[1], b[2])], fill=colour(b[3]), width=2)
        if ch['tx'] is not None:
            cx, cy = px(ch['tx'], ch['ty'])
            d.line([(cx - 5, cy - 5), (cx + 5, cy + 5)], fill=(200, 0, 0), width=2)
            d.line([(cx - 5, cy + 5), (cx + 5, cy - 5)], fill=(200, 0, 0), width=2)
    img.save(out)
    print(f'drew {len(mine)} chunks of map {map_id} to {out} ({w}x{h}, {1 / scale:.1f} yd a pixel)')


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--saved')
    ap.add_argument('--draw', type=int)
    ap.add_argument('--out', default='walks.png')
    args = ap.parse_args()
    chunks = gather(args)
    print(f'{len(chunks)} chunks')
    summary(chunks)
    if args.draw:
        draw(chunks, args.draw, args.out)


if __name__ == '__main__':
    main()
