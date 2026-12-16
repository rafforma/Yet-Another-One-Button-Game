#!/usr/bin/env python3
"""Multicolour side panels: space scenery left and right of the playfield.

The pictures are drawn at multicolour resolution (each cell is 4x8 wide
pixels) with 4 values per pixel:
    0 background ($d021 blue)   1 $d022 grey   2 $d023 light grey
    3 the cell's own colour (colour RAM 0-7: white, yellow, cyan, ...)
They are cut into characters, duplicates removed, and written to
panels.asm (charset data + screen and colour maps; colour RAM gets +8 so
the VIC shows those cells in multicolour, the rest of the game stays hires).

    python3 tools/make_panels.py            -> panels.asm
    python3 tools/make_panels.py --preview  -> also build/panels_preview.png
"""
import math
import os
import random
import sys

from PIL import Image

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import boss_art  # noqa: E402

# character codes the game does not use (ROM letters/digits stay at $00-$3f;
# $a0 is the wall block, $c0-$c7 the power bar, $e0-$fe our own chars)
FREE = [c for c in range(0x40, 0xe0) if c != 0xa0 and not (0xc0 <= c <= 0xc7)]

D021, D022, D023 = 6, 12, 15           # blue, grey, light grey
WHITE, RED, CYAN, PURPLE, GREEN, BLUE, YELLOW = 1, 2, 3, 4, 5, 6, 7

PAL = {0: (0, 0, 0), 1: (255, 255, 255), 2: (104, 55, 43), 3: (112, 164, 178),
       4: (111, 61, 134), 5: (88, 141, 67), 6: (53, 40, 121), 7: (184, 199, 111),
       8: (111, 79, 37), 9: (67, 57, 0), 10: (154, 103, 89), 11: (68, 68, 68),
       12: (108, 108, 108), 13: (154, 210, 132), 14: (108, 94, 181), 15: (149, 149, 149)}

BAYER = [[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]]


