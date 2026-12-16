#!/usr/bin/env python3
"""Build sprites_hires.bin (C64 hires sprites, 64 bytes each) from ASCII art.

'#' = pixel on, anything else = off. Each sprite is at most 24x21.
Enemies and pickups are bottom-aligned (their feet touch row 20) so that
everything standing on the ground lines up with the player's ship.

    python3 tools/make_sprites.py            -> sprites_hires.bin
    python3 tools/make_sprites.py --preview  -> also build/sprites_preview.png

The frame order here must match the F_* constants in game.asm.
"""
import math
import os
import random
import sys

W, H = 24, 21


def grid(rows, align="top", xoff=0):
    rows = [r.rstrip() for r in rows]
    assert len(rows) <= H, f"too many rows ({len(rows)})"
    g = [[0] * W for _ in range(H)]
    top = H - len(rows) if align == "bottom" else 0
    for y, r in enumerate(rows):
        assert len(r) + xoff <= W, f"row too wide: {r!r}"
        for x, ch in enumerate(r):
            if ch == "#":
                g[top + y][x + xoff] = 1
    return g


def outline(g):
    """Keep only the edge pixels of solid shapes (line-art look)."""
    def on(x, y):
        return 0 <= x < W and 0 <= y < H and g[y][x]
    return [[1 if g[y][x] and not (on(x - 1, y) and on(x + 1, y) and on(x, y - 1) and on(x, y + 1))
             else 0 for x in range(W)] for y in range(H)]


def mirror(rows):
    """Left half (24 wide) + its mirror image -> 48 wide rows."""
    return [r.ljust(24, ".") + r.ljust(24, ".")[::-1] for r in rows]


def to_bytes(g):
    out = bytearray()
    for y in range(H):
        for xb in range(3):
            b = 0
            for bit in range(8):
                b = (b << 1) | g[y][xb * 8 + bit]
            out.append(b)
    out.append(0)  # 64th byte padding
    return bytes(out)


# ---------------------------------------------------------------- player
SHIP_TOP = [
    ".......##.......",
    "......####......",
    "......#..#......",
    ".....##..##.....",
    "..#.########.#..",
    ".##.##.##.##.##.",
    "####.######.####",
    "################",
    "##.####..####.##",
    "#...##....##...#",
]
SHIP0 = SHIP_TOP + ["....#......#...."]
SHIP1 = SHIP_TOP + ["....#......#....", "....#......#...."]


# ---------------------------------------------------------------- pickups
COIN_A = [
    "...######...",
    "..#......#..",
    ".#..####..#.",
    "#..#....#..#",
    "#.#......#.#",
    "#.#..##..#.#",
    "#.#..##..#.#",
    "#.#......#.#",
    "#..#....#..#",
    ".#..####..#.",
    "..#......#..",
    "...######...",
]
COIN_B = [
    "....####....",
    "...#....#...",
    "..#.####.#..",
    "..#.#..#.#..",
    "..#.#..#.#..",
    "..#.#..#.#..",
    "..#.#..#.#..",
    "..#.#..#.#..",
    "..#.#..#.#..",
    "..#.####.#..",
    "...#....#...",
    "....####....",
]
COIN_C = ["....####...."] + [".....##....."] * 10 + ["....####...."]

# power-up capsule, 4 frames: a glint runs down the glass
CAP_BODY = [
    ".######.",
    "#......#",
    "#......#",
    "#......#",
    "#......#",
    "#......#",
    "#......#",
    "########",
    "#.####.#",
    "########",
    ".######.",
]


def capsule(frame):
    rows = [list(r) for r in CAP_BODY]
    for k in range(2):
        y = 1 + frame * 2 + k
        if y < 7:
            rows[y][2] = "#"
            rows[y][3] = "#" if k == 0 else "."
    return ["".join(r) for r in rows]

