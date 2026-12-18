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
        self.status = ttk.Label(bar, text="", anchor="e")
        self.status.pack(side="right", fill="x", expand=True)

        self.nb = ttk.Notebook(self)
        self.nb.pack(fill="both", expand=True)
        self.tiles_tab = TilesTab(self.nb, self)
        self.turrets_tab = TurretsTab(self.nb, self)
        self.sections_tab = SectionsTab(self.nb, self)
        self.levels_tab = LevelsTab(self.nb, self)
        self.nb.add(self.tiles_tab, text="Tile")
        self.nb.add(self.turrets_tab, text="Torrette")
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
        for tab in (self.tiles_tab, self.turrets_tab, self.sections_tab, self.levels_tab):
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
        counts = [c for _, c in ld.char_counts(self.project)]
        errs = ld.check(self.project)
        full = max(range(len(counts)), key=lambda i: -1 if counts[i] is None else counts[i],
                   default=None)
        if full is None:
            txt = "nessun livello"
        else:
            bad = [i for i, c in enumerate(counts) if c is None]
            i = bad[0] if bad else full
            txt = (f"caratteri: livello {i + 1} " +
                   (f"oltre {len(ld.FREE)}" if bad else f"{counts[i]}/{len(ld.FREE)}") +
                   " (il più pieno; ogni livello ha i suoi)")
            use = [max(m[0] / ld.MERGE_BUF, m[1] / ld.MERGE_CYCLES)
                   for m in ld.merge_counts(self.project) if m]
            if use:
                txt += f"   sfondo nei buchi: {round(100 * max(use))}%"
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

    def try_level(self, starttime=None):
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
        if starttime:
            flags.append(f":starttime={starttime}")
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
        self.layer = tk.StringVar(value="px")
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
            self.cv.bind(b, lambda e: self.paint(e, self.pen.get(), True))
        for b in ("<Button-3>", "<B3-Motion>"):
            self.cv.bind(b, lambda e: self.paint(e, 0, False))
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
        for v, txt in enumerate(("0 sfondo (nero)", "1 scuro (blu, $d022)", "2 chiaro (azzurro, $d023)",
                                 "3 colore del tile")):
            f = ttk.Frame(right)
            f.pack(fill="x")
            sw = tk.Label(f, width=3, relief="ridge")
            sw.pack(side="left")
            ttk.Radiobutton(f, text=txt, variable=self.pen, value=v).pack(side="left")
            self.pen_btns.append(sw)
        ttk.Label(right, text="Disegna su").pack(anchor="w", pady=(8, 0))
        ttk.Radiobutton(right, text="pixel", variable=self.layer, value="px",
                        command=self.refresh).pack(anchor="w")
        ttk.Radiobutton(right, text="trasparenze (solo sul nero)", variable=self.layer,
                        value="holes", command=self.refresh).pack(anchor="w")
        lf = ttk.Frame(right)
        lf.pack(anchor="w")
        tk.Label(lf, width=3, bg=HOLE, relief="ridge").pack(side="left")
        ttk.Label(lf, text=" = si vede lo sfondo lontano").pack(side="left")
        hf = ttk.Frame(right)
        hf.pack(fill="x")
        ttk.Button(hf, text="Tutto il nero", command=lambda: self.all_holes(True)).pack(
            side="left", fill="x", expand=True)
        ttk.Button(hf, text="Nessuna", command=lambda: self.all_holes(False)).pack(
            side="left", fill="x", expand=True)
        ttk.Label(right, text="Strumento").pack(anchor="w", pady=(8, 0))
        for v, txt in (("pen", "matita"), ("fill", "riempi"), ("line_h", "riga orizzontale"),
                       ("line_v", "riga verticale")):
            ttk.Radiobutton(right, text=txt, variable=self.tool, value=v).pack(anchor="w")
        ttk.Label(right, text="Colore del tile (0-7)").pack(anchor="w", pady=(8, 0))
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

        far = ttk.LabelFrame(self, text="Sfondo lontano (parallasse)", padding=6)
        far.pack(side="left", fill="y", padx=(10, 0))
        pfr = ttk.Frame(far)
        pfr.pack(anchor="w", pady=(0, 4))
        ttk.Label(pfr, text="pattern").pack(side="left")
        self.pat_name = None
        self.pat_cb = ttk.Combobox(pfr, state="readonly", width=12)
        self.pat_cb.pack(side="left", padx=4)
        self.pat_cb.bind("<<ComboboxSelected>>", self.pick_pattern)
        for txt, cmd in (("Nuovo", self.new_pattern), ("Rinomina", self.rename_pattern),
                         ("Elimina", self.delete_pattern)):
            ttk.Button(pfr, text=txt, width=8, command=cmd).pack(side="left")
        szf = ttk.Frame(far)
        szf.pack(anchor="w", pady=(0, 4))
        ttk.Label(szf, text="dimensione").pack(side="left")
        self.pat_size = tk.IntVar(value=8)
        self.size_btns = [ttk.Radiobutton(szf, text=t, variable=self.pat_size, value=v,
                                          command=self.set_size)
                          for t, v in (("8×8", 8), ("16×16", 16))]
        for b in self.size_btns:
            b.pack(side="left", padx=2)
        ff = ttk.Frame(far)
        ff.pack(anchor="w")
        self.bcv = tk.Canvas(ff, width=ld.BG_W * self.BW, height=ld.BG_H * self.BH,
                             highlightthickness=0,
                             cursor="pencil")
        self.bcv.pack(side="left")
        for b in ("<Button-1>", "<B1-Motion>"):
            self.bcv.bind(b, lambda e: self.bpaint(e, self.pen.get()))
        for b in ("<Button-3>", "<B3-Motion>"):
            self.bcv.bind(b, lambda e: self.bpaint(e, 0))
        self.bcv.bind("<ButtonRelease-1>", self.end_stroke)
        self.bcv.bind("<ButtonRelease-3>", self.end_stroke)
        self.banim = tk.Canvas(ff, width=96, height=192, highlightthickness=0)
        self.banim.pack(side="left", padx=(8, 0))
        sf = ttk.Frame(far)
        sf.pack(anchor="w", pady=4)
        ttk.Label(sf, text="velocità").pack(side="left")
        self.bspeed = tk.StringVar()
        sp = ttk.Spinbox(sf, from_=0, to=255, increment=16, width=5, textvariable=self.bspeed,
                         command=self.set_bspeed)
        sp.pack(side="left", padx=4)
        sp.bind("<Return>", self.set_bspeed)
        sp.bind("<FocusOut>", self.set_bspeed)
        ttk.Label(sf, text="(la mappa: 128)").pack(side="left")
        ttk.Label(far, foreground="#555", wraplength=230, justify="left", text=(
            "Un carattere ripetuto nel tile 'empty' (e nei caratteri vuoti delle "
            "torrette) e visto attraverso il nero degli altri tile dove il loro "
            "layer 'trasparenze' lo dice: il gioco li fonde a ogni passo. Scorre sempre, anche quando la mappa è ferma: se è più lento "
            "della mappa sembra lontano. Velocità in 256esimi di pixel per frame. "
            "Penna come per i tile (1 blu, 2 azzurro, 3 il colore del tile "
            "'empty', o del tile in cui si trova).\n"
            "Fondere costa: tieni i pixel accesi nella colonna di sinistra e su "
            "poche righe; se è troppo, la barra in alto lo dice.\n"
            "A destra: lo sfondo e, in bianco, una riga della mappa che scorre.\n"
            "Il primo pattern è lo sfondo delle celle vuote, sempre (8×8). Nei buchi dei tile "
            "(layer trasparenze) si vede il pattern della loro sezione (scheda Sezioni; "
            "senza: il primo). Quando una sezione comincia ad arrivare, il suo pattern "
            "prende i buchi: il vecchio sparisce riga per riga, poi entra il nuovo "
            "(32 frame). Un pattern 16×16 (2×2 caratteri) costa di più da fondere; "
            "nei suoi buchi le stelle non si vedono.")).pack(anchor="w")
        stf = ttk.LabelFrame(far, text="Campo stellato", padding=4)
        stf.pack(anchor="w", fill="x", pady=(6, 0))
        self.st_on = tk.BooleanVar()
        ttk.Checkbutton(stf, text="acceso", variable=self.st_on,
                        command=self.set_stars).pack(anchor="w")
        self.st_vars = []
        for lbl, hi, inc in (("stelle per strato", 16, 1), ("velocità lontane", 255, 8),
                             ("medie", 255, 8), ("vicine", 255, 8)):
            r = ttk.Frame(stf)
            r.pack(anchor="w")
            ttk.Label(r, text=lbl, width=16).pack(side="left")
            v = tk.StringVar()
            sp = ttk.Spinbox(r, from_=1 if hi == 16 else 0, to=hi, increment=inc, width=5,
                             textvariable=v, command=self.set_stars)
            sp.pack(side="left")
            sp.bind("<Return>", self.set_stars)
            sp.bind("<FocusOut>", self.set_stars)
            self.st_vars.append(v)
        ttk.Label(stf, foreground="#555", wraplength=230, justify="left", text=(
            "Tre strati di stelle sparse (blu, azzurre, del colore del tile "
            "'empty'), dietro i tile; sopra lo sfondo qui sopra (vuoto: solo "
            "stelle). Velocità come lo sfondo; la mappa scorre a 128.")).pack(anchor="w")
        self.bphase = 0.0
        self.mphase = 0.0
        self.after(40, self.banimate)
        for k in "0123":
            self.ed.bind(k, lambda e, k=k: self.key_pen(e, int(k)))
        self.reload()

    BW, BH = 30, 15                             # a fat pixel of the backdrop

    def back(self):
        return ld.backdrop(self.ed.project, self.pat_name)

    def fat(self):
        """a fat pixel on the canvas (w, h), the pattern's columns and rows"""
        rows = len(self.back()["pixels"])
        return (self.BW, self.BH, ld.BG_W, ld.BG_H) if rows == ld.BG_H else \
               (20, 10, 2 * ld.BG_W, 2 * ld.BG_H)

    def set_size(self):
        b = self.back()
        n = self.pat_size.get()
        if (len(b["pixels"]) == ld.BG_H) == (n == 8):
            return
        if n == 16 and b["name"] == ld.patterns(self.ed.project)[0]["name"]:
            messagebox.showinfo("Pattern", "Il primo pattern (lo sfondo delle celle vuote) "
                                           "resta 8×8: i 16×16 sono per i buchi delle sezioni.")
            self.pat_size.set(8)
            return
        self.ed.push_undo()
        px = ld.pat16(b["pixels"]) if n == 16 else [r[:ld.BG_W] for r in b["pixels"][:ld.BG_H]]
        self.set_back(dict(b, pixels=px))
        self.ed.changed(tiles=True)
        self.draw_back()

    def set_back(self, b, old=None):
        pats = self.ed.project.setdefault("patterns", [dict(x) for x in ld.patterns(self.ed.project)])
        for i, x in enumerate(pats):
            if x["name"] == (old or b["name"]):
                pats[i] = b
                return

    def sync_patterns(self):
        names = [b["name"] for b in ld.patterns(self.ed.project)]
        if self.pat_name not in names:
            self.pat_name = names[0]
        self.pat_cb.config(values=names)
        self.pat_cb.set(self.pat_name)

    def pick_pattern(self, e=None):
        self.pat_name = self.pat_cb.get()
        self.draw_back()

    def new_pattern(self):
        names = {b["name"] for b in ld.patterns(self.ed.project)}
        name = ask_name(self, "Nuovo pattern", "pattern", names)
        if not name:
            return
        self.ed.push_undo()
        self.ed.project.setdefault("patterns", [dict(x) for x in ld.patterns(self.ed.project)])
        self.ed.project["patterns"].append({"name": name, "pixels": ["0" * ld.BG_W] * ld.BG_H,
                                            "speed": self.back()["speed"]})
        self.pat_name = name
        self.ed.changed(tiles=True)
        self.sync_patterns()
        self.draw_back()

    def rename_pattern(self):
        old = self.back()["name"]
        names = {b["name"] for b in ld.patterns(self.ed.project)}
        name = ask_name(self, "Rinomina pattern", old, names - {old})
        if not name or name == old:
            return
        self.ed.push_undo()
        self.set_back(dict(self.back(), name=name), old)
        for sec in self.ed.project["sections"]:
            if sec.get("pattern") == old:
                sec["pattern"] = name
        self.pat_name = name
        self.ed.changed(tiles=True)
        self.sync_patterns()

    def delete_pattern(self):
        pats = ld.patterns(self.ed.project)
        if len(pats) < 2:
            messagebox.showinfo("Elimina pattern", "Serve almeno un pattern.")
            return
        name = self.back()["name"]
        used = [sec["name"] for sec in self.ed.project["sections"] if sec.get("pattern") == name]
        msg = f"Eliminare il pattern '{name}'?"
        if used:
            msg += f"\nLe sezioni {', '.join(used)} useranno '{pats[0]['name'] if pats[0]['name'] != name else pats[1]['name']}'."
        if not messagebox.askyesno("Elimina pattern", msg):
            return
        self.ed.push_undo()
        self.ed.project["patterns"] = [b for b in pats if b["name"] != name]
        for sec in self.ed.project["sections"]:
            if sec.get("pattern") == name:
                sec.pop("pattern")
        self.pat_name = None
        self.ed.changed(tiles=True)
        self.sync_patterns()
        self.draw_back()

    def bpaint(self, e, v):
        bw, bh, cols, rows = self.fat()
        x, y = e.x // bw, e.y // bh
        b = self.back()
        if not (0 <= x < cols and 0 <= y < rows) or b["pixels"][y][x] == str(v):
            return
        if not self.stroke:
            self.ed.push_undo()
            self.stroke = True
        rows = list(b["pixels"])
        rows[y] = rows[y][:x] + str(v) + rows[y][x + 1:]
        self.set_back(dict(b, pixels=rows))
        self.ed.changed(tiles=True)
        self.draw_back()

    def sync_stars(self):
        st = ld.stars(self.ed.project)
        self.st_on.set(bool(st["on"]))
        for v, x in zip(self.st_vars, [st["n"]] + list(st["speeds"])):
            if v.get() != str(x):
                v.set(str(x))

    def set_stars(self, e=None):
        st = ld.stars(self.ed.project)
        try:
            vals = [int(v.get()) for v in self.st_vars]
        except ValueError:
            self.bell()
            return self.sync_stars()
        new = {"on": bool(self.st_on.get()), "n": max(1, min(16, vals[0])),
               "speeds": [max(0, min(255, x)) for x in vals[1:]]}
        if new == st:
            return self.sync_stars()
        self.ed.push_undo()
        self.ed.project["stars"] = new
        self.ed.changed(tiles=True)
        self.sync_stars()

    def set_bspeed(self, e=None):
        try:
            v = max(0, min(255, int(self.bspeed.get())))
        except ValueError:
            self.bell()
            v = None
        b = self.back()
        if v is None or v == b["speed"]:
            self.bspeed.set(str(b["speed"]))
            return
        self.ed.push_undo()
        self.set_back(dict(b, speed=v))
        self.ed.changed(tiles=True)
        self.draw_back()

    def draw_back(self):
        b = self.back()
        if self.bspeed.get() != str(b["speed"]):
            self.bspeed.set(str(b["speed"]))
        pal = ld.tile_palette(self.ed.theme.get(), self.tiles()[0]["colour"])
        bw, bh, cols, rows = self.fat()
        self.pat_size.set(8 if rows == ld.BG_H else 16)
        self.bcv.config(width=cols * bw, height=rows * bh)
        self.bcv.delete("all")
        for y, row in enumerate(b["pixels"]):
            for x, v in enumerate(row):
                self.bcv.create_rectangle(x * bw, y * bh, (x + 1) * bw,
                                          (y + 1) * bh, fill=hexrgb(pal[int(v)]),
                                          outline="#303030" if v == "0" else "")
        if rows > ld.BG_H:                              # the characters' edges
            self.bcv.create_line(ld.BG_W * bw, 0, ld.BG_W * bw, rows * bh, fill="#ff8000")
            self.bcv.create_line(0, ld.BG_H * bh, cols * bw, ld.BG_H * bh, fill="#ff8000")
        im = Image.new("RGB", (48, 96 + rows))          # 3 panels wide, 6 tall, one more
        px = im.load()
        for y in range(im.height):
            for x in range(24):
                px[x * 2, y] = px[x * 2 + 1, y] = pal[int(b["pixels"][y % rows][x % cols])]
        self.bsrc = im
        self.brows = rows

    def banimate(self):
        """the backdrop moving at its speed, a map line at 128 (2 frames each tick)"""
        try:
            if not self.winfo_viewable():
                return
            if not hasattr(self, "bsrc"):
                self.draw_back()
            b = self.back()
            rows = getattr(self, "brows", ld.BG_H)
            self.bphase = (self.bphase + 2 * b["speed"] / 256) % rows
            self.mphase = (self.mphase + 1) % 96
            off = int(self.bphase)
            im = self.bsrc.crop((0, rows - off, 48, rows + 96 - off)).resize((96, 192))
            self.bimg = ImageTk.PhotoImage(im)
            self.banim.delete("all")
            self.banim.create_image(0, 0, image=self.bimg, anchor="nw")
            y = int(self.mphase) * 2
            self.banim.create_rectangle(0, y, 96, y + 4, fill="white", outline="")
        finally:
            self.after(40, self.banimate)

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
        self.sync_stars()
        self.sync_patterns()
        self.draw_back()
        self.refresh()

    def on_select(self, e):
        s = self.lb.curselection()
        if s:
            self.sel = s[0]
            self.refresh()

    def refresh(self):
        self.draw_back()
        t = self.tile()
        pal = ld.tile_palette(self.ed.theme.get(), t["colour"])
        self.cv.delete("all")
        on = self.layer.get() == "holes"
        for y, row in enumerate(t["pixels"]):
            for x, v in enumerate(row):
                see = v == "0" and ld.see_through(t, x, y)
                self.cv.create_rectangle(x * self.CW, y * self.CH, (x + 1) * self.CW,
                                         (y + 1) * self.CH,
                                         fill=HOLE if see and (on or self.sel == 0) else
                                         HOLE_DIM if see else hexrgb(pal[int(v)]),
                                         outline="#ffffff" if see and on else
                                         "#303030" if v == "0" else "")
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
        seen = {ld.EMPTY_KEY, ld.HOLE_KEY}
        for x in others:
            seen.update(ld.tile_keys(x))
        mine = set(ld.tile_keys(t)) - {ld.EMPTY_KEY, ld.HOLE_KEY}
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
        t = self.tile()
        t["pixels"] = pixels
        if t.get("holes"):                      # a pixel no longer black: no hole
            h = ["".join("1" if c == "1" and v == "0" else "0" for c, v in zip(hr, pr))
                 for hr, pr in zip(t["holes"], pixels)]
            if any("1" in r for r in h):
                t["holes"] = h
            else:
                t.pop("holes")
        self.ed.changed(tiles=True)
        self.refresh()

    def paint(self, e, v, left=True):
        if self.sel == 0:
            return
        c = self.cell(e)
        if not c:
            return
        if self.layer.get() == "holes":
            return self.paint_holes(c, left)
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

    def paint_holes(self, c, on):
        """the transparency layer: left button on, right off; 'riempi' takes
        the black pixels joined to the one clicked"""
        x, y = c
        t = self.tile()
        px = t["pixels"]
        hl = [list(r) for r in (t.get("holes") or ld.blank_holes())]
        v = "1" if on else "0"
        tool = self.tool.get()
        if tool == "fill":
            if self.stroke or px[y][x] != "0":
                return
            todo, seen = [(x, y)], set()
            while todo:
                a, b = todo.pop()
                if (a, b) in seen or not (0 <= a < ld.TW and 0 <= b < ld.TH) or px[b][a] != "0":
                    continue
                seen.add((a, b))
                hl[b][a] = v
                todo += [(a + 1, b), (a - 1, b), (a, b + 1), (a, b - 1)]
        elif tool == "line_h":
            hl[y] = [v if px[y][a] == "0" else hl[y][a] for a in range(ld.TW)]
        elif tool == "line_v":
            for b, r in enumerate(hl):
                if px[b][x] == "0":
                    r[x] = v
        else:
            if hl[y][x] == v or px[y][x] != "0":    # black only: the others stay
                return
            hl[y][x] = v
        if ["".join(r) for r in hl] == list(t.get("holes") or ld.blank_holes()):
            return
        if not self.stroke:
            self.ed.push_undo()
            self.stroke = True
        self.set_holes(["".join(r) for r in hl])

    def set_holes(self, holes):
        t = self.tile()
        if holes and any("1" in r for r in holes):
            t["holes"] = holes
        else:
            t.pop("holes", None)
        self.ed.changed(tiles=True)
        self.refresh()

    def all_holes(self, on):
        if not self.guard():
            return
        self.ed.push_undo()
        px = self.tile()["pixels"]
        self.set_holes(["".join("1" if on and v == "0" else "0" for v in r) for r in px]
                       if on else None)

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

    def transform(self, f, holes=None):
        """f on the pixels and on the transparency layer (or holes: the layer)"""
        if not self.guard():
            return
        self.ed.push_undo()
        t = self.tile()
        if holes is not None or t.get("holes"):
            h = holes if holes is not None else f(t["holes"])
            if h and any("1" in r for r in h):
                t["holes"] = list(h)
            else:
                t.pop("holes", None)
        self.set_pixels(f(t["pixels"]))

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
        self.transform(lambda p: ld.blank_pixels(), holes=[])

    def copy_from(self):
        names = [t["name"] for t in self.tiles()]
        name = simpledialog.askstring("Copia", "Copia i pixel dal tile:\n" + ", ".join(names),
                                      parent=self)
        if name in names:
            src = self.ed.tile_by_name(name)
            self.transform(lambda p: list(src["pixels"]), holes=list(src.get("holes") or []))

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
            if t.get("holes"):
                self.tiles()[self.sel + 1]["holes"] = list(t["holes"])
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
KIND_LABELS = {"char": "caratteri", "sprite": "sprite", "block": "blocco"}
FIRE_LABELS = {"none": "non spara", "straight": "dritto", "aimed": "mirato",
               "fan3": "ventaglio da 3", "fan5": "ventaglio da 5"}


