#!/usr/bin/env python3
"""
Level data of the game: one JSON project (levels/project.json), written by
the editor (tools/editor.py), turned into assembler here.

PROJECT
	tiles:    super tiles, 4 x 4 multicolour characters (16 x 32 fat
	          pixels). Each: name, colour (0-7, colour RAM: the accents,
	          colour RAM), pixels (32 strings of 16 digits 0-3:
	          0 background, 1 $d022 dark, 2 $d023 structure, 3 accent),
	          holes (optional, the transparency layer: 32 strings of 16
	          "0"/"1"; the backdrop shows where a pixel is 0 under a 1.
	          Without it the tile is solid; 'empty' shows it everywhere).
	sections: map sections, scrolled into view by a "section" event.
	          Each: name, rows (top to bottom, 5 tile names each),
	          turrets: [{type, col, row, pol}] (col 0-19, row: character
	          row from the top of the section, the turret's top left).
	turrets:  turret types. Each: name, kind ("char": 2 x 2 characters
	          stamped on the map, "sprite": a sprite on the map, "block":
	          a destructible tile, 2 x 2 characters that only take hits:
	          any number of them, their characters have codes of their
	          own), hp,
	          fire (none, straight, aimed, fan3, fan5), rate (frames
	          between shots), points (BCD as decimal digits, e.g. 20),
	          sprite (TURRET or CORE, the sprite ones), intact and wreck
	          (the char ones: 16 strings of 8 digits 0-3).
	backdrop: the far background behind the map: pixels (16 strings of
	          8 digits 0-3: 2 x 2 multicolour characters, repeated in every
	          empty cell, also the empty ones of the tiles) and speed
	          (256ths of a pixel a frame; the map scrolls at 128). It
	          moves all the time, the map only when a section comes:
	          parallax.
	pf_tiles: 6 (super tiles across; older projects had 4 or 5: load() moves
	          them, see migrate).
	levels:   the timeline of every level. Each: name, events, short
	          (the events of the :shortlevel test build, may be empty:
	          then the normal ones). An event: t (frames, 50 a second),
	          type (see EVENT_TYPES) and its parameters.

OUTPUT
	tiles.asm       super tiles, sections, turrets, the backdrop (BG_SPEED
	                and its 16 copies, shifted down 0-15 pixels), and for
	                every level what level_load copies: its own characters
	                (only those of its sections; a character used twice is
	                stored once; empty = CH_BG, the backdrop), the codes of
	                its super tiles, wrecks and blocks
	level_far.asm   that data, as much as fits at $9000-$9fff
	level_data.asm  level_N_data blocks with calls to the wave macros of
	                levels.asm, NUM_LEVELS and the level tables

Usage: leveldata.py [--preview]   (previews of the sections in build/)
"""
import json
import os
import sys

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
PROJECT = os.path.join(ROOT, "levels", "project.json")

# characters free for tiles: $b0-$d7 software sprites, $d8-: bullets, stars
FREE_RANGE = range(0x40, 0xb0)
FREE = [c for c in FREE_RANGE if c != 0xa0 and not 0xad <= c <= 0xaf]   # ($ad-$af: CH_STARH)
TW, TH = 16, 32                         # a super tile in fat pixels
SEC_W = 6                               # game.asm PF_TILES: super tiles across a section
PF_COLS = SEC_W * 4                     # playfield columns
LANE_MAX = PF_COLS - 3                  # lanes 0..21 (a lane: 8 pixels, objects 24 wide)
SCR_SPEED = 128                         # scroll.asm: 256ths of a pixel a frame
SCR_TAIL = 25                           # scroll.asm: empty rows after a section

MODELS = ["SKULL", "BAT", "BEETLE", "EYE"]
PATTERNS = ["SNAKE", "WIDE", "LOOP", "RIPPLE", "DIVE"]
POLARITY = ["LIGHT", "DARK"]

# parameter kinds: int, num (may be x.5), lane (0-17, may be x.5), lanes
# (list of lanes), model, pattern, pol, side (0 left, 1 right), section
EVENT_TYPES = {
    "section": [("section", "section")],
    "h_snake": [("model", "model"), ("pat", "pattern"), ("n", "int"), ("dt", "int"),
                ("k", "lane"), ("pol", "pol")],
    "h_row":   [("model", "model"), ("pat", "pattern"), ("lanes", "lanes"), ("dph", "int"),
                ("pol", "pol")],
    "p_line":  [("model", "model"), ("n", "int"), ("dt", "int"), ("k", "lane"), ("pol", "pol")],
    "p_sweep": [("model", "model"), ("n", "int"), ("dt", "int"), ("k0", "lane"), ("dk", "num"),
                ("pol", "pol")],
    "p_rain2": [("model", "model"), ("n", "int"), ("dt", "int")],
    "p_row":   [("model", "model"), ("lanes", "lanes"), ("pol", "pol")],
    "p_swoop": [("side", "side"), ("n", "int"), ("dt", "int"), ("pol", "pol")],
    "boss":    [],
}
EVENT_HELP = {
    "section": "una sezione di mappa scorre sullo schermo",
    "h_snake": "orda: n nemici sulla stessa traiettoria sinusoidale, uno ogni dt frame",
    "h_row":   "orda: un nemico per corsia, la fase avanza di dph ottavi",
    "p_line":  "n nemici nello stesso punto, uno ogni dt frame",
    "p_sweep": "n nemici che attraversano le corsie (da k0, passo dk)",
    "p_rain2": "n nemici in corsie a caso, colori alterni",
    "p_row":   "più nemici nello stesso istante",
    "p_swoop": "una fila di nemici in picchiata da un lato",
    "boss":    "il boss",
}
TURRET_FIRE = ["none", "straight", "aimed", "fan3", "fan5"]
TURRET_SPRITES = {"TURRET": 10, "CORE": 15}    # MODEL_TURRET, MODEL_CORE (game.asm)
TURRET_MAX = 8                                   # turrets.asm TU_MAX


def blank_turret_pixels():
    return ["0" * 8 for _ in range(16)]


def new_turret(name, kind="char"):
    return {"name": name, "kind": kind, "hp": 3, "fire": "aimed", "rate": 90, "points": 20,
            "sprite": "TURRET", "intact": blank_turret_pixels(), "wreck": blank_turret_pixels()}


EMPTY_KEY = bytes(8) + bytes([255] * 8)  # a blank character: the backdrop's own
HOLE_KEY = b"hole" * 4                  # a character of a tile all holes: CH_BGH, the
                                        # backdrop as the holes show it (hole_pixels)


def cell_key(px, cy, cx, holes=None, blank_shows=False):
    """a character of a drawing: its 8 bytes, then 8 of holes: the bit pairs
    where the backdrop shows, pen 0 under the transparency layer (holes:
    rows of "0" / "1" like the pixels; none: no holes). All holes: the
    backdrop as the holes show it (HOLE_KEY, no merging); blank_shows: a
    blank character is that too, whatever the layer (the turrets: they have
    none)."""
    data, mask = [], []
    for y in range(8):
        row = px[cy * 8 + y][cx * 4:cx * 4 + 4]
        lay = holes[cy * 8 + y][cx * 4:cx * 4 + 4] if holes else "0000"
        data.append(sum(int(v) << (6 - 2 * x) for x, v in enumerate(row)))
        mask.append(sum(3 << (6 - 2 * x) for x, v in enumerate(row) if v == "0" and lay[x] == "1"))
    if not any(data) and (blank_shows or all(m == 255 for m in mask)):
        return HOLE_KEY
    return bytes(data + mask)