# power-down capsule: an arrow pointing down that moves (2 frames)
def pdown(frame):
    arrow = [
        "#..##..#",
        "#..##..#",
        "#.####.#",
        "#..##..#",
    ]
    rows = [".######.", "#......#"]
    rows += (["#......#"] + arrow) if frame else (arrow + ["#......#"])
    rows += ["#......#", "########", "#.#..#.#", "########", ".######."]
    return rows


HEART = [
    "..##...##..",
    ".####.####.",
    "##.########",
    "#.#########",
    "###########",
    ".#########.",
    "..#######..",
    "...#####...",
    "....###....",
    ".....#.....",
]

# ---------------------------------------------------------------- enemies
SKULL_TOP = [
    "........########........",
    "......############......",
    ".....##############.....",
    "....################....",
    "...##################...",
    "...##################...",
    "...###....####....###...",
    "...##......##......##...",
    "...##......##......##...",
    "...###....####....###...",
    "....######.##.######....",
    ".....#####....#####.....",
    "......####.##.####......",
    "......############......",
    "......#.##.##.##.#......",
]
SKULL0 = SKULL_TOP + [
    "......############......",
    ".......##########.......",
    "",
]
SKULL1 = SKULL_TOP + [
    "",
    "......############......",
    ".......##########.......",
]

BAT0 = [
    "##....................##",
    "###..................###",
    ".####......##......####.",
    ".#####....####....#####.",
    "..######.######.######..",
    "..####################..",
    "...######.#..#.######...",
    "....#####.####.#####....",
    ".....##...####...##.....",
    "..........#..#..........",
]
BAT1 = [
    ".........#....#.........",
    ".........######.........",
    "........##.##.##........",
    "...#####.######.#####...",
    ".######################.",
    "####...##########...####",
    "###......######......###",
    "##........####........##",
    "#.........#..#.........#",
    "",
]

BEETLE_BODY = {
    "a0": "......#..........#......",
    "a1": ".......#........#.......",
    "h0": "........########........",
    "h1": ".......##.####.##.......",
    "s0": "....################....",
    "b0": "...#######.##.#######...",
    "b1": "....######.##.######....",
    "t0": "......####.##.####......",
    "t1": "........###..###........",
}
BEETLE0 = [
    BEETLE_BODY["a0"], BEETLE_BODY["a1"], BEETLE_BODY["h0"], BEETLE_BODY["h1"],
    "..#...############...#..",
    "...#.##############.#...",
    BEETLE_BODY["s0"],
    BEETLE_BODY["b0"],
    "..#.######.##.######.#..",
    ".#..######.##.######..#.",
    BEETLE_BODY["b1"],
    BEETLE_BODY["b0"],
    "..#.######.##.######.#..",
    ".#...#####.##.#####...#.",
    BEETLE_BODY["t0"], BEETLE_BODY["t1"],
]
BEETLE1 = [
    BEETLE_BODY["a1"], BEETLE_BODY["a0"], BEETLE_BODY["h0"], BEETLE_BODY["h1"],
    "......############......",
    "..#..##############..#..",
    BEETLE_BODY["s0"],
    BEETLE_BODY["b0"],
    ".#..######.##.######..#.",
    "..#.######.##.######.#..",
    BEETLE_BODY["b1"],
    ".#.#######.##.#######.#.",
    "....######.##.######....",
    ".....#####.##.#####.....",
    BEETLE_BODY["t0"], BEETLE_BODY["t1"],
]

EYE_BALL = [
    "........########........",
    "......############......",
    ".....##############.....",
    "....#####......#####....",
    "...####..........####...",
    "...###....####....###...",
    "..###....######....###..",
    "..###...###..###...###..",
    "..###...###..###...###..",
    "..###....######....###..",
    "...###....####....###...",
    "...####..........####...",
    "....#####......#####....",
    ".....##############.....",
    "......############......",
    "........########........",
]
EYE0 = EYE_BALL + [
    ".......#..#..#..#.......",
    "......#...#..#...#......",
    ".......#..#..#..#.......",
]
EYE1 = EYE_BALL + [
    "......#..#....#..#......",
    ".......#..#..#..#.......",
    "......#..#....#..#......",
]



