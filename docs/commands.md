# Commands

Every command has the form

```
ruleboy COMMAND game.rboy [options]
```

Run `ruleboy` alone to see this list. If you run the compiler from its sources instead of the standalone `ruleboy` file, write `swipl compiler/ruleboy.pl` in place of `ruleboy`.

## What each command does

| Command | What it does | What it writes |
|---|---|---|
| `check` | Looks for mistakes, and prints each one with its line and column. Prints nothing if there are none. | nothing |
| `report` | Checks, then shows how many bytes each fact type uses, and how much work each rule and each phase may do in one frame. | nothing |
| `run` | Checks, builds the web page, and opens it in your browser. | `out/NAME/NAME.html` |
| `web` | The same as `run`, without opening the page. | `out/NAME/NAME.html` |
| `build` | Writes the Arduino sketch: the C++ file and the runtime files it needs. | `out/NAME/NAME.ino` and the files beside it |
| `hex` | Builds, then compiles the sketch for the Arduboy with `arduino-cli`. The `.hex` file plays in the [Ardens](https://github.com/tiberiusbrown/Ardens) emulator. | `out/NAME/build/NAME.ino.hex` |
| `upload` | Builds, compiles, and sends the game to an Arduboy that is plugged in and switched on. | `out/NAME/build/` |
| `interp` | Runs the game in the test interpreter, with buttons from a file, and prints every step. For testing Ruleboy itself. | the dump, on the screen |
| `parse` | Prints the program as Ruleboy reads it. For testing Ruleboy itself. | the tree, on the screen |

`NAME` is the file's name without `.rboy`, so `ruleboy run star.rboy` writes `out/star/star.html`. The `out` folder is made in the folder you run the command in. `hex` and `upload` also fill `out/arduino-work/NAME/` with arduino-cli's own work files, including its own copies of the `.hex` and `.elf`; you can ignore that folder, and use the `.hex` in `out/NAME/build/`.

## Options

| Option | For | What it does |
|---|---|---|
| `-o DIR` | all that write files | write into `DIR` instead of `out` |
| `--store-budget N` | all | the most bytes the facts may use (default 1000; see the spec, [Memory](spec.md#memory)) |
| `--cost-limit N` | all | the most checks a frame may take (default 160000 / fps; see the spec, [Matching cost](spec.md#matching-cost)) |
| `--debug` | `build`, `hex`, `upload` | on the Arduboy, blink a small mark in the top-right corner once a [runtime error](spec.md#runtime-errors) has happened |
| `--profile` | `build`, `hex`, `upload` | on the Arduboy, show the slowest frame so far in the top-left corner, in microseconds |
| `--port PORT` | `upload` | the USB port of the Arduboy, if Ruleboy can't find it by itself |
| `--sizes` | `hex`, `upload` | show where the flash goes: your rules, sprites, sounds, text, Ruleboy's runtime, the libraries, and the Arduino core that every game carries, each with its biggest pieces |
| `--inputs FILE` | `interp` | the buttons for each frame (the format is in [implementation.md](implementation.md#input-scripts)) |
| `--seed N` | `interp` | the random seed |
| `--frames N` | `interp` | how many frames to run |

## What each command needs

- Every command needs [SWI-Prolog](https://www.swi-prolog.org) (`swipl`), even the standalone `ruleboy` file.
- `web` and `run` also need `clang` and `wasm-ld`. On a Mac, `clang` comes with Xcode's command line tools (`xcode-select --install`), and `wasm-ld` with `brew install lld`.
- `hex` and `upload` need `arduino-cli`, the Arduino AVR core, and the Arduboy2 and ArduboyTones libraries. `make setup` installs them. Ruleboy uses the libraries in the project's `.arduino/` folder when they are there, unless you have set `ARDUINO_DIRECTORIES_USER` to choose others.

If something is missing, the command says what, and how to install it.

## The web page

The page made by `run` and `web` plays the game, and shows what is happening inside it.

| Key | Button on the page | What it does |
|---|---|---|
| arrow keys | | the Arduboy's arrows |
| Z or A | | the Arduboy's A button |
| X or S | | the Arduboy's B button |
| P | Pause | pause, or carry on |
| N | Step | while paused, run one more frame |
| R | Power on | start again as if the Arduboy had just been switched on, with a new random seed (or the one in the address) |
| T | Trace | keep a log of every frame, not just the last |
| M | Sound | sound on or off |
| F | Full view | only the game, as large as the window allows; F again ("Show code/trace") brings back the program and the panels. In full view the game stops recording its trace, so it runs without pauses; the panels and the T log pick up again from the next frame after you leave it. The page remembers your choice, and `?view=full` or `?view=panels` in the address chooses too |

**R is not your program's `restart`.** It throws away every fact and runs `start` and `restart` from the beginning, like switching the Arduboy off and on. Facts that your `restart` keeps on purpose, such as a best score, are lost too. To test those, play through to your game's own restart.

The buttons are in a column left of the screen. Under the screen are your program and, beside it, these panels:

- **Last frame, phase by phase:** every rule that changed something in the last frame, how often it ran, and the facts it removed (`−`) and added (`+`). Rules that only draw are counted, not listed.
- **Facts after the frame:** every fact in the game.
- **Errors:** every [runtime error](spec.md#runtime-errors), with its rule, phase and frame. Look here when a fact seems to vanish: a fact dropped because its type was full, or because another fact already had its key, shows up here. (A number too big or too small for its field is not an error: it stops at the end of the field's range. See the spec, [Storing](spec.md#storing).)
- **Trace:** with T on, the rules that changed something, frame after frame.

Under the screen are the frame number, the frames per second, and the random **seed**. To play the same game again, with the same random numbers, add `?seed=N` to the page's address.
