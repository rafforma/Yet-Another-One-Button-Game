#!/usr/bin/env python3
"""
Background tiles for the scrolling playfield (scroll.asm).

A super tile is 4 x 4 characters (32 x 32 pixels). The playfield is 16
columns wide: a map row is 4 super tiles. The characters are cut from the
drawings and shared (a character used twice is stored once); code 32 (space)
is the empty character. The characters are multicolour; colour RAM: one
colour per super tile (every character of it), the accents.

For now the data is hand-made here (the editor comes later): a lattice
tower with plates on its sides.

Writes tiles.asm:
	tile_char_codes / tile_char_data   characters to copy into the charset
	st_chars        16 codes per super tile (row by row)
	st_colour       theme colour (tm index, 0-7) per super tile
	section_<n>     map rows, top to bottom, 4 super tiles each
	section tables  start / number of rows

Usage: make_tiles.py [--preview]   (preview into build/tiles_preview.png)
"""
import os
import sys

from PIL import Image, ImageDraw

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
FREE = [c for c in range(0x40, 0xb0) if c != 0xa0]   # $b0-$d7: software sprites, $d8-$df: enemy bullets


# Multicolour: a super tile is 16 x 32 fat pixels, 2 bits each:
#   0 background, 1 = $d022 (dark: shadows), 2 = $d023 (the structure),
#   3 = colour RAM (the super tile's own colour: accents).
# Under a bullet the 3s are shown as 2 (the cell takes the bullet's colour).
BG, DARK, BODY, ACCENT = 0, 1, 2, 3
W, H = 16, 32


def canvas():
    im = Image.new("L", (W, H), BG)
    return im, ImageDraw.Draw(im)


def empty():
    return canvas()[0]


def lattice_l():
    """left half of the tower: a beam on the left, cross braces to the middle"""
    im, d = canvas()
    d.line([0, 0, 0, 31], fill=ACCENT)              # the beam: light, body, shadow
    d.line([1, 0, 1, 31], fill=BODY)
    d.line([2, 3, 2, 31], fill=DARK)
    d.line([1, 0, 15, 0], fill=ACCENT)              # the crossbar
    d.line([1, 1, 15, 1], fill=BODY)
    d.line([3, 2, 15, 2], fill=DARK)
    d.line([3, 3, 15, 31], fill=BODY)               # the braces
    d.line([15, 3, 3, 31], fill=BODY)
    for y in range(6, 32, 8):                       # bolts on the beam
        d.point([(1, y)], fill=ACCENT)
    return im


def lattice_r():
    return mirror(lattice_l())


def plate_l():
    """riveted plate on an arm, left of the tower"""
    im, d = canvas()
    d.rectangle([1, 4, 13, 27], fill=DARK)          # the panel
    d.rectangle([1, 4, 13, 27], outline=ACCENT)
    d.line([1, 4, 13, 4], fill=ACCENT)
    d.line([13, 5, 13, 27], fill=BODY)              # its lit edge
    d.line([2, 27, 13, 27], fill=BODY)
    d.rectangle([3, 7, 11, 24], outline=BODY)
    for x, y in ((4, 9), (10, 9), (4, 22), (10, 22)):
        d.point([(x, y)], fill=ACCENT)
    d.line([14, 14, 15, 14], fill=BODY)             # the arm
    d.line([14, 15, 15, 15], fill=DARK)
    d.line([14, 17, 15, 17], fill=BODY)
    return im


def plate_r():
    return mirror(plate_l())


def cap_top_l():
    im, d = canvas()
    d.polygon([(0, 31), (0, 20), (6, 8), (15, 8), (15, 31)], outline=BODY)
    d.line([0, 20, 6, 8], fill=ACCENT)
    d.line([6, 8, 15, 8], fill=ACCENT)
    d.line([2, 31, 2, 21], fill=DARK)
    d.line([2, 21, 7, 12], fill=DARK)
    d.line([7, 12, 15, 12], fill=BODY)
    return im


def cap_top_r():
    return mirror(cap_top_l())


def cap_bot_l():
    return cap_top_l().transpose(Image.FLIP_TOP_BOTTOM)


def cap_bot_r():
    return cap_top_r().transpose(Image.FLIP_TOP_BOTTOM)


def mirror(im):
    return im.transpose(Image.FLIP_LEFT_RIGHT)


# super tiles: (name, drawing, colour = tm index 0-7)
LATTICE, PLATE = 1, 5                   # accents: white lights, green plates
SUPER = [
    ("empty", empty, 1),                    # colour: the fast stars (white)
    ("lattice_l", lattice_l, LATTICE),
    ("lattice_r", lattice_r, LATTICE),
    ("plate_l", plate_l, PLATE),
    ("plate_r", plate_r, PLATE),
    ("cap_top_l", cap_top_l, LATTICE),
    ("cap_top_r", cap_top_r, LATTICE),
    ("cap_bot_l", cap_bot_l, LATTICE),
    ("cap_bot_r", cap_bot_r, LATTICE),
]
S = {name: i for i, (name, _, _) in enumerate(SUPER)}

