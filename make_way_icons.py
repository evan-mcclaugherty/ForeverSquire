"""Write the wayfinding pictures (ROUTE-20, UI-56): white or grey shapes the game tints by task.

11-25: the crystal beacon (A1, "with different colors like A2 for different things"), the compass bar's marks (F2): a
faceted crystal (its four faces in four greys, so a tint keeps them apart), a soft glow, a chevron, a heart and a small
triangle. Drawn eight times over and scaled to 64 x 64, written as 32-bit TGA like UI/Icons/*.tga (make_rail_icons.py).
install_addon.WAY_ICONS carries them into the game.
"""
import math
from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent
OUT = ROOT / 'AddOns' / 'ArthasForever2' / 'UI' / 'Icons'
SIZE = 64
BIG = SIZE * 8
NAMES = ['crystal', 'glow', 'chevron', 'heart', 'tri']
# ROUTE-14d (11-25, I2 "i like I2 flat discs and the new height"): the task glyphs over a head, line icons on the 24 grid
GLYPHS = ['g_pickup', 'g_turnin', 'g_objective', 'g_coin', 'g_hammer', 'g_bank', 'g_mail', 'g_gavel', 'g_book',
          'g_feather', 'g_moon', 'g_heart', 'g_pin']


def sc(*pts):
    return [(x * BIG / 64, y * BIG / 64) for x, y in pts]


def crystal():
    img = Image.new('RGBA', (BIG, BIG), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    top, right, bottom, left, mid = (32, 3), (54, 32), (32, 61), (10, 32), (32, 30)
    for pts, g in (((top, left, mid), 255), ((top, right, mid), 214), ((left, bottom, mid), 150), ((right, bottom, mid), 112)):
        d.polygon(sc(*pts), fill=(g, g, g, 255))
    d.line(sc(top, right, bottom, left, top), fill=(255, 255, 255, 255), width=int(BIG / 64 * 2.4), joint='curve')
    d.line(sc((22, 18), (28, 10)), fill=(255, 255, 255, 220), width=int(BIG / 64 * 2))           # a glint
    return img


def glow():
    img = Image.new('RGBA', (BIG, BIG), (255, 255, 255, 0))
    px = img.load()
    c = BIG / 2
    for y in range(BIG):
        for x in range(BIG):
            r = math.hypot(x - c, y - c) / c
            a = max(0.0, 1 - r) ** 2.2
            px[x, y] = (255, 255, 255, int(a * 255))
    return img


def stroke_img(points_list, width):
    img = Image.new('RGBA', (BIG, BIG), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    w = int(BIG / 64 * width)
    for pts in points_list:
        p = sc(*pts)
        d.line(p, fill=(255, 255, 255, 255), width=w, joint='curve')
        r = w / 2
        for x, y in p:
            d.ellipse((x - r, y - r, x + r, y + r), fill=(255, 255, 255, 255))
    return img


def chevron():
    return stroke_img([((22, 12), (42, 32), (22, 52))], 8)


def heart():
    img = Image.new('RGBA', (BIG, BIG), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    pts = []
    for i in range(361):
        t = math.radians(i)
        x = 16 * math.sin(t) ** 3
        y = 13 * math.cos(t) - 5 * math.cos(2 * t) - 2 * math.cos(3 * t) - math.cos(4 * t)
        pts.append((32 + x * 1.75, 30 - y * 1.75))
    d.polygon(sc(*pts), fill=(255, 255, 255, 255))
    return img


def tri():
    img = Image.new('RGBA', (BIG, BIG), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.polygon(sc((32, 10), (56, 52), (8, 52)), fill=(255, 255, 255, 255))
    return img


def glyph(draw):
    from make_rail_icons import Pen
    pen = Pen()
    draw(pen)
    return pen.mask


def g_pickup(p):
    p.line((12, 4.5), (12, 14)); p.dot(12, 19, 1.6)


def g_turnin(p):
    p.arc(12, 8.5, 3.6, 180, 405)
    p.line((12 + 3.6 * math.cos(math.radians(45)), 8.5 + 3.6 * math.sin(math.radians(45))), (12, 13), (12, 14.5))
    p.dot(12, 19, 1.6)


def g_objective(p):
    p.circle(12, 12, 7.5); p.circle(12, 12, 2.6)
    p.line((12, 1.8), (12, 4.6)); p.line((12, 19.4), (12, 22.2)); p.line((1.8, 12), (4.6, 12)); p.line((19.4, 12), (22.2, 12))


def g_coin(p):
    p.circle(12, 12, 8.5); p.circle(12, 12, 4.2)


def g_hammer(p):
    p.rounded(5, 4, 19, 10, 1.5); p.line((12, 10), (12, 21))


def g_bank(p):
    p.line((3, 10), (12, 4), (21, 10))
    for x in (5.5, 10, 14, 18.5):
        p.line((x, 11), (x, 18))
    p.line((3, 20.5), (21, 20.5))


def g_mail(p):
    p.rounded(3, 6, 21, 19, 2); p.line((3.8, 7.5), (12, 13.5), (20.2, 7.5))


def g_gavel(p):
    p.line((12.5, 3), (21, 11.5), (17.5, 15), (9, 6.5), (12.5, 3))
    p.line((11.2, 10.8), (3.5, 18.5)); p.line((12, 21), (21, 21))


def g_book(p):
    p.line((12, 6.5), (4, 5), (4, 18.5), (12, 20), (20, 18.5), (20, 5), (12, 6.5), (12, 20))


def g_feather(p):
    p.line((19.5, 4.5), (13, 6.5), (8.5, 10.5), (6, 16), (5, 20))
    p.line((19.5, 4.5), (18, 11), (13.5, 16), (8, 19.2), (5, 20))
    p.line((5, 20), (14, 11))


def g_moon(p):
    from make_rail_icons import night
    night(p)


def g_heart(p):
    pts = []
    for i in range(0, 361, 6):
        t = math.radians(i)
        x = 16 * math.sin(t) ** 3
        y = 13 * math.cos(t) - 5 * math.cos(2 * t) - 2 * math.cos(3 * t) - math.cos(4 * t)
        pts.append((12 + x * 0.52, 12.5 - y * 0.52))
    p.line(*pts)


def g_pin(p):
    p.arc(12, 9.5, 6, 135, 405)
    p.line((12 + 6 * math.cos(math.radians(135)), 9.5 + 6 * math.sin(math.radians(135))), (12, 21),
           (12 + 6 * math.cos(math.radians(45)), 9.5 + 6 * math.sin(math.radians(45))))
    p.dot(12, 9.5, 2)


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    for name in GLYPHS:
        mask = glyph(globals()[name]).resize((SIZE, SIZE), Image.LANCZOS)
        white = Image.new('L', (SIZE, SIZE), 255)
        Image.merge('RGBA', (white, white, white, mask)).save(OUT / f'{name}.tga', orientation=1)
        print('wrote', (OUT / f'{name}.tga').relative_to(ROOT))
    for name in NAMES:
        img = globals()[name]().resize((SIZE, SIZE), Image.LANCZOS)
        img.save(OUT / f'{name}.tga', orientation=1)                # top-left first, 8 alpha bits, not compressed
        print('wrote', (OUT / f'{name}.tga').relative_to(ROOT))


if __name__ == '__main__':
    main()