def blank_holes():
    return ["0" * TW for _ in range(TH)]


def see_through(tile, x, y):
    """does the backdrop show at this pixel of a tile (its layer; the
    'empty' tile everywhere)"""
    if tile["pixels"][y][x] != "0":
        return False
    return tile["name"] == "empty" or bool(tile.get("holes")) and tile["holes"][y][x] == "1"


def turret_cells(px):
    """the 4 characters of a char turret: top left, top right, bottom left,
    bottom right (cell_key)"""
    return [cell_key(px, cy, cx, blank_shows=True) for cy in range(2) for cx in range(2)]


CHAR_KINDS = ("char", "block")           # drawn in characters on the map
KIND_ID = {"char": 0, "sprite": 1, "block": 2}


def turret_size(kind):
    """columns, rows of the map it covers"""
    return (2, 2) if kind in CHAR_KINDS else (3, 3)


DEFAULTS = {"model": "BAT", "pat": "SNAKE", "n": 6, "dt": 14, "k": 10, "pol": "LIGHT",
            "lanes": [6, 9, 12, 15], "dph": 1, "k0": 0, "dk": 1, "side": 0, "section": None}


def load(path=PROJECT):
    with open(path) as f:
        return migrate(json.load(f))


def migrate(project):
    """the one backdrop: the first pattern of the library"""
    if "patterns" not in project:
        b = dict(DEFAULT_BACKDROP)
        b.update(project.pop("backdrop", {}))
        project["patterns"] = [dict(name="base", pixels=b["pixels"], speed=b["speed"])]
    return migrate_width(project)


def migrate_width(project):
    """a project of a narrower playfield (pf_tiles 4: none written; 5):
    for every super tile it lacks, sections get an empty one on the left
    (the playfield grew to the left), their turrets move with them, the
    enemies' lanes 2 to the right (the middle of the playfield is 2 lanes
    further)"""
    n = SEC_W - project.get("pf_tiles", 4)
    if n <= 0:
        return project
    for sec in project["sections"]:
        sec["rows"] = [["empty"] * n + list(r) for r in sec["rows"]]
        for tu in sec.get("turrets", []):
            tu["col"] += 4 * n
    for lv in project["levels"]:
        for ev in lv["events"] + lv.get("short", []):
            for k in ("k", "k0"):
                if k in ev:
                    ev[k] += 2 * n
            if "lanes" in ev:
                ev["lanes"] = [x + 2 * n for x in ev["lanes"]]
    project["pf_tiles"] = SEC_W
    return project
    for sec in project["sections"]:
        sec["rows"] = [["empty"] + list(r) for r in sec["rows"]]
        for tu in sec.get("turrets", []):
            tu["col"] += 4
    for lv in project["levels"]:
        for ev in lv["events"] + lv.get("short", []):
            for k in ("k", "k0"):
                if k in ev:
                    ev[k] += 2
            if "lanes" in ev:
                ev["lanes"] = [x + 2 for x in ev["lanes"]]
    project["pf_tiles"] = SEC_W
    return project


def save(project, path=PROJECT):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = path + ".tmp"
    with open(tmp, "w") as f:
        json.dump(project, f, indent=1)
        f.write("\n")
    os.replace(tmp, path)


def new_event(kind, t, project):
    ev = {"t": t, "type": kind}
    for name, _ in EVENT_TYPES[kind]:
        ev[name] = DEFAULTS[name]
    if kind == "section" and project["sections"]:
        ev["section"] = project["sections"][0]["name"]
    return ev


def blank_pixels():
    return ["0" * TW for _ in range(TH)]


def tile_cells(pixels, holes=None, var=False):
    """the 16 characters of a super tile, row by row (cell_key: 8 bytes of
    data, 8 of holes; var: then the quarter of a 16 x 16 pattern its holes
    show, (row & 1) * 2 + (column & 1): the same drawing in two places is
    two characters)"""
    out = []
    for cy in range(4):
        for cx in range(4):
            k = cell_key(pixels, cy, cx, holes)
            if var and k != HOLE_KEY and any(k[8:16]):
                k = k + bytes([(cy & 1) * 2 + (cx & 1)])
            out.append(k)
    return out


def tile_keys(tile, var=False):
    if tile["name"] == "empty":                 # the space between sections
        return [EMPTY_KEY] * 16
    return tile_cells(tile["pixels"], tile.get("holes"), var)


def big_patterns(project):
    """has the project patterns of 16 x 16 (2 x 2 characters)"""
    return any(len(b["pixels"]) == 2 * BG_H for b in patterns(project))


def turret_chars(project):
    """characters of the turrets and blocks: data (shared with any equal one)
    or (("block", name, corner), data): a code of its own, so that a hit
    knows it"""
    out = []
    for tt in project.get("turrets", []):
        if tt["kind"] == "char":
            out += turret_cells(tt["intact"]) + turret_cells(tt["wreck"])
        elif tt["kind"] == "block":
            out += [(("block", tt["name"], k), d) for k, d in enumerate(turret_cells(tt["intact"]))]
            out += turret_cells(tt["wreck"])
    return out


CH_BG = 0xE0                            # chars.asm: the backdrop, CH_BG .. CH_BG+3
CH_BGH = 0xE4                           # chars.asm: the backdrop as the holes show it
BG_W, BG_H = 4, 8                       # the backdrop: one character, fat pixels
DEFAULT_BACKDROP = {"pixels": [         # dashes, light on top: lit on the left
    "2000",                             # column only, so that merging it into the
    "1000",                             # holes of the tiles stays cheap
    "0000",
    "0000",
    "0000",
    "0000",
    "0000",
    "0000"], "speed": 64}


DEFAULT_STARS = {"on": False, "n": 12, "speeds": [32, 64, 112]}


def stars(project):
    """the starfield (stars.asm): on, stars per layer, the 3 layers' speeds
    (256ths of a pixel a frame: far, middle, near)"""
    s = dict(DEFAULT_STARS)
    s.update(project.get("stars", {}))
    return s


def patterns(project):
    """the library of backdrops ("scrolling tiles"): [{name, pixels, speed}].
    The empty cells show the first; the holes of the tiles (their
    transparency layer) the one of their section (its "pattern", else the
    first)"""
    return project.get("patterns") or [dict(DEFAULT_BACKDROP, name="base")]


def backdrop(project, name=None):
    """the pattern called name (none, or not there: the first)"""
    pats = patterns(project)
    for b in pats:
        if b["name"] == name:
            return b
    return pats[0]


def section_pattern(project, section):
    return backdrop(project, section.get("pattern"))


def own_pattern(project, section):
    """does the section show a pattern of its own (not the first): then its
    empty tiles are holes, the pattern shows there too"""
    return section_pattern(project, section)["name"] != patterns(project)[0]["name"]