# map sections, top to bottom, 4 super tiles a row
TOWER = [
    ["empty", "cap_top_l", "cap_top_r", "empty"],
    ["plate_l", "lattice_l", "lattice_r", "empty"],
    ["empty", "lattice_l", "lattice_r", "plate_r"],
    ["plate_l", "lattice_l", "lattice_r", "empty"],
    ["empty", "lattice_l", "lattice_r", "empty"],
    ["plate_l", "lattice_l", "lattice_r", "plate_r"],
    ["empty", "lattice_l", "lattice_r", "empty"],
    ["empty", "lattice_l", "lattice_r", "plate_r"],
    ["plate_l", "lattice_l", "lattice_r", "empty"],
    ["empty", "cap_bot_l", "cap_bot_r", "empty"],
]
SECTIONS = [("tower", TOWER)]


def cells(im):
    """the 16 characters of a 32x32 drawing, row by row (8 bytes each)"""
    out = []
    for cy in range(4):
        for cx in range(4):
            out.append(bytes(
                sum(im.getpixel((cx * 4 + x, cy * 8 + y)) << (6 - 2 * x) for x in range(4))
                for y in range(8)))
    return out


def main():
    codes = {bytes(8): 32}                          # empty: the space
    chars = []
    st_chars = []
    for name, draw, _ in SUPER:
        row = []
        for data in cells(draw()):
            if data not in codes:
                assert len(chars) < len(FREE), "out of free characters"
                codes[data] = FREE[len(chars)]
                chars.append((FREE[len(chars)], data))
            row.append(codes[data])
        st_chars.append(row)

    out = ["// generated by tools/make_tiles.py: background tiles (scroll.asm)",
           f".var TILE_CHARS = {len(chars)}",
           f".var SUPER_TILES = {len(SUPER)}",
           "tile_char_codes:",
           "\t.byte " + ",".join(f"${c:02x}" for c, _ in chars),
           "tile_char_data:"]
    out += ["\t.byte " + ",".join(f"${b:02x}" for b in data) for _, data in chars]
    out.append("st_chars:       // 16 codes per super tile, row by row")
    for (name, _, _), row in zip(SUPER, st_chars):
        out.append("\t.byte " + ",".join(f"${c:02x}" for c in row) + f"   // {name}")
    out.append("st_ptr_lo:\t.byte " + ",".join(f"<(st_chars+{i * 16})" for i in range(len(SUPER))))
    out.append("st_ptr_hi:\t.byte " + ",".join(f">(st_chars+{i * 16})" for i in range(len(SUPER))))
    out.append("st_colour:      // tm index")
    out.append("\t.byte " + ",".join(str(c) for _, _, c in SUPER))
    for name, rows in SECTIONS:
        out.append(f"section_{name}:   // top to bottom")
        out += ["\t.byte " + ",".join(str(S[t]) for t in r) for r in rows]
    out.append("section_lo:\t.byte " + ",".join(f"<section_{n}" for n, _ in SECTIONS))
    out.append("section_hi:\t.byte " + ",".join(f">section_{n}" for n, _ in SECTIONS))
    out.append("section_rows:\t.byte " + ",".join(str(len(r)) for _, r in SECTIONS))
    for i, (n, _) in enumerate(SECTIONS):
        out.append(f".var SECTION_{n.upper()} = {i}")
    with open(os.path.join(ROOT, "tiles.asm"), "w") as f:
        f.write("\n".join(out) + "\n")
    print(f"{len(SUPER)} super tiles, {len(chars)} characters of {len(FREE)}")

    if "--preview" in sys.argv:
        for name, rows in SECTIONS:
            pal = {"bg": (62, 81, 240), 1: (0, 0, 0), 2: (145, 245, 220)}
            acc = {1: (255, 255, 255), 5: (119, 220, 70), 0: (0, 0, 0)}
            im = Image.new("RGB", (128, 32 * len(rows)), pal["bg"])
            px = im.load()
            for y, r in enumerate(rows):
                for x, t in enumerate(r):
                    _, draw, col = SUPER[S[t]]
                    tile = draw()
                    for ty in range(H):
                        for tx in range(W):
                            v = tile.getpixel((tx, ty))
                            if v:
                                c = acc[col] if v == ACCENT else pal[v]
                                for k in range(2):
                                    px[x * 32 + tx * 2 + k, y * 32 + ty] = c
            im = im.resize((im.width * 3, im.height * 3), Image.NEAREST)
            im.save(os.path.join(ROOT, "build", f"tiles_{name}_preview.png"))


main()