# ---------------------------------------------------------------- effects
def explosion(frame):
    """Procedural blast: a ring of debris that grows and thins out."""
    rnd = random.Random(1234 + frame)
    g = [[0] * W for _ in range(H)]
    cx, cy = 11.5, 10
    # (inner radius, outer radius, density inside the band, density of the core)
    inner, outer, dens, core = [
        (0, 4.5, 0.85, 0),
        (0, 7.5, 0.65, 0),
        (5, 9.5, 0.55, 0.12),
        (7.5, 10.5, 0.32, 0.04),
        (9, 11.5, 0.14, 0),
    ][frame]
    for y in range(H):
        for x in range(W):
            d = math.hypot((x - cx) * 0.9, y - cy) + rnd.uniform(-0.8, 0.8)
            if inner <= d <= outer:
                on = rnd.random() < dens
            else:
                on = d < inner and rnd.random() < core
            g[y][x] = 1 if on else 0
    return g


def sparkle(frame):
    """Spawn effect: a star that opens up and fades."""
    g = [[0] * W for _ in range(H)]
    cx, cy = 11, 10
    arm = [2, 5, 8][frame]
    for i in range(-arm, arm + 1):
        if frame < 2 or abs(i) > 4:
            g[cy][cx + i] = 1
            g[cy + i][cx] = 1 if 0 <= cy + i < H else 0
        if frame >= 1 and abs(i) <= arm * 0.6 and (frame == 1 or abs(i) > 3):
            for sx, sy in ((i, i), (i, -i)):
                if 0 <= cy + sy < H:
                    g[cy + sy][cx + sx] = 1
    if frame == 2:
        g[cy][cx] = 1
    return g


# ---------------------------------------------------------------- boss
BOSS_LEFT = [
    "#.......................",
    "##......................",
    ".##.....................",
    ".###....................",
    "..###...................",
    "..####..................",
    "...####.................",
    "...#####..........######",
    "....#####.....##########",
    "....######.#############",
    ".....###################",
    ".....###################",
    "....####################",
    "....####################",
    "...#####################",
    "...######.......########",
    "...#####..........######",
    "..######...####....#####",
    "..#####...######....####",
    "..#####...##..##....####",
    "..#####...##..##....####",
    "..#####...######....####",
    "..######...####....#####",
    "...######..........#####",
    "...########.......######",
    "....####################",
    "....##################.#",
    "....#################..#",
    ".....###################",
    ".....###################",
    "......##................",
    "......##.#.#.#.#.#.#.#.#",
    "......##.#.#.#.#.#.#.#.#",
    "......##................",
    "......##.#.#.#.#.#.#.#.#",
    ".......#################",
    "........################",
    ".........###############",
    "...........#############",
    "..............##########",
    "................########",
    "....................####",
]


def outline_rows(rows):
    """Outline for any size of ASCII art (used on the whole 48x42 boss)."""
    h, w = len(rows), len(rows[0])

    def on(x, y):
        return 0 <= x < w and 0 <= y < h and rows[y][x] == "#"
    return ["".join("#" if on(x, y) and not (on(x - 1, y) and on(x + 1, y) and on(x, y - 1)
                                              and on(x, y + 1)) else "." for x in range(w))
            for y in range(h)]


def boss_parts():
    full = outline_rows(mirror(BOSS_LEFT))
    assert len(full) == 42
    return [
        grid([r[:24] for r in full[:21]]),
        grid([r[24:] for r in full[:21]]),
        grid([r[:24] for r in full[21:]]),
        grid([r[24:] for r in full[21:]]),
    ]


