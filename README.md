# Yet Another One Button Game
Single button shooter for the mythic Commodore 64.

Your ship runs back and forth on its own. The button fires **and** reverses direction:
shoot the falling skulls and don't run into the ones that have landed.

## Controls
One button: joystick fire (port 2 or 1) or SPACE.
Press the button on the title screen to play.
Leave the title alone for a few seconds to see the **hall of fame** (top 5).
Made the top 5? Enter your 3 letters arcade style: **hold** to scroll A-Z, **tap** to confirm.

The game is endless: level after level, each one harder than the one before
(denser waves, faster enemies, quicker shots; maximum from level 16).
The 6 hand-made wave patterns repeat, with a boss every 3rd level.

Enemies: skulls, zig-zag bats, armoured beetles (3 hits), eyes that shoot back, a 4-sprite boss.
Shot enemies drop capsules and sometimes a **heart** (extra life).

### Weapons
The power bar at the top of the playfield shows the weapon level (1-5 slots):

1. one small shot
2. one bigger shot
3. one large energy ball (double damage)
4. two separate shots at once
5. three separate shots at once

A yellow **power-up** capsule raises the level, an orange **power-down** capsule (arrow down)
lowers it: dodge it by turning. Losing a life halves the level.

## Project layout
- `game.asm` – main loop, sprite multiplexer, title / game over screens
- `models.asm` – objects (player, enemies, pickups, boss) and their behaviour
- `levels.asm` – level scripting macros and the 6 wave patterns
  (difficulty per level: `diff_*` tables in `models.asm`)
- `sfx.asm` – SID sound effects (all 3 voices, no music): edit the `sfxDef` table
- `hof.asm` – hall of fame tables, name entry, attract mode
- `chars.asm` – custom charset: character bullets, stars, walls, big power bar, messages
- `tools/make_sprites.py` – the hires sprites as editable ASCII art → `sprites_hires.bin`
  (`make sprites_hires.bin`, preview in `build/sprites_preview.png`)

## Build
Requires Java, [KickAssembler](http://theweb.dk/KickAssembler/) and (optionally) VICE / exomizer.

```
make                      # build/game.prg
make run                  # build and start in VICE (x64sc)
make release              # packed build/yaobg.prg (needs exomizer)
make KICKASS=/path/KickAss.jar   # if KickAss.jar lives elsewhere
```

Test builds with a simulated button (for unattended runs in VICE):
`java -jar KickAss.jar game.asm :autoplay=1 [:shortlevel=1] [:startpower=N] [:lowhof=1]`

`old/` holds earlier experimental versions of the source, kept for reference.
