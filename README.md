# Yet Another One Button Game
Single button shooter for the mythic Commodore 64.

Your ship runs back and forth on its own. The button fires **and** reverses direction:
shoot the falling skulls and don't run into the ones that have landed.

## Controls
One button: joystick fire (port 2 or 1) or SPACE.
On the title screen **tap** to switch mode (Endless / Levels), **hold** to start.

- **Endless**: the waves never stop, play for the high score.
- **Levels**: clear the wave to move to the next stage.

## Build
Requires Java, [KickAssembler](http://theweb.dk/KickAssembler/) and (optionally) VICE / exomizer.

```
make                      # build/game.prg
make run                  # build and start in VICE (x64sc)
make release              # packed build/yaobg.prg (needs exomizer)
make KICKASS=/path/KickAss.jar   # if KickAss.jar lives elsewhere
```

Test builds with a simulated button (for unattended runs in VICE):
`java -jar KickAss.jar game.asm :autoplay=1 [:levels=1] [:shortlevel=1]`

`old/` holds earlier experimental versions of the source, kept for reference.