# arcade prototype: turret and core of the big ships, centred on (12, 10)
def part_frames():
    def blank():
        return [[0] * W for _ in range(H)]

    def disc(g, cx, cy, r, v=1):
        for y in range(H):
            for x in range(W):
                if (x - cx) ** 2 + (y - cy) ** 2 <= r * r + r:
                    g[y][x] = v

    def turret(flash):
        g = blank()
        disc(g, 12, 9, 6)
        disc(g, 12, 9, 4, 0)
        disc(g, 12, 9, 2)
        for y in range(14, 20):            # barrel, pointing down
            g[y][11] = g[y][13] = 1
            g[y][12] = 1 if flash and y > 16 else 0
        g[19][12] = 1
        return g

    def core(k):
        g = blank()
        r = 5 + k
        for y in range(H):
            for x in range(W):
                d = abs(x - 12) + abs(y - 10)
                if d == r or d == r - 3 or d <= 1:
                    g[y][x] = 1
        return g
    return [turret(False), turret(True), core(0), core(2)]


# ---------------------------------------------------------------- frame list
# (name, grid, preview colour) -- order == F_* constants in game.asm
def frames():
    b = "bottom"
    f = [
        ("SHIP0", grid(SHIP0), "yellow"),
        ("SHIP1", grid(SHIP1), "yellow"),
        ("CAP0", grid(capsule(0), b, 8), "yellow"),
        ("CAP1", grid(capsule(1), b, 8), "yellow"),
        ("CAP2", grid(capsule(2), b, 8), "yellow"),
        ("CAP3", grid(capsule(3), b, 8), "yellow"),
        ("HEART", outline(grid(HEART, b, 6)), "lightred"),
        ("SKULL0", outline(grid(SKULL0, b)), "yellow"),
        ("SKULL1", outline(grid(SKULL1, b)), "yellow"),
        ("BAT0", grid(BAT0, b), "yellow"),
        ("BAT1", grid(BAT1, b), "yellow"),
        ("BEETLE0", outline(grid(BEETLE0, b)), "yellow"),
        ("BEETLE1", outline(grid(BEETLE1, b)), "yellow"),
        ("EYE0", outline(grid(EYE0, b)), "yellow"),
        ("EYE1", outline(grid(EYE1, b)), "yellow"),
    ]
    f += [(f"EXPL{i}", explosion(i), "yellow") for i in range(5)]
    f += [(f"SPARK{i}", sparkle(i), "white") for i in range(3)]
    for name, g in zip(("TURRET0", "TURRET1", "CORE0", "CORE1"), part_frames()):
        f.append((name, g, "yellow"))
    f += [("PDOWN0", grid(pdown(0), b, 8), "orange"), ("PDOWN1", grid(pdown(1), b, 8), "orange")]
    f += hud_frames()
    return f


# HUD sprites: small mixed-case labels on rows 0-5; the game draws the bold
# digits (DIGITS, also emitted as hud_digits in hud_font.asm) on rows 8-14
SMALL = {
    "S": [" ###", "#   ", " ## ", "   #", "   #", "### "],
    "L": ["#   ", "#   ", "#   ", "#   ", "#   ", "####"],
    "c": ["   ", "   ", " ##", "#  ", "#  ", " ##"],
    "o": ["    ", "    ", " ## ", "#  #", "#  #", " ## "],
    "r": ["    ", "    ", "# ##", "##  ", "#   ", "#   "],
    "e": ["    ", "    ", " ## ", "####", "#   ", " ###"],
    "i": ["#", " ", "#", "#", "#", "#"],
    "v": ["   ", "   ", "# #", "# #", "# #", " # "],
    "s": ["   ", "   ", " ##", "#  ", " ##", "## "],
    "l": ["#", "#", "#", "#", "#", "#"],
}
DIGITS = [
    [" ### ", "## ##", "## ##", "## ##", "## ##", "## ##", " ### "],
    [" ##  ", "###  ", " ##  ", " ##  ", " ##  ", " ##  ", "#### "],
    ["#### ", "   ##", "   ##", " ### ", "##   ", "##   ", "#####"],
    ["#### ", "   ##", "   ##", " ### ", "   ##", "   ##", "#### "],
    ["## ##", "## ##", "## ##", "#####", "   ##", "   ##", "   ##"],
    ["#####", "##   ", "##   ", "#### ", "   ##", "   ##", "#### "],
    [" ### ", "##   ", "##   ", "#### ", "## ##", "## ##", " ### "],
    ["#####", "   ##", "  ## ", "  ## ", " ##  ", " ##  ", " ##  "],
    [" ### ", "## ##", "## ##", " ### ", "## ##", "## ##", " ### "],
    [" ### ", "## ##", "## ##", " ####", "   ##", "   ##", " ### "],
]


