#!/usr/bin/env python3
"""Side panel pictures (left of the playfield, and right under the HUD).

Draws line art with PIL, cuts it into 8x8 hires characters (one colour per
cell, like the rest of the game), removes duplicates and writes panels.asm:
the character set data plus the screen and colour maps.

    python3 tools/make_panels.py            -> panels.asm
    python3 tools/make_panels.py --preview  -> also build/panels_preview.png
"""
import os
import random
import sys

from PIL import Image, ImageDraw

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from make_sprites import SKULL0, grid, outline  # noqa: E402

# character codes the game does not use (ROM letters/digits stay at $00-$3f;
# $a0 is the wall block, $c0-$c7 the power bar, $e0-$fe our own chars)
FREE = [c for c in range(0x40, 0xe0) if c != 0xa0 and not (0xc0 <= c <= 0xc7)]

YELLOW, WHITE, LBLUE, LRED, CYAN = 7, 1, 14, 10, 3
PREVIEW = {7: (240, 240, 110), 1: (255, 255, 255), 14: (120, 140, 255),
           10: (240, 120, 120), 3: (112, 220, 220)}


class Panel:
    """A picture made of layers; each layer has one C64 colour."""

    def __init__(self, cols, rows):
        self.w, self.h = cols * 8, rows * 8
        self.cols, self.rows = cols, rows
        self.layers = []

    def layer(self, color):
        im = Image.new("1", (self.w, self.h), 0)
        self.layers.append((color, im))
        return ImageDraw.Draw(im), im

    def cells(self):
        """-> list of (8 bytes, colour) per cell, row by row."""
        out = []
        for cy in range(self.rows):
            for cx in range(self.cols):
                bits = [[0] * 8 for _ in range(8)]
                best, best_n = YELLOW, 0
                for color, im in self.layers:
                    n = 0
                    for y in range(8):
                        for x in range(8):
                            if im.getpixel((cx * 8 + x, cy * 8 + y)):
                                bits[y][x] = 1
                                n += 1
                    if n > best_n:
                        best, best_n = color, n
                data = bytes(sum(b << (7 - i) for i, b in enumerate(row)) for row in bits)
                out.append((data, best))
        return out


