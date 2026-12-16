# Yet Another One Button Game
Single button shooter for the mythic Commodore 64.

Your ship runs back and forth on its own. The button fires **and** reverses direction:
shoot the falling skulls and don't run into the ones that have landed.

## Build
Requires Java, [KickAssembler](http://theweb.dk/KickAssembler/) and (optionally) VICE / exomizer.

```
make                      # build/game.prg
make run                  # build and start in VICE (x64sc)
make release              # packed build/yaobg.prg (needs exomizer)
make KICKASS=/path/KickAss.jar   # if KickAss.jar lives elsewhere
```

`old/` holds earlier experimental versions of the source, kept for reference.