def label_frame(word, right, digits, centre=False):
    g = [[0] * W for _ in range(H)]
    cols = []
    for ch in word:
        for x in range(len(SMALL[ch][0])):
            cols.append([SMALL[ch][y][x] == "#" for y in range(6)])
        cols.append([False] * 6)
    cols = cols[:-1]
    x0 = W - len(cols) if right else 0
    d0 = 0
    if centre:                         # label and digits centred
        x0 = (W - len(cols)) // 2
        d0 = (W - (len(digits) * 6 - 1)) // 2
    for x, col in enumerate(cols):
        for y in range(6):
            g[y][x0 + x] = int(col[y])
    for k, d in enumerate(digits):     # sample value, for the preview only
        for y, row in enumerate(DIGITS[d]):
            for x, ch in enumerate(row):
                g[8 + y][d0 + k * 6 + x] = int(ch == "#") if preview_digits else 0
    return g


preview_digits = False


def hud_frames():
    return [("HUD_LIVES", label_frame("Lives", False, [3]), "yellow"),
            ("HUD_SCORE", label_frame("Score", True, [0, 2, 2, 2]), "yellow"),
            ("HUD_LEVEL", label_frame("Level", False, [0, 1], centre=True), "yellow")]


PALETTE = {
    "white": (255, 255, 255), "cyan": (112, 220, 220), "purple": (180, 80, 200),
    "green": (90, 190, 90), "yellow": (240, 240, 110), "orange": (220, 140, 60),
    "lightred": (240, 120, 120), "lightblue": (120, 140, 255),
}


def preview(fr, path):
    from PIL import Image
    s, per_row = 4, 8
    rows = (len(fr) + per_row - 1) // per_row
    im = Image.new("RGB", (per_row * (W + 2) * s, rows * (H + 2) * s), (20, 20, 20))
    for i, (_, g, col) in enumerate(fr):
        ox, oy = (i % per_row) * (W + 2) * s, (i // per_row) * (H + 2) * s
        for y in range(H):
            for x in range(W):
                c = PALETTE[col] if g[y][x] else (53, 40, 164)  # C64 blue
                for dy in range(s):
                    for dx in range(s):
                        im.putpixel((ox + x * s + dx, oy + y * s + dy), c)
    im.save(path)


def main():
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    fr = frames()
    data = b"".join(to_bytes(g) for _, g, _ in fr)
    assert len(fr) <= 32, "sprite area at $8800-$8fff holds 32 frames"
    with open(os.path.join(root, "sprites_hires.bin"), "wb") as fh:
        fh.write(data)
    print(f"{len(fr)} frames, {len(data)} bytes")
    with open(os.path.join(root, "hud_font.asm"), "w") as fh:
        fh.write("// generated by tools/make_sprites.py -- do not edit\n")
        fh.write("// bold HUD digits 0-9, 7 rows each, 5 pixels left-aligned in the byte\n")
        fh.write("hud_digits:\n")
        for d in DIGITS:
            bs = [sum(1 << (7 - x) for x, ch in enumerate(r) if ch == "#") for r in d]
            fh.write("\t.byte " + ",".join(f"${b:02x}" for b in bs) + "\n")
    for i, (name, _, _) in enumerate(fr):
        print(f"  {i:2d} {name}")
    if "--preview" in sys.argv:
        global preview_digits
        preview_digits = True
        fr = frames()
        os.makedirs(os.path.join(root, "build"), exist_ok=True)
        preview(fr, os.path.join(root, "build", "sprites_preview.png"))


if __name__ == "__main__":
    main()