def stars(panel, n, seed, avoid):
    """Stars on free cells, using only 3 shapes so they share characters."""
    rnd = random.Random(seed)
    shapes = [[(3, 3)], [(5, 5)], [(4, 3), (3, 4), (4, 4), (5, 4), (4, 5)]]
    used = set()
    for color in (WHITE, LBLUE):
        d, _ = panel.layer(color)
        for _ in range(n // 2):
            for _ in range(200):
                cx, cy = rnd.randrange(panel.cols), rnd.randrange(panel.rows)
                x, y = cx * 8, cy * 8
                near = any(abs(cx - ux) <= 1 and abs(cy - uy) <= 1 for ux, uy in used)
                hit = any(x0 < x + 8 and x < x1 and y0 < y + 8 and y < y1
                          for x0, y0, x1, y1 in avoid)
                if not near and not hit:
                    break
            else:
                continue                     # no room left: fewer stars
            used.add((cx, cy))
            for px, py in rnd.choice(shapes):
                d.point((x + px, y + py), fill=1)


def left_panel():
    p = Panel(10, 25)
    # ringed planet
    d, im = p.layer(YELLOW)
    cx, cy, r = 40, 44, 24
    d.ellipse((cx - r, cy - r, cx + r, cy + r), outline=1)
    for dy, gap in ((-12, 6), (-2, 10), (9, 4)):           # cloud bands
        half = int((r * r - dy * dy) ** 0.5) - 3
        d.line((cx - half, cy + dy, cx - gap, cy + dy), fill=1)
        d.line((cx + gap + 4, cy + dy, cx + half, cy + dy), fill=1)
    d.ellipse((cx - 13, cy - 21, cx - 5, cy - 15), outline=1)  # crater
    ring = Image.new("1", (p.w, p.h), 0)
    ImageDraw.Draw(ring).ellipse((cx - 38, cy - 8, cx + 38, cy + 10), outline=1)
    ImageDraw.Draw(ring).ellipse((cx - 34, cy - 5, cx + 34, cy + 7), outline=1)
    for y in range(p.h):
        for x in range(p.w):
            if not ring.getpixel((x, y)):
                continue
            inside = (x - cx) ** 2 + (y - cy) ** 2 <= r * r
            if inside and y < cy + 1:
                continue                     # behind the planet
            im.putpixel((x, y), 1)
    # front of the ring hides the planet outline between its two edges
    for y in range(cy + 2, cy + 8):
        for x in range(cx - r, cx + r + 1):
            if ring.getpixel((x, y)) == 0 and (x - cx) ** 2 + (y - cy) ** 2 <= (r + 1) ** 2:
                if abs((x - cx) ** 2 + (y - cy) ** 2 - r * r) < 2 * r:
                    im.putpixel((x, y), 0)

    # moon
    d, _ = p.layer(WHITE)
    d.ellipse((60, 84, 74, 98), outline=1)
    d.point((64, 89), fill=1)
    d.point((69, 93), fill=1)

    # the one button: red dome (rows 15-18) on a yellow box (rows 19-23)
    d, _ = p.layer(LRED)
    d.arc((14, 112, 66, 152), 180, 360, fill=1)           # dome
    d.line((14, 132, 14, 144), fill=1)                    # skirt
    d.line((66, 132, 66, 144), fill=1)
    d.arc((14, 138, 66, 150), 0, 180, fill=1)
    d.arc((22, 118, 50, 140), 200, 250, fill=1)           # shine
    d.arc((24, 120, 50, 142), 200, 240, fill=1)
    d, _ = p.layer(YELLOW)
    d.arc((4, 152, 76, 170), 180, 360, fill=1)            # box top
    d.arc((4, 152, 76, 170), 0, 180, fill=1)
    d.line((4, 161, 4, 182), fill=1)
    d.line((76, 161, 76, 182), fill=1)
    d.arc((4, 174, 76, 190), 0, 180, fill=1)
    for x in (14, 24, 56, 66):                            # screws
        d.point((x, 178), fill=1)
    stars(p, 18, 7, [(10, 16, 70, 72), (0, 34, 80, 56), (58, 82, 76, 100), (2, 110, 78, 192)])
    return p


def right_panel():
    p = Panel(10, 12)
    d, im = p.layer(YELLOW)
    big = [[0] * 72 for _ in range(63)]
    sk = grid(SKULL0, "bottom")
    for y in range(21):
        for x in range(24):
            if sk[y][x]:
                for dy in range(3):
                    for dx in range(3):
                        big[y * 3 + dy][x * 3 + dx] = 1
    edge = [[1 if big[y][x] and not all(
        0 <= x + ox < 72 and 0 <= y + oy < 63 and big[y + oy][x + ox]
        for ox, oy in ((1, 0), (-1, 0), (0, 1), (0, -1))) else 0
        for x in range(72)] for y in range(63)]
    ox, oy = 4, 96 - 63 - 4
    for y in range(63):
        for x in range(72):
            if edge[y][x]:
                im.putpixel((ox + x, oy + y), 1)
    stars(p, 10, 11, [(4, 30, 76, 92)])
    return p


def main():
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    panels = [("left", left_panel(), 0, 0), ("right", right_panel(), 30, 13)]
    chars = {bytes(8): 32}            # empty cell -> space
    charset = []
    maps = []
    for name, p, col, row in panels:
        scr, colr = [], []
        for data, color in p.cells():
            if data not in chars:
                assert len(charset) < len(FREE), "out of free characters"
                chars[data] = FREE[len(charset)]
                charset.append((FREE[len(charset)], data))
            scr.append(chars[data])
            colr.append(color)
        maps.append((name, p, col, row, scr, colr))
    print(f"{len(charset)} characters used of {len(FREE)} free")

    lines = ["// generated by tools/make_panels.py -- do not edit",
             f".var PANEL_CHARS = {len(charset)}",
             "panel_char_codes:"]
    lines += ["\t.byte " + ",".join(f"${c:02x}" for c, _ in charset[i:i + 16])
              for i in range(0, len(charset), 16)]
    lines.append("panel_char_data:")
    lines += ["\t.byte " + ",".join(f"${b:02x}" for b in data) for _, data in charset]
    for name, p, col, row, scr, colr in maps:
        lines.append(f".var PANEL_{name.upper()}_COL = {col}")
        lines.append(f".var PANEL_{name.upper()}_ROW = {row}")
        lines.append(f".var PANEL_{name.upper()}_W = {p.cols}")
        lines.append(f".var PANEL_{name.upper()}_H = {p.rows}")
        lines.append(f"panel_{name}_scr:")
        lines += ["\t.byte " + ",".join(f"${c:02x}" for c in scr[r * p.cols:(r + 1) * p.cols])
                  for r in range(p.rows)]
        lines.append(f"panel_{name}_col:")
        lines += ["\t.byte " + ",".join(str(c) for c in colr[r * p.cols:(r + 1) * p.cols])
                  for r in range(p.rows)]
    with open(os.path.join(root, "panels.asm"), "w") as fh:
        fh.write("\n".join(lines) + "\n")

    if "--preview" in sys.argv:
        s = 3
        im = Image.new("RGB", (320 * s, 200 * s), (62, 49, 162))
        for name, p, col, row, scr, colr in maps:
            cells = p.cells()
            for i, (data, color) in enumerate(cells):
                cx, cy = col + i % p.cols, row + i // p.cols
                for y in range(8):
                    for x in range(8):
                        if data[y] >> (7 - x) & 1:
                            for dy in range(s):
                                for dx in range(s):
                                    im.putpixel(((cx * 8 + x) * s + dx, (cy * 8 + y) * s + dy),
                                                PREVIEW[color])
        os.makedirs(os.path.join(root, "build"), exist_ok=True)
        im.save(os.path.join(root, "build", "panels_preview.png"))


if __name__ == "__main__":
    main()
