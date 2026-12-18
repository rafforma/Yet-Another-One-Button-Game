# Build: make            -> build/yaobg.prg
#        make run        -> build and start in VICE
#        make run release -> start the latest release in VICE (no new release)
#        make editor     -> level editor (levels/project.json)
#        make cover      -> media/cover.png (320x200 space scene + title, needs VICE chargen ROM)
#        make release    -> exomizer-packed build/release/yaobg-X.Y.Z.prg with the
#                           version from VERSION, then VERSION goes to X.Y.Z+1
#                           (needs exomizer in PATH)
# Override the assembler path with: make KICKASS=/path/to/KickAss.jar

KICKASS ?= $(HOME)/experiment/C64Demo-PublicReleases/Delirious11/Extras/KickAss/KickAss.jar
JAVA    ?= java
VICE    ?= x64sc
EXO     ?= exomizer

SRC  = game.asm
PRG  = yaobg.prg
VER := $(shell cat VERSION)
DEPS = VERSION $(wildcard *.asm) $(wildcard *.bin) sprites_hires.bin boss_sprites.bin tiles.asm level_data.asm level_far.asm
OUT  = build

all: $(OUT)/$(PRG)

$(OUT)/$(PRG): $(DEPS)
	@mkdir -p $(OUT)
	$(JAVA) -jar $(KICKASS) $(SRC) :devversion=$(VER) -odir $(OUT) -o $(OUT)/$(PRG) -symbolfile -showmem

sprites_hires.bin hud_font.asm: tools/make_sprites.py
	python3 tools/make_sprites.py --preview

boss_sprites.bin: tools/make_boss.py
	python3 tools/make_boss.py --preview

# the levels, made with the editor (make editor)
tiles.asm level_data.asm level_far.asm &: levels/project.json tools/leveldata.py
	python3 tools/leveldata.py --preview

editor:
	python3 tools/editor.py

# "make run release" starts the latest release without making a new one
RUN_RELEASE := $(and $(filter run,$(MAKECMDGOALS)),$(filter release,$(MAKECMDGOALS)))
ifneq ($(RUN_RELEASE),)
run: ;
else
run: $(OUT)/$(PRG)
	$(VICE) -autostartprgmode 1 -autostart $<
endif

cover: tools/make_cover.py tools/make_panels.py
	python3 tools/make_cover.py

ifneq ($(RUN_RELEASE),)
release:
	@latest=$$(ls -v $(OUT)/release/yaobg-*.prg 2>/dev/null | tail -1); \
	if [ -z "$$latest" ]; then echo "no release yet: make release"; exit 1; fi; \
	echo "running $$latest"; \
	$(VICE) -autostartprgmode 1 -autostart $$latest
else
# release build of the current VERSION, then the next release gets X.Y.Z+1
release: $(DEPS)
	@mkdir -p $(OUT)/release
	$(JAVA) -jar $(KICKASS) $(SRC) :version=$(VER) -odir $(OUT)/release -o $(OUT)/release/unpacked.prg
	$(EXO) sfx basic -o $(OUT)/release/yaobg-$(VER).prg $(OUT)/release/unpacked.prg
	@rm -f $(OUT)/release/unpacked.prg
	@awk -F. '{ printf "%d.%d.%d\n", $$1, $$2, $$3 + 1 }' VERSION > VERSION.tmp && mv VERSION.tmp VERSION
	@echo "released $(OUT)/release/yaobg-$(VER).prg, next version: $$(cat VERSION)"
endif

clean:
	rm -rf $(OUT)

.PHONY: all run cover release clean editor
