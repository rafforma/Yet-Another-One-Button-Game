#!/usr/bin/env python3
"""Cover picture at C64 resolution (320x200): a multicolour space scene in
the style of the side panels (shaded crescent moon, nebula, starbursts,
coloured stars), a big tilted version of the player's ship on the left, and
the title and the author in the C64 font.

    python3 tools/make_cover.py [--chargen PATH]  -> media/cover.png

The C64 character ROM is not part of the repository: by default it is read
from VICE (~/.local/share/vice/C64/chargen-901225-01.bin).
"""
import math
import os
import random
import sys

from PIL import Image

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import make_panels as mp  # noqa: E402
import make_sprites as ms  # noqa: E402

W, H = 320, 200
PAL = mp.PAL


def chargen(path):
    data = open(path, "rb").read()

    def glyph(ch):
        code = ord(ch) - 64 if "A" <= ch <= "Z" else ord(ch)
        return [[data[code * 8 + y] >> (7 - x) & 1 for x in range(8)] for y in range(8)]
    return glyph


def scene():
    """the whole screen as one multicolour panel (160x200 wide pixels)"""
    p = mp.Panel(40, 25, 0, 0)
    # keep the text areas clear: title rows 3-8, author rows 22-23
    for cy in list(range(3, 9)) + [22, 23]:
        for cx in range(5, 35):
            p.blocked.add((cx, cy))
    for cy in range(10, 23):                                   # room for the ship
        for cx in range(0, 13):
            p.blocked.add((cx, cy))
    mp.sphere(p, 134, 134, 34, (-1, -0.35, -0.35), mp.YELLOW)  # yellow crescent
    mp.sphere(p, 112, 98, 8, (-0.5, -0.7, 1), mp.CYAN, crescent=False)
    mp.sphere(p, 14, 12, 7, (-0.6, -0.8, 0.9), mp.WHITE, crescent=False)
    mp.starburst(p, 146, 14, mp.WHITE, arm=6, halo=10)
    mp.starburst(p, 82, 104, mp.CYAN)
    mp.starburst(p, 12, 186, mp.CYAN, arm=5, halo=9)
    # nebula: a purple band of dots across the middle
    rnd = random.Random(5)
    for cy in range(9, 22):
        for cx in range(8, 36):
            band = abs((cx - 8) * 0.45 - (cy - 9) - 0.5)
            if (cx, cy) in p.used or (cx, cy) in p.blocked or rnd.random() > 0.8 - band * 0.22:
                continue
            for x, y, val in rnd.choice(mp.NEBULA_SHAPES):
                p.put(cx * 4 + x, cy * 8 + y, val, rnd.choice((mp.PURPLE, mp.PURPLE, mp.WHITE)))
            p.used.add((cx, cy))
    mp.starfield(p, 150, 9, (mp.WHITE, mp.WHITE, mp.CYAN, mp.PURPLE), gap=0)
    return p


def ship(im, cx=54, cy=132, angle=15):
    """a big version of the player's ship drawn with polygons at C64
    resolution: pointed fuselage with cyan cockpit, swept stepped wings with
    cannons, engine flame; tilted by angle degrees, black drop shadow"""
    from PIL import ImageDraw
    a = math.radians(angle)
    ca, sa = math.cos(a), math.sin(a)

    def tr(pts, mirror=False):
        out = []
        for x, y in pts:
            x = -x if mirror else x
            out.append((cx + x * ca - y * sa, cy + x * sa + y * ca))
        return out

    body = [(0, -38), (7, -24), (10, -6), (11, 12), (7, 22), (-7, 22), (-11, 12), (-10, -6), (-7, -24)]
    wing = [(9, -4), (24, 2), (40, 10), (48, 16), (48, 24), (34, 20), (10, 18)]
    cannon_in = [(22, -14), (27, -14), (27, 8), (22, 8)]
    cannon_out = [(41, 0), (46, 0), (46, 18), (41, 18)]
    cockpit = [(0, -28), (4, -18), (4, -8), (-4, -8), (-4, -18)]
    flame_out = [(-6, 22), (6, 22), (0, 40)]
    flame_in = [(-3, 22), (3, 22), (0, 32)]
    cuts = [[(12, 8), (44, 19)], [(0, -2), (0, 16)]]          # panel lines

    layers = []                                                # (polygons/lines, colour)
    hull = [tr(body)] + [tr(p_, m) for p_ in (wing, cannon_in, cannon_out) for m in (False, True)]
    layers.append(("poly", hull, 7))
    layers.append(("poly", [tr(flame_out)], 2))
    layers.append(("poly", [tr(flame_in)], 7))
    layers.append(("poly", [tr(cockpit)], 3))
    layers.append(("line", [tr(c, m) for c in cuts for m in (False, True)], mp.D021))

    def render(kind, shapes):
        m = Image.new("1", (W, H), 0)
        d = ImageDraw.Draw(m)
        for sh in shapes:
            if kind == "poly":
                d.polygon(sh, fill=1)
            else:
                d.line(sh, fill=1)
        return m

    shadow = render("poly", hull + [tr(flame_out)])
    for y in range(H - 2):
        for x in range(W - 2):
            if shadow.getpixel((x, y)):
                im.putpixel((x + 2, y + 2), PAL[0])
    for kind, shapes, c in layers:
        m = render(kind, shapes)
        for y in range(H):
            for x in range(W):
                if m.getpixel((x, y)):
                    im.putpixel((x, y), PAL[c])


def main():
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    path = os.path.expanduser("~/.local/share/vice/C64/chargen-901225-01.bin")
    if "--chargen" in sys.argv:
        path = sys.argv[sys.argv.index("--chargen") + 1]
    glyph = chargen(path)

    im = Image.new("RGB", (W, H), PAL[mp.D021])
    p = scene()
    for i, (data, color) in enumerate(p.cells()):
        cx, cy = i % p.cols, i // p.cols
        for y in range(8):
            for x in range(4):
                val = data[y] >> (6 - 2 * x) & 3
                if val:
                    rgb = PAL[{1: mp.D022, 2: mp.D023, 3: color & 7}[val]]
                    im.putpixel((cx * 8 + x * 2, cy * 8 + y), rgb)
                    im.putpixel((cx * 8 + x * 2 + 1, cy * 8 + y), rgb)

    def text(s, y, color, scale=1, shadow=None):
        x0 = (W - len(s) * 8 * scale) // 2
        for i, ch in enumerate(s):
            g = glyph(ch)
            for layer, (ox, oy, c) in enumerate(((scale, scale, shadow), (0, 0, color))):
                if c is None:
                    continue
                for gy in range(8):
                    for gx in range(8):
                        if g[gy][gx]:
                            for dy in range(scale):
                                for dx in range(scale):
                                    im.putpixel((x0 + i * 8 * scale + gx * scale + dx + ox,
                                                 y + gy * scale + dy + oy), PAL[c])

    ship(im)
    text("YET ANOTHER", 28, 7, 2, shadow=0)
    text("ONE BUTTON GAME", 50, 1, 2, shadow=0)
    text("PROGRAMMED BY ANNINAGAMES", 180, 3)

    out = os.path.join(root, "media")
    os.makedirs(out, exist_ok=True)
    im.save(os.path.join(out, "cover.png"))
    print("media/cover.png", W, "x", H)


if __name__ == "__main__":
    main()