def pattern_bytes(pixels):
    """the character's 8 bytes"""
    return [sum(int(v) << (6 - 2 * i) for i, v in enumerate(r[:4])) for r in pixels]


def pat16(pixels):
    """a pattern as 16 rows of 8 fat pixels (2 x 2 characters): 8 x 8 repeated"""
    if len(pixels) == BG_H:
        return [r * 2 for r in pixels] * 2
    return list(pixels)


def pattern_quarters(pixels):
    """32 bytes: the left characters' 16 rows, then the right ones'"""
    p = pat16(pixels)
    return pattern_bytes([r[:4] for r in p]) + pattern_bytes([r[4:] for r in p])


def quarter_byte(pixels, v, j, k):
    """row j of quarter v ((row & 1) * 2 + (column & 1)) at phase k (0-15)"""
    p = pat16(pixels)
    r = p[(8 * (v >> 1) + j - k) % 16]
    c = (v & 1) * 4
    return pattern_bytes([r[c:c + 4]])[0]


def backdrop_copies(pixels):
    """32 lists of 16: byte j (character j // 8: top left, top right, bottom
    left, bottom right; its row j % 8) of copy k = shifted down k pixels.
    The engine has 2 x 2 characters; the one character is repeated."""
    if len(pixels) == BG_H and len(pixels[0]) == BG_W:
        pixels = [r * 2 for r in pixels] * 2
    def byte(row, c):
        return sum(int(v) << (6 - 2 * i) for i, v in enumerate(row[c * 4:c * 4 + 4]))
    return [[byte(pixels[(8 * (j // 16) + j % 8 - k) % 16], (j // 8) % 2) for k in range(16)]
            for j in range(32)]


def hole_pixels(pixels):
    """the backdrop as the holes of the tiles show it: its colour RAM
    pixels (3, the empty tile's colour on the empty cells) would take the
    tile's accent there, so they are dark blue (1)"""
    return [r.replace("3", "1") for r in pixels]


def backdrop_union(project):
    """the pixels any phase of the backdrop may light (a byte mask)"""
    m = 0
    for r in (r for b in patterns(project) for r in b["pixels"]):
        for i, v in enumerate(r):
            if v != "0":
                m |= 3 << (6 - 2 * (i % 4))
    return m


MERGE_BUF = 1024                        # chars.asm: room for bg_gen's code ($a800-$abff)
MERGE_CYCLES = 1100                      # the most bg_merge may take in a frame: it ends at IRQ1 exit,
                                        # 1010 measured: line 53 (24 rows: the screen shows from 55)


def merge_plan(chars, pixels, union=None):
    """what bg_gen (chars.asm) makes for these characters: (bytes of code,
    the most cycles bg_merge takes in a frame). Row by row: for every byte
    with a hole where the backdrop may light, lda backdrop row / and #mask /
    tax when the mask changes, then stx (a byte all holes) or txa / ora #byte
    / sta; rts. A row runs only when its backdrop row changes. union: the
    pixels every pattern may light (BG_UNION), else this one's."""
    if union is None:
        union = 0
        for r in pixels:
            for i, v in enumerate(r):
                if v != "0":
                    union |= 3 << (6 - 2 * (i % 4))
    big = any(len(d) > 16 for _, d in chars)    # BG_BIG: 4 quarters a row to check
    size, cost = 0, []
    for j in range(8):
        last, sz, cy = None, 1, 6 + 6 + 5 + 30
        for _, d in chars:
            m = d[8 + j] & union
            if not m:
                continue
            q = (m, d[16] if len(d) > 16 else 0)
            if q != last:
                last, sz, cy = q, sz + 6, cy + 8
            sz, cy = (sz + 3, cy + 4) if d[j] == 0 else (sz + 6, cy + 8)
        size += sz
        cost.append(cy)

    def row(k, j):                              # row j of the 4 quarters at phase k, masked
        return tuple(quarter_byte(pixels, v, j, k) & union for v in range(4))
    worst = max(sum(cost[j] for j in range(8) if row(k, j) != row((k + 1) % 16, j))
                for k in range(16))
    return size, worst + 8 * (15 + (52 if big else 0))


def pack_chars(tiles, extra=(), var=False):
    """(chars [(code, data)], codes of every tile, codes dict) or ValueError"""
    codes = {EMPTY_KEY: CH_BG, HOLE_KEY: CH_BGH}
    chars, st = [], []

    over = []                                   # past the free codes: counted only

    def fresh(key, data):
        if len(chars) >= len(FREE):
            over.append(key)
            codes[key] = None
        else:
            codes[key] = FREE[len(chars)]
            chars.append((FREE[len(chars)], data))

    def code(data):
        if data not in codes:
            fresh(data, data)
        return codes[data]
    for t in tiles:
        st.append([code(d) for d in tile_keys(t, var)])
    for d in extra:
        if isinstance(d, tuple):                # a code of its own
            fresh(d[0], d[1])
        else:
            code(d)
    if over:
        raise ValueError(f"too many characters: {len(chars) + len(over)} of {len(FREE)}")
    return chars, st, codes


def count_chars(tiles, project=None):
    seen = {EMPTY_KEY, HOLE_KEY}
    own = 0
    var = bool(project) and big_patterns(project)
    for t in tiles:
        seen.update(tile_keys(t, var))
    if project:
        for d in turret_chars(project):
            if isinstance(d, tuple):
                own += 1
            else:
                seen.add(d)
    return len(seen) - 1 + own


def section_stamps(project, section):
    """{(tile row, tile col): {cell 0-15: char data or block key}}: the char
    turrets and blocks of a section"""
    types = {t["name"]: t for t in project.get("turrets", [])}
    out = {}
    for tu in section.get("turrets", []):
        tt = types.get(tu["type"])
        if not tt or tt["kind"] not in CHAR_KINDS:
            continue
        for k, data in enumerate(turret_cells(tt["intact"])):
            if tt["kind"] == "block":
                data = ("block", tt["name"], k)
            r, c = tu["row"] + k // 2, tu["col"] + k % 2
            out.setdefault((r // 4, c // 4), {})[(r % 4) * 4 + c % 4] = data
    return out


def section_frames(rows):
    """frames a section takes to scroll in and out"""
    return (rows * 4 + SCR_TAIL) * 8 * 256 // SCR_SPEED


def check(project):
    """list of problems (empty: all fine)"""
    errs = []
    names = [t["name"] for t in project["tiles"]]
    if not names or names[0] != "empty" or set("".join(project["tiles"][0]["pixels"])) != {"0"}:
        errs.append("the first tile must be 'empty' and blank (the space between sections)")
    if len(set(names)) != len(names):
        errs.append("two tiles with the same name")
    pats = patterns(project)
    pnames = [b["name"] for b in pats]
    if len(set(pnames)) != len(pnames) or len(pats) > 8:
        errs.append("patterns: names all different, 8 at most")
    if len(pats[0]["pixels"]) != BG_H:
        errs.append(f"pattern {pats[0]['name']}: the first (the empty cells') is 8 x 8")
    for sec in project["sections"]:
        if sec.get("pattern") and sec["pattern"] not in pnames:
            errs.append(f"section {sec['name']}: no pattern {sec['pattern']}")
    for b in pats:
        h = len(b["pixels"])
        if h not in (BG_H, 2 * BG_H) or any(len(r) != BG_W * h // BG_H or set(r) - set("0123")
                                            for r in b["pixels"]) \
                or not 0 <= int(b["speed"]) <= 255:
            errs.append(f"pattern {b['name']}: 8 x 8 or 16 x 16 pixels (digits 0-3), speed 0-255")
    st = stars(project)
    if not 1 <= int(st["n"]) <= 16 or len(st["speeds"]) != 3 or \
            any(not 0 <= int(v) <= 255 for v in st["speeds"]):
        errs.append("stars: 1 to 16 a layer, 3 speeds 0-255")
    supers, sec_rows = super_tiles(project)
    for n, lv0 in enumerate(project["levels"], 1):
      for tag, lv in builds(lv0):
        where = f"level {n}" + (" (short)" if tag else "")
        try:
            level_charset(project, lv, supers, sec_rows)
        except ValueError as e:
            parts = []
            for name in sorted(level_sections(lv)):
                try:
                    one = len(level_charset(project, {"events": [
                        {"type": "section", "section": name}]}, supers, sec_rows)[0])
                except ValueError:
                    one = "> " + str(len(FREE))
                parts.append(f"{name} {one}")
            errs.append(f"{where}: {e} ({', '.join(parts)}; the ones they share "
                        "count once)")
    if not errs:
        for n, m in enumerate(merge_counts(project), 1):
            if m and m[0] > MERGE_BUF:
                errs.append(f"level {n}: the backdrop through the holes needs {m[0]} bytes of "
                            f"code (at most {MERGE_BUF}): fewer holes, or a backdrop on fewer columns")
            elif m and m[1] > MERGE_CYCLES:
                errs.append(f"level {n}: the backdrop through the holes takes {m[1]} cycles "
                            f"(at most {MERGE_CYCLES}): lit pixels on fewer rows or columns")
    tnames = [t["name"] for t in project.get("turrets", [])]
    if len(set(tnames)) != len(tnames):
        errs.append("two turret types with the same name")
    snames = [s["name"] for s in project["sections"]]
    if len(set(snames)) != len(snames):
        errs.append("two sections with the same name")
    for s in project["sections"]:
        if not s["name"].isidentifier():
            errs.append(f"section name '{s['name']}': letters, digits and _ only")
        if not 1 <= len(s["rows"]) <= 256 // SEC_W:
            errs.append(f"section {s['name']}: 1 to {256 // SEC_W} rows")
        for r in s["rows"]:
            if len(r) != SEC_W:
                errs.append(f"section {s['name']}: rows of {SEC_W} tiles")
            for n in r:
                if n not in names:
                    errs.append(f"section {s['name']}: unknown tile {n}")
        types = {t["name"]: t for t in project.get("turrets", [])}
        for tu in s.get("turrets", []):
            tt = types.get(tu["type"])
            if not tt:
                errs.append(f"section {s['name']}: unknown turret {tu['type']}")
                continue
            w, h = turret_size(tt["kind"])
            if not (0 <= tu["col"] <= PF_COLS - w and 0 <= tu["row"] <= len(s["rows"]) * 4 - h):
                errs.append(f"section {s['name']}: turret {tu['type']} outside the map")
    if not project["levels"]:
        errs.append("no levels")
    for i, lv in enumerate(project["levels"]):
        for ev in lv["events"] + lv.get("short", []):
            if ev["type"] == "section" and ev["section"] not in snames:
                errs.append(f"level {i + 1}: unknown section {ev['section']}")
            if not 0 <= ev["t"] < 65535:
                errs.append(f"level {i + 1}: time {ev['t']} out of range")
            ks = [ev[k] for k in ("k", "k0") if k in ev] + list(ev.get("lanes", []))
            if any(not 0 <= k <= LANE_MAX for k in ks):
                errs.append(f"level {i + 1}: lanes 0-{LANE_MAX}")
    return errs


def num(v):
    return str(int(v)) if float(v) == int(v) else str(v)


def lanes_asm(lanes):
    return "List().add(" + ",".join(num(k) for k in lanes) + ")"


def event_asm(ev):
    p = ev
    m = lambda: "MODEL_" + p["model"]
    w = lambda: "WAVE_" + p["pat"]
    t = num(p["t"])
    k = p["type"]
    if k == "section":
        return f"p_section(L, {t}, SECTION_{p['section'].upper()})"
    if k == "h_snake":
        return f"h_snake(L, {t}, {m()}, {w()}, {p['n']}, {p['dt']}, {num(p['k'])}, {p['pol']})"
    if k == "h_row":
        return f"h_row(L, {t}, {m()}, {w()}, {lanes_asm(p['lanes'])}, {p['dph']}, {p['pol']})"
    if k == "p_line":
        return f"p_line(L, {t}, {m()}, {p['n']}, {p['dt']}, lane({num(p['k'])}), {p['pol']})"
    if k == "p_sweep":
        return f"p_sweep(L, {t}, {m()}, {p['n']}, {p['dt']}, {num(p['k0'])}, {num(p['dk'])}, {p['pol']})"
    if k == "p_rain2":
        return f"p_rain2(L, {t}, {m()}, {p['n']}, {p['dt']})"
    if k == "p_row":
        return f"p_row(L, {t}, {m()}, {lanes_asm(p['lanes'])}, {p['pol']})"
    if k == "p_swoop":
        return f"p_swoop(L, {t}, {p['side']}, {p['n']}, {p['dt']}, {p['pol']})"
    if k == "boss":
        return f"w_boss(L, {t}, {p.get('kind', 0)})"
    raise ValueError(k)


def builds(level):
    """the builds a level has a charset for: [("", its events)] and, when it
    has short events, ("short", those): each build loads only its own"""
    out = [("", {"events": level["events"]})]
    if level.get("short"):
        out.append(("short", {"events": level["short"]}))
    return out


def level_sections(level):
    """names of the sections a level scrolls (its events and its short ones)"""
    return {e["section"] for e in level["events"] + level.get("short", []) if e["type"] == "section"}


def super_tiles(project):
    """the super tiles: the project's, then those with char turrets or blocks
    stamped on them. (list of (base tile name, stamps {cell: data or key}),
    rows of every section as super tile indices)"""
    tiles = project["tiles"]
    idx = {t["name"]: i for i, t in enumerate(tiles)}
    supers = [(t["name"], {}) for t in tiles]
    derived = {}
    sec_rows = []
    for s in project["sections"]:
        stamps = section_stamps(project, s)
        own = own_pattern(project, s)
        rows = []
        for y, r in enumerate(s["rows"]):
            row = []
            for x, n in enumerate(r):
                cells = stamps.get((y, x))
                if own and n == "empty":        # its pattern: the empty tile all holes
                    cells = dict({k: HOLE_KEY for k in range(16)}, **(cells or {}))
                if not cells:
                    row.append(idx[n])
                    continue
                key = (n, tuple(sorted(cells.items())))
                if key not in derived:
                    derived[key] = len(supers)
                    supers.append((n, dict(cells)))
                row.append(derived[key])
            rows.append(row)
        sec_rows.append(rows)
    return supers, sec_rows


def level_charset(project, level, supers, sec_rows):
    """the characters of one level: (chars [(code, data)], {super tile: 16
    codes}, codes). Only what its sections show: every level has all the
    free codes for itself. ValueError if they do not fit."""
    tiles = {t["name"]: t for t in project["tiles"]}
    used = level_sections(level)
    snames = [s["name"] for s in project["sections"]]
    sts = {0}                                   # the empty tile, always
    for name in used:
        if name in snames:
            for r in sec_rows[snames.index(name)]:
                sts.update(r)
    sts = sorted(sts)
    tnames = {tu["type"] for s in project["sections"] if s["name"] in used
              for tu in s.get("turrets", [])}
    ttypes = [t for t in project.get("turrets", []) if t["name"] in tnames]
    base_names = list(dict.fromkeys(supers[i][0] for i in sts))
    chars, st, codes = pack_chars([tiles[n] for n in base_names],
                                  turret_chars({"turrets": ttypes}), big_patterns(project))
    base = dict(zip(base_names, st))
    out = {}
    for i in sts:
        n, cells = supers[i]
        out[i] = [codes[cells[k]] if k in cells else base[n][k] for k in range(16)]
    return chars, out, codes


def char_counts(project):
    """[(level name, characters used or None if they do not fit)]"""
    supers, sec_rows = super_tiles(project)
    out = []
    for lv in project["levels"]:
        try:
            out.append((lv.get("name", ""), max(len(level_charset(project, b, supers, sec_rows)[0])
                                                for _, b in builds(lv))))
        except ValueError:
            out.append((lv.get("name", ""), None))
    return out


def merge_counts(project):
    """for every level: merge_plan (None: no charset)"""
    supers, sec_rows = super_tiles(project)
    union = backdrop_union(project)
    pxs = [b["pixels"] for b in patterns(project)]
    out = []
    for lv in project["levels"]:
        try:
            plans = [merge_plan(level_charset(project, b, supers, sec_rows)[0], px, union)
                     for _, b in builds(lv) for px in pxs]
            out.append((max(p[0] for p in plans), max(p[1] for p in plans)))
        except ValueError:
            out.append(None)
    return out


LEVEL_DATA_FAR = 0x1000                 # bytes of level data at $9000 (the rest: inline)


def tiles_asm(project):
    supers, sec_rows = super_tiles(project)
    tiles = project["tiles"]
    if len(supers) > 256:
        raise ValueError("too many super tiles with turrets (256)")
    types = project.get("turrets", [])
    tix = {t["name"]: i for i, t in enumerate(types)}
    out = ["// generated by tools/leveldata.py from levels/project.json: do not edit",
           f".var SUPER_TILES = {len(supers)}",
           ".var BG_MASKS = $bc00      // the holes of the level's characters, 8 bytes a code",
           ".var BG_VAR = $bf80        // the quarter of a 16 x 16 pattern each code shows",
           "                           // from $40 (level_load; bg_gen in chars.asm)",
           "st_chars:       // 16 codes per super tile, row by row (the level's: level_load)",
           f"\t.fill SUPER_TILES*16, $20"]
    out.append("st_ptr_lo:\t.byte " + ",".join(f"<(st_chars+{i * 16})" for i in range(len(supers))))
    out.append("st_ptr_hi:\t.byte " + ",".join(f">(st_chars+{i * 16})" for i in range(len(supers))))
    out.append("st_colour:      // tm index")
    colour = {t["name"]: t["colour"] for t in tiles}
    out.append("\t.byte " + ",".join(str(colour[n]) for n, _ in supers))
    secs = project["sections"]
    for s, rows in zip(secs, sec_rows):
        out.append(f"section_{s['name']}:   // top to bottom")
        out += ["\t.byte " + ",".join(str(i) for i in r) for r in rows]
    if secs:
        out.append("section_lo:\t.byte " + ",".join(f"<section_{s['name']}" for s in secs))
        out.append("section_hi:\t.byte " + ",".join(f">section_{s['name']}" for s in secs))
        out.append("section_rows:\t.byte " + ",".join(str(len(s["rows"])) for s in secs))
    else:
        out += ["section_lo:", "section_hi:", "section_rows:"]
    for i, s in enumerate(secs):
        out.append(f".var SECTION_{s['name'].upper()} = {i}")
    out += turrets_asm(project)

    # every level: what level_load copies (src, dst, length), its data
    blobs = {}                                  # bytes -> label: levels that share it
    lv_records = []                             # per level: {build: (records, codes)}
    for n, lv0 in enumerate(project["levels"], 1):
      lv_records.append({})
      for tag, lv in builds(lv0):
        try:
            chars, st, codes = level_charset(project, lv, supers, sec_rows)
        except ValueError as e:
            raise ValueError(f"level {n}" + (" (short)" if tag else "") + f": {e}")
        cs, holes, qv = bytearray(), bytearray(), bytearray()
        for code, data in chars:                # codes from $40 up, $a0 kept
            while 0x40 + len(cs) // 8 < code:
                cs += bytes([0xff] * 8)         # (only $a0: the reversed space)
                holes += bytes(8)
                qv.append(0)
            cs += data[:8]
            holes += data[8:16]
            qv.append(data[16] if len(data) > 16 else 0)
        ncodes = len(cs) // 8
        wreck = bytearray()
        for t in types:
            wreck += bytes(codes.get(d, CH_BG) for d in turret_cells(t["wreck"])) \
                if t["kind"] in CHAR_KINDS else bytes([CH_BG] * 4)
        info = bytearray([255] * len(FREE_RANGE))
        for i, t in enumerate(types):
            if t["kind"] == "block" and ("block", t["name"], 0) in codes:
                for k in range(4):
                    info[codes[("block", t["name"], k)] - FREE_RANGE[0]] = i * 4 + k
        recs = []
        if not any(qv):
            qv = bytearray()
        for data, dst in ((bytes(cs), "bank+$2000+$40*8"), (bytes(holes), "BG_MASKS"),
                          (bytes(qv), "BG_VAR"),
                          (bytes(wreck), "tt_wreck"), (bytes(info), "bk_info")):
            if data:
                recs.append((data, dst))
        runs = []                               # super tiles: runs of indices
        for i in sorted(st):
            if runs and runs[-1][0] + len(runs[-1][1]) == i:
                runs[-1][1].append(st[i])
            else:
                runs.append((i, [st[i]]))
        for i, rows in runs:
            recs.append((bytes(c for r in rows for c in r), f"st_chars+{i * 16}"))
        lrec = []
        for data, dst in recs:
            if data not in blobs:
                blobs[data] = f"ld_{len(blobs)}"
            lrec.append((blobs[data], dst, len(data)))
        lv_records[-1][tag] = (lrec, ncodes)
    out.append("// what level_load copies for every level: source, destination, length")
    out.append("// (a :shortlevel build loads the charset of the short events, if any)")
    for n, b in enumerate(lv_records, 1):
        for tag, (lrec, _) in b.items():
            out.append(f"level_{n}_load{'_' + tag if tag else ''}:")
            for src, dst, ln in lrec:
                out.append(f"\t.word {src}, {dst}, {ln}")
            out.append("\t.word 0")
    short = 'cmdLineVars.containsKey("shortlevel")'

    def pick(b, f):
        return f(b[""], "") if "short" not in b else f"({short} ? {f(b['short'], '_short')} : {f(b[''], '')})"
    n = len(lv_records)
    out.append("level_ncodes:\t.byte " + ",".join(pick(b, lambda v, t: str(v[1])) for b in lv_records) +
               "   // codes $40.. of each level (bg_gen merges them)")
    out.append("level_load_lo:\t.byte " + ",".join(
        pick(b, lambda v, t, i=i: f"<level_{i}_load{t}") for i, b in enumerate(lv_records, 1)))
    out.append("level_load_hi:\t.byte " + ",".join(
        pick(b, lambda v, t, i=i: f">level_{i}_load{t}") for i, b in enumerate(lv_records, 1)))
    far, near, used = [], [], 0                 # the data: at $9000 while it fits
    for data, label in blobs.items():
        lines = [f"{label}:"] + ["\t.byte " + ",".join(f"${b:02x}" for b in data[i:i + 16])
                                 for i in range(0, len(data), 16)]
        if used + len(data) <= LEVEL_DATA_FAR:
            far += lines
            used += len(data)
        else:
            near += lines
    out += near
    far = ["// generated by tools/leveldata.py: level data that level_load copies,",
           f"// imported at $9000 by game.asm ({used} bytes)"] + far

    pats = patterns(project)
    out.append(f".var BG_UNION = ${backdrop_union(project):02x}      // the pixels the patterns may light")
    out.append(f".var PATTERNS = {len(pats)}")
    out.append(f".var BG_BIG = {1 if big_patterns(project) else 0}      // 16 x 16 patterns: quarters (BG_VAR)")
    out.append("pat_p0:         // the first pattern: the empty cells' (8 x 8)")
    out.append("\t.byte " + ",".join(f"${v:02x}" for v in pattern_bytes(pats[0]["pixels"])))
    out.append("pat_b0:         // the same as the holes would show it (the bullets over it)")
    out.append("\t.byte " + ",".join(f"${v:02x}" for v in pattern_bytes(hole_pixels(pats[0]["pixels"]))))
    out.append("pat_h:          // every pattern as the holes show it (hole_pixels): its left")
    out.append("                // characters' 16 rows, the right ones' (8 x 8: repeated)")
    for b in pats:
        q = pattern_quarters(hole_pixels(b["pixels"]))
        out += ["\t.byte " + ",".join(f"${v:02x}" for v in q[i:i + 16]) for i in (0, 16)]
    def uni(b):
        hp = hole_pixels(b["pixels"])
        return all(len({quarter_byte(hp, v, j, 0) for v in range(4)}) == 1 for j in range(8))
    out.append("pat_uni:\t.byte " + ",".join(str(int(uni(b))) for b in pats) +
               "   // its 4 quarters the same (stars in the holes)")
    out.append("pat_spd:\t.byte " + ",".join(str(int(b["speed"])) for b in pats) +
               "   // 256ths of a pixel a frame")
    pidx = {b["name"]: i for i, b in enumerate(pats)}
    out.append("section_pat:\t.byte " + ",".join(str(pidx.get(sec.get("pattern"), 0))
                                                 for sec in project["sections"]) +
               "   // the pattern of every section")
    st = stars(project)
    out.append(f".var STARS = {1 if st['on'] else 0}      // the starfield (stars.asm)")
    out.append(f".var STAR_N = {int(st['n'])}")
    out.append(".var STAR_SPEEDS = List().add(" + ", ".join(str(int(v)) for v in st["speeds"]) + ")")
    return ("\n".join(out) + "\n", "\n".join(far) + "\n",
            max([c for _, c in char_counts(project) if c] or [0]))


def turrets_asm(project):
    """turret types (tt_*) and the turrets of every section (turrets.asm)"""
    types = project.get("turrets", [])
    tix = {t["name"]: i for i, t in enumerate(types)}
    out = ["// turret types", f".var TURRET_TYPES = {len(types)}"]

    def table(label, vals):
        out.append(f"{label}:" + ("\t.byte " + ",".join(str(v) for v in vals) if vals else ""))
    table("tt_kind", [KIND_ID[t["kind"]] for t in types])
    table("tt_model", [TURRET_SPRITES.get(t.get("sprite", "TURRET"), 10) for t in types])
    table("tt_hp", [max(1, min(255, int(t["hp"]))) for t in types])
    table("tt_fire", [TURRET_FIRE.index(t["fire"]) for t in types])
    table("tt_rate", [max(1, min(255, int(t["rate"]))) for t in types])
    table("tt_points", [f"${int(t['points']) % 100:02d}" for t in types])
    out.append("tt_wreck:       // 4 codes per type (the level's: level_load)")
    out.append(f"\t.fill {max(1, 4 * len(types))}, {CH_BG}")
    out.append("bk_info:        // codes $40-$af: block type * 4 + corner, $ff (the level's)")
    out.append(f"\t.fill {len(FREE_RANGE)}, $ff")
    out.append("// turrets of each section: row (character rows left when its top row is")
    out.append("// read, see next_row), column, type, polarity; 0 at the end")
    for s in project["sections"]:
        kinds = {t["name"]: t["kind"] for t in types}
        lst = sorted((tu for tu in s.get("turrets", []) if kinds.get(tu["type"]) != "block"),
                     key=lambda tu: -tu["row"])
        out.append(f"section_tur_{s['name']}:")
        for tu in lst:                  # read bottom up: row r with r+1 rows left
            out.append(f"\t.byte {tu['row'] + 1},{tu['col']},{tix[tu['type']]},"
                       f"{1 if tu.get('pol') == 'DARK' else 0}")
        out.append("\t.byte 0")
    secs = project["sections"]
    table("section_tur_lo", [f"<section_tur_{s['name']}" for s in secs])
    table("section_tur_hi", [f">section_tur_{s['name']}" for s in secs])
    return out


def levels_asm(project):
    out = ["// generated by tools/leveldata.py from levels/project.json: do not edit",
           "// (the wave macros are in levels.asm)"]
    levels = project["levels"]
    for i, lv in enumerate(levels):
        n = i + 1
        out.append("")
        out.append(f"// LEVEL {n} - {lv.get('name', '')}")
        out.append(f"level_{n}_data: {{")
        out.append("\t.var L = List()")
        body = ["\t" + event_asm(e) for e in lv["events"]]
        short = ["\t" + event_asm(e) for e in lv.get("short", [])]
        prefix = ""
        if n == 1:
            out.append("\t.if (hordetest) {")
            out.append("\t\thorde_test(L)")
            prefix = "} else "
        if short:
            out.append(f"\t{prefix}.if (shortlevel) {{")
            out += ["\t" + s for s in short]
            prefix = "} else "
        if prefix:
            out.append("\t} else {")
            out += ["\t" + s for s in body]
            out.append("\t}")
        else:
            out += body
        out.append("\temitLevel(L)")
        out.append("}")
    out.append("")
    out.append(f".var NUM_LEVELS = {len(levels)}")
    out.append("level_table_lo:\t.byte " + ", ".join(f"<level_{i + 1}_data" for i in range(len(levels))))
    out.append("level_table_hi:\t.byte " + ", ".join(f">level_{i + 1}_data" for i in range(len(levels))))
    return "\n".join(out) + "\n"


def write_if_changed(path, text):
    try:
        with open(path) as f:
            if f.read() == text:
                return
    except FileNotFoundError:
        pass
    with open(path, "w") as f:
        f.write(text)


def generate(project):
    errs = check(project)
    if errs:
        raise ValueError("\n".join(errs))
    text, far, nchars = tiles_asm(project)
    write_if_changed(os.path.join(ROOT, "tiles.asm"), text)
    write_if_changed(os.path.join(ROOT, "level_far.asm"), far)
    write_if_changed(os.path.join(ROOT, "level_data.asm"), levels_asm(project))
    return nchars


# C64 colours (VICE palette) and the themes of theme.asm (tm maps)
C64 = [(0, 0, 0), (255, 255, 255), (159, 78, 68), (106, 191, 198), (160, 87, 163), (92, 171, 94),
       (80, 69, 155), (201, 212, 135), (161, 104, 60), (109, 84, 18), (203, 126, 117), (98, 98, 98),
       (137, 137, 137), (154, 226, 155), (136, 126, 203), (173, 173, 173)]
THEMES = [                              # one palette now (theme.asm tm); the
    ("GAME", [0, 1, 2, 3, 4, 5, 0, 7, 8, 9, 10, 11, 12, 13, 14, 15]),   # editor keeps the index
]
BG_IDX = 6
MC_DARK, MC_LIGHT = 6, 14               # theme.asm: $d022, $d023


def tile_palette(theme, colour):
    """RGB of the four pixel values of a tile with that accent colour"""
    tm = THEMES[theme][1]
    return [C64[tm[BG_IDX]], C64[MC_DARK], C64[MC_LIGHT], C64[tm[colour]]]


def render_tile(tile, theme, scale=1, back=None):
    """back: backdrop pixels, seen through every hole (pen 0), as the game
    merges them (bg_gen)"""
    from PIL import Image
    pal = tile_palette(theme, tile["colour"])
    im = Image.new("RGB", (TW * 2, TH))
    px = im.load()
    rows = tile["pixels"]
    for y, row in enumerate(rows):
        for x, v in enumerate(row):
            if back and v == "0" and see_through(tile, x, y):   # the backdrop
                v = back[y % len(back)][x % len(back[0])]
                if v == "3" and tile["name"] != "empty":       # hole_pixels
                    v = "1"
            px[x * 2, y] = px[x * 2 + 1, y] = pal[int(v)]
    if scale != 1:
        im = im.resize((im.width * scale, im.height * scale), Image.NEAREST)
    return im


def render_turret(pixels, theme, colour, scale=1, back=None):
    """a char turret (16 x 16 pixels), its accents in the tile's colour;
    back: the backdrop through its holes"""
    from PIL import Image
    pal = tile_palette(theme, colour)
    im = Image.new("RGB", (16, 16))
    px = im.load()
    for y, row in enumerate(pixels):
        for x, v in enumerate(row):
            if back and v == "0" and not any(
                    c != "0" for r in pixels[y // 8 * 8:y // 8 * 8 + 8] for c in r[x // 4 * 4:x // 4 * 4 + 4]):
                v = back[y % len(back)][x % len(back[0])]   # blank characters only
                if v == "3":                                  # hole_pixels
                    v = "1"
            px[x * 2, y] = px[x * 2 + 1, y] = pal[int(v)]
    if scale != 1:
        im = im.resize((16 * scale, 16 * scale), Image.NEAREST)
    return im


def render_section(project, section, theme, scale=1):
    """the map as the game draws it: the char turrets stamped on it"""
    from PIL import Image
    tiles = {t["name"]: t for t in project["tiles"]}
    types = {t["name"]: t for t in project.get("turrets", [])}
    rows = section["rows"]
    im = Image.new("RGB", (SEC_W * 32, 32 * max(1, len(rows))))
    for y, r in enumerate(rows):
        for x, n in enumerate(r):
            if n == "empty" and own_pattern(project, section):     # holes: hole_pixels
                back = hole_pixels(section_pattern(project, section)["pixels"])
            elif n == "empty":
                back = backdrop(project)["pixels"]
            else:
                back = section_pattern(project, section)["pixels"]
            im.paste(render_tile(tiles[n], theme, back=back),
                     (x * 32, y * 32))
    for tu in section.get("turrets", []):
        tt = types.get(tu["type"])
        if tt and tt["kind"] in CHAR_KINDS and tu["row"] // 4 < len(rows):
            base = tiles[rows[tu["row"] // 4][min(SEC_W - 1, tu["col"] // 4)]]
            im.paste(render_turret(tt["intact"], theme, base["colour"],
                                   back=section_pattern(project, section)["pixels"]),
                     (tu["col"] * 8, tu["row"] * 8))
    if scale != 1:
        im = im.resize((im.width * scale, im.height * scale), Image.NEAREST)
    return im



# --- the game's rules, for the editor's score (keep in step with the asm) ---

# models.asm
MODEL_ID = {"SKULL": 1, "BAT": 4, "BEETLE": 5, "EYE": 6, "BOSS": 7, "SWOOP_L": 8, "SWOOP_R": 9}
MODEL_SECTION0 = 24
DIFF_SPEED = [76, 86, 96, 106, 116, 128, 140, 152, 165, 178, 192, 206, 220, 234, 246, 255]
DIFF_SKULL = [1, 1, 1, 2, 2, 2, 2, 2, 3, 3, 3, 3, 3, 3, 3, 3]
DIFF_SLOW = [1, 1, 1, 1, 1, 1, 1, 1, 1, 2, 2, 2, 2, 2, 2, 2]
DIFF_EYE = [80, 74, 68, 62, 56, 50, 46, 42, 38, 34, 30, 28, 26, 24, 22, 20]
PLAY_MIN_X, PLAY_MAX_X = (28 - PF_COLS) * 8 + 24, 224   # models.asm
WAVE_Y0 = 30
SPAWN_FRAMES = 12                       # the spark before an enemy moves
WAVE_PAT = [                            # wave_pat: dphase, shx, vy lo, vy hi, shy
    (3, 1, 0, 1, 0xff), (2, 0, 192, 0, 0xff), (4, 1, 32, 1, 1), (4, 2, 128, 0, 0xff),
    (5, 1, 192, 1, 0xff)]
SWOOP_PATH = [(20, 0, 2), (16, 1, 2), (24, 2, 1), (16, 1, 0), (10, 0, 1), (1, -1, 2)]
SINE = [int(round(52 * __import__("math").sin(i * 2 * __import__("math").pi / 256))) for i in range(256)]


def schedule_sections(events, project, tpf):
    """when every section event really scrolls (scroll.asm scroll_start):
    {id(event): (start, rows end, scroll end) in frames, or None: ignored}.
    One arriving while the rows of another are still coming waits and
    comes right after them; while the other only scrolls out, at once."""
    rows = {s["name"]: len(s["rows"]) for s in project["sections"]}
    out = {}
    cur = None                          # [start, rows end, end, event]
    pending = None
    for ev in sorted((e for e in events if e["type"] == "section"), key=lambda e: e["t"]):
        f = ev["t"] / tpf
        while True:                     # what happened before f
            if pending and cur and cur[1] <= f:
                s = cur[1]
                n = rows.get(pending["section"], 0) * 64
                out[id(cur[3])] = (cur[0], cur[1], cur[1])          # its tail cut
                cur = [s, s + n, s + n + SCR_TAIL * 16, pending]
                out[id(pending)] = tuple(cur[:3])
                pending = None
                continue
            break
        n = rows.get(ev["section"], 0) * 64
        if cur is None or f >= cur[1]:
            if cur is not None and f < cur[2]:
                out[id(cur[3])] = (cur[0], cur[1], f)              # tail cut
            cur = [f, f + n, f + n + SCR_TAIL * 16, ev]
            out[id(ev)] = tuple(cur[:3])
        elif pending is None:
            pending = ev
            out[id(ev)] = "wait"
        else:
            out[id(ev)] = None
    if pending and cur:
        s = cur[1]
        n = rows.get(pending["section"], 0) * 64
        out[id(cur[3])] = (cur[0], cur[1], cur[1])
        out[id(pending)] = (s, s + n, s + n + SCR_TAIL * 16)
    return out


def lane(k):
    return PLAY_MIN_X + k * 8


def ticks_per_frame(level_idx):
    """the timeline clock (game_put_enemy): speed/128 ticks a frame"""
    return DIFF_SPEED[min(level_idx, 15)] / 128


class Rng:
    """levels.asm rand(): the same numbers at every build, in build order"""
    def __init__(self):
        self.v = 4242

    def __call__(self, n):
        self.v = (self.v * 75 + 74) % 65537
        return self.v % n


def expand(ev, rng, project):
    """the spawns of an event: (t, model, x, y byte), as the macros make them"""
    k, t = ev["type"], ev["t"]
    pol = 1 if ev.get("pol") == "DARK" else 0
    m = MODEL_ID.get(ev.get("model"), 0)
    hy = lambda ph: 0x80 + (ph % 8) * 16 + PATTERNS.index(ev["pat"])
    if k == "section":
        n = [s["name"] for s in project["sections"]].index(ev["section"])
        return [(t, MODEL_SECTION0 + n, 0, 50)]
    if k == "h_snake":
        return [(t + i * ev["dt"], m, lane(ev["k"]) + pol, hy(0)) for i in range(ev["n"])]
    if k == "h_row":
        return [(t, m, lane(l) + pol, hy(i * ev["dph"])) for i, l in enumerate(ev["lanes"])]
    if k == "p_line":
        return [(t + i * ev["dt"], m, lane(ev["k"]) + pol, 50) for i in range(ev["n"])]
    if k == "p_sweep":
        return [(t + i * ev["dt"], m, lane(ev["k0"] + i * ev["dk"]) + pol, 50)
                for i in range(ev["n"])]
    if k == "p_rain2":
        return [(t + i * ev["dt"], m, lane(rng(LANE_MAX + 1)) + i % 2, 50) for i in range(ev["n"])]
    if k == "p_row":
        return [(t, m, lane(l) + pol, 50) for l in ev["lanes"]]
    if k == "p_swoop":
        if ev["side"] == 0:
            return [(t + i * ev["dt"], MODEL_ID["SWOOP_L"], lane(PF_COLS // 2 - 7) + pol, 50) for i in range(ev["n"])]
        return [(t + i * ev["dt"], MODEL_ID["SWOOP_R"], lane(PF_COLS // 2 + 2) + pol, 50) for i in range(ev["n"])]
    if k == "boss":
        return [(t, MODEL_ID["BOSS"], lane(PF_COLS // 2 - 5), 50)]
    raise ValueError(k)


def expand_all(project, short=False):
    """per level: per event, its spawns (the random lanes follow the build
    order: every level, from the first)"""
    rng = Rng()
    out = []
    for lv in project["levels"]:
        evs = lv.get("short") if short and lv.get("short") else lv["events"]
        out.append([expand(e, rng, project) for e in evs])
    return out


def sine(phase, sh):
    if sh == 0xff:
        return 0
    return SINE[phase & 255] >> sh


def simulate(spawn, level_idx):
    """[(x, y)] a frame, from the spawn until it leaves (sprite coordinates)"""
    t, m, x, yb = spawn
    lv = min(level_idx, 15)
    x = int(x)
    pts = []
    if yb >= 0x80:                                  # a horde
        pat = WAVE_PAT[yb & 15]
        dph, shx, vyl, vyh, shy = pat
        ph = (yb & 0x70) * 2
        wx = x
        y = WAVE_Y0
        pts += [(x, y)] * SPAWN_FRAMES
        wy = ((WAVE_Y0 - sine(ph + 64, shy)) & 255) * 256
        while len(pts) < 2000:
            ph = (ph + dph) & 255
            wy += vyl + vyh * 256
            if wy >= 65536:
                break
            y = (wy >> 8) + sine(ph + 64, shy)
            if not 0 <= y < 250:
                break
            x = (wx + sine(ph, shx)) & 255
            pts.append((x, y))
        return pts
    y = yb
    pts += [(x, y)] * SPAWN_FRAMES
    dx, var, var2, seg = 0, 0, 0, 0
    while len(pts) < 2000:
        dy = 0
        if m == MODEL_ID["SKULL"]:
            dy = DIFF_SKULL[lv]
        elif m == MODEL_ID["BEETLE"]:
            dy = DIFF_SLOW[lv]
        elif m == MODEL_ID["BAT"]:
            dy = DIFF_SLOW[lv]
            if dx == 0:
                dx = 2
            var += 1
            if var % 16 == 0:
                dx = -dx
            if x < PLAY_MIN_X + 2:
                dx = 2
            if x >= PLAY_MAX_X - 2:
                dx = -2
        elif m == MODEL_ID["EYE"]:
            if var2 == 0:
                dy = 2
                if y >= 80:
                    var2, var, dy = 1, 25, 0
            elif var2 >= 4:
                dy = 2
            else:
                var -= 1
                if var == 0:
                    var = DIFF_EYE[lv]
                    var2 += 1
        elif m in (MODEL_ID["SWOOP_L"], MODEL_ID["SWOOP_R"]):
            if var2 == 0 and seg < len(SWOOP_PATH):
                var2, dx, dsy = SWOOP_PATH[seg]
                if m == MODEL_ID["SWOOP_R"]:
                    dx = -dx
                seg += 1
                swoop_dy = dsy
            dy = swoop_dy if seg else 2
            if var2:
                var2 -= 1
        else:
            break
        x = (x + dx) & 255
        y += dy
        if y >= 250:
            break
        pts.append((x, y))
    return pts

def main():
    project = load()
    try:
        nchars = generate(project)
    except ValueError as e:
        sys.exit("levels/project.json:\n" + str(e))
    print(f"{len(project['tiles'])} super tiles, {nchars} characters of {len(FREE)}, "
          f"{len(project['sections'])} sections, {len(project['levels'])} levels")
    if "--preview" in sys.argv:
        os.makedirs(os.path.join(ROOT, "build"), exist_ok=True)
        for s in project["sections"]:
            render_section(project, s, 0, 3).save(
                os.path.join(ROOT, "build", f"tiles_{s['name']}_preview.png"))


if __name__ == "__main__":
    main()