HOLE = "#ff00c8"                        # the transparency layer: no C64 colour
HOLE_DIM = "#4a0038"                    # (dim while drawing the pixels)


class TurretsTab(ttk.Frame):
    CW, CH = 24, 12                     # a fat pixel

    def __init__(self, master, ed):
        super().__init__(master, padding=6)
        self.ed = ed
        self.sel = 0
        self.pen = tk.IntVar(value=2)
        self.stroke = False

        left = ttk.Frame(self)
        left.pack(side="left", fill="y")
        ttk.Label(left, text="Tipi di torretta").pack(anchor="w")
        self.lb = tk.Listbox(left, width=24, height=16, exportselection=False)
        self.lb.pack(fill="y", expand=True)
        self.lb.bind("<<ListboxSelect>>", self.on_select)
        for txt, cmd in (("Nuova a caratteri", lambda: self.new("char")),
                         ("Nuova sprite", lambda: self.new("sprite")),
                         ("Nuovo blocco distruttibile", lambda: self.new("block")),
                         ("Duplica", self.dup), ("Rinomina", self.rename),
                         ("Elimina", self.delete)):
            ttk.Button(left, text=txt, command=cmd).pack(fill="x")

        mid = ttk.Frame(self, padding=(10, 0))
        mid.pack(side="left", fill="y")
        self.draw_frame = ttk.Frame(mid)
        self.draw_frame.pack(anchor="w")
        self.cvs = {}
        for i, (key, txt) in enumerate((("intact", "Intatta"), ("wreck", "Distrutta"))):
            f = ttk.Frame(self.draw_frame, padding=(0, 0, 12, 0))
            f.grid(row=0, column=i)
            ttk.Label(f, text=txt).pack(anchor="w")
            cv = tk.Canvas(f, width=8 * self.CW, height=16 * self.CH, highlightthickness=0,
                           cursor="pencil")
            cv.pack()
            for b in ("<Button-1>", "<B1-Motion>"):
                cv.bind(b, lambda e, k=key: self.paint(e, k, self.pen.get()))
            for b in ("<Button-3>", "<B3-Motion>"):
                cv.bind(b, lambda e, k=key: self.paint(e, k, 0))
            cv.bind("<ButtonRelease-1>", self.end_stroke)
            cv.bind("<ButtonRelease-3>", self.end_stroke)
            self.cvs[key] = cv
        pf = ttk.Frame(self.draw_frame)
        pf.grid(row=1, column=0, columnspan=2, sticky="w", pady=6)
        self.pen_sw = []
        for v, txt in enumerate(("0 sfondo", "1 blu", "2 azzurro", "3 colore")):
            sw = tk.Label(pf, width=2, relief="ridge")
            sw.grid(row=v // 2, column=(v % 2) * 2)
            ttk.Radiobutton(pf, text=txt, variable=self.pen, value=v).grid(
                row=v // 2, column=(v % 2) * 2 + 1, sticky="w")
            self.pen_sw.append(sw)
        ttk.Button(self.draw_frame, text="Copia intatta → distrutta",
                   command=self.copy_wreck).grid(row=2, column=0, sticky="w")
        ttk.Label(self.draw_frame, foreground="#555", wraplength=380, justify="left", text=(
            "2 × 2 caratteri, stampati sulla mappa. L'accento (3) prende il colore del "
            "tile sotto la torretta. Quando è distrutta i suoi caratteri diventano quelli "
            "della seconda immagine.")).grid(row=3, column=0, columnspan=2, sticky="w", pady=6)
        self.sprite_frame = ttk.Frame(mid)
        self.sprite_cv = tk.Canvas(self.sprite_frame, width=200, height=110,
                                   highlightthickness=0, bg="#1c1c28")
        self.sprite_cv.pack(anchor="w")
        ttk.Label(self.sprite_frame, foreground="#555", wraplength=380, justify="left", text=(
            "Uno sprite che segue la mappa (3 × 3 caratteri). Il colore è quello della "
            "polarità scelta quando la metti nella sezione. I disegni sono quelli degli "
            "sprite del gioco: TURRET o CORE.")).pack(anchor="w", pady=6)

        self.form = ttk.LabelFrame(self, text="Proprietà", padding=8)
        self.form.pack(side="left", fill="y")
        self.reload()

    def types(self):
        return self.ed.project.get("turrets", [])

    def tt(self):
        return self.types()[self.sel] if self.types() else None

    def reload(self):
        self.sel = max(0, min(self.sel, len(self.types()) - 1))
        self.lb.delete(0, "end")
        for t in self.types():
            self.lb.insert("end", f"{t['name']}   ({KIND_LABELS[t['kind']]})")
        if self.types():
            self.lb.selection_set(self.sel)
        self.refresh()

    def on_select(self, e):
        s = self.lb.curselection()
        if s:
            self.sel = s[0]
            self.refresh()

    def refresh(self):
        t = self.tt()
        self.draw_frame.pack_forget()
        self.sprite_frame.pack_forget()
        self.build_form()
        if not t:
            return
        if t["kind"] in ld.CHAR_KINDS:
            self.draw_frame.pack(anchor="w")
            pal = ld.tile_palette(self.ed.theme.get(), 1)
            for key, cv in self.cvs.items():
                cv.delete("all")
                for y, row in enumerate(t[key]):
                    for x, v in enumerate(row):
                        cv.create_rectangle(x * self.CW, y * self.CH, (x + 1) * self.CW,
                                            (y + 1) * self.CH, fill=hexrgb(pal[int(v)]),
                                            outline="#303030" if v == "0" else "")
                cv.create_line(4 * self.CW, 0, 4 * self.CW, 16 * self.CH, fill="#ff8000")
                cv.create_line(0, 8 * self.CH, 8 * self.CW, 8 * self.CH, fill="#ff8000")
            for v, sw in enumerate(self.pen_sw):
                sw.config(bg=hexrgb(pal[v]))
        else:
            self.sprite_frame.pack(anchor="w")
            self.sprite_cv.delete("all")
            self.sprite_imgs = []
            for pol in (0, 1):
                img = ImageTk.PhotoImage(sprite_image(ld.TURRET_SPRITES[t["sprite"]], pol,
                                                      self.ed.theme.get(), 4))
                self.sprite_imgs.append(img)
                self.sprite_cv.create_image(4 + pol * 100, 4, image=img, anchor="nw")

    def build_form(self):
        for w in self.form.winfo_children():
            w.destroy()
        t = self.tt()
        if not t:
            ttk.Label(self.form, text="Nessuna torretta: creane una.").grid(row=0, column=0)
            return
        rows = [("tipo", "kind", list(KIND_LABELS)), ("vita (colpi)", "hp", None)]
        if t["kind"] != "block":
            rows += [("sparo", "fire", list(FIRE_LABELS)), ("ogni (frame)", "rate", None)]
        rows.append(("punti", "points", None))
        if t["kind"] == "sprite":
            rows.append(("disegno", "sprite", list(ld.TURRET_SPRITES)))
        for r, (label, key, choices) in enumerate(rows):
            ttk.Label(self.form, text=label).grid(row=r, column=0, sticky="w", pady=1)
            if choices:
                lab = KIND_LABELS if key == "kind" else FIRE_LABELS
                cb = ttk.Combobox(self.form, state="readonly", width=16,
                                  values=[lab.get(c, c) for c in choices])
                cb.set(lab.get(t[key], t[key]))
                cb.bind("<<ComboboxSelected>>",
                        lambda e, k=key, cb=cb, ch=choices: self.set(k, ch[cb.current()]))
                cb.grid(row=r, column=1, sticky="we")
            else:
                var = tk.StringVar(value=str(t[key]))
                sp = ttk.Spinbox(self.form, from_=1, to=255 if key != "points" else 99,
                                 textvariable=var, width=16,
                                 command=lambda k=key, v=var: self.set_num(k, v))
                sp.bind("<Return>", lambda e, k=key, v=var: self.set_num(k, v))
                sp.bind("<FocusOut>", lambda e, k=key, v=var: self.set_num(k, v))
                sp.grid(row=r, column=1, sticky="we")
        used = [s["name"] for s in self.ed.project["sections"]
                if any(tu["type"] == t["name"] for tu in s.get("turrets", []))]
        note = ("Un pezzo di mappa che si rompe: non spara, non ha colore. "
                "Se ne possono mettere quanti vuoi; i suoi 4 caratteri sono solo suoi.\n"
                if t["kind"] == "block" else "Il colore opposto al tuo raddoppia il danno.\n")
        ttk.Label(self.form, foreground="#555", wraplength=240, justify="left",
                  text=note +
                       f"Usata in: {', '.join(used) or 'nessuna sezione'}").grid(
            row=len(rows), column=0, columnspan=2, sticky="w", pady=8)

    def set(self, key, v):
        t = self.tt()
        if t[key] == v:
            return
        self.ed.push_undo()
        t[key] = v
        self.ed.changed(tiles=True)
        self.reload()

    def set_num(self, key, var):
        try:
            v = int(var.get())
        except ValueError:
            self.bell()
            self.build_form()
            return
        v = max(1 if key != "points" else 0, min(255 if key != "points" else 99, v))
        self.set(key, v)

    def paint(self, e, key, v):
        t = self.tt()
        if not t or t["kind"] not in ld.CHAR_KINDS:
            return
        x, y = e.x // self.CW, e.y // self.CH
        if not (0 <= x < 8 and 0 <= y < 16) or t[key][y][x] == str(v):
            return
        if not self.stroke:
            self.ed.push_undo()
            self.stroke = True
        row = list(t[key][y])
        row[x] = str(v)
        t[key][y] = "".join(row)
        self.ed.changed(tiles=True)
        self.refresh()

    def end_stroke(self, e):
        self.stroke = False

    def copy_wreck(self):
        t = self.tt()
        if t:
            self.ed.push_undo()
            t["wreck"] = list(t["intact"])
            self.ed.changed(tiles=True)
            self.refresh()

    def names(self):
        return {t["name"] for t in self.types()}

    def new(self, kind):
        name = ask_name(self, "Nuova torretta", unique("turret", self.names()), self.names())
        if name:
            self.ed.push_undo()
            self.ed.project.setdefault("turrets", []).append(ld.new_turret(name, kind))
            self.sel = len(self.types()) - 1
            self.ed.changed(tiles=True)
            self.reload()

    def dup(self):
        t = self.tt()
        if not t:
            return
        name = ask_name(self, "Duplica torretta", unique(t["name"], self.names()), self.names())
        if name:
            self.ed.push_undo()
            self.types().insert(self.sel + 1, dict(json.loads(json.dumps(t)), name=name))
            self.sel += 1
            self.ed.changed(tiles=True)
            self.reload()

    def rename(self):
        t = self.tt()
        if not t:
            return
        old = t["name"]
        name = ask_name(self, "Rinomina torretta", old, self.names() - {old})
        if name and name != old:
            self.ed.push_undo()
            t["name"] = name
            for s in self.ed.project["sections"]:
                for tu in s.get("turrets", []):
                    if tu["type"] == old:
                        tu["type"] = name
            self.ed.changed(tiles=True)
            self.reload()

    def delete(self):
        t = self.tt()
        if not t:
            return
        n = sum(1 for s in self.ed.project["sections"] for tu in s.get("turrets", [])
                if tu["type"] == t["name"])
        msg = f"Eliminare la torretta '{t['name']}'?"
        if n:
            msg += f"\nVengono tolte anche le {n} messe nelle sezioni."
        if not messagebox.askyesno("Elimina torretta", msg):
            return
        self.ed.push_undo()
        for s in self.ed.project["sections"]:
            s["turrets"] = [tu for tu in s.get("turrets", []) if tu["type"] != t["name"]]
        del self.types()[self.sel]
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
        self.tur_brush = None
        self.mode = tk.StringVar(value="tile")
        self.pol = tk.StringVar(value="LIGHT")
        self.stroke = False
        self.imgs = {}

        left = ttk.Frame(self)
        left.pack(side="left", fill="y")
        ttk.Label(left, text="Sezioni di mappa").pack(anchor="w")
        self.lb = tk.Listbox(left, width=22, height=6, exportselection=False)
        self.lb.pack(fill="x")
        self.lb.bind("<<ListboxSelect>>", self.on_select)
        for txt, cmd in (("Nuova", self.new), ("Duplica", self.dup), ("Rinomina", self.rename),
                         ("Elimina", self.delete)):
            ttk.Button(left, text=txt, command=cmd).pack(fill="x")
        mf = ttk.Frame(left)
        mf.pack(fill="x", pady=(8, 0))
        ttk.Label(mf, text="Metti:").pack(side="left")
        ttk.Radiobutton(mf, text="tile", variable=self.mode, value="tile",
                        command=self.refresh).pack(side="left")
        ttk.Radiobutton(mf, text="torrette", variable=self.mode, value="turret",
                        command=self.refresh).pack(side="left")
        pf = ttk.Frame(left)
        pf.pack(fill="x")
        ttk.Label(pf, text="colore:").pack(side="left")
        ttk.Radiobutton(pf, text="chiaro", variable=self.pol, value="LIGHT").pack(side="left")
        ttk.Radiobutton(pf, text="scuro", variable=self.pol, value="DARK").pack(side="left")
        bf = ttk.Frame(left)
        bf.pack(fill="x", pady=(4, 0))
        ttk.Label(bf, text="sfondo:").pack(side="left")
        self.pat_cb = ttk.Combobox(bf, state="readonly", width=14)
        self.pat_cb.pack(side="left", padx=4)
        self.pat_cb.bind("<<ComboboxSelected>>", self.set_pattern)
        ttk.Label(left, text="Riga selezionata").pack(anchor="w", pady=(8, 0))
        for txt, cmd in (("Inserisci sopra", lambda: self.insert(0)),
                         ("Inserisci sotto", lambda: self.insert(1)),
                         ("Duplica riga", self.dup_row), ("Elimina riga", self.del_row),
                         ("Sposta su", lambda: self.move_row(-1)),
                         ("Sposta giù", lambda: self.move_row(1)),
                         ("Specchia riga ↔", self.mirror_row)):
            ttk.Button(left, text=txt, command=cmd).pack(fill="x")
        self.info = ttk.Label(left, text="", wraplength=170)
        self.info.pack(anchor="w", pady=6)
        ttk.Label(left, text="Sinistro: metti (tile o torretta)\nDestro: prendi il tile /\n"
                             "togli la torretta\nLa riga in basso arriva per prima.",
                  foreground="#555").pack(anchor="w")

        mid = ttk.Frame(self, padding=(10, 0))
        mid.pack(side="left", fill="y")
        self.cv = tk.Canvas(mid, width=24 + ld.SEC_W * 32 * self.SC, height=700, bg="#202020",
                            highlightthickness=0)
        sb = ttk.Scrollbar(mid, orient="vertical", command=self.cv.yview)
        self.cv.configure(yscrollcommand=sb.set)
        self.cv.pack(side="left", fill="y")
        sb.pack(side="left", fill="y")
        self.cv.bind("<Button-1>", self.click)
        self.cv.bind("<B1-Motion>", lambda e: self.mode.get() == "tile" and self.click(e))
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
        s = self.section()
        self.pat_cb.config(values=[b["name"] for b in ld.patterns(self.ed.project)])
        self.pat_cb.set(ld.section_pattern(self.ed.project, s)["name"] if s else "")

    def set_pattern(self, e=None):
        s = self.section()
        name = self.pat_cb.get()
        if not s or ld.section_pattern(self.ed.project, s)["name"] == name:
            return
        self.ed.push_undo()
        s["pattern"] = name
        self.ed.changed(tiles=True)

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
        self.cv.create_rectangle(23, self.row * size, 24 + ld.SEC_W * size, (self.row + 1) * size,
                                 outline="#ff8000")
        self.draw_turrets(s)
        self.cv.configure(scrollregion=(0, 0, 24 + ld.SEC_W * size, len(s["rows"]) * size))
        fr = ld.section_frames(len(s["rows"]))
        self.info.config(text=f"{len(s['rows'])} righe di tile = {len(s['rows']) * 4} di "
                              f"caratteri.\nScorre per {fr} frame ({fr / 50:.1f} s), "
                              f"uscita compresa.")

    def turret_img(self, tt, pol, colour):
        key = (tt["name"], pol, colour, self.ed.theme.get(), json.dumps(tt))
        if key not in self.imgs:
            if tt["kind"] in ld.CHAR_KINDS:
                im = ld.render_turret(tt["intact"], self.ed.theme.get(), colour, self.SC)
            else:
                im = sprite_image(ld.TURRET_SPRITES[tt["sprite"]], pol, self.ed.theme.get(),
                                  self.SC)
            self.imgs[key] = ImageTk.PhotoImage(im)
        return self.imgs[key]

    def draw_turrets(self, s):
        types = {t["name"]: t for t in self.ed.project.get("turrets", [])}
        c = 8 * self.SC                                 # a character
        for tu in s.get("turrets", []):
            tt = types.get(tu["type"])
            if not tt:
                continue
            x, y = 24 + tu["col"] * c, tu["row"] * c
            pol = 1 if tu.get("pol") == "DARK" else 0
            base = self.ed.tile_by_name(s["rows"][min(len(s["rows"]) - 1, tu["row"] // 4)]
                                        [min(ld.SEC_W - 1, tu["col"] // 4)])
            self.cv.create_image(x, y, image=self.turret_img(tt, pol, base["colour"]),
                                 anchor="nw")
            w, h = ld.turret_size(tt["kind"])
            if self.mode.get() == "turret":
                self.cv.create_rectangle(x, y, x + w * c, y + h * c,
                                         outline="#e04040" if pol else "#ffffff", dash=(3, 2))

    def draw_palette(self):
        self.pal.delete("all")
        if self.mode.get() == "turret":
            return self.draw_tur_palette()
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

    def draw_tur_palette(self):
        self.pal_tur = []
        types = self.ed.project.get("turrets", [])
        if not types:
            self.pal.create_text(8, 8, anchor="nw", fill="white",
                                 text="Nessuna torretta: creale nella scheda Torrette.")
            return
        if self.tur_brush not in {t["name"] for t in types}:
            self.tur_brush = types[0]["name"]
        x = y = 6
        for t in types:
            img = self.turret_img(t, 0, 1)
            self.pal.create_image(x, y, image=img, anchor="nw")
            fire = FIRE_LABELS[t["fire"]]
            self.pal.create_text(x + 60, y + 4, anchor="nw", fill="white",
                                 text=f"{t['name']}  ({KIND_LABELS[t['kind']]})\n"
                                      f"vita {t['hp']}, "
                                      + (f"{fire}, " if t["kind"] != "block" else "")
                                      + f"{t['points']} punti")
            if t["name"] == self.tur_brush:
                self.pal.create_rectangle(x - 3, y - 3, x + 260, y + 50, outline="#ff8000",
                                          width=2)
            self.pal_tur.append((y, y + 50, t["name"]))
            y += 60

    def pal_click(self, e):
        if self.mode.get() == "turret":
            for y1, y2, name in getattr(self, "pal_tur", []):
                if y1 <= e.y <= y2:
                    self.tur_brush = name
                    self.draw_palette()
            return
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

    def cell_at(self, e):
        c = 8 * self.SC
        s = self.section()
        if not s or e.x < 24:
            return None
        col, row = (e.x - 24) // c, int(self.cv.canvasy(e.y)) // c
        if 0 <= col < ld.PF_COLS and 0 <= row < len(s["rows"]) * 4:
            return col, row
        return None

    def turret_under(self, col, row):
        types = {t["name"]: t for t in self.ed.project.get("turrets", [])}
        for tu in self.section().get("turrets", []):
            tt = types.get(tu["type"])
            w, h = ld.turret_size(tt["kind"]) if tt else (1, 1)
            if tu["col"] <= col < tu["col"] + w and tu["row"] <= row < tu["row"] + h:
                return tu
        return None

    def place_turret(self, e):
        p = self.cell_at(e)
        types = {t["name"]: t for t in self.ed.project.get("turrets", [])}
        tt = types.get(self.tur_brush)
        if not p or not tt:
            return
        s = self.section()
        w, h = ld.turret_size(tt["kind"])
        col = min(p[0], ld.PF_COLS - w)
        row = min(p[1], len(s["rows"]) * 4 - h)
        if row < 0:
            return
        self.ed.push_undo()
        turrets = s.setdefault("turrets", [])
        for tu in list(turrets):                        # what it covers goes
            tw, th = ld.turret_size(types[tu["type"]]["kind"]) if tu["type"] in types else (1, 1)
            if tu["col"] < col + w and col < tu["col"] + tw and tu["row"] < row + h \
                    and row < tu["row"] + th:
                turrets.remove(tu)
        turrets.append({"type": tt["name"], "col": col, "row": row, "pol": self.pol.get()})
        self.ed.changed(tiles=True)
        self.draw_map()

    def click(self, e):
        if self.mode.get() == "turret":
            return self.place_turret(e)
        p = self.at(e)
        if not p:
            return
        x, y = p
        self.row = y
        s = self.section()
        if 0 <= x < ld.SEC_W and s["rows"][y][x] != self.brush:
            if not self.stroke:
                self.ed.push_undo()
                self.stroke = True
            s["rows"][y][x] = self.brush
            self.ed.changed()
        self.draw_map()

    def pick(self, e):
        if self.mode.get() == "turret":
            c = self.cell_at(e)
            tu = c and self.turret_under(*c)
            if tu:
                self.ed.push_undo()
                self.section()["turrets"].remove(tu)
                self.ed.changed(tiles=True)
                self.draw_map()
            return
        p = self.at(e)
        if p and 0 <= p[0] < ld.SEC_W:
            self.brush = self.section()["rows"][p[1]][p[0]]
            self.draw_palette()

    def edit_rows(self, f):
        """f works on [tiles, turrets of the row (row relative to it)] items,
        so that the turrets go with their row"""
        s = self.section()
        if not s:
            return
        self.ed.push_undo()
        tur = s.get("turrets", [])
        packed = [[list(r), [dict(t, row=t["row"] - 4 * i) for t in tur if t["row"] // 4 == i]]
                  for i, r in enumerate(s["rows"])]
        f(packed)
        if not packed:
            packed.append([["empty"] * ld.SEC_W, []])
        s["rows"] = [p[0] for p in packed]
        s["turrets"] = [dict(t, row=t["row"] + 4 * i) for i, p in enumerate(packed) for t in p[1]]
        self.ed.changed(tiles=True)
        self.reload()

    def insert(self, below):
        def f(rows):
            rows.insert(self.row + below, [["empty"] * ld.SEC_W, []])
            self.row += below
        self.edit_rows(f)

    def dup_row(self):
        def f(rows):
            rows.insert(self.row + 1, json.loads(json.dumps(rows[self.row])))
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
        types = {t["name"]: t for t in self.ed.project.get("turrets", [])}

        def twin(n):
            for a, b in (("_l", "_r"), ("_r", "_l")):
                if n.endswith(a) and n[:-2] + b in names:
                    return n[:-2] + b
            return n

        def f(rows):
            tiles, tur = rows[self.row]
            for t in tur:
                w = ld.turret_size(types[t["type"]]["kind"])[0] if t["type"] in types else 1
                t["col"] = ld.PF_COLS - w - t["col"]
            rows[self.row] = [[twin(n) for n in tiles[::-1]], tur]
        self.edit_rows(f)

    def names(self):
        return {s["name"] for s in self.sections()}

    def new(self):
        name = ask_name(self, "Nuova sezione", unique("section", self.names()), self.names())
        if name:
            self.ed.push_undo()
            self.sections().append({"name": name, "rows": [["empty"] * ld.SEC_W for _ in range(4)]})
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
            self.sections().insert(self.sel + 1, json.loads(json.dumps(dict(s, name=name))))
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
# THE SCORE: an endless playfield, y = time (up: later), x = the playfield.
# A frame is ZOOM pixels high; a C64 pixel 2 * ZOOM wide, so that a map
# section, which scrolls half a pixel a frame, shows at its true shape.

SPRITES = os.path.join(ld.ROOT, "sprites_hires.bin")
MODEL_FRAME = {1: 7, 4: 9, 5: 11, 6: 13, 7: 7, 8: 9, 9: 9, 10: 23, 15: 25}  # F_* - SPR_BASE
POL_TM = (1, 2)                         # pol_cols: light white, dark red
X0 = 64                                 # the playfield's left edge on the canvas
TOP = 30
HEADROOM = 50 * 20                      # endless: 20 seconds more above the last thing
PALETTE = [
    ("Nemici", [("SKULL", "p_line", {"model": "SKULL", "n": 1}),
                ("BAT", "p_line", {"model": "BAT", "n": 1}),
                ("BEETLE", "p_line", {"model": "BEETLE", "n": 1}),
                ("EYE", "p_line", {"model": "EYE", "n": 1})]),
    ("Formazioni", [("∿ snake", "h_snake", {}),
                    ("∿ wide", "h_snake", {"pat": "WIDE", "n": 8, "dt": 12}),
                    ("∿ loop", "h_snake", {"pat": "LOOP", "n": 5, "dt": 20}),
                    ("∿ dive", "h_snake", {"pat": "DIVE", "model": "SKULL", "dt": 10}),
                    ("≈ row", "h_row", {"pat": "RIPPLE", "model": "SKULL"}),
                    ("│ line", "p_line", {"n": 4, "dt": 30}),
                    ("╲ sweep", "p_sweep", {"model": "SKULL", "n": 6, "dt": 12}),
                    ("∴ rain", "p_rain2", {"model": "SKULL", "n": 10, "dt": 30}),
                    ("═ row", "p_row", {"model": "EYE", "lanes": [6, 14]}),
                    ("↘ swoop", "p_swoop", {"n": 6, "dt": 16}),
                    ("☠ boss", "boss", {})]),
]
LABELS = {"t": "tempo (tick)", "model": "nemico", "pat": "traiettoria", "n": "quanti",
          "dt": "intervallo (tick)", "k": f"corsia (0-{ld.LANE_MAX})", "lanes": "corsie",
          "dph": "sfasamento", "pol": "colore", "k0": "prima corsia",
          "dk": "passo corsie", "side": "lato", "section": "sezione"}


def sprite_image(model, pol, theme, scale):
    data = open(SPRITES, "rb").read()
    f = MODEL_FRAME.get(model, 7)
    col = ld.C64[ld.THEMES[theme][1][POL_TM[pol]]]
    im = Image.new("RGBA", (24, 21), (0, 0, 0, 0))
    px = im.load()
    for y in range(21):
        for b in range(3):
            v = data[f * 64 + y * 3 + b]
            for i in range(8):
                if v & (0x80 >> i):
                    px[b * 8 + i, y] = col + (255,)
    return im.resize((max(1, round(24 * scale)), max(1, round(21 * scale))), Image.NEAREST)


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
        self.zoom = tk.DoubleVar(value=1.0)
        self.trails = tk.BooleanVar(value=True)
        self.selected = []              # selected events (the dicts themselves)
        self.clip = []
        self.drag = None
        self.pal_drag = None
        self.menu_f = 0
        self.imgs = {}

        # --- left: levels and the palette -------------------------------
        left = ttk.Frame(self)
        left.pack(side="left", fill="y")
        ttk.Label(left, text="Livelli").pack(anchor="w")
        self.lb = tk.Listbox(left, width=24, height=6, exportselection=False)
        self.lb.pack(fill="x")
        self.lb.bind("<<ListboxSelect>>", self.on_level)
        bf = ttk.Frame(left)
        bf.pack(fill="x")
        for i, (txt, cmd) in enumerate((("Nuovo", self.new), ("Duplica", self.dup),
                                        ("Elimina", self.delete), ("Su", lambda: self.move(-1)),
                                        ("Giù", lambda: self.move(1)))):
            ttk.Button(bf, text=txt, width=7, command=cmd).grid(row=i // 3, column=i % 3)
        self.name = tk.Text(left, width=24, height=3, wrap="word")
        self.name.pack(fill="x", pady=4)
        self.name.bind("<FocusOut>", self.set_name)
        rf = ttk.Frame(left)
        rf.pack(fill="x")
        ttk.Radiobutton(rf, text="eventi", variable=self.which, value="events",
                        command=self.switch_list).pack(side="left")
        ttk.Radiobutton(rf, text="breve (:shortlevel)", variable=self.which, value="short",
                        command=self.switch_list).pack(side="left")
        ttk.Label(left, text="Tavolozza: trascina sulla partitura").pack(anchor="w", pady=(8, 0))
        self.pal = tk.Canvas(left, width=190, bg="#1c1c28", highlightthickness=0)
        self.pal.pack(fill="both", expand=True)
        self.pal.bind("<Button-1>", self.pal_press)
        self.pal.bind("<B1-Motion>", self.pal_motion)
        self.pal.bind("<ButtonRelease-1>", self.pal_release)

        # --- centre: the score ------------------------------------------
        mid = ttk.Frame(self, padding=(8, 0))
        mid.pack(side="left", fill="y")
        hdr = ttk.Frame(mid)
        hdr.pack(fill="x")
        ttk.Label(hdr, text="zoom").pack(side="left")
        zc = ttk.Combobox(hdr, state="readonly", width=5, values=["0.5", "0.75", "1", "1.5", "2"])
        zc.set("1")
        zc.pack(side="left")
        zc.bind("<<ComboboxSelected>>", lambda e: (self.zoom.set(float(zc.get())),
                                                   self.redraw()))
        ttk.Checkbutton(hdr, text="scie", variable=self.trails,
                        command=self.redraw).pack(side="left", padx=6)
        self.speed_lbl = ttk.Label(hdr, text="")
        self.speed_lbl.pack(side="left")
        body = ttk.Frame(mid)
        body.pack(fill="y", expand=True)
        self.cv = tk.Canvas(body, width=X0 + ld.PF_COLS * 16 + 80, bg="#14141e", highlightthickness=0)
        sb = ttk.Scrollbar(body, orient="vertical", command=self.cv.yview)
        self.cv.configure(yscrollcommand=sb.set)
        self.cv.pack(side="left", fill="y", expand=True)
        sb.pack(side="left", fill="y")
        self.cv.bind("<Button-1>", self.press)
        self.cv.bind("<Shift-Button-1>", lambda e: self.press(e, add=True))
        self.cv.bind("<Control-Button-1>", self.toggle_lane)
        self.cv.bind("<B1-Motion>", self.motion)
        self.cv.bind("<ButtonRelease-1>", self.release)
        self.cv.bind("<Button-3>", self.context)
        self.cv.bind("<Motion>", self.hover)
        self.cv.bind("<Button-4>", lambda e: self.cv.yview_scroll(-3, "units"))
        self.cv.bind("<Button-5>", lambda e: self.cv.yview_scroll(3, "units"))
        self.cv.bind("<MouseWheel>", lambda e: self.cv.yview_scroll(-e.delta // 40, "units"))
        self.pos = ttk.Label(mid, text="")
        self.pos.pack(anchor="w")
        self.menu = tk.Menu(self, tearoff=0)
        self.menu.add_command(label="▶ Prova da qui (F6)", command=self.try_here)
        self.menu.add_command(label="Incolla qui (Ctrl+V)", command=self.paste)
        self.menu.add_command(label="Duplica selezione (Ctrl+D)", command=self.dup_events)
        self.menu.add_command(label="Elimina selezione (Canc)", command=self.del_events)
        self.menu.add_separator()
        self.menu.add_command(label="Inserisci 5 secondi qui", command=lambda: self.insert_time(1))
        self.menu.add_command(label="Togli 5 secondi qui", command=lambda: self.insert_time(-1))

        # --- right: the event and the list -------------------------------
        right = ttk.Frame(self)
        right.pack(side="left", fill="both", expand=True)
        self.form = ttk.LabelFrame(right, text="Evento", padding=8)
        self.form.pack(fill="x")
        ttk.Label(right, text="Tutti gli eventi").pack(anchor="w", pady=(8, 0))
        cols = ("t", "s", "type", "params")
        self.tv = ttk.Treeview(right, columns=cols, show="headings", selectmode="extended")
        for c, txt, w in (("t", "tick", 50), ("s", "sec", 45), ("type", "tipo", 70),
                          ("params", "parametri", 300)):
            self.tv.heading(c, text=txt)
            self.tv.column(c, width=w, anchor="w", stretch=(c == "params"))
        self.tv.pack(fill="both", expand=True)
        self.tv.bind("<<TreeviewSelect>>", self.on_list)
        ttk.Label(right, foreground="#555", justify="left", text=(
            "Partitura: clic seleziona, Maiusc+clic aggiunge, trascinare sposta "
            "(su/giù il tempo, destra/sinistra la corsia). Il rombo in cima a una fila "
            "cambia quanti nemici. Ctrl+clic su una fila (row) aggiunge o toglie una corsia. "
            "Clic destro: prova da qui, incolla, tempo in più o in meno.")).pack(fill="x")
        for seq, f in (("<Delete>", self.del_events), ("<Control-c>", self.copy),
                       ("<Control-v>", self.paste), ("<Control-d>", self.dup_events),
                       ("<F6>", self.try_here_mouse)):
            self.ed.bind(seq, lambda e, f=f: self.key(e, f), add="+")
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

    def tpf(self):
        """timeline ticks a frame, first time through this level"""
        return ld.ticks_per_frame(self.sel)

    def t2f(self, t):
        return t / self.tpf()

    def f2t(self, f):
        return f * self.tpf()

    def key(self, e, f):
        if self.ed.current_tab() is self and not isinstance(e.widget, (tk.Entry, ttk.Entry,
                                                                        tk.Text)):
            f()

    def sort(self):
        self.events().sort(key=lambda e: e["t"])

    def commit(self):
        """after a change of the events"""
        self.sort()
        self.ed.changed()
        self.refresh()

    # --- levels ---------------------------------------------------------
    def reload(self):
        self.sel = max(0, min(self.sel, len(self.levels()) - 1))
        self.lb.delete(0, "end")
        for i, lv in enumerate(self.levels()):
            self.lb.insert("end", f"{i + 1}  {lv.get('name', '')}")
        self.lb.selection_set(self.sel)
        self.selected = []
        self.refresh()
        self.after_idle(self.scroll_bottom)

    def scroll_bottom(self):
        self.cv.yview_moveto(1.0)

    def on_level(self, e):
        s = self.lb.curselection()
        if s and s[0] != self.sel:
            self.set_name()
            self.sel = s[0]
            self.selected = []
            self.refresh()
            self.scroll_bottom()

    def switch_list(self):
        self.selected = []
        self.refresh()
        self.scroll_bottom()

    def set_name(self, e=None):
        txt = " ".join(self.name.get("1.0", "end").split())
        if self.levels() and txt != self.level().get("name", ""):
            self.ed.push_undo()
            self.level()["name"] = txt
            self.ed.changed()
            self.lb.delete(self.sel)
            self.lb.insert(self.sel, f"{self.sel + 1}  {txt}")
            self.lb.selection_set(self.sel)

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

    # --- views ----------------------------------------------------------
    def refresh(self):
        self.selected = [e for e in self.selected if any(e is x for x in self.events())]
        self.name.delete("1.0", "end")
        self.name.insert("1.0", self.level().get("name", ""))
        self.speed_lbl.config(text=f"livello {self.sel + 1}: {self.tpf():.2f} tick/frame "
                                   "(la prima volta)")
        self.fill_list()
        self.build_form()
        self.draw_palette()
        self.redraw()

    def fill_list(self):
        self.tv.delete(*self.tv.get_children())
        for i, ev in enumerate(self.events()):
            self.tv.insert("", "end", iid=str(i), values=(
                ev["t"], f"{self.t2f(ev['t']) / 50:.1f}", ev["type"], describe(ev)))
        ids = [str(i) for i, e in enumerate(self.events()) if any(e is s for s in self.selected)]
        self.listing = True
        self.tv.selection_set(ids)
        if ids:
            self.tv.see(ids[0])
        self.listing = False

    def on_list(self, e):
        if getattr(self, "listing", False):
            return
        sel = [self.events()[int(i)] for i in self.tv.selection()]
        if [id(x) for x in sel] != [id(x) for x in self.selected]:
            self.selected = sel
            self.build_form()
            self.redraw()
            if sel:
                self.show_frame(self.t2f(sel[0]["t"]))

    def show_frame(self, f):
        top, bottom = self.cv.yview()
        y = self.Y(f)
        h = self.total_h
        if not top * h + 40 < y < bottom * h - 40:
            self.cv.yview_moveto(max(0, (y - (bottom - top) * h / 2) / h))

    # --- the palette ----------------------------------------------------
    def draw_palette(self):
        c = self.pal
        c.delete("all")
        self.pal_items = []
        y = 6
        groups = [("Navi (sezioni)", [(s["name"], "section", {"section": s["name"]})
                                      for s in self.ed.project["sections"]])] + PALETTE
        for title, items in groups:
            c.create_text(6, y, text=title, anchor="nw", fill="#9090b0",
                          font=("TkDefaultFont", 9, "bold"))
            y += 18
            for i, (label, kind, params) in enumerate(items):
                x = 6 + (i % 2) * 92
                if i % 2 == 0 and i:
                    y += 26
                c.create_rectangle(x, y, x + 86, y + 22, fill="#2a2a3c", outline="#44445c")
                c.create_text(x + 6, y + 11, text=label, anchor="w", fill="white",
                              font=("TkDefaultFont", 9))
                self.pal_items.append(((x, y, x + 86, y + 22), kind, params))
            y += 34

    def pal_hit(self, e):
        for (x1, y1, x2, y2), kind, params in self.pal_items:
            if x1 <= e.x <= x2 and y1 <= e.y <= y2:
                return kind, params
        return None

    def pal_press(self, e):
        self.pal_drag = self.pal_hit(e)

    def score_pos(self, e):
        """pointer over the score: (canvas x, canvas y) or None"""
        px, py = e.x_root - self.cv.winfo_rootx(), e.y_root - self.cv.winfo_rooty()
        if 0 <= px < self.cv.winfo_width() and 0 <= py < self.cv.winfo_height():
            return self.cv.canvasx(px), self.cv.canvasy(py)
        return None

    def pal_motion(self, e):
        self.cv.delete("ghost")
        if not self.pal_drag:
            return
        p = self.score_pos(e)
        if p:
            x, y = p
            z = self.zoom.get()
            self.cv.create_rectangle(x - 24 * z, y - 21 * z, x + 24 * z, y + 21 * z,
                                     outline="#ffcc00", dash=(3, 2), tags="ghost")
            self.cv.create_text(x + 28 * z, y, text=self.pal_drag[0], fill="#ffcc00",
                                anchor="w", tags="ghost")

    def pal_release(self, e):
        self.cv.delete("ghost")
        drag, self.pal_drag = self.pal_drag, None
        if not drag:
            return
        p = self.score_pos(e)
        if not p:
            return
        kind, params = drag
        if kind == "section" and not params.get("section"):
            return
        f = self.F(p[1])
        ev = ld.new_event(kind, max(0, self.snap_t(self.f2t(f))), self.ed.project)
        ev.update(json.loads(json.dumps(params)))
        lane = self.lane_at(p[0])
        if "k" in ev:
            ev["k"] = lane
        if "k0" in ev:
            ev["k0"] = lane
        if kind == "p_swoop":
            ev["side"] = 0 if lane < ld.LANE_MAX / 2 else 1
        self.ed.push_undo()
        self.events().append(ev)
        self.selected = [ev]
        self.commit()

    # --- geometry -------------------------------------------------------
    def Y(self, f):
        return TOP + (self.total_f - f) * self.zoom.get()

    def F(self, y):
        return self.total_f - (y - TOP) / self.zoom.get()

    def X(self, sx):
        """sprite x -> canvas x"""
        return X0 + (sx - ld.PLAY_MIN_X) * 2 * self.zoom.get()

    def lane_at(self, cx):
        px = (cx - X0) / (2 * self.zoom.get()) - 12      # sprite left edge, playfield px
        return clean(min(ld.LANE_MAX, max(0, round(px / 4) / 2)))

    @staticmethod
    def snap_t(t):
        return int(round(t / 5) * 5)

    # --- drawing --------------------------------------------------------
    def sprite(self, model, pol):
        key = (model, pol, self.zoom.get(), self.ed.theme.get())
        if key not in self.imgs:
            self.imgs[key] = ImageTk.PhotoImage(sprite_image(model, pol, self.ed.theme.get(),
                                                             2 * self.zoom.get()))
        return self.imgs[key]

    def section_img(self, name):
        s = next(s for s in self.ed.project["sections"] if s["name"] == name)
        key = ("score", name, self.zoom.get(), json.dumps(s["rows"]))
        cache = self.ed.cache                   # emptied when a tile or the theme changes
        if key not in cache:
            im = ld.render_section(self.ed.project, s, self.ed.theme.get())
            z = 2 * self.zoom.get()
            im = im.resize((round(im.width * z), round(im.height * z)), Image.NEAREST)
            cache[key] = ImageTk.PhotoImage(im)
        return cache[key]

    def layout(self):
        """spawns and spans of every event, in frames"""
        exp = ld.expand_all(self.ed.project, short=self.which.get() == "short")[self.sel]
        if self.which.get() == "short" and not self.level().get("short"):
            exp = []
        out = []
        self.sched = ld.schedule_sections(self.events(), self.ed.project, self.tpf())
        for ev, spawns in zip(self.events(), exp):
            f0 = self.t2f(ev["t"])
            if ev["type"] == "section":
                sc = self.sched.get(id(ev))
                out.append((ev, f0, sc[2] if sc else f0, spawns))
            else:
                last = max(self.t2f(s[0]) for s in spawns) if spawns else f0
                out.append((ev, f0, last, spawns))
        return out

    def redraw(self):
        c = self.cv
        c.delete("all")
        z = self.zoom.get()
        lay = self.layout()
        end = max([b for _, _, b, _ in lay] + [0])
        self.total_f = end + HEADROOM
        self.total_h = TOP + self.total_f * z + 40
        width = X0 + ld.PF_COLS * 16 * z + 90
        c.configure(scrollregion=(0, 0, width, self.total_h), width=max(width, 300))
        pw = ld.PF_COLS * 16 * z
        bg = ld.C64[ld.THEMES[self.ed.theme.get()][1][ld.BG_IDX]]
        c.create_rectangle(X0, 0, X0 + pw, self.total_h, fill=hexrgb(tuple(v // 2 for v in bg)),
                           outline="", tags="bg")
        for k in range(ld.LANE_MAX + 1):                # lane centres
            x = self.X(ld.lane(k) + 12)
            c.create_line(x, 0, x, self.total_h, fill="#262640", tags="bg")
        step = 50 if z >= 0.75 else 100
        for f in range(0, int(self.total_f) + 1, step):  # the ruler
            y = self.Y(f)
            big = f % 250 == 0
            c.create_line(X0 - (12 if big else 5), y, X0 + (pw if big else 0), y,
                          fill="#3a3a58" if big else "#555570")
            c.create_text(X0 - 14, y, text=f"{f // 50}s", anchor="e", fill="#9a9ab8",
                          font=("TkDefaultFont", 8))
            if big:
                c.create_text(X0 - 14, y + 11, text=f"t{self.f2t(f):.0f}", anchor="e",
                              fill="#60607a", font=("TkDefaultFont", 7))
        c.create_text(X0 + pw / 2, self.Y(0) + 14, text="▲ inizio del livello", fill="#9a9ab8")

        for i, (ev, f0, f1, spawns) in enumerate(lay):  # sections: where they really scroll
            if ev["type"] != "section":
                continue
            tag = f"ev{i}"
            sc = self.sched.get(id(ev))
            x = X0 + pw + 6
            if not sc:                                  # a third one at once: ignored
                y = self.Y(f0)
                c.create_rectangle(X0, y - 10, X0 + pw, y + 10, fill="#601818",
                                   outline="#e04040", tags=(tag, "ev"))
                c.create_text(X0 + pw / 2, y, text=f"⚠ {ev['section']}: ignorata (troppe insieme)",
                              fill="white", font=("TkDefaultFont", 8), tags=(tag, "ev"))
                continue
            s0, s1, s2 = sc
            try:
                img = self.section_img(ev["section"])
                c.create_image(X0, self.Y(s0), image=img, anchor="sw", tags=(tag, "ev"))
                top = self.Y(s0) - img.height()
                sec = next(x for x in self.ed.project["sections"] if x["name"] == ev["section"])
                types = {t["name"]: t for t in self.ed.project.get("turrets", [])}
                for tu in sec.get("turrets", []):     # sprite turrets on the map
                    tt = types.get(tu["type"])
                    if tt and tt["kind"] == "sprite":
                        c.create_image(X0 + tu["col"] * 16 * z, top + tu["row"] * 16 * z,
                                       image=self.sprite(ld.TURRET_SPRITES[tt["sprite"]],
                                                         1 if tu.get("pol") == "DARK" else 0),
                                       anchor="nw", tags=(tag, "ev"))
            except StopIteration:
                pass
            c.create_rectangle(x, self.Y(s2), x + 6, self.Y(s0), fill="#3a8ee6", outline="",
                               tags=(tag, "ev"))
            label = ev["section"]
            if s0 > f0 + 1:                             # waited: joined to the one before
                label += " (in coda)"
                c.create_line(x + 3, self.Y(f0), x + 3, self.Y(s0), fill="#80b0f0",
                              dash=(2, 2), tags=(tag, "ev"))
                c.create_oval(x, self.Y(f0) - 3, x + 6, self.Y(f0) + 3, outline="#80b0f0",
                              tags=(tag, "ev"))
            c.create_text(x + 10, self.Y(s0) - 4, text=label, anchor="sw", fill="#80b0f0",
                          font=("TkDefaultFont", 8), tags=(tag, "ev"))
        for i, (ev, f0, f1, spawns) in enumerate(lay):  # enemies, trails
            if ev["type"] == "section":
                continue
            tag = f"ev{i}"
            if ev["type"] == "boss":
                y = self.Y(f0)
                c.create_rectangle(X0, y - 10, X0 + pw, y + 10, fill="#601818", outline="#e04040",
                                   tags=(tag, "ev"))
                c.create_text(X0 + pw / 2, y, text="☠ BOSS", fill="white", tags=(tag, "ev"))
                continue
            for sp in spawns:
                fs = self.t2f(sp[0])
                pol = int(sp[2]) & 1
                colour = hexrgb(ld.C64[ld.THEMES[self.ed.theme.get()][1][POL_TM[pol]]])
                if self.trails.get():
                    pts = ld.simulate(sp, self.sel)
                    line = []
                    for j in range(0, len(pts), 3):
                        line += [self.X(pts[j][0] + 12), self.Y(fs + j)]
                    if len(line) >= 4:
                        c.create_line(*line, fill=colour, width=1, dash=(3, 3),
                                      tags=(tag, "ev", "trail"))
                c.create_image(self.X(int(sp[2]) + 12), self.Y(fs), image=self.sprite(sp[1], pol),
                               tags=(tag, "ev"))
            if "n" in ev and ev["n"] > 1 or ev["type"] in ("h_snake", "p_line", "p_sweep",
                                                           "p_rain2", "p_swoop"):
                hx = self.X(int(spawns[-1][2]) + 12)
                hy = self.Y(f1) - 21 * z - 6
                c.create_polygon(hx, hy - 6, hx + 6, hy, hx, hy + 6, hx - 6, hy,
                                 fill="#ffcc00", outline="", tags=(tag, "ev", "handle", f"h{i}"))
        for i, (ev, f0, f1, spawns) in enumerate(lay):  # selection
            if any(ev is s for s in self.selected):
                bb = c.bbox(f"ev{i}")
                if bb:
                    c.create_rectangle(bb[0] - 3, bb[1] - 3, bb[2] + 3, bb[3] + 3,
                                       outline="#ffcc00", dash=(4, 2), tags=("sel", f"ev{i}"))
        c.tag_lower("bg")

    # --- mouse ----------------------------------------------------------
    def hit(self, x, y):
        for item in reversed(self.cv.find_overlapping(x - 2, y - 2, x + 2, y + 2)):
            tags = self.cv.gettags(item)
            if "trail" in tags or "sel" in tags:
                continue
            for t in tags:
                if t.startswith("h") and t[1:].isdigit():
                    return int(t[1:]), "handle"
            for t in tags:
                if t.startswith("ev") and t[2:].isdigit():
                    return int(t[2:]), "body"
        return None

    def hover(self, e):
        x, y = self.cv.canvasx(e.x), self.cv.canvasy(e.y)
        f = self.F(y)
        self.pos.config(text=f"{f / 50:.1f}s   tick {self.f2t(f):.0f}   corsia "
                             f"{ld.num(self.lane_at(x))}")

    def press(self, e, add=False):
        x, y = self.cv.canvasx(e.x), self.cv.canvasy(e.y)
        h = self.hit(x, y)
        self.drag = None
        if h is None:
            if not add:
                self.selected = []
            self.drag = ("band", x, y)
            self.build_form()
            self.fill_list()
            self.redraw()
            return
        i, part = h
        ev = self.events()[i]
        if add:
            if any(ev is s for s in self.selected):
                self.selected = [s for s in self.selected if s is not ev]
            else:
                self.selected.append(ev)
        elif not any(ev is s for s in self.selected) or part == "handle":
            self.selected = [ev]
        self.fill_list()
        self.build_form()
        self.redraw()
        self.drag = (part, x, y, ev, False)

    def motion(self, e):
        if not self.drag:
            return
        x, y = self.cv.canvasx(e.x), self.cv.canvasy(e.y)
        z = self.zoom.get()
        if self.drag[0] == "band":
            self.cv.delete("band")
            self.cv.create_rectangle(self.drag[1], self.drag[2], x, y, outline="#ffcc00",
                                     dash=(2, 2), tags="band")
            return
        part, x0, y0, ev, moved = self.drag
        if part == "handle":
            if "n" not in ev:
                return
            dt_f = self.t2f(ev.get("dt", 1)) or 1
            n = max(1, int(round((self.F(y) - self.t2f(ev["t"])) / dt_f)) + 1)
            if n != ev["n"]:
                if not moved:
                    self.ed.push_undo()
                    self.drag = (part, x0, y0, ev, True)
                ev["n"] = min(n, 60)
                self.redraw()
            return
        dt = self.snap_t(self.f2t((y0 - y) / z))
        dl = round((x - x0) / (8 * z)) / 2             # half lanes
        if not dt and not dl:
            return
        if not moved:
            self.ed.push_undo()
            self.drag = (part, x0, y0, ev, True)
            self.orig = [(s, json.loads(json.dumps(s))) for s in self.selected]
        for s, o in self.orig:
            s["t"] = max(0, o["t"] + dt)
            if "k" in s:
                s["k"] = clean(min(ld.LANE_MAX, max(0, o["k"] + dl)))
            if "k0" in s:
                s["k0"] = clean(min(ld.LANE_MAX, max(0, o["k0"] + dl)))
            if "lanes" in s:
                lanes = [clean(x + dl) for x in o["lanes"]]
                if all(0 <= x <= ld.LANE_MAX for x in lanes):
                    s["lanes"] = lanes
        self.redraw()

    def release(self, e):
        d, self.drag = self.drag, None
        if not d:
            return
        if d[0] == "band":
            self.cv.delete("band")
            x, y = self.cv.canvasx(e.x), self.cv.canvasy(e.y)
            if abs(y - d[2]) < 4:
                return
            f1, f2 = sorted((self.F(d[2]), self.F(y)))
            for ev, f0, fe, _ in self.layout():
                if f1 <= f0 <= f2 and not any(ev is s for s in self.selected):
                    self.selected.append(ev)
            self.fill_list()
            self.build_form()
            self.redraw()
        elif d[4]:
            self.commit()

    def toggle_lane(self, e):
        """ctrl+click: a lane on / off in the selected row"""
        x, y = self.cv.canvasx(e.x), self.cv.canvasy(e.y)
        rows = [s for s in self.selected if "lanes" in s]
        if not rows:
            return
        ev = rows[0]
        lane = self.lane_at(x)
        lanes = list(ev["lanes"])
        if lane in lanes:
            if len(lanes) == 1:
                return
            lanes.remove(lane)
        else:
            lanes = sorted(lanes + [lane])
        self.ed.push_undo()
        ev["lanes"] = lanes
        self.commit()

    def context(self, e):
        y = self.cv.canvasy(e.y)
        self.menu_f = self.F(y)
        h = self.hit(self.cv.canvasx(e.x), y)
        if h and not any(self.events()[h[0]] is s for s in self.selected):
            self.selected = [self.events()[h[0]]]
            self.fill_list()
            self.build_form()
            self.redraw()
        self.menu.tk_popup(e.x_root, e.y_root)

    # --- commands -------------------------------------------------------
    def try_here(self):
        self.ed.try_level(starttime=max(0, int(self.f2t(self.menu_f))))

    def try_here_mouse(self):
        px = self.cv.winfo_pointery() - self.cv.winfo_rooty()
        self.menu_f = self.F(self.cv.canvasy(px))
        self.try_here()

    def copy(self):
        if self.selected:
            t0 = min(s["t"] for s in self.selected)
            self.clip = [dict(json.loads(json.dumps(s)), t=s["t"] - t0) for s in self.selected]

    def paste(self):
        if not self.clip:
            return
        px = self.cv.winfo_pointery() - self.cv.winfo_rooty()
        f = self.menu_f if self.menu.winfo_ismapped() else self.F(self.cv.canvasy(px))
        t0 = max(0, self.snap_t(self.f2t(f)))
        self.ed.push_undo()
        new = [dict(json.loads(json.dumps(c)), t=c["t"] + t0) for c in self.clip]
        self.events().extend(new)
        self.selected = new
        self.commit()

    def dup_events(self):
        if not self.selected:
            return
        t0 = min(s["t"] for s in self.selected)
        t1 = max(s["t"] for s in self.selected)
        gap = max(50, t1 - t0 + 50)
        self.ed.push_undo()
        new = [dict(json.loads(json.dumps(s)), t=s["t"] + gap) for s in self.selected]
        self.events().extend(new)
        self.selected = new
        self.commit()

    def del_events(self):
        if not self.selected:
            return
        self.ed.push_undo()
        lv = self.level()
        lv[self.which.get()] = [e for e in self.events()
                                if not any(e is s for s in self.selected)]
        self.selected = []
        self.commit()

    def insert_time(self, sign):
        t0 = self.f2t(self.menu_f)
        d = self.snap_t(self.f2t(250)) * sign
        evs = [e for e in self.events() if e["t"] >= t0]
        if not evs or any(e["t"] + d < t0 for e in evs if sign < 0):
            if sign < 0:
                self.bell()
                return
        self.ed.push_undo()
        for e in evs:
            e["t"] += d
        self.commit()

    # --- form -----------------------------------------------------------
    def build_form(self):
        for w in self.form.winfo_children():
            w.destroy()
        if len(self.selected) != 1:
            ttk.Label(self.form, text=f"{len(self.selected)} eventi selezionati" if self.selected
                      else "Scegli un evento sulla partitura\no trascinane uno dalla tavolozza."
                      ).grid(row=0, column=0)
            return
        ev = self.selected[0]
        ttk.Label(self.form, text=ev["type"], font=("TkDefaultFont", 11, "bold")).grid(
            row=0, column=0, columnspan=2, sticky="w")
        ttk.Label(self.form, text=ld.EVENT_HELP[ev["type"]], wraplength=280,
                  foreground="#555").grid(row=1, column=0, columnspan=2, sticky="w", pady=(0, 6))
        fields = [("t", "frame")] + ld.EVENT_TYPES[ev["type"]]
        for r, (name, kind) in enumerate(fields, start=2):
            ttk.Label(self.form, text=LABELS.get(name, name)).grid(row=r, column=0, sticky="w")
            self.field(name, kind, ev).grid(row=r, column=1, sticky="we", pady=1)
        ttk.Label(self.form, foreground="#555",
                  text=f"= {self.t2f(ev['t']) / 50:.1f} s dall'inizio del livello").grid(
            row=len(fields) + 2, column=0, columnspan=2, sticky="w", pady=(4, 0))

    def field(self, name, kind, ev):
        choices = {"model": ld.MODELS, "pattern": ld.PATTERNS, "pol": ld.POLARITY,
                   "side": ["sinistra", "destra"],
                   "section": [s["name"] for s in self.ed.project["sections"]]}
        if kind in choices:
            cb = ttk.Combobox(self.form, state="readonly", width=14, values=choices[kind])
            v = ev[name]
            cb.set(["sinistra", "destra"][v] if kind == "side" else (v or ""))
            cb.bind("<<ComboboxSelected>>", lambda e: self.apply(
                ev, name, cb.current() if kind == "side" else cb.get()))
            return cb
        var = tk.StringVar(value=" ".join(ld.num(x) for x in ev[name]) if kind == "lanes"
                           else ld.num(ev[name]))
        if kind in ("int", "frame"):
            w = ttk.Spinbox(self.form, from_=0 if kind == "frame" else 1, to=9999,
                            increment=10 if kind == "frame" else 1, textvariable=var, width=14,
                            command=lambda: self.apply_text(ev, name, kind, var))
        else:
            w = ttk.Entry(self.form, textvariable=var, width=16)
        w.bind("<Return>", lambda e: self.apply_text(ev, name, kind, var))
        w.bind("<FocusOut>", lambda e: self.apply_text(ev, name, kind, var))
        return w

    def apply_text(self, ev, name, kind, var):
        s = var.get().strip()
        try:
            if kind in ("int", "frame"):
                v = int(s)
            elif kind == "lanes":
                v = [ld_number(x) for x in s.replace(",", " ").split()]
                if not v or any(not 0 <= x <= ld.LANE_MAX for x in v):
                    raise ValueError
            else:
                v = ld_number(s)
                if kind == "lane" and not 0 <= v <= ld.LANE_MAX:
                    raise ValueError
        except ValueError:
            self.bell()
            self.build_form()
            return
        self.apply(ev, name, v)

    def apply(self, ev, name, v):
        if ev.get(name) == v or not any(ev is e for e in self.events()):
            return
        self.ed.push_undo()
        ev[name] = v
        self.commit()


def clean(v):
    """6.0 -> 6 (the JSON and the asm keep whole lanes whole)"""
    return int(v) if v == int(v) else v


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
