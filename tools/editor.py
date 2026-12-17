#!/usr/bin/env python3
"""
Level editor: super tiles, map sections and the timeline of the levels.

Edits levels/project.json (format in tools/leveldata.py). Ctrl+S saves and
writes tiles.asm / level_data.asm; F5 saves too, builds the game starting
at the current level and runs it in VICE.

	Tile     paint the 16 x 32 fat pixels of a super tile (4 x 4
	         characters): left button the pen, right button background.
	Sezioni  build a map section from tiles: left button puts the chosen
	         tile, right button picks it up, rows added / moved / removed.
	Livelli  the events of a level: list, properties and a timeline (drag
	         an event to move it in time).

Usage: editor.py [project.json]
"""
import json
import os
import subprocess
import sys
import tkinter as tk
from tkinter import messagebox, simpledialog, ttk

from PIL import Image, ImageTk

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import leveldata as ld  # noqa: E402

KICKASS = os.environ.get("KICKASS", os.path.expanduser(
    "~/experiment/C64Demo-PublicReleases/Delirious11/Extras/KickAss/KickAss.jar"))
VICE = os.environ.get("VICE", "x64sc")
UNDO_MAX = 100


def hexrgb(c):
    return "#%02x%02x%02x" % c


class Editor(tk.Tk):
    def __init__(self, path):
        super().__init__()
        self.path = path
        self.project = ld.load(path)
        self.saved = self.snapshot()
        self.undo_stack, self.redo_stack = [], []
        self.theme = tk.IntVar(value=0)
        self.cache = {}
        self.title("YAOBG - editor dei livelli")
        self.geometry("1280x820")

        bar = ttk.Frame(self, padding=4)
        bar.pack(fill="x")
        ttk.Button(bar, text="Salva (Ctrl+S)", command=self.save).pack(side="left")
        ttk.Button(bar, text="Prova livello (F5)", command=self.try_level).pack(side="left", padx=4)
        ttk.Button(bar, text="Annulla (Ctrl+Z)", command=self.undo).pack(side="left")
        ttk.Button(bar, text="Ripeti (Ctrl+Y)", command=self.redo).pack(side="left", padx=4)
        ttk.Label(bar, text="  Tema:").pack(side="left")
        tcb = ttk.Combobox(bar, state="readonly", width=10, values=[n for n, _ in ld.THEMES])
        tcb.current(0)
        tcb.pack(side="left")
        tcb.bind("<<ComboboxSelected>>", lambda e: self.set_theme(tcb.current()))
        self.status = ttk.Label(bar, text="", anchor="e")
        self.status.pack(side="right", fill="x", expand=True)

        self.nb = ttk.Notebook(self)
        self.nb.pack(fill="both", expand=True)
        self.tiles_tab = TilesTab(self.nb, self)
        self.sections_tab = SectionsTab(self.nb, self)
        self.levels_tab = LevelsTab(self.nb, self)
        self.nb.add(self.tiles_tab, text="Tile")
        self.nb.add(self.sections_tab, text="Sezioni")
        self.nb.add(self.levels_tab, text="Livelli")
        self.nb.bind("<<NotebookTabChanged>>", lambda e: self.current_tab().refresh())

        self.bind_all("<Control-s>", lambda e: self.save())
        self.bind_all("<Control-z>", lambda e: self.undo())
        self.bind_all("<Control-y>", lambda e: self.redo())
        self.bind_all("<F5>", lambda e: self.try_level())
        self.protocol("WM_DELETE_WINDOW", self.quit_editor)
        self.update_status()

    # --- state ----------------------------------------------------------
    def snapshot(self):
        return json.dumps(self.project, sort_keys=True)

    def push_undo(self):
        """call before every change"""
        self.undo_stack.append(self.snapshot())
        del self.undo_stack[:-UNDO_MAX]
        self.redo_stack.clear()

    def changed(self, tiles=False):
        """call after every change"""
        if tiles:
            self.cache.clear()
        self.update_status()

    def restore(self, snap):
        self.project = json.loads(snap)
        self.cache.clear()
        for tab in (self.tiles_tab, self.sections_tab, self.levels_tab):
            tab.reload()
        self.current_tab().refresh()
        self.update_status()

    def undo(self):
        if self.undo_stack:
            self.redo_stack.append(self.snapshot())
            self.restore(self.undo_stack.pop())

    def redo(self):
        if self.redo_stack:
            self.undo_stack.append(self.snapshot())
            self.restore(self.redo_stack.pop())

    def dirty(self):
        return self.snapshot() != self.saved

    def current_tab(self):
        return self.nametowidget(self.nb.select())

    def update_status(self):
        n = ld.count_chars(self.project["tiles"])
        errs = ld.check(self.project)
        txt = f"caratteri {n}/{len(ld.FREE)}"
        if errs:
            txt += "   ⚠ " + errs[0]
        if self.dirty():
            txt += "   (non salvato)"
        self.status.config(text=txt, foreground="red" if errs else "black")

    def set_theme(self, i):
        self.theme.set(i)
        self.cache.clear()
        self.current_tab().refresh()

    # --- images ---------------------------------------------------------
    def tile_photo(self, name, scale):
        key = (name, scale)
        if key not in self.cache:
            t = self.tile_by_name(name)
            self.cache[key] = ImageTk.PhotoImage(ld.render_tile(t, self.theme.get(), scale))
        return self.cache[key]

    def tile_by_name(self, name):
        for t in self.project["tiles"]:
            if t["name"] == name:
                return t
        return self.project["tiles"][0]

    # --- files ----------------------------------------------------------
    def save(self):
        ld.save(self.project, self.path)
        self.saved = self.snapshot()
        msg = "salvato"
        if self.path == ld.PROJECT:
            try:
                n = ld.generate(self.project)
                msg += f", tiles.asm / level_data.asm scritti ({n} caratteri)"
            except ValueError as e:
                messagebox.showwarning("Salvato, ma non generato", str(e))
                msg += ", asm NON generato"
        self.update_status()
        self.status.config(text=self.status.cget("text") + "   " + msg)
        return True

    def try_level(self):
        if ld.check(self.project):
            messagebox.showerror("Prova", "\n".join(ld.check(self.project)))
            return
        self.save()
        level = self.levels_tab.level_index() + 1
        root = ld.ROOT
        out = os.path.join(root, "build", "editor")
        os.makedirs(out, exist_ok=True)
        prg = os.path.join(out, "test.prg")
        flags = [f":startlevel={level}"]
        if self.levels_tab.list_name() == "short":
            flags.append(":shortlevel=1")
        cmd = ["java", "-jar", KICKASS, "game.asm", *flags, "-odir", out, "-o", prg]
        r = subprocess.run(cmd, cwd=root, capture_output=True, text=True)
        if r.returncode != 0 or "Error" in r.stdout:
            messagebox.showerror("Assemblaggio fallito", (r.stdout + r.stderr)[-3000:])
            return
        try:
            subprocess.Popen([VICE, "-autostartprgmode", "1", "-autostart", prg], cwd=root,
                             stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        except FileNotFoundError:
            messagebox.showerror("Prova", f"{VICE} non trovato")

    def quit_editor(self):
        if self.dirty():
            r = messagebox.askyesnocancel("Esci", "Salvare le modifiche?")
            if r is None:
                return
            if r:
                self.save()
        self.destroy()


def ask_name(parent, title, initial, taken):
    while True:
        name = simpledialog.askstring(title, "Nome (lettere, cifre, _):", initialvalue=initial,
                                      parent=parent)
        if name is None:
            return None
        name = name.strip()
        if not name.isidentifier():
            messagebox.showerror(title, "Solo lettere, cifre e _ (non all'inizio una cifra).")
        elif name in taken:
            messagebox.showerror(title, f"'{name}' esiste già.")
        else:
            return name


def unique(base, taken):
    if base not in taken:
        return base
    i = 2
    while f"{base}_{i}" in taken:
        i += 1
    return f"{base}_{i}"


# =========================================================================
class TilesTab(ttk.Frame):
    CW, CH = 24, 12                     # one fat pixel on the canvas

    def __init__(self, master, ed):
        super().__init__(master, padding=6)
        self.ed = ed
        self.sel = 1 if len(ed.project["tiles"]) > 1 else 0
        self.pen = tk.IntVar(value=2)
        self.tool = tk.StringVar(value="pen")
        self.stroke = False

        left = ttk.Frame(self)
        left.pack(side="left", fill="y")
        ttk.Label(left, text="Super tile (4×4 caratteri)").pack(anchor="w")
        self.lb = tk.Listbox(left, width=22, height=20, exportselection=False)
        self.lb.pack(fill="y", expand=True)
        self.lb.bind("<<ListboxSelect>>", self.on_select)
        for txt, cmd in (("Nuovo", self.new), ("Duplica", self.dup), ("Rinomina", self.rename),
                         ("Elimina", self.delete), ("Su", lambda: self.move(-1)),
                         ("Giù", lambda: self.move(1))):
            ttk.Button(left, text=txt, command=cmd).pack(fill="x")

        mid = ttk.Frame(self, padding=(10, 0))
        mid.pack(side="left", fill="y")
        self.cv = tk.Canvas(mid, width=ld.TW * self.CW, height=ld.TH * self.CH,
                            highlightthickness=0, cursor="pencil")
        self.cv.pack()
        for b in ("<Button-1>", "<B1-Motion>"):
            self.cv.bind(b, lambda e: self.paint(e, self.pen.get()))
        for b in ("<Button-3>", "<B3-Motion>"):
            self.cv.bind(b, lambda e: self.paint(e, 0))
        self.cv.bind("<ButtonRelease-1>", self.end_stroke)
        self.cv.bind("<ButtonRelease-3>", self.end_stroke)
        self.cv.bind("<Motion>", self.hover)
        self.pos = ttk.Label(mid, text="")
        self.pos.pack(anchor="w")
        pf = ttk.Frame(mid)
        pf.pack(anchor="w", pady=4)
        self.prev = tk.Canvas(pf, width=2 * 96, height=96, highlightthickness=0)
        self.prev.pack(side="left")
        self.info = ttk.Label(pf, text="", wraplength=180)
        self.info.pack(side="left", padx=8, anchor="n")

        right = ttk.Frame(self)
        right.pack(side="left", fill="y")
        ttk.Label(right, text="Penna (tasti 0-3)").pack(anchor="w")
        self.pen_btns = []
        for v, txt in enumerate(("0 sfondo", "1 scuro ($d022)", "2 struttura ($d023)",
                                 "3 accento (colore del tile)")):
            f = ttk.Frame(right)
            f.pack(fill="x")
            sw = tk.Label(f, width=3, relief="ridge")
            sw.pack(side="left")
            ttk.Radiobutton(f, text=txt, variable=self.pen, value=v).pack(side="left")
            self.pen_btns.append(sw)
        ttk.Label(right, text="Strumento").pack(anchor="w", pady=(8, 0))
        for v, txt in (("pen", "matita"), ("fill", "riempi"), ("line_h", "riga orizzontale"),
                       ("line_v", "riga verticale")):
            ttk.Radiobutton(right, text=txt, variable=self.tool, value=v).pack(anchor="w")
        ttk.Label(right, text="Colore accento (indice tema 0-7)").pack(anchor="w", pady=(8, 0))
        cf = ttk.Frame(right)
        cf.pack(anchor="w")
        self.col_btns = []
        for i in range(8):
            b = tk.Button(cf, text=str(i), width=2, command=lambda i=i: self.set_colour(i))
            b.grid(row=i // 4, column=i % 4)
            self.col_btns.append(b)
        ttk.Label(right, text="Trasforma").pack(anchor="w", pady=(8, 0))
        for txt, cmd in (("Specchia ↔", self.mirror), ("Capovolgi ↕", self.flip),
                         ("Sposta ← 1 carattere", lambda: self.roll(-4, 0)),
                         ("Sposta → 1 carattere", lambda: self.roll(4, 0)),
                         ("Sposta ↑ 1 carattere", lambda: self.roll(0, -8)),
                         ("Sposta ↓ 1 carattere", lambda: self.roll(0, 8)),
                         ("Copia da tile...", self.copy_from), ("Pulisci", self.clear)):
            ttk.Button(right, text=txt, command=cmd).pack(fill="x")
        for k in "0123":
            self.ed.bind(k, lambda e, k=k: self.key_pen(e, int(k)))
        self.reload()

    def key_pen(self, e, v):
        if self.ed.current_tab() is self and not isinstance(e.widget, (tk.Entry, ttk.Entry, tk.Text)):
            self.pen.set(v)

    def tiles(self):
        return self.ed.project["tiles"]

    def tile(self):
        return self.tiles()[self.sel]

    def reload(self):
        self.sel = min(self.sel, len(self.tiles()) - 1)
        self.lb.delete(0, "end")
        for t in self.tiles():
            self.lb.insert("end", f"{t['name']}   [{t['colour']}]")
        self.lb.selection_clear(0, "end")
        self.lb.selection_set(self.sel)
        self.lb.see(self.sel)
        self.refresh()

    def on_select(self, e):
        s = self.lb.curselection()
        if s:
            self.sel = s[0]
            self.refresh()

    def refresh(self):
        t = self.tile()
        pal = ld.tile_palette(self.ed.theme.get(), t["colour"])
        self.cv.delete("all")
        for y, row in enumerate(t["pixels"]):
            for x, v in enumerate(row):
                self.cv.create_rectangle(x * self.CW, y * self.CH, (x + 1) * self.CW,
                                         (y + 1) * self.CH, fill=hexrgb(pal[int(v)]),
                                         outline="#303030" if v == "0" else "")
        for x in range(1, 4):                       # the character grid
            self.cv.create_line(x * 4 * self.CW, 0, x * 4 * self.CW, ld.TH * self.CH,
                                fill="#ff8000")
        for y in range(1, 4):
            self.cv.create_line(0, y * 8 * self.CH, ld.TW * self.CW, y * 8 * self.CH,
                                fill="#ff8000")
        for v, sw in enumerate(self.pen_btns):
            sw.config(bg=hexrgb(pal[v]))
        tm = ld.THEMES[self.ed.theme.get()][1]
        for i, b in enumerate(self.col_btns):
            c = ld.C64[tm[i]]
            b.config(bg=hexrgb(c), activebackground=hexrgb(c),
                     fg="black" if sum(c) > 380 else "white",
                     relief="sunken" if i == t["colour"] else "raised")
        self.draw_preview()
        self.draw_info()

    def draw_preview(self):
        self.prev.delete("all")
        t = self.tile()
        img = self.ed.tile_photo(t["name"], 3) if self.sel else None
        if img:
            for i in range(2):
                self.prev.create_image(i * 96, 0, image=img, anchor="nw")

    def draw_info(self):
        t = self.tile()
        others = [x for i, x in enumerate(self.tiles()) if i != self.sel]
        seen = {bytes(8)}
        for x in others:
            seen.update(ld.tile_cells(x["pixels"]))
        mine = set(ld.tile_cells(t["pixels"])) - {bytes(8)}
        new = len(mine - seen)
        used = [s["name"] for s in self.ed.project["sections"]
                if any(t["name"] in r for r in s["rows"])]
        self.info.config(text=f"{len(mine)} caratteri diversi, {new} solo suoi.\n"
                              f"Usato in: {', '.join(used) or 'nessuna sezione'}")

    def cell(self, e):
        x, y = e.x // self.CW, e.y // self.CH
        if 0 <= x < ld.TW and 0 <= y < ld.TH:
            return x, y
        return None

    def hover(self, e):
        c = self.cell(e)
        if c:
            x, y = c
            self.pos.config(text=f"x {x}  y {y}   carattere {x // 4},{y // 8}")

    def set_pixels(self, pixels):
        self.tile()["pixels"] = pixels
        self.ed.changed(tiles=True)
        self.refresh()

    def paint(self, e, v):
        if self.sel == 0:
            return
        c = self.cell(e)
        if not c:
            return
        x, y = c
        px = [list(r) for r in self.tile()["pixels"]]
        tool = self.tool.get()
        if tool == "fill":
            if self.stroke:
                return
            old = px[y][x]
            if old == str(v):
                return
            todo = [(x, y)]
            while todo:
                a, b = todo.pop()
                if 0 <= a < ld.TW and 0 <= b < ld.TH and px[b][a] == old:
                    px[b][a] = str(v)
                    todo += [(a + 1, b), (a - 1, b), (a, b + 1), (a, b - 1)]
        elif tool == "line_h":
            px[y] = [str(v)] * ld.TW
        elif tool == "line_v":
            for r in px:
                r[x] = str(v)
        else:
            if px[y][x] == str(v):
                return
            px[y][x] = str(v)
        if not self.stroke:
            self.ed.push_undo()
            self.stroke = True
        self.set_pixels(["".join(r) for r in px])

    def end_stroke(self, e):
        self.stroke = False
        self.ed.update_status()

    def guard(self):
        if self.sel == 0:
            messagebox.showinfo("Tile", "'empty' è lo spazio vuoto: non si modifica.")
            return False
        return True

    def set_colour(self, i):
        if not self.guard():
            return
        self.ed.push_undo()
        self.tile()["colour"] = i
        self.ed.changed(tiles=True)
        self.reload()

    def transform(self, f):
        if not self.guard():
            return
        self.ed.push_undo()
        self.set_pixels(f(self.tile()["pixels"]))

    def mirror(self):
        self.transform(lambda p: [r[::-1] for r in p])

    def flip(self):
        self.transform(lambda p: p[::-1])

    def roll(self, dx, dy):
        def f(p):
            p = p[-dy:] + p[:-dy] if dy else p
            return [r[-dx:] + r[:-dx] for r in p] if dx else p
        self.transform(f)

    def clear(self):
        self.transform(lambda p: ld.blank_pixels())

    def copy_from(self):
        names = [t["name"] for t in self.tiles()]
        name = simpledialog.askstring("Copia", "Copia i pixel dal tile:\n" + ", ".join(names),
                                      parent=self)
        if name in names:
            src = self.ed.tile_by_name(name)
            self.transform(lambda p: list(src["pixels"]))

    def names(self):
        return {t["name"] for t in self.tiles()}

    def new(self):
        name = ask_name(self, "Nuovo tile", unique("tile", self.names()), self.names())
        if name:
            self.ed.push_undo()
            self.tiles().append({"name": name, "colour": 1, "pixels": ld.blank_pixels()})
            self.sel = len(self.tiles()) - 1
            self.ed.changed(tiles=True)
            self.reload()

    def dup(self):
        t = self.tile()
        name = ask_name(self, "Duplica tile", unique(t["name"], self.names()), self.names())
        if name:
            self.ed.push_undo()
            self.tiles().insert(self.sel + 1, {"name": name, "colour": t["colour"],
                                               "pixels": list(t["pixels"])})
            self.sel += 1
            self.ed.changed(tiles=True)
            self.reload()

    def rename(self):
        if not self.guard():
            return
        old = self.tile()["name"]
        name = ask_name(self, "Rinomina tile", old, self.names() - {old})
        if name and name != old:
            self.ed.push_undo()
            self.tile()["name"] = name
            for s in self.ed.project["sections"]:
                s["rows"] = [[name if n == old else n for n in r] for r in s["rows"]]
            self.ed.changed(tiles=True)
            self.reload()

    def delete(self):
        if not self.guard():
            return
        name = self.tile()["name"]
        used = [s["name"] for s in self.ed.project["sections"] if any(name in r for r in s["rows"])]
        msg = f"Eliminare '{name}'?"
        if used:
            msg += f"\nNelle sezioni {', '.join(used)} diventa 'empty'."
        if not messagebox.askyesno("Elimina tile", msg):
            return
        self.ed.push_undo()
        for s in self.ed.project["sections"]:
            s["rows"] = [["empty" if n == name else n for n in r] for r in s["rows"]]
        del self.tiles()[self.sel]
        self.ed.changed(tiles=True)
        self.reload()

    def move(self, d):
        i = self.sel
        j = i + d
        if i == 0 or not 1 <= j < len(self.tiles()):
            return
        self.ed.push_undo()
        t = self.tiles()
        t[i], t[j] = t[j], t[i]
        self.sel = j
        self.ed.changed(tiles=True)
        self.reload()


# =========================================================================
class SectionsTab(ttk.Frame):
    SC = 2                              # a super tile: 64 x 64 on screen

    def __init__(self, master, ed):
        super().__init__(master, padding=6)
        self.ed = ed
        self.sel = 0
        self.row = 0
        self.brush = "empty"
        self.stroke = False

        left = ttk.Frame(self)
        left.pack(side="left", fill="y")
        ttk.Label(left, text="Sezioni di mappa").pack(anchor="w")
        self.lb = tk.Listbox(left, width=22, height=6, exportselection=False)
        self.lb.pack(fill="x")
        self.lb.bind("<<ListboxSelect>>", self.on_select)
        for txt, cmd in (("Nuova", self.new), ("Duplica", self.dup), ("Rinomina", self.rename),
                         ("Elimina", self.delete)):
            ttk.Button(left, text=txt, command=cmd).pack(fill="x")
        ttk.Label(left, text="Riga selezionata").pack(anchor="w", pady=(12, 0))
        for txt, cmd in (("Inserisci sopra", lambda: self.insert(0)),
                         ("Inserisci sotto", lambda: self.insert(1)),
                         ("Duplica riga", self.dup_row), ("Elimina riga", self.del_row),
                         ("Sposta su", lambda: self.move_row(-1)),
                         ("Sposta giù", lambda: self.move_row(1)),
                         ("Specchia riga ↔", self.mirror_row)):
            ttk.Button(left, text=txt, command=cmd).pack(fill="x")
        self.info = ttk.Label(left, text="", wraplength=170)
        self.info.pack(anchor="w", pady=6)
        ttk.Label(left, text="Sinistro: metti il tile\nDestro: prendi il tile\n"
                             "Clic sul margine: scegli la riga\nLa mappa entra dall'alto:\n"
                             "la riga in basso arriva per prima.",
                  foreground="#555").pack(anchor="w")

        mid = ttk.Frame(self, padding=(10, 0))
        mid.pack(side="left", fill="y")
        self.cv = tk.Canvas(mid, width=24 + 4 * 32 * self.SC, height=700, bg="#202020",
                            highlightthickness=0)
        sb = ttk.Scrollbar(mid, orient="vertical", command=self.cv.yview)
        self.cv.configure(yscrollcommand=sb.set)
        self.cv.pack(side="left", fill="y")
        sb.pack(side="left", fill="y")
        self.cv.bind("<Button-1>", self.click)
        self.cv.bind("<B1-Motion>", self.click)
        self.cv.bind("<ButtonRelease-1>", lambda e: setattr(self, "stroke", False))
        self.cv.bind("<Button-3>", self.pick)
        self.cv.bind("<Button-4>", lambda e: self.cv.yview_scroll(-2, "units"))
        self.cv.bind("<Button-5>", lambda e: self.cv.yview_scroll(2, "units"))
        self.cv.bind("<MouseWheel>", lambda e: self.cv.yview_scroll(-e.delta // 60, "units"))

        right = ttk.Frame(self)
        right.pack(side="left", fill="both", expand=True)
        ttk.Label(right, text="Tavolozza (clic per scegliere)").pack(anchor="w")
        self.pal = tk.Canvas(right, bg="#202020", highlightthickness=0, width=300)
        self.pal.pack(fill="both", expand=True)
        self.pal.bind("<Button-1>", self.pal_click)
        self.pal.bind("<Configure>", lambda e: self.draw_palette())
        self.reload()

    def sections(self):
        return self.ed.project["sections"]

    def section(self):
        return self.sections()[self.sel] if self.sections() else None

    def reload(self):
        self.sel = max(0, min(self.sel, len(self.sections()) - 1))
        self.lb.delete(0, "end")
        for s in self.sections():
            self.lb.insert("end", f"{s['name']}   ({len(s['rows'])} righe)")
        if self.sections():
            self.lb.selection_set(self.sel)
        if self.brush not in {t["name"] for t in self.ed.project["tiles"]}:
            self.brush = "empty"
        self.refresh()

    def on_select(self, e):
        s = self.lb.curselection()
        if s:
            self.sel = s[0]
            self.row = 0
            self.refresh()

    def refresh(self):
        self.draw_map()
        self.draw_palette()

    def draw_map(self):
        self.cv.delete("all")
        s = self.section()
        if not s:
            self.info.config(text="Nessuna sezione")
            return
        size = 32 * self.SC
        self.row = max(0, min(self.row, len(s["rows"]) - 1))
        for y, r in enumerate(s["rows"]):
            yy = y * size
            self.cv.create_rectangle(0, yy, 22, yy + size - 1,
                                     fill="#ff8000" if y == self.row else "#404040", outline="")
            self.cv.create_text(11, yy + size // 2, text=str(y + 1), fill="white")
            for x, n in enumerate(r):
                self.cv.create_image(24 + x * size, yy, image=self.ed.tile_photo(n, self.SC),
                                     anchor="nw")
        self.cv.create_rectangle(23, self.row * size, 24 + 4 * size, (self.row + 1) * size,
                                 outline="#ff8000")
        self.cv.configure(scrollregion=(0, 0, 24 + 4 * size, len(s["rows"]) * size))
        fr = ld.section_frames(len(s["rows"]))
        self.info.config(text=f"{len(s['rows'])} righe di tile = {len(s['rows']) * 4} di "
                              f"caratteri.\nScorre per {fr} frame ({fr / 50:.1f} s), "
                              f"uscita compresa.")

    def draw_palette(self):
        self.pal.delete("all")
        size = 32 * self.SC
        w = max(1, self.pal.winfo_width())
        cols = max(1, (w - 8) // (size + 8))
        for i, t in enumerate(self.ed.project["tiles"]):
            x = 4 + (i % cols) * (size + 8)
            y = 4 + (i // cols) * (size + 22)
            self.pal.create_image(x, y, image=self.ed.tile_photo(t["name"], self.SC), anchor="nw",
                                  tags=("tile", t["name"]))
            if t["name"] == self.brush:
                self.pal.create_rectangle(x - 2, y - 2, x + size + 1, y + size + 1,
                                          outline="#ff8000", width=2)
            self.pal.create_text(x + size // 2, y + size + 8, text=t["name"], fill="white",
                                 font=("TkDefaultFont", 8))
        self.pal_cols = cols

    def pal_click(self, e):
        size = 32 * self.SC
        c = (e.x - 4) // (size + 8)
        r = (e.y - 4) // (size + 22)
        i = r * self.pal_cols + c
        if 0 <= c < self.pal_cols and 0 <= i < len(self.ed.project["tiles"]):
            self.brush = self.ed.project["tiles"][i]["name"]
            self.draw_palette()

    def at(self, e):
        size = 32 * self.SC
        y = int(self.cv.canvasy(e.y)) // size
        x = (e.x - 24) // size if e.x >= 24 else -1
        s = self.section()
        if not s or not 0 <= y < len(s["rows"]):
            return None
        return x, y

    def click(self, e):
        p = self.at(e)
        if not p:
            return
        x, y = p
        self.row = y
        s = self.section()
        if 0 <= x < 4 and s["rows"][y][x] != self.brush:
            if not self.stroke:
                self.ed.push_undo()
                self.stroke = True
            s["rows"][y][x] = self.brush
            self.ed.changed()
        self.draw_map()

    def pick(self, e):
        p = self.at(e)
        if p and 0 <= p[0] < 4:
            self.brush = self.section()["rows"][p[1]][p[0]]
            self.draw_palette()

    def edit_rows(self, f):
        s = self.section()
        if not s:
            return
        self.ed.push_undo()
        f(s["rows"])
        if not s["rows"]:
            s["rows"].append(["empty"] * 4)
        self.ed.changed()
        self.reload()

    def insert(self, below):
        def f(rows):
            rows.insert(self.row + below, ["empty"] * 4)
            self.row += below
        self.edit_rows(f)

    def dup_row(self):
        def f(rows):
            rows.insert(self.row + 1, list(rows[self.row]))
            self.row += 1
        self.edit_rows(f)

    def del_row(self):
        self.edit_rows(lambda rows: rows.pop(self.row))

    def move_row(self, d):
        s = self.section()
        j = self.row + d
        if not s or not 0 <= j < len(s["rows"]):
            return

        def f(rows):
            rows[self.row], rows[j] = rows[j], rows[self.row]
            self.row = j
        self.edit_rows(f)

    def mirror_row(self):
        """reverse the row; tiles named *_l / *_r swap with their twin"""
        names = {t["name"] for t in self.ed.project["tiles"]}

        def twin(n):
            for a, b in (("_l", "_r"), ("_r", "_l")):
                if n.endswith(a) and n[:-2] + b in names:
                    return n[:-2] + b
            return n

        def f(rows):
            rows[self.row] = [twin(n) for n in rows[self.row][::-1]]
        self.edit_rows(f)

    def names(self):
        return {s["name"] for s in self.sections()}

    def new(self):
        name = ask_name(self, "Nuova sezione", unique("section", self.names()), self.names())
        if name:
            self.ed.push_undo()
            self.sections().append({"name": name, "rows": [["empty"] * 4 for _ in range(4)]})
            self.sel = len(self.sections()) - 1
            self.ed.changed()
            self.reload()

    def dup(self):
        s = self.section()
        if not s:
            return
        name = ask_name(self, "Duplica sezione", unique(s["name"], self.names()), self.names())
        if name:
            self.ed.push_undo()
            self.sections().insert(self.sel + 1, {"name": name,
                                                  "rows": [list(r) for r in s["rows"]]})
            self.sel += 1
            self.ed.changed()
            self.reload()

    def rename(self):
        s = self.section()
        if not s:
            return
        old = s["name"]
        name = ask_name(self, "Rinomina sezione", old, self.names() - {old})
        if name and name != old:
            self.ed.push_undo()
            s["name"] = name
            for lv in self.ed.project["levels"]:
                for ev in lv["events"] + lv.get("short", []):
                    if ev["type"] == "section" and ev["section"] == old:
                        ev["section"] = name
            self.ed.changed()
            self.reload()

    def delete(self):
        s = self.section()
        if not s:
            return
        name = s["name"]
        uses = sum(1 for lv in self.ed.project["levels"]
                   for ev in lv["events"] + lv.get("short", [])
                   if ev["type"] == "section" and ev["section"] == name)
        msg = f"Eliminare la sezione '{name}'?"
        if uses:
            msg += f"\nVengono tolti anche i {uses} eventi che la fanno scorrere."
        if not messagebox.askyesno("Elimina sezione", msg):
            return
        self.ed.push_undo()
        for lv in self.ed.project["levels"]:
            for k in ("events", "short"):
                lv[k] = [ev for ev in lv.get(k, [])
                         if not (ev["type"] == "section" and ev["section"] == name)]
        del self.sections()[self.sel]
        self.ed.changed()
        self.reload()


# =========================================================================
TYPE_COLOURS = {"section": "#3a8ee6", "boss": "#e04040", "h_snake": "#40b060",
                "h_row": "#40b060", "p_line": "#c09030", "p_sweep": "#c09030",
                "p_rain2": "#a060c0", "p_row": "#c09030", "p_swoop": "#d07030"}


def event_span(ev, project):
    """frames an event keeps spawning (sections: scrolling)"""
    k = ev["type"]
    if k == "section":
        for s in project["sections"]:
            if s["name"] == ev["section"]:
                return ld.section_frames(len(s["rows"]))
        return 0
    if "n" in ev and "dt" in ev:
        return max(0, (int(ev["n"]) - 1) * int(ev["dt"]))
    return 0


def describe(ev):
    parts = []
    for name, kind in ld.EVENT_TYPES[ev["type"]]:
        v = ev[name]
        if kind == "lanes":
            v = " ".join(ld.num(x) for x in v)
        elif kind == "side":
            v = "destra" if v else "sinistra"
        elif kind in ("lane", "num"):
            v = ld.num(v)
        parts.append(f"{name}={v}")
    return "  ".join(parts)


class LevelsTab(ttk.Frame):
    def __init__(self, master, ed):
        super().__init__(master, padding=6)
        self.ed = ed
        self.sel = 0
        self.which = tk.StringVar(value="events")
        self.ev_sel = None
        self.scale = tk.DoubleVar(value=0.5)
        self.drag = None

        bottom = ttk.Frame(self)
        bottom.pack(side="bottom", fill="x")
        top = ttk.Frame(self)
        top.pack(fill="both", expand=True)

        left = ttk.Frame(top)
        left.pack(side="left", fill="y")
        ttk.Label(left, text="Livelli").pack(anchor="w")
        self.lb = tk.Listbox(left, width=24, height=8, exportselection=False)
        self.lb.pack(fill="x")
        self.lb.bind("<<ListboxSelect>>", self.on_level)
        for txt, cmd in (("Nuovo", self.new), ("Duplica", self.dup), ("Elimina", self.delete),
                         ("Su", lambda: self.move(-1)), ("Giù", lambda: self.move(1))):
            ttk.Button(left, text=txt, command=cmd).pack(fill="x")
        ttk.Label(left, text="Descrizione").pack(anchor="w", pady=(10, 0))
        self.name = tk.Text(left, width=24, height=4, wrap="word")
        self.name.pack(fill="x")
        self.name.bind("<FocusOut>", self.set_name)
        ttk.Label(left, text="Lista").pack(anchor="w", pady=(10, 0))
        ttk.Radiobutton(left, text="eventi del gioco", variable=self.which, value="events",
                        command=self.refresh).pack(anchor="w")
        ttk.Radiobutton(left, text="breve (test :shortlevel)", variable=self.which,
                        value="short", command=self.refresh).pack(anchor="w")
        ttk.Label(left, text="Il gioco ricomincia dal primo\ndopo l'ultimo, più difficile.",
                  foreground="#555").pack(anchor="w", pady=8)

        mid = ttk.Frame(top, padding=(10, 0))
        mid.pack(side="left", fill="both", expand=True)
        cols = ("t", "s", "type", "params")
        self.tv = ttk.Treeview(mid, columns=cols, show="headings", selectmode="browse")
        for c, txt, w in (("t", "frame", 60), ("s", "sec", 50), ("type", "tipo", 80),
                          ("params", "parametri", 440)):
            self.tv.heading(c, text=txt)
            self.tv.column(c, width=w, anchor="w", stretch=(c == "params"))
        self.tv.pack(fill="both", expand=True)
        self.tv.bind("<<TreeviewSelect>>", self.on_event)
        bf = ttk.Frame(mid)
        bf.pack(fill="x", pady=4)
        ttk.Label(bf, text="Nuovo:").pack(side="left")
        self.new_type = ttk.Combobox(bf, state="readonly", width=10, values=list(ld.EVENT_TYPES))
        self.new_type.set("h_snake")
        self.new_type.pack(side="left")
        ttk.Button(bf, text="Aggiungi", command=self.add_event).pack(side="left", padx=4)
        ttk.Button(bf, text="Duplica", command=self.dup_event).pack(side="left")
        ttk.Button(bf, text="Elimina", command=self.del_event).pack(side="left", padx=4)
        ttk.Label(bf, text="  Sposta tutti da qui di").pack(side="left")
        self.shift = ttk.Spinbox(bf, from_=-2000, to=2000, increment=10, width=6)
        self.shift.set(50)
        self.shift.pack(side="left")
        ttk.Button(bf, text="frame", command=self.shift_events).pack(side="left", padx=2)

        self.form = ttk.LabelFrame(top, text="Evento", padding=8)
        self.form.pack(side="left", fill="y")

        hdr = ttk.Frame(bottom)
        hdr.pack(fill="x")
        ttk.Label(hdr, text="Timeline (trascina un evento per spostarlo; barre: durata)").pack(
            side="left")
        ttk.Label(hdr, text="zoom").pack(side="right")
        ttk.Scale(hdr, from_=0.1, to=2.0, variable=self.scale,
                  command=lambda v: self.draw_timeline()).pack(side="right")
        self.tl = tk.Canvas(bottom, height=190, bg="#1c1c28", highlightthickness=0)
        tsb = ttk.Scrollbar(bottom, orient="horizontal", command=self.tl.xview)
        self.tl.configure(xscrollcommand=tsb.set)
        self.tl.pack(fill="x")
        tsb.pack(fill="x")
        self.tl.bind("<Button-1>", self.tl_press)
        self.tl.bind("<B1-Motion>", self.tl_motion)
        self.tl.bind("<ButtonRelease-1>", self.tl_release)
        self.reload()

    # --- data -----------------------------------------------------------
    def levels(self):
        return self.ed.project["levels"]

    def level(self):
        return self.levels()[self.sel]

    def level_index(self):
        return self.sel

    def list_name(self):
        return self.which.get()

    def events(self):
        return self.level().setdefault(self.which.get(), [])

    def sort(self):
        evs = self.events()
        keep = evs[self.ev_sel] if self.ev_sel is not None and self.ev_sel < len(evs) else None
        evs.sort(key=lambda e: e["t"])
        if keep is not None:
            self.ev_sel = next(i for i, e in enumerate(evs) if e is keep)

    # --- lists ----------------------------------------------------------
    def reload(self):
        self.sel = max(0, min(self.sel, len(self.levels()) - 1))
        self.lb.delete(0, "end")
        for i, lv in enumerate(self.levels()):
            self.lb.insert("end", f"{i + 1}  {lv.get('name', '')}")
        self.lb.selection_set(self.sel)
        self.ev_sel = None
        self.refresh()

    def on_level(self, e):
        s = self.lb.curselection()
        if s:
            self.set_name()
            self.sel = s[0]
            self.ev_sel = None
            self.refresh()

    def set_name(self, e=None):
        txt = " ".join(self.name.get("1.0", "end").split())
        if self.levels() and txt != self.level().get("name", ""):
            self.ed.push_undo()
            self.level()["name"] = txt
            self.ed.changed()
            self.lb.delete(self.sel)
            self.lb.insert(self.sel, f"{self.sel + 1}  {txt}")
            self.lb.selection_set(self.sel)

    def refresh(self):
        self.name.delete("1.0", "end")
        self.name.insert("1.0", self.level().get("name", ""))
        self.tv.delete(*self.tv.get_children())
        for i, ev in enumerate(self.events()):
            self.tv.insert("", "end", iid=str(i), values=(ev["t"], f"{ev['t'] / 50:.1f}",
                                                         ev["type"], describe(ev)))
        if self.ev_sel is not None and self.ev_sel < len(self.events()):
            self.tv.selection_set(str(self.ev_sel))
            self.tv.see(str(self.ev_sel))
        else:
            self.ev_sel = None
        self.build_form()
        self.draw_timeline()

    def on_event(self, e):
        s = self.tv.selection()
        i = int(s[0]) if s else None
        if i != self.ev_sel:
            self.ev_sel = i
            self.build_form()
            self.draw_timeline()

    def new(self):
        self.ed.push_undo()
        self.levels().insert(self.sel + 1, {"name": "nuovo livello", "events": [], "short": []})
        self.sel += 1
        self.ed.changed()
        self.reload()

    def dup(self):
        self.ed.push_undo()
        self.levels().insert(self.sel + 1, json.loads(json.dumps(self.level())))
        self.sel += 1
        self.ed.changed()
        self.reload()

    def delete(self):
        if len(self.levels()) < 2:
            return
        if messagebox.askyesno("Elimina livello", f"Eliminare il livello {self.sel + 1}?"):
            self.ed.push_undo()
            del self.levels()[self.sel]
            self.ed.changed()
            self.reload()

    def move(self, d):
        j = self.sel + d
        if not 0 <= j < len(self.levels()):
            return
        self.ed.push_undo()
        lv = self.levels()
        lv[self.sel], lv[j] = lv[j], lv[self.sel]
        self.sel = j
        self.ed.changed()
        self.reload()

    # --- events ---------------------------------------------------------
    def add_event(self):
        evs = self.events()
        t = evs[self.ev_sel]["t"] + 100 if self.ev_sel is not None else (
            evs[-1]["t"] + 100 if evs else 50)
        self.ed.push_undo()
        evs.append(ld.new_event(self.new_type.get(), t, self.ed.project))
        self.ev_sel = len(evs) - 1
        self.sort()
        self.ed.changed()
        self.refresh()

    def dup_event(self):
        if self.ev_sel is None:
            return
        self.ed.push_undo()
        ev = json.loads(json.dumps(self.events()[self.ev_sel]))
        ev["t"] += 50
        self.events().append(ev)
        self.ev_sel = len(self.events()) - 1
        self.sort()
        self.ed.changed()
        self.refresh()

    def del_event(self):
        if self.ev_sel is None:
            return
        self.ed.push_undo()
        del self.events()[self.ev_sel]
        self.ev_sel = min(self.ev_sel, len(self.events()) - 1) if self.events() else None
        self.ed.changed()
        self.refresh()

    def shift_events(self):
        if self.ev_sel is None:
            return
        try:
            d = int(self.shift.get())
        except ValueError:
            return
        evs = self.events()
        t0 = evs[self.ev_sel]["t"]
        if any(e["t"] >= t0 and e["t"] + d < 0 for e in evs):
            return
        self.ed.push_undo()
        for e in evs:
            if e["t"] >= t0:
                e["t"] += d
        self.sort()
        self.ed.changed()
        self.refresh()

    # --- form -----------------------------------------------------------
    def build_form(self):
        for w in self.form.winfo_children():
            w.destroy()
        if self.ev_sel is None:
            ttk.Label(self.form, text="Scegli un evento\ndalla lista o dalla timeline.").pack()
            return
        ev = self.events()[self.ev_sel]
        ttk.Label(self.form, text=ev["type"], font=("TkDefaultFont", 11, "bold")).grid(
            row=0, column=0, columnspan=2, sticky="w")
        ttk.Label(self.form, text=ld.EVENT_HELP[ev["type"]], wraplength=230,
                  foreground="#555").grid(row=1, column=0, columnspan=2, sticky="w", pady=(0, 6))
        fields = [("t", "frame")] + ld.EVENT_TYPES[ev["type"]]
        labels = {"t": "tempo (frame)", "model": "nemico", "pat": "traiettoria", "n": "quanti",
                  "dt": "intervallo (frame)", "k": "corsia (0-13)", "lanes": "corsie",
                  "dph": "sfasamento", "pol": "colore", "k0": "prima corsia",
                  "dk": "passo corsie", "side": "lato", "section": "sezione"}
        for r, (name, kind) in enumerate(fields, start=2):
            ttk.Label(self.form, text=labels.get(name, name)).grid(row=r, column=0, sticky="w")
            w = self.field(name, kind, ev)
            w.grid(row=r, column=1, sticky="we", pady=1)
        ttk.Label(self.form, text="Corsie: 0 vicino al muro sinistro,\n13 al destro; .5 a metà.",
                  foreground="#555").grid(row=len(fields) + 3, column=0, columnspan=2,
                                          sticky="w", pady=6)

    def field(self, name, kind, ev):
        choices = {"model": ld.MODELS, "pattern": ld.PATTERNS, "pol": ld.POLARITY,
                   "side": ["sinistra", "destra"],
                   "section": [s["name"] for s in self.ed.project["sections"]]}
        if kind in choices:
            cb = ttk.Combobox(self.form, state="readonly", width=14, values=choices[kind])
            v = ev[name]
            cb.set(["sinistra", "destra"][v] if kind == "side" else (v or ""))

            def pick(e, cb=cb):
                val = cb.get()
                self.apply(name, cb.current() if kind == "side" else val)
            cb.bind("<<ComboboxSelected>>", pick)
            return cb
        var = tk.StringVar(value=" ".join(ld.num(x) for x in ev[name]) if kind == "lanes"
                           else ld.num(ev[name]))
        if kind in ("int", "frame"):
            w = ttk.Spinbox(self.form, from_=0 if kind == "frame" else 1, to=9999,
                            increment=10 if kind == "frame" else 1, textvariable=var, width=14,
                            command=lambda: self.apply_text(name, kind, var))
        else:
            w = ttk.Entry(self.form, textvariable=var, width=16)
        w.bind("<Return>", lambda e: self.apply_text(name, kind, var))
        w.bind("<FocusOut>", lambda e: self.apply_text(name, kind, var))
        return w

    def apply_text(self, name, kind, var):
        s = var.get().strip()
        try:
            if kind in ("int", "frame"):
                v = int(s)
            elif kind == "lanes":
                v = [ld_number(x) for x in s.replace(",", " ").split()]
                if not v or any(not 0 <= x <= 13 for x in v):
                    raise ValueError
            else:
                v = ld_number(s)
                if kind == "lane" and not 0 <= v <= 13:
                    raise ValueError
        except ValueError:
            self.bell()
            self.build_form()
            return
        self.apply("t" if name == "t" else name, v)

    def apply(self, name, v):
        if self.ev_sel is None:
            return
        ev = self.events()[self.ev_sel]
        if ev.get(name) == v:
            return
        self.ed.push_undo()
        ev[name] = v
        self.sort()
        self.ed.changed()
        self.refresh()

    # --- timeline -------------------------------------------------------
    def draw_timeline(self):
        c = self.tl
        c.delete("all")
        k = self.scale.get()
        evs = self.events()
        end = max([e["t"] + event_span(e, self.ed.project) for e in evs] + [500]) + 200
        width = int(end * k) + 40
        c.configure(scrollregion=(0, 0, width, 190))
        for f in range(0, end, 50):
            x = 20 + f * k
            big = f % 500 == 0
            c.create_line(x, 0, x, 190, fill="#38384c" if big else "#26263a")
            if big or k > 0.6:
                c.create_text(x + 2, 182, text=f"{f // 50}s", fill="#8888aa", anchor="w",
                              font=("TkDefaultFont", 7))
        lanes_y = {}
        for i, e in enumerate(evs):
            x = 20 + e["t"] * k
            span = event_span(e, self.ed.project) * k
            lane = 0
            while any(x < r and x + max(span, 60) > l2
                      for l2, r in lanes_y.get(lane, [])):
                lane += 1
            lanes_y.setdefault(lane, []).append((x, x + max(span, 60)))
            y = 6 + (lane % 7) * 24
            col = TYPE_COLOURS.get(e["type"], "#888")
            sel = i == self.ev_sel
            if span:
                c.create_rectangle(x, y + 4, x + span, y + 14, fill=col, outline="",
                                   stipple="gray50", tags=(f"ev{i}",))
            c.create_rectangle(x - 3, y, x + 3, y + 18, fill=col,
                               outline="white" if sel else "", width=2, tags=(f"ev{i}",))
            label = e["type"] if e["type"] != "section" else "▤ " + str(e["section"])
            if "model" in e:
                label += " " + e["model"].lower()
            c.create_text(x + 6, y + 9, text=label, anchor="w",
                          fill="white" if sel else "#d0d0d0", font=("TkDefaultFont", 8),
                          tags=(f"ev{i}",))

    def tl_hit(self, e):
        x, y = self.tl.canvasx(e.x), self.tl.canvasy(e.y)
        for item in reversed(self.tl.find_overlapping(x - 3, y - 3, x + 3, y + 3)):
            for tag in self.tl.gettags(item):
                if tag.startswith("ev"):
                    return int(tag[2:])
        return None

    def tl_press(self, e):
        i = self.tl_hit(e)
        if i is None:
            return
        self.ev_sel = i
        self.tv.selection_set(str(i))
        self.drag = (i, self.tl.canvasx(e.x), self.events()[i]["t"], False)
        self.build_form()
        self.draw_timeline()

    def tl_motion(self, e):
        if not self.drag:
            return
        i, x0, t0, moved = self.drag
        t = max(0, int(round((t0 + (self.tl.canvasx(e.x) - x0) / self.scale.get()) / 5)) * 5)
        ev = self.events()[i]
        if t != ev["t"]:
            if not moved:
                self.ed.push_undo()
                self.drag = (i, x0, t0, True)
            ev["t"] = t
            self.draw_timeline()

    def tl_release(self, e):
        if self.drag and self.drag[3]:
            self.sort()
            self.ed.changed()
            self.refresh()
        self.drag = None


def ld_number(s):
    v = float(s)
    if v * 2 != int(v * 2):
        raise ValueError
    return int(v) if v == int(v) else v


def main():
    path = os.path.abspath(sys.argv[1]) if len(sys.argv) > 1 else ld.PROJECT
    Editor(path).mainloop()


if __name__ == "__main__":
    main()
