#!/usr/bin/env python3
"""
Level data of the game: one JSON project (levels/project.json), written by
the editor (tools/editor.py), turned into assembler here.

PROJECT
	tiles:    super tiles, 4 x 4 multicolour characters (16 x 32 fat
	          pixels). Each: name, colour (theme index 0-7: the accents,
	          colour RAM), pixels (32 strings of 16 digits 0-3:
	          0 background, 1 $d022 dark, 2 $d023 structure, 3 accent).
	sections: map sections, scrolled into view by a "section" event.
	          Each: name, rows (top to bottom, 4 tile names each).
	levels:   the timeline of every level. Each: name, events, short
	          (the events of the :shortlevel test build, may be empty:
	          then the normal ones). An event: t (frames, 50 a second),
	          type (see EVENT_TYPES) and its parameters.

OUTPUT
	tiles.asm       the characters (shared: a character used twice is
	                stored once; empty = space), super tiles, sections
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
FREE = [c for c in range(0x40, 0xb0) if c != 0xa0]
TW, TH = 16, 32                         # a super tile in fat pixels
SCR_SPEED = 128                         # scroll.asm: 256ths of a pixel a frame
SCR_TAIL = 25                           # scroll.asm: empty rows after a section

MODELS = ["SKULL", "BAT", "BEETLE", "EYE"]
PATTERNS = ["SNAKE", "WIDE", "LOOP", "RIPPLE", "DIVE"]
POLARITY = ["LIGHT", "DARK"]

# parameter kinds: int, num (may be x.5), lane (0-13, may be x.5), lanes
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
DEFAULTS = {"model": "BAT", "pat": "SNAKE", "n": 6, "dt": 14, "k": 6, "pol": "LIGHT",
            "lanes": [2, 5, 8, 11], "dph": 1, "k0": 0, "dk": 1, "side": 0, "section": None}


def load(path=PROJECT):
    with open(path) as f:
        return json.load(f)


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


def tile_cells(pixels):
    """the 16 characters of a super tile, row by row, 8 bytes each"""
    out = []
    for cy in range(4):
        for cx in range(4):
            out.append(bytes(
                sum(int(pixels[cy * 8 + y][cx * 4 + x]) << (6 - 2 * x) for x in range(4))
                for y in range(8)))
    return out


def pack_chars(tiles):
    """(chars [(code, data)], codes of every tile) or raises ValueError"""
    codes = {bytes(8): 32}
    chars, st = [], []
    for t in tiles:
        row = []
        for data in tile_cells(t["pixels"]):
            if data not in codes:
                if len(chars) >= len(FREE):
                    raise ValueError(f"too many characters ({len(FREE)} free)")
                codes[data] = FREE[len(chars)]
                chars.append((FREE[len(chars)], data))
            row.append(codes[data])
        st.append(row)
    return chars, st


def count_chars(tiles):
    seen = {bytes(8)}
    for t in tiles:
        seen.update(tile_cells(t["pixels"]))
    return len(seen) - 1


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
    try:
        pack_chars(project["tiles"])
    except ValueError as e:
        errs.append(str(e))
    snames = [s["name"] for s in project["sections"]]
    if len(set(snames)) != len(snames):
        errs.append("two sections with the same name")
    for s in project["sections"]:
        if not s["name"].isidentifier():
            errs.append(f"section name '{s['name']}': letters, digits and _ only")
        if not 1 <= len(s["rows"]) <= 63:
            errs.append(f"section {s['name']}: 1 to 63 rows")
        for r in s["rows"]:
            for n in r:
                if n not in names:
                    errs.append(f"section {s['name']}: unknown tile {n}")
    if not project["levels"]:
        errs.append("no levels")
    for i, lv in enumerate(project["levels"]):
        for ev in lv["events"] + lv.get("short", []):
            if ev["type"] == "section" and ev["section"] not in snames:
                errs.append(f"level {i + 1}: unknown section {ev['section']}")
            if not 0 <= ev["t"] < 65535:
                errs.append(f"level {i + 1}: time {ev['t']} out of range")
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
        return f"w_boss(L, {t})"
    raise ValueError(k)


def tiles_asm(project):
    tiles = project["tiles"]
    chars, st = pack_chars(tiles)
    idx = {t["name"]: i for i, t in enumerate(tiles)}
    out = ["// generated by tools/leveldata.py from levels/project.json: do not edit",
           f".var TILE_CHARS = {len(chars)}",
           f".var SUPER_TILES = {len(tiles)}",
           "tile_char_codes:",
           "\t.byte " + ",".join(f"${c:02x}" for c, _ in chars),
           "tile_char_data:"]
    out += ["\t.byte " + ",".join(f"${b:02x}" for b in data) for _, data in chars]
    out.append("st_chars:       // 16 codes per super tile, row by row")
    for t, row in zip(tiles, st):
        out.append("\t.byte " + ",".join(f"${c:02x}" for c in row) + f"   // {t['name']}")
    out.append("st_ptr_lo:\t.byte " + ",".join(f"<(st_chars+{i * 16})" for i in range(len(tiles))))
    out.append("st_ptr_hi:\t.byte " + ",".join(f">(st_chars+{i * 16})" for i in range(len(tiles))))
    out.append("st_colour:      // tm index")
    out.append("\t.byte " + ",".join(str(t["colour"]) for t in tiles))
    secs = project["sections"]
    for s in secs:
        out.append(f"section_{s['name']}:   // top to bottom")
        out += ["\t.byte " + ",".join(str(idx[n]) for n in r) for r in s["rows"]]
    if secs:
        out.append("section_lo:\t.byte " + ",".join(f"<section_{s['name']}" for s in secs))
        out.append("section_hi:\t.byte " + ",".join(f">section_{s['name']}" for s in secs))
        out.append("section_rows:\t.byte " + ",".join(str(len(s["rows"])) for s in secs))
    else:
        out += ["section_lo:", "section_hi:", "section_rows:"]
    for i, s in enumerate(secs):
        out.append(f".var SECTION_{s['name'].upper()} = {i}")
    return "\n".join(out) + "\n", len(chars)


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
    text, nchars = tiles_asm(project)
    write_if_changed(os.path.join(ROOT, "tiles.asm"), text)
    write_if_changed(os.path.join(ROOT, "level_data.asm"), levels_asm(project))
    return nchars


# C64 colours (VICE palette) and the themes of theme.asm (tm maps)
C64 = [(0, 0, 0), (255, 255, 255), (159, 78, 68), (106, 191, 198), (160, 87, 163), (92, 171, 94),
       (80, 69, 155), (201, 212, 135), (161, 104, 60), (109, 84, 18), (203, 126, 117), (98, 98, 98),
       (137, 137, 137), (154, 226, 155), (136, 126, 203), (173, 173, 173)]
THEMES = [
    ("CLASSIC",  [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15]),
    ("PHOSPHOR", [0, 1, 5, 5, 5, 5, 0, 5, 8, 9, 10, 11, 5, 13, 14, 13]),
    ("NEON",     [0, 1, 4, 4, 4, 3, 0, 3, 8, 9, 10, 11, 6, 13, 14, 14]),
    ("SUNSET",   [0, 1, 2, 7, 2, 7, 9, 7, 8, 9, 10, 11, 8, 13, 15, 10]),
]
BG_IDX = 6


def tile_palette(theme, colour):
    """RGB of the four pixel values of a tile with that accent colour"""
    tm = THEMES[theme][1]
    return [C64[tm[BG_IDX]], C64[tm[0]], C64[tm[3]], C64[tm[colour]]]


def render_tile(tile, theme, scale=1):
    from PIL import Image
    pal = tile_palette(theme, tile["colour"])
    im = Image.new("RGB", (TW * 2, TH))
    px = im.load()
    for y, row in enumerate(tile["pixels"]):
        for x, v in enumerate(row):
            px[x * 2, y] = px[x * 2 + 1, y] = pal[int(v)]
    if scale != 1:
        im = im.resize((im.width * scale, im.height * scale), Image.NEAREST)
    return im


def render_section(project, section, theme, scale=1):
    from PIL import Image
    tiles = {t["name"]: t for t in project["tiles"]}
    rows = section["rows"]
    im = Image.new("RGB", (128, 32 * max(1, len(rows))))
    for y, r in enumerate(rows):
        for x, n in enumerate(r):
            im.paste(render_tile(tiles[n], theme), (x * 32, y * 32))
    if scale != 1:
        im = im.resize((im.width * scale, im.height * scale), Image.NEAREST)
    return im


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