class Panel:
    def __init__(self, cols, rows, col, row):
        self.cols, self.rows, self.col, self.row = cols, rows, col, row
        self.w, self.h = cols * 4, rows * 8
        self.v = [[0] * self.w for _ in range(self.h)]       # value 0-3
        self.c = [[None] * self.w for _ in range(self.h)]    # colour of value 3
        self.used = set()                                    # cells taken
        self.blocked = set()                                 # cells kept empty

    def put(self, x, y, val, color=None):
        x, y = int(x), int(y)
        if 0 <= x < self.w and 0 <= y < self.h and (x // 4, y // 8) not in self.blocked:
            self.v[y][x] = val
            self.c[y][x] = color if val == 3 else None

    def take(self, x0, y0, x1, y1):
        """mark the cells covering this pixel box as used (no stars there)"""
        for cy in range(max(0, y0 // 8), min(self.rows, y1 // 8 + 1)):
            for cx in range(max(0, x0 // 4), min(self.cols, x1 // 4 + 1)):
                self.used.add((cx, cy))

    def cells(self):
        """-> list of (8 bytes, colour RAM value) per cell, row by row"""
        out = []
        for cy in range(self.rows):
            for cx in range(self.cols):
                rows, votes = [], {}
                for y in range(8):
                    b = 0
                    for x in range(4):
                        val = self.v[cy * 8 + y][cx * 4 + x]
                        b = b << 2 | val
                        if val == 3:
                            col = self.c[cy * 8 + y][cx * 4 + x]
                            votes[col] = votes.get(col, 0) + 1
                    rows.append(b)
                color = max(votes, key=votes.get) if votes else WHITE
                out.append((bytes(rows), color + 8))
        return out


def sphere(p, cx, cy, r, light, color, crescent=True):
    """Shaded ball. light = (lx, ly, lz) direction; unlit side left empty when
    crescent, else in grey. Shading: grey -> light grey -> colour, dithered."""
    lx, ly, lz = light
    n = math.sqrt(lx * lx + ly * ly + lz * lz)
    lx, ly, lz = lx / n, ly / n, lz / n
    imax = 1.0 if lz >= 0 else math.sqrt(lx * lx + ly * ly)
    for y in range(int(cy - r) - 1, int(cy + r) + 2):
        for x in range(int(cx - r / 2) - 1, int(cx + r / 2) + 2):
            dx, dy = (x + 0.5 - cx) * 2 / r, (y + 0.5 - cy) / r
            d2 = dx * dx + dy * dy
            if d2 > 1:
                continue
            dz = math.sqrt(1 - d2)
            i = dx * lx + dy * ly + dz * lz
            if i <= 0.02:
                if not crescent:
                    p.put(x, y, 1 if (x + y) % 2 and d2 > 0.85 else 0)
                continue
            t = min(1.0, i / imax) ** 0.45 * 4.0 + (BAYER[y % 4][x % 4] / 16 - 0.5) * 0.9
            val = max(0, min(3, int(t)))
            if val == 0 and d2 > 0.8:
                val = 1                       # keep the rim visible
            p.put(x, y, val, color)
    p.take(int(cx - r / 2) - 1, int(cy - r) - 1, int(cx + r / 2) + 1, int(cy + r) + 1)


def starburst(p, cx, cy, color, arm=6, halo=11):
    for k in range(1, arm + 1):
        val = 2 if k <= arm // 2 else 1
        for sx, sy in ((k / 2, 0), (-k / 2, 0), (0, k), (0, -k)):
            p.put(cx + sx, cy + sy, val)
    for dx in (-1, 0):
        for dy in (-1, 0, 1):
            p.put(cx + dx, cy + dy, 3, color)
    p.put(cx - 1, cy - 1, 2)
    p.put(cx, cy + 1, 2)
    for a in range(0, 360, 20):                  # dotted halo
        x = cx + math.cos(math.radians(a)) * halo / 2
        y = cy + math.sin(math.radians(a)) * halo
        p.put(x, y, 1 if a % 40 else 2)
    p.take(int(cx - halo / 2) - 1, cy - halo - 1, int(cx + halo / 2) + 1, cy + halo + 1)


# star cells: a few shapes only, so they share characters; colours vary freely
STAR_SHAPES = [
    [(1, 3, 3)], [(2, 5, 3)], [(1, 2, 2)], [(2, 6, 1)], [(0, 4, 3), (3, 1, 1)],
    [(1, 2, 2), (1, 3, 3), (1, 4, 2), (0, 3, 1), (2, 3, 1)],     # small cross
]
NEBULA_SHAPES = [
    [(0, 1, 3), (2, 4, 1), (1, 6, 3)], [(3, 0, 1), (1, 3, 3), (3, 5, 3)],
    [(0, 2, 1), (2, 2, 3), (1, 7, 1)], [(2, 1, 3), (0, 5, 3), (3, 6, 1)],
]


def starfield(p, n, seed, colors, shapes=STAR_SHAPES, gap=1):
    rnd = random.Random(seed)
    placed = 0
    for _ in range(n * 40):
        if placed >= n:
            break
        cx, cy = rnd.randint(0, p.cols - 1), rnd.randint(0, p.rows - 1)
        if (cx, cy) in p.used or (cx, cy) in p.blocked:
            continue
        if gap and any((cx + i, cy + j) in p.used for i in (-1, 0, 1) for j in (-1, 0, 1)):
            continue
        color = rnd.choice(colors)
        for x, y, val in rnd.choice(shapes):
            p.put(cx * 4 + x, cy * 8 + y, val, color)
        p.used.add((cx, cy))
        placed += 1


def left_panel():
    p = Panel(10, 25, 0, 0)
    sphere(p, 20, 38, 26, (-1, -0.5, -0.3), GREEN)          # big crescent moon
    sphere(p, 33, 92, 7, (-0.6, -0.8, 0.9), WHITE, crescent=False)
    starburst(p, 14, 168, CYAN)
    # nebula: a purple cloud of dots, densest along a diagonal band
    rnd = random.Random(3)
    for cy in range(9, 19):
        for cx in range(1, 10):
            band = abs((cx - 1) - (cy - 9) * 0.7 - 1.5)
            if (cx, cy) in p.used or rnd.random() > 0.75 - band * 0.18:
                continue
            for x, y, val in rnd.choice(NEBULA_SHAPES):
                p.put(cx * 4 + x, cy * 8 + y, val, rnd.choice((PURPLE, PURPLE, WHITE)))
            p.used.add((cx, cy))
    starfield(p, 46, 7, (WHITE, WHITE, CYAN, PURPLE), gap=0)
    return p


def right_panel():
    p = Panel(10, 25, 30, 0)
    sphere(p, 22, 124, 30, (-1, -0.35, -0.35), YELLOW)         # yellow crescent
    sphere(p, 30, 58, 6, (-0.5, -0.7, 1), CYAN, crescent=False)
    starburst(p, 10, 182, WHITE, arm=5, halo=9)
    starfield(p, 44, 11, (WHITE, CYAN, CYAN, WHITE, PURPLE), gap=0)
    return p


def main():
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    panels = [("left", left_panel()), ("right", right_panel())]
    chars = {bytes(8): 32}            # empty cell -> space
    charset, maps = [], []
    for name, p in panels:
        scr, colr = [], []
        for data, color in p.cells():
            if data not in chars:
                assert len(charset) < len(FREE), "out of free characters"
                chars[data] = FREE[len(charset)]
                charset.append((FREE[len(charset)], data))
            scr.append(chars[data])
            colr.append(color)
        maps.append((name, p, scr, colr))
    # the character boss (two frames) after the panels
    panel_only = len(charset)
    boss_maps, boss_codes = [], set()
    for f in range(2):
        m = []
        for data in boss_art.cells(f):
            if data not in chars:
                assert len(charset) < len(FREE), "out of free characters (boss)"
                chars[data] = FREE[len(charset)]
                charset.append((FREE[len(charset)], data))
            m.append(chars[data])
            if chars[data] != 32:
                boss_codes.add(chars[data])
        boss_maps.append(m)
    print(f"{len(charset)} characters used of {len(FREE)} free "
          f"(boss {len(boss_codes)})")

    lines = ["// generated by tools/make_panels.py -- do not edit",
             f".var PANEL_CHARS = {len(charset)}",
             f".var PANEL_ONLY_CHARS = {panel_only}   // the rest: the boss (shared with the big ships)",
             f".var PANEL_D022 = {D022}",
             f".var PANEL_D023 = {D023}",
             "panel_char_codes:"]
    lines += ["\t.byte " + ",".join(f"${c:02x}" for c, _ in charset[i:i + 16])
              for i in range(0, len(charset), 16)]
    lines.append("panel_char_data:")
    lines += ["\t.byte " + ",".join(f"${b:02x}" for b in data) for _, data in charset]
    for name, p, scr, colr in maps:
        n = name.upper()
        lines += [f".var PANEL_{n}_COL = {p.col}", f".var PANEL_{n}_ROW = {p.row}",
                  f".var PANEL_{n}_W = {p.cols}", f".var PANEL_{n}_H = {p.rows}",
                  f"panel_{name}_scr:"]
        lines += ["\t.byte " + ",".join(f"${c:02x}" for c in scr[r * p.cols:(r + 1) * p.cols])
                  for r in range(p.rows)]
        lines.append(f"panel_{name}_col:")
        lines += ["\t.byte " + ",".join(str(c) for c in colr[r * p.cols:(r + 1) * p.cols])
                  for r in range(p.rows)]
    lines += [f".var BOSS_W = {boss_art.COLS}", f".var BOSS_H = {boss_art.ROWS}"]
    for f, m in enumerate(boss_maps):
        lines.append(f"boss_map{f}:")
        lines += ["\t.byte " + ",".join(f"${c:02x}" for c in m[r * boss_art.COLS:(r + 1) * boss_art.COLS])
                  for r in range(boss_art.ROWS)]
    lines.append("boss_flag:   // 1 for the characters the boss is made of")
    lines += ["\t.byte " + ",".join("1" if c in boss_codes else "0" for c in range(r, r + 32))
              for r in range(0, 256, 32)]
    with open(os.path.join(root, "panels.asm"), "w") as fh:
        fh.write("\n".join(lines) + "\n")

    if "--preview" in sys.argv:
        s = 3
        im = Image.new("RGB", (320 * s, 200 * s), PAL[D021])
        for name, p, scr, colr in maps:
            for i, (data, color) in enumerate(p.cells()):
                cx, cy = p.col + i % p.cols, p.row + i // p.cols
                for y in range(8):
                    for x in range(4):
                        val = data[y] >> (6 - 2 * x) & 3
                        if not val:
                            continue
                        rgb = PAL[{1: D022, 2: D023, 3: color & 7}[val]]
                        for dy in range(s):
                            for dx in range(2 * s):
                                im.putpixel(((cx * 8 + x * 2) * s + dx, (cy * 8 + y) * s + dy), rgb)
        os.makedirs(os.path.join(root, "build"), exist_ok=True)
        im.save(os.path.join(root, "build", "panels_preview.png"))


if __name__ == "__main__":
    main()
