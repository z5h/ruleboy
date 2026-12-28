# Playdate as a second target: notes and open questions

Not started. These notes say what a Playdate build would take, so that a
game can target either the Arduboy or the Playdate (one target per game,
not both in one build).

## What is already target-independent

- **The language and the compiler's front end.** Rules, facts, phases,
  matching and the dump format don't depend on the hardware.
- **The platform layer** (`runtime/rb_platform.h`). The generated code
  only calls `rb_plat_*`, the drawing functions and `rb_sound`. There are
  already three implementations (Arduboy, web, headless); a Playdate one
  would be a fourth, `platform_playdate.c`, on the Playdate C SDK.
- **Buttons.** The Playdate has the same d-pad plus A and B, so the
  `button` enum maps one to one.
- **Screen constants.** `width`, `height`, `max_x` and `max_y` exist, so
  games written with them adapt to 400×240; games with literal
  coordinates don't.
- **Drawing.** Both screens are 1-bit, and the drawing code is Ruleboy's
  own C copy of Arduboy2's algorithms (`rb_draw.h`, `rb_fill.h`,
  `rb_circle.h`, `rb_text.h`, `rb_shapes.h`), not the library, so it is
  portable.

## What needs work

1. **A target in the language.** The spec fixes the screen at 128×64,
   `fps` at most 60, sprites at most 128×64, and gives a store budget and
   a cost limit. These become per-target values: on the Playdate 400×240,
   `fps` at most 50, and much looser budgets (far more RAM, a CPU about
   10× faster). `check`, `report`, the interpreter and difftest need the
   target, since `onscreen` and the screen constants depend on it.
2. **The screen buffer.** The runtime draws in Arduboy2's layout (bytes of
   8 vertical pixels, in pages); the Playdate's frame buffer is rows of
   horizontal bytes, 52 bytes per row. Plan: keep drawing in the Arduboy
   layout at 400×240 and convert once per frame (about 12 KB, cheap on
   the Playdate), so there stays one set of pixel-exact routines covered
   by the existing tests. The other way is to make the routines
   layout-generic. Some routines keep clipped coordinates in 8 bits
   (`rb_fill_buffer`, the text code), since 0…127 fits a byte; those
   widen to 16 bits.
3. **Sound.** Sounds are `[Hz:ms]` note lists. On the Playdate a small
   sequencer would play them on a square-wave synth voice (`PDSynth`),
   stepped from the frame update. `invert` maps to the display's own
   invert, as on the Arduboy.
4. **Build command.** `ruleboy build --target playdate` writes a folder
   with the generated code, the runtime and a Makefile for the Playdate
   SDK; the SDK's `pdc` then makes a `.pdx` for the Simulator or the
   device. `upload` and `hex` stay Arduboy-only.
5. **The web runner** at the target's size: a 400×240 canvas, the full
   view and the layout adjusted.
6. **The font.** Arduboy2's 5×7 font is small on 400×240; keep it, and
   maybe add a 2× option later.
7. **Check against the SDK docs** while writing `platform_playdate.c`: the
   frame buffer's bit order and which bit value is white, the synth calls,
   and refresh-rate pacing.

## The crank (optional)

The Playdate's one distinctive input. It needs a language addition, such
as a built-in value `crank` (0…359) and an event when it turns. A game
that uses it builds only for the Playdate.

## Open questions

- **Where is the target chosen?** In the program (`target playdate.`,
  the Arduboy by default) or only on the command line? Leaning towards
  the program: a game's coordinates are written for one screen, so
  `check`, `report` and `run` should all see the same target without
  extra flags.
- **The crank:** with the first Playdate version, or later?

## Rough order

1. Spec and compiler: the target, per-target limits; the interpreter and
   difftest per target; a Playdate-sized corner test.
2. Runtime: the screen size as a parameter, wider clipped coordinates;
   the pixel-exact tests extended to 400×240.
3. The web runner at the target's size. Playdate games can then be
   written and tested before touching the SDK.
4. `platform_playdate.c` and the build command, tested in the Simulator.
5. The crank, if wanted.
