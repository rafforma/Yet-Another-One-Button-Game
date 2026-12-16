#!/usr/bin/env python3
"""Cover picture at C64 resolution (320x200): a multicolour space scene in
the style of the side panels (shaded crescent moons, nebula, starbursts,
coloured stars) with the title and the author in the C64 font.

    python3 tools/make_cover.py [--chargen PATH]  -> media/cover.png

The C64 character ROM is not part of the repository: by default it is read
from VICE (~/.local/share/vice/C64/chargen-901225-01.bin).
"""
import os
import random
import sys

from PIL import Image

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import make_panels as mp  # noqa: E402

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
    mp.sphere(p, 24, 128, 46, (-1, -0.5, -0.3), mp.GREEN)      # big green crescent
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

    text("YET ANOTHER", 28, 7, 2, shadow=0)
    text("ONE BUTTON GAME", 50, 1, 2, shadow=0)
    text("PROGRAMMED BY ANNINAGAMES", 180, 3)

    out = os.path.join(root, "media")
    os.makedirs(out, exist_ok=True)
    im.save(os.path.join(out, "cover.png"))
    print("media/cover.png", W, "x", H)


if __name__ == "__main__":
    main()
