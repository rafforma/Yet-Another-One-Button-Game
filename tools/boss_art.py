"""The character boss: a giant face with slit eyes, a drooling mouth and
dithered tentacles, 16x8 hires characters (128x64 pixels), two frames.

Used by make_panels.py, which owns the character allocation.
"""
import math

W, H = 128, 64
COLS, ROWS = W // 8, H // 8

# 4x4 ordered dither on 2x2 pixel blocks: chunky like the reference
BAYER = [[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]]


def _half(frame):
    """left half (64 x 64): 1 = yellow"""
    g = [[0] * 64 for _ in range(H)]

    # tentacle: a sinuous dithered band curling outwards at the bottom
    for y in range(H):
        t = (y // 4 * 4) / H                  # edges on a 4 pixel grid:
        cx = 13 + 7 * math.sin(t * math.pi * 1.6 + 0.4) - (t ** 3) * 10
        hw = 9 - t * 4
        x0, x1 = round((cx - hw) / 4) * 4, round((cx + hw) / 4) * 4
        for x in range(64):
            if not x0 <= x < x1:              # few distinct edge characters
                continue
            if (x // 2 + y // 2) % 2 == 0:    # 2x2 checker: inner cells repeat
                g[y][x] = 1

    # face: rounded block, chin narrowing in steps towards the mouth
    for y in range(H):
        for x in range(64):
            dx = 64 - x                       # distance from the centre line
            if y < 30:
                inside = dx <= 42
            else:
                # lower half: an ellipse cut into 4 pixel steps (blocky jaw)
                yy = (y // 4) * 4
                inside = (dx / 42) ** 2 + ((yy - 28) / 22) ** 2 <= 1
            if inside:
                g[y][x] = 1

    # mouth: dark opening with three teeth hanging from the top
    for y in range(34, 47):
        for x in range(50, 64):
            g[y][x] = 0
    for tx in (51, 57):
        for k in range(5):
            for x in range(tx + k // 2, tx + 5 - k // 2):
                g[34 + k][x] = 1
    for y in range(47, 50):                   # lower lip
        for x in range(52, 64):
            g[y][x] = 1

    # drool: blocks dripping from the middle of the mouth
    drips = [(60, 50), (62, 55), (60, 60)] if frame == 0 else [(62, 51), (60, 57)]
    for x0, y0 in drips:
        for y in range(y0, min(H, y0 + 3)):
            for x in range(x0, x0 + 3):
                if x < 64:
                    g[y][x] = 1

    # slit eye, angled down towards the middle (angry); half closed in frame 1
    for x in range(26, 54):
        t = (x - 26) / 28
        top = 16 + t * 5
        h = (5 - abs(t - 0.5) * 4) if frame == 0 else 1.5
        for y in range(int(top), int(top + h) + 1):
            g[y][x] = 0
    if frame == 0:                            # pupil
        for y in range(18, 21):
            for x in range(44, 48):
                g[y][x] = 1
    # brow ridge: a dark diagonal line above the eye
    for x in range(28, 56, 1):
        y = int(10 + (x - 28) * 0.22)
        g[y][x] = 0
    return g


def frame(f):
    """-> 64 rows of 128 pixels (symmetric)"""
    half = _half(f)
    return [row + row[::-1] for row in half]


def cells(f):
    """-> list (row by row) of 8-byte cells"""
    g = frame(f)
    out = []
    for cy in range(ROWS):
        for cx in range(COLS):
            out.append(bytes(sum(g[cy * 8 + y][cx * 8 + x] << (7 - x) for x in range(8))
                             for y in range(8)))
    return out
