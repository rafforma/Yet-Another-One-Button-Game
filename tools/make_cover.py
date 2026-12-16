#!/usr/bin/env python3
"""Cover picture (itch.io size 630x500) made from the game's own graphics:
the multicolour side panels, the character boss, sprites, walls, and the
title in the C64 font.

    python3 tools/make_cover.py [--chargen PATH]  -> media/cover.png

The C64 character ROM is not part of the repository: by default it is read
from VICE (~/.local/share/vice/C64/chargen-901225-01.bin).
"""
import os
import sys

from PIL import Image

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import boss_art  # noqa: E402
import make_panels as mp  # noqa: E402
import make_sprites as ms  # noqa: E402

W, H = 315, 250            # C64 pixels; saved 2x
PAL = mp.PAL
BLUE = PAL[6]


class Canvas:
    def __init__(self):
        self.im = Image.new("RGB", (W, H), BLUE)

    def px(self, x, y, c):
        if 0 <= x < W and 0 <= y < H:
            self.im.putpixel((x, y), PAL[c] if isinstance(c, int) else c)

    def bitmap(self, rows, x0, y0, c, scale=1):
        for y, row in enumerate(rows):
            for x, on in enumerate(row):
                if on:
                    for dy in range(scale):
                        for dx in range(scale):
                            self.px(x0 + x * scale + dx, y0 + y * scale + dy, c)


def chargen(path):
    data = open(path, "rb").read()
    def glyph(ch):
        if "A" <= ch <= "Z":
            code = ord(ch) - 64
        elif ch == " ":
            code = 32
        else:
            code = ord(ch)                       # digits, punctuation
        return [[data[code * 8 + y] >> (7 - x) & 1 for x in range(8)] for y in range(8)]
    return glyph


def text(cv, glyph, s, y, c, scale=1, shadow=None):
    x0 = (W - len(s) * 8 * scale) // 2
    for i, ch in enumerate(s):
        g = glyph(ch)
        if shadow is not None:
            cv.bitmap(g, x0 + i * 8 * scale + scale, y + scale, shadow, scale)
        cv.bitmap(g, x0 + i * 8 * scale, y, c, scale)


def panel(cv, p, x0, y0):
    """draw a make_panels Panel (multicolour, wide pixels)"""
    for i, (data, color) in enumerate(p.cells()):
        cx, cy = i % p.cols, i // p.cols
        for y in range(8):
            for x in range(4):
                val = data[y] >> (6 - 2 * x) & 3
                if val:
                    c = {1: mp.D022, 2: mp.D023, 3: color & 7}[val]
                    for dx in range(2):
                        cv.px(x0 + cx * 8 + x * 2 + dx, y0 + cy * 8 + y, c)


def main():
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    path = os.path.expanduser("~/.local/share/vice/C64/chargen-901225-01.bin")
    if "--chargen" in sys.argv:
        path = sys.argv[sys.argv.index("--chargen") + 1]
    glyph = chargen(path)
    cv = Canvas()

    # side panels, full height
    panel(cv, mp.left_panel(), 0, 46)
    panel(cv, mp.right_panel(), W - 80, 46)
    for y in range(0, 46):                       # a few stars above them
        for x in (13, 47, 61, 260, 291, 302):
            if (x * 7 + y * 13) % 23 == 0:
                cv.px(x, y, 1)

    # corridor: walls like in the game (red block, yellow stripe)
    left, right = 88, W - 88                     # inner edges
    for y in range(52, H):
        for x in range(left - 8, left - 3):
            cv.px(x, y, 2)
        for x in range(left - 3, left):
            cv.px(x, y, 7)
        for x in range(right, right + 3):
            cv.px(x, y, 7)
        for x in range(right + 3, right + 8):
            cv.px(x, y, 2)
    for y in range(52, H):                       # corridor background
        for x in range(left, right):
            cv.px(x, y, BLUE)
    for i in range(22):                          # corridor stars
        cv.px(left + (i * 37) % (right - left), 60 + (i * 53) % 180, 1 if i % 3 else 4)

    # the boss, centred in the corridor
    g = boss_art.frame(0)
    bx = (W - boss_art.W) // 2
    cv.bitmap(g, bx, 56, 7)

    # laser from its mouth, eyes, the player's ship and its shots
    mouth = bx + 56
    for y in range(56 + 64, 212):
        for x in range(mouth, mouth + 16):
            cv.px(x, y, 3)                       # solid beam, one colour
    fr = {name: g for name, g, _ in ms.frames()}
    cv.bitmap(fr["EYE0"], left + 6, 136, 7)
    cv.bitmap(fr["EYE1"], right - 30, 152, 7)
    cv.bitmap(fr["CAP1"], left + 30, 176, 7)
    ship_x = right - 44
    cv.bitmap(fr["SHIP0"], ship_x, 216, 7)
    for k, y in enumerate((168, 186, 202)):      # shots going up
        for dy in range(4):
            for dx in range(2):
                cv.px(ship_x + 11 + dx, y + dy, 7)

    # title and author
    text(cv, glyph, "YET ANOTHER", 6, 7, 2, shadow=0)
    text(cv, glyph, "ONE BUTTON GAME", 26, 1, 2, shadow=0)
    for y in range(H - 16, H):                   # band for the credit
        for x in range(W):
            cv.px(x, y, 0)
    text(cv, glyph, "PROGRAMMED BY ANNINAGAMES", H - 12, 3)

    out = os.path.join(root, "media")
    os.makedirs(out, exist_ok=True)
    cv.im.resize((W * 2, H * 2), Image.NEAREST).save(os.path.join(out, "cover.png"))
    print("media/cover.png", W * 2, "x", H * 2)


if __name__ == "__main__":
    main()
