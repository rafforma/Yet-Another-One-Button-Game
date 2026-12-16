# Build: make            -> build/game.prg
#        make run        -> build and start in VICE
#        make release    -> exomizer-packed build/yaobg.prg (needs exomizer in PATH)
# Override the assembler path with: make KICKASS=/path/to/KickAss.jar

KICKASS ?= $(HOME)/experiment/C64Demo-PublicReleases/Delirious11/Extras/KickAss/KickAss.jar
JAVA    ?= java
VICE    ?= x64sc
EXO     ?= exomizer

SRC  = game.asm
DEPS = $(wildcard *.asm) $(wildcard *.bin) sprites_hires.bin panels.asm
OUT  = build

all: $(OUT)/game.prg

$(OUT)/game.prg: $(DEPS)
	@mkdir -p $(OUT)
	$(JAVA) -jar $(KICKASS) $(SRC) -odir $(OUT) -symbolfile -showmem

sprites_hires.bin hud_font.asm: tools/make_sprites.py
	python3 tools/make_sprites.py --preview

panels.asm: tools/make_panels.py tools/boss_art.py
	python3 tools/make_panels.py --preview

run: $(OUT)/game.prg
	$(VICE) -autostartprgmode 1 -autostart $<

release: $(OUT)/game.prg
	$(EXO) sfx basic -o $(OUT)/yaobg.prg $<

clean:
	rm -rf $(OUT)

.PHONY: all run release clean
