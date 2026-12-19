"""Write the companion rail's icons (UI-55a): flat white line icons, drawn here, tinted in the game.

11-25: "can you change the icons on the companion to like standard like "web" icons to match the companion vibe? those
stick out really hard. even if you have to make your own for like dungeon, leaving". The game's own icons were busy
painted squares; these are thin strokes on a clear ground, one look for every action.

Each is drawn on a 24-unit grid (the size web icon sets use), 2 units of stroke with round ends and joins, eight
times over and scaled down to 64 x 64, written as a 32-bit TGA the game reads (like UI/HudMask.tga). Needs Pillow.
Run it again after changing a shape; install_addon.AUTOLOADED carries the files into the game.
"""
import math
from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent
OUT = ROOT / 'AddOns' / 'ArthasForever2' / 'UI' / 'Icons'
SIZE = 64
BIG = SIZE * 8
UNIT = BIG / 24
STROKE = 2.1 * UNIT
NAMES = ['leveling', 'done', 'night', 'ready', 'dungeon', 'window', 'chars']


class Pen:
    def __init__(self):
        self.mask = Image.new('L', (BIG, BIG), 0)
        self.d = ImageDraw.Draw(self.mask)

    @staticmethod
    def at(x, y):
        return (x * UNIT, y * UNIT)

    def line(self, *pts):
        """A stroke through grid points, round at every end and corner."""
        p = [self.at(x, y) for x, y in pts]
        if len(p) > 1:
            self.d.line(p, fill=255, width=int(round(STROKE)))
        r = STROKE / 2
        for x, y in p:
            self.d.ellipse((x - r, y - r, x + r, y + r), fill=255)

    def arc(self, cx, cy, r, a0, a1, steps=96):
        """A stroke along a circle from angle a0 to a1 (degrees, clockwise from three o'clock, as on screen)."""
        if a1 < a0:
            a1 += 360
        n = max(2, int(steps * (a1 - a0) / 360) + 1)
        pts = []
        for i in range(n + 1):
            a = math.radians(a0 + (a1 - a0) * i / n)
            pts.append((cx + r * math.cos(a), cy + r * math.sin(a)))
        self.line(*pts)

    def circle(self, cx, cy, r):
        self.arc(cx, cy, r, 0, 360)

    def dot(self, x, y, r):
        x, y = self.at(x, y)
        r = r * UNIT
        self.d.ellipse((x - r, y - r, x + r, y + r), fill=255)

    def rounded(self, x0, y0, x1, y1, r):
        """A rounded rectangle's outline."""
        self.arc(x0 + r, y0 + r, r, 180, 270)
        self.line((x0 + r, y0), (x1 - r, y0))
        self.arc(x1 - r, y0 + r, r, 270, 360)
        self.line((x1, y0 + r), (x1, y1 - r))
        self.arc(x1 - r, y1 - r, r, 0, 90)
        self.line((x1 - r, y1), (x0 + r, y1))
        self.arc(x0 + r, y1 - r, r, 90, 180)
        self.line((x0, y1 - r), (x0, y0 + r))


def leveling(p):
    # Leveling Mode: a line climbing to the right
    p.line((2.5, 17.5), (9, 11), (13, 15), (21, 7))
    p.line((15, 7), (21, 7), (21, 13))


def done(p):
    # Done Questing: a check in a circle
    p.circle(12, 12, 9.5)
    p.line((7.5, 12.3), (10.6, 15.4), (16.6, 9.2))


def night(p):
    # Done for the Night: a crescent moon (a circle with another taken out of its upper right)
    ax, ay, ar = 11.5, 12.5, 9
    bx, by, br = 17, 7.5, 7
    dx, dy = bx - ax, by - ay
    dd = math.hypot(dx, dy)
    a = (ar * ar - br * br + dd * dd) / (2 * dd)
    h = math.sqrt(ar * ar - a * a)
    mx, my = ax + a * dx / dd, ay + a * dy / dd
    i1 = (mx + h * dy / dd, my - h * dx / dd)
    i2 = (mx - h * dy / dd, my + h * dx / dd)

    def ang(cx, cy, pt):
        return math.degrees(math.atan2(pt[1] - cy, pt[0] - cx)) % 360
    # the big circle's outer edge, the long way round from one meeting point to the other (away from the small one)
    s1, s2 = ang(ax, ay, i1), ang(ax, ay, i2)
    mid = ang(ax, ay, (bx, by))
    first, second = (s1, s2) if not ((s1 < mid < s2) or (s2 < s1 and (mid > s1 or mid < s2))) else (s2, s1)
    p.arc(ax, ay, ar, first, second)
    # the small circle's edge inside the big one (towards the big one's centre)
    t1, t2 = ang(bx, by, i1), ang(bx, by, i2)
    toward = ang(bx, by, (ax, ay))
    inner = (t1, t2) if ((t1 < toward < t2) or (t2 < t1 and (toward > t1 or toward < t2))) else (t2, t1)
    p.arc(bx, by, br, inner[0], inner[1])


def ready(p):
    # Get Ready to Leave Town: out of a doorway, an arrow going
    p.line((9, 3), (5, 3), (5, 21), (9, 21))
    p.line((10, 12), (21, 12))
    p.line((16, 7), (21, 12), (16, 17))


def dungeon(p):
    # Go to a Dungeon: an arched gate with its portcullis down
    p.line((4, 21), (4, 11))
    p.arc(12, 11, 8, 180, 360)
    p.line((20, 11), (20, 21))
    p.line((2, 21), (22, 21))
    for x in (9.3, 14.7):
        top = 11 - math.sqrt(64 - (x - 12) ** 2)
        p.line((x, top + 1.2), (x, 21))
    p.line((4, 14.5), (20, 14.5))


def window(p):
    # Open Main Window: a window with its title bar
    p.rounded(2.5, 4, 21.5, 20, 2.5)
    p.line((2.5, 9), (21.5, 9))
    p.dot(6, 6.5, 1.05)
    p.dot(9, 6.5, 1.05)


def chars(p):
    # Your Characters: two people, one behind the other
    p.circle(9, 7.5, 3.8)
    p.line((2.5, 21), (2.5, 19.5))
    p.arc(6.5, 19.5, 4, 180, 270)
    p.line((6.5, 15.5), (11.5, 15.5))
    p.arc(11.5, 19.5, 4, 270, 360)
    p.line((15.5, 19.5), (15.5, 21))
    p.arc(15.2, 7.5, 3.8, 290, 70)
    p.arc(18, 19.5, 3.5, 290, 360)
    p.line((21.5, 19.5), (21.5, 21))


def render(name):
    pen = Pen()
    globals()[name](pen)
    alpha = pen.mask.resize((SIZE, SIZE), Image.LANCZOS)
    white = Image.new('L', (SIZE, SIZE), 255)
    return Image.merge('RGBA', (white, white, white, alpha))


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    for name in NAMES:
        img = render(name)
        img.save(OUT / f'{name}.tga', orientation=1)                # top-left first, 8 alpha bits, not compressed
        print('wrote', (OUT / f'{name}.tga').relative_to(ROOT))


if __name__ == '__main__':
    main()
