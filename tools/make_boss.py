#!/usr/bin/env python3
"""Build the boss sprites (multicolour, 64 bytes each) -> boss_sprites.bin.

Multicolour sprites have fat pixels (12 x 21 per sprite) in 3 colours:
  1 = $d025 blue (the tiles' dark), 3 = $d026 light blue (the tiles' light),
  2 = the sprite's own colour: the accent (polarity white / red, or the
      neutral yellow of the armour). 0 = transparent.
Shaded like the tiles: light from the top left.

    python3 tools/make_boss.py            -> boss_sprites.bin
    python3 tools/make_boss.py --preview  -> also build/boss_preview.png

The frame order must match the BF_* constants in boss.asm.
"""
import math
import os
import sys

SW, SH = 12, 21                     # a sprite in fat pixels
BAYER = [[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]]
LIGHT = (-0.55, -0.6, 0.58)


class Canvas:
    def __init__(self, w, h):
        self.w, self.h = w, h
        self.p = [[0] * w for _ in range(h)]

    def set(self, x, y, v):
        x, y = int(x), int(y)
        if 0 <= x < self.w and 0 <= y < self.h:
            self.p[y][x] = v

    def get(self, x, y):
        return self.p[y][x] if 0 <= x < self.w and 0 <= y < self.h else 0

    def cell(self, cx, cy):
        """the sprite at fat pixel (cx, cy) -> 63 bytes + 1"""
        out = bytearray()
        for y in range(SH):
            for b in range(3):
                v = 0
                for k in range(4):
                    v = (v << 2) | self.get(cx + b * 4 + k, cy + y)
                out.append(v)
        out.append(0)
        return bytes(out)


def level(i, x, y):
    """light intensity 0..1 -> colour, ordered dither between the steps"""
    t = BAYER[y % 4][x % 4] / 16
    if i < 0.08:
        return 1 if (i + 0.12) / 0.2 > t else 0
    if i < 0.36:
        return 1
    if i < 0.6:
        return 3 if (i - 0.36) / 0.24 > t else 1
    return 3


def shade_ellipse(c, cx, cy, rx, ry, flat=0.0, rim=True):
    """a shaded dome (rx in fat pixels, ry in lines)"""
    for y in range(c.h):
        for x in range(c.w):
            dx, dy = (x + .5 - cx) / rx, (y + .5 - cy) / ry
            d = dx * dx + dy * dy
            if d > 1:
                continue
            nz = math.sqrt(1 - d)
            n = (dx * (1 - flat), dy * (1 - flat), nz + flat)
            m = math.sqrt(sum(v * v for v in n))
            i = sum(a * b for a, b in zip(n, LIGHT)) / m
            v = level(i, x, y)
            if rim and d > 0.78 and dx + dy > 0.3:          # dark rim, lower right
                v = 1
            c.set(x, y, v)


def panel(c, x0, y0, x1, y1, bevel=1):
    """a flat plate: lit top/left edge, dark bottom/right edge, dithered face"""
    for y in range(y0, y1):
        for x in range(x0, x1):
            if y < y0 + bevel or x < x0 + 1:
                v = 3
            elif y >= y1 - bevel or x >= x1 - 1:
                v = 1
            else:
                v = 3 if BAYER[y % 4][x % 4] < 6 else 1
            c.set(x, y, v)


def hline(c, x0, x1, y, v):
    for x in range(x0, x1):
        c.set(x, y, v)


def vline(c, x, y0, y1, v):
    for y in range(y0, y1):
        c.set(x, y, v)


def mirror_x(c, x0, x1):
    """copy columns x0..x1-1 mirrored onto the right of the canvas"""
    for y in range(c.h):
        for x in range(x0, x1):
            c.set(c.w - 1 - x, y, c.p[y][x])


# ------------------------------------------------------------- sentinel
# canvas 48 x 50 fat pixels: left pod at x 0-11 (y 8-49), hub x 12-35
# (y 0-41), right pod x 36-47 (y 8-49)
POD_DY = 8


