"""Write arthas.ico for the Forever application: a frost star on a midnight disc.

Distinct from the retail app's gold coin at a glance, so the two never get mixed up on the taskbar.
Needs Pillow (pip install pillow). Run once; the file is small.
"""
import math
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter

SIZE = 512
MIDNIGHT = (14, 18, 40)
DEEP = (22, 32, 72)
RIM = (120, 190, 240)
FROST = (225, 243, 255)
GLOW = (90, 170, 230)


def draw():
    img = Image.new('RGBA', (SIZE, SIZE), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    c = SIZE / 2
    r = SIZE / 2 - 6
    # The disc, darker at the edge, lit from the centre.
    steps = 60
    for i in range(steps):
        t = i / (steps - 1)
        rad = r * (1 - t)
        col = tuple(int(MIDNIGHT[k] + (DEEP[k] - MIDNIGHT[k]) * (1 - t) ** 1.6) for k in range(3))
        d.ellipse((c - rad, c - rad, c + rad, c + rad), fill=col + (255,))
    # A thin icy rim.
    d.ellipse((c - r, c - r, c + r, c + r), outline=RIM + (255,), width=int(SIZE * 0.025))
    # A soft glow behind the star.
    glow = Image.new('RGBA', (SIZE, SIZE), (0, 0, 0, 0))
    gd = ImageDraw.Draw(glow)
    gr = r * 0.52
    gd.ellipse((c - gr, c - gr, c + gr, c + gr), fill=GLOW + (120,))
    glow = glow.filter(ImageFilter.GaussianBlur(SIZE * 0.07))
    img.alpha_composite(glow)
    d = ImageDraw.Draw(img)
    # Six spokes with chevrons: a frost star.
    spoke = r * 0.60
    w = int(SIZE * 0.035)
    for k in range(6):
        a = math.radians(k * 60 - 90)
        ux, uy = math.cos(a), math.sin(a)
        d.line((c, c, c + ux * spoke, c + uy * spoke), fill=FROST + (255,), width=w)
        for frac in (0.55, 0.8):
            px, py = c + ux * spoke * frac, c + uy * spoke * frac
            arm = spoke * 0.18
            for sign in (-1, 1):
                b = a + sign * math.radians(55)
                d.line((px, py, px + math.cos(b) * arm, py + math.sin(b) * arm), fill=FROST + (255,), width=int(w * 0.8))
    cr = r * 0.09
    d.ellipse((c - cr, c - cr, c + cr, c + cr), fill=FROST + (255,))
    return img


def build(path):
    img = draw()
    sizes = [(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)]
    img.save(path, format='ICO', sizes=sizes)
    img.resize((256, 256), Image.LANCZOS).save(Path(path).with_suffix('.png'))
    return path


if __name__ == '__main__':
    print('wrote', build(Path(__file__).with_name('arthas.ico')))