def sentinel(core_open):
    c = Canvas(48, 50)
    # hub: dome
    shade_ellipse(c, 24, 14, 10, 13, flat=0.1)
    hline(c, 23, 25, 0, 3)                                  # antenna
    vline(c, 24, 0, 3, 3)
    c.set(23, 1, 2); c.set(24, 1, 2)                        # beacon (accent)
    for x in (17, 21, 26, 30):                              # dome lights
        c.set(x, 9 + abs(x - 23) // 3, 2)
    for y in range(3, 14):                                  # dome seams
        w = 10 * math.sqrt(max(0, 1 - ((y + .5 - 14) / 13) ** 2))
        for f in (-0.45, 0.45):
            c.set(24 + f * w, y, 1)
    for x in range(15, 34):
        if c.get(x, 7):
            c.set(x, 7, 1)
    # hub: belt with windows
    panel(c, 12, 14, 36, 21)
    for x in (14, 18, 28, 32):
        hline(c, x, x + 2, 16, 2)
        hline(c, x, x + 2, 17, 2)
        hline(c, x, x + 2, 18, 1)
    hline(c, 22, 26, 17, 1)
    # hub: the lower body, tapering
    for y in range(21, 42):
        half = max(1, round(12 * math.sqrt(max(0, 1 - ((y - 21) / 21.5) ** 2))))
        for x in range(24 - half, 24 + half):
            dx = (x + .5 - 24) / half
            i = 0.62 - 0.5 * dx - 0.45 * (y - 21) / 20
            v = level(i, x, y)
            if x == 24 - half or y == 21:
                v = 3
            if x == 24 + half - 1 or y == 41:
                v = 1
            c.set(x, y, v)
    # the core hatch
    for y in range(24, 37):
        for x in range(18, 30):
            dx, dy = (x + .5 - 24) / 6, (y + .5 - 30.5) / 6.5
            d = dx * dx + dy * dy
            if d > 1:
                continue
            if d > 0.72:
                v = 1 if dx + dy > 0 else 3                 # its frame
            elif core_open:
                v = 2 if d < 0.18 or (0.4 < d < 0.55) else (1 if d > 0.55 else 3)
            else:
                v = 1 if (y % 3 == 0) else 3                 # closed shutters
                if abs(x + .5 - 24) < 1:
                    v = 1
            c.set(x, y, v)
    for x in (15, 32):                                      # vents
        for y in (24, 27, 30):
            c.set(x, y, 1)
    # left pod: arm from the hub, then the shaded ball
    for k in range(10):
        y = 15 + k * 0.5
        c.set(12 - k, int(y), 3)
        c.set(12 - k, int(y) + 1, 1)
    shade_ellipse(c, 6, POD_DY + 17, 6, 11)
    for y in range(POD_DY + 13, POD_DY + 22):               # the polarity eye
        for x in range(2, 10):
            dx, dy = (x + .5 - 6) / 3, (y + .5 - (POD_DY + 17.5)) / 4
            d = dx * dx + dy * dy
            if d <= 1:
                c.set(x, y, 2 if d > 0.3 else (1 if d > 0.08 else 3))
    for x in (2, 6, 9):                                     # thrusters
        vline(c, x, POD_DY + 28, POD_DY + 33, 1)
        c.set(x, POD_DY + 33, 2)
    hline(c, 2, 11, POD_DY + 27, 1)
    # right pod: the mirror of the left one (the arm too)
    mirror_x(c, 0, 12)
    return c


# frames: hub TL, TR, BL, BR (closed), BL, BR (open), pod L top, bottom,
# pod R top, bottom
def frames():
    closed, opened = sentinel(False), sentinel(True)
    f = [closed.cell(12, 0), closed.cell(24, 0), closed.cell(12, 21), closed.cell(24, 21),
         opened.cell(12, 21), opened.cell(24, 21),
         closed.cell(0, POD_DY), closed.cell(0, POD_DY + 21),
         closed.cell(36, POD_DY), closed.cell(36, POD_DY + 21)]
    return f, (closed, opened)


PAL = {0: (0, 0, 0), 1: (62, 81, 240), 3: (136, 152, 255)}
ACC = {"yellow": (255, 255, 92), "white": (255, 255, 255), "red": (189, 81, 108)}


def preview(canvases, path):
    from PIL import Image
    S = 4
    w = sum(c.w * 2 + 8 for c in canvases)
    h = max(c.h for c in canvases)
    im = Image.new("RGB", (w * S, h * S), (0, 0, 0))
    px = im.load()
    ox = 0
    for c in canvases:
        for y in range(c.h):
            for x in range(c.w):
                v = c.p[y][x]
                if v == 2:
                    col = ACC["white"] if x < 12 else ACC["red"] if x >= 36 else ACC["yellow"]
                else:
                    col = PAL[v]
                for k in range(2 * S):
                    for j in range(S):
                        px[(ox + x * 2) * S + k, y * S + j] = col
        ox += c.w * 2 + 8
    im.save(path)


def main():
    f, cs = frames()
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    with open(os.path.join(root, "boss_sprites.bin"), "wb") as fh:
        fh.write(b"".join(f))
    if "--preview" in sys.argv:
        os.makedirs(os.path.join(root, "build"), exist_ok=True)
        preview(cs, os.path.join(root, "build", "boss_preview.png"))
    print(f"boss_sprites.bin: {len(f)} frames")


if __name__ == "__main__":
    main()
