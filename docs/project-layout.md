# Project layout

Every folder and file in the repository, and what it's for. To learn the language, read [Getting started](getting-started.md); for why things are built this way, read the [implementation plan](implementation.md).

## The big picture

```
                         game.rboy
                             |
          compiler/  lexer -> parser -> resolve -> check      (the front end)
                             |
                    checked program
                    /                \
   layout + cost, then ir -> codegen   interp/  reference interpreter
                    |                    |
              game.ino + runtime/       dump of every step
            /        |        \              |
      Arduboy     browser    headless ------ compared by tools/difftest.pl
   (arduino-cli)  (clang ->  (cc; for
                   wasm)      tests)
```

The **compiler** reads a `.rboy` file, checks it, and writes an Arduino sketch: generated C++ plus copies of the **runtime** files. That one sketch is built three ways: for the Arduboy, for the browser (WebAssembly in a single HTML page), and headless on your computer for tests. A separate **reference interpreter** runs the same program straight from the language's rules. The **differential tests** run both on the same button presses and require their outputs to match line for line. The interpreter shares the front end with the compiler, but none of its code generation, so the two are independent checks on each other.

## Top level

| Path | What it is |
| --- | --- |
| `README.md` | What Ruleboy is, how to try it, and where the documents are |
| `LICENSE` | The BSD 3-Clause license |
| `PLAYDATE.md` | Notes and open questions on a Playdate build (not started) |
| `CLAUDE.md` | Working rules for Claude Code (an AI coding assistant) in this repository; also a good summary of the project's rules for people |
| `Makefile` | `make setup`, `test`, `difftest`, `device`, `grammar`, `dist`, `site` (see below) |
| `docs/` | The documents, and the tutorial's programs |
| `compiler/` | The compiler, in SWI-Prolog |
| `interp/` | The reference interpreter, in SWI-Prolog |
| `runtime/` | Hand-written C and C++ that every generated sketch includes, and the browser page's template |
| `examples/` | Example games |
| `tests/` | All tests and their expected outputs |
| `tools/` | Test drivers and build helpers |
| `editors/` | Syntax highlighting for editors |
| `site/` | The website, [z5h.github.io/ruleboy](https://z5h.github.io/ruleboy/): `index.html`, and `play/star_catch.html`, the tutorial's game as a web page (made by `make site`, and committed) |
| `.github/workflows/pages.yml` | Publishes `site/` with GitHub Pages whenever it changes on `main` |

Made by the build, and not in git (see `.gitignore`):

| Path | What it is |
| --- | --- |
| `out/` | Everything the compiler writes: `out/NAME/` is a sketch folder (also holding the web page and `.hex` files), `out/arduino-work/` arduino-cli's work files (which you can ignore), `out/difftest/` and `out/device/` the test builds |
| `.arduino/` | The Arduino libraries, pinned to fixed versions by `make setup`, so builds don't depend on what's installed elsewhere. `make`, `hex` and `upload` all use them |
| `.tmp/` | Scratch files |
| `ruleboy` | The standalone compiler, made by `make dist` |

## `docs/`

| File | What it is |
| --- | --- |
| `spec.md` | The language specification: the source of truth for what Ruleboy means |
| `getting-started.md` | The tutorial: building Star catch in five steps |
| `commands.md` | Every `ruleboy` command and option, what it needs and writes, and the web page's keys and panels |
| `tutorial/step1.rboy` … `step5.rboy` | The tutorial's program after each step. The tutorial's code blocks are copied from these files, and a test checks that they still match and that each step shows every line it adds |
| `tutorial/star_catch_native/` | The same game written by hand in C++ for the Arduboy, for comparison; `make device` compiles it |
| `implementation.md` | How the compiler, runtime and tests are built, the measurements behind the limits, and open decisions |
| `project-layout.md` | This document |

## `compiler/`

The compiler is a pipeline of passes. Each takes terms and returns terms plus a list of messages; none of them prints anything or keeps global state, so they can later serve a language server too.

**Front end** (also used by the interpreter):

| File | What it does |
| --- | --- |
| `lexer.pl` | Characters to tokens, each with its line and column. Also `token_spans/2`, which the web page's highlighter uses |
| `parser.pl` | Tokens to the AST (syntax tree). Stops at the first syntax error. Accepts a few things the grammar doesn't (such as a rule with no heads), so the checker can explain them better |
| `ast.pl` | Documents the shape of every AST node. Every node carries its position |
| `resolve.pl` | Builds the symbol table: what every name is (fact type, enum value, constant, sprite, built-in…). Checks declarations. Built-in names live here |
| `check.pl` | Checks rules: variable scopes, types, and the spec's errors and warnings. Returns the *checked program* that every later pass starts from. (Its module is called `rb_check`, because SWI-Prolog has a library module named `check`) |
| `arith.pl` | Integer arithmetic exactly as the spec and the C code do it: 32-bit, with wrap-around and division by zero flagged |
| `notes.pl` | What a quoted note, rest or drum in a sound means, as tones in Hz and milliseconds |
| `messages.pl` | Every message a user can see, and nothing else does. One plain sentence each, with file, line and column |

**Middle and back end:**

| File | What it does |
| --- | --- |
| `layout.pl` | Chooses each fact type's storage (a bitset or a pool) and computes the memory table |
| `cost.pl` | The worst-case number of checks each rule can make in a frame |
| `ir.pl` | Turns each rule into a plan of nested loops |
| `codegen.pl` | Writes the C++ sketch from the plans, including sprites and sounds as flash data |

**Commands and outputs:**

| File | What it does |
| --- | --- |
| `ruleboy.pl` | The command line: `check`, `report`, `build`, `web`, `run`, `hex`, `upload`, `interp`, `parse`. Runs the passes and prints the messages |
| `embedded.pl` | Reads the runtime files, the web page template and Arduboy2's font when the compiler loads, so the standalone compiler carries them inside itself |
| `web.pl` | `web` and `run`: compiles a sketch to WebAssembly with clang and fills in the page template |
| `web_source.pl` | The highlighted program text and the table of rules shown on the web page |
| `device.pl` | `hex` and `upload`: runs arduino-cli, finds the Arduboy among the USB ports, reports flash and RAM use |
| `flash.pl` | `--sizes`: sorts the compiled game's flash, as listed by `avr-nm`, into groups such as your rules, sprites, sounds and the libraries |

## `interp/`

| File | What it does |
| --- | --- |
| `interp.pl` | The reference interpreter: runs a checked program by the spec's operational semantics, frame by frame. It must not use `ir.pl` or `codegen.pl` |
| `shapes.pl` | `touches`, `onscreen` and `offscreen`: which pixels each shape has, and whether two shapes share one |
| `inputs.pl` | Reads input scripts: which buttons are held in each frame |
| `dump.pl` | Writes the canonical dump: after every phase, the rules that fired, the actions, every fact and every error. The generated C writes the same format |

## `runtime/`

The generated code calls only the functions declared in `rb_platform.h`. Each platform file implements them; each runtime file is wrapped in its platform's `#ifdef`, so a sketch folder can hold all of them.

| File | What it is |
| --- | --- |
| `rb_platform.h` | The interface between generated code and a platform: screen, buttons, sound, tracing |
| `rb_common.c` | Shared by every platform: integer helpers, the random number generator, turning buttons into events, the error flag |
| `rb_config.h` | Build options. Each sketch gets its own copy, written by `build` (`--debug`, `--profile`, which kinds of shape the game uses, and whether it plays a song) |
| `rb_fill.h` | Filled rectangles, written a byte at a time into the screen buffer |
| `rb_draw.h` | Fills, rects and lines on the screen, with exactly the pixels of their shapes however far off the screen they reach, shared so the device and the browser draw the same pixels |
| `rb_shapes.h` | `touches`, `onscreen` and `offscreen`, included by `rb_common.c` |
| `rb_text.h` | Text and numbers, a byte per column, with exactly Arduboy2's pixels |
| `rb_circle.h` | Circles and discs, with exactly Arduboy2's pixels |
| `rb_song.h` | Where a looping song is at a given time, so the Arduboy can pick it up again after a sound |
| `platform_arduboy.cpp` | The Arduboy: Arduboy2 and ArduboyTones |
| `platform_web.c` | The browser: draws into a screen buffer in WebAssembly memory and calls JavaScript for tracing |
| `platform_headless.c` | No screen: reads an input script and prints the dump, for the differential tests |
| `web_runner.html` | The web page template: screen, keys, sound, the trace panel and the program text |
| `rb_trace.js` | The page's tracing: rebuilds the dump from the WebAssembly trace calls (also used by the tests, under node) |

## `examples/`

Complete games, each tested on every change: checked, built for the Arduboy, and compared between interpreter and generated code.

| File | The game |
| --- | --- |
| `coin_grab.rboy` | Collect the coins in a maze while a ghost chases you. Also the spec's complete example |
| `sky_guard.rboy` | Stop falling missiles with rockets whose blasts set off more blasts |
| `maze_walk.rboy` | A maze bigger than the screen; the view follows the player |
| `jukebox.rboy` | Not a game: three songs (a tune, drums, and both taking turns) to pick from, and a sound to play over them |

## `tests/`

| Path | What it checks |
| --- | --- |
| `run_unit.pl` | Runs every file in `unit/` |
| `run_golden.pl` | Runs the golden tests: a command's output compared with a checked-in `.expected` file |
| `run_docs.pl` | Checks the documents against the code: the tutorial's code blocks (and that each step shows what it adds), the README's and the website's code samples, the spec's complete example, and that the tutorial and examples check cleanly |
| `unit/` | Unit tests (plunit) for single modules: lexer, parser, arithmetic, notes, shapes, layout and cost, interpreter, sound data and the font in the generated code, web source, device, the flash breakdown |
| `parse/` | `parse` golden tests: the AST of each input, or its syntax error (`err_*.rboy`) |
| `check/` | `check` golden tests: one input per error and warning, with the exact message text and position |
| `report/` | `report` golden tests: memory tables and rule costs, including the numbers the spec states |
| `*/examples/` | The same three commands on every example game |
| `diff/corners/` | Semantic corner tests: small programs with input scripts (`.inputs`) and dumps (`.expected`) written by hand from the spec. Never regenerate these: if the interpreter disagrees, find out which side is wrong |
| `diff/*.rboy` | More programs for the differential tests |
| `runtime/` | C tests of runtime drawing code, and of `touches`, `onscreen` and `offscreen`, against Arduboy2's own pixel-by-pixel code |
| `device/hello/` | A hand-written sketch that proves the Arduino toolchain works |

## `tools/`

| File | What it does |
| --- | --- |
| `difftest.pl` | The differential test: interpreter vs the headless build vs the WebAssembly build, on the corner tests and on 20 random input scripts per program |
| `gen_inputs.pl` | Random input scripts with fixed seeds |
| `wasm_dump.mjs` | Runs a game's WebAssembly under node and prints its dump |
| `grammar_test.sh` | Checks the tree-sitter grammar against the compiler |
| `dist_header.pl` | Makes the standalone compiler find SWI-Prolog wherever it's installed |
| `dist_test.sh` | Checks that the standalone compiler needs nothing from the repository |

## `editors/`

`tree-sitter-ruleboy/` is a tree-sitter grammar with highlight queries, for Helix and editors like it. Its [README](../editors/tree-sitter-ruleboy/README.md) says how to install it. `src/parser.c` is generated by `make grammar` and kept in git, because editors build from it.

## Make targets

| Target | What it does |
| --- | --- |
| `make setup` | Once: installs the Arduino AVR core and the Arduboy libraries into `.arduino/` |
| `make test` | Unit tests, golden tests and the document checks. Run before every commit |
| `make difftest` | Runtime C tests, then the differential tests |
| `make device` | Compiles every example for the Arduboy |
| `make grammar` | Regenerates and tests the tree-sitter grammar |
| `make dist` | Builds the standalone compiler `./ruleboy`, and tests it |
| `make site` | Rebuilds the website's game page, `site/play/star_catch.html`, from tutorial step 5. Run it when step 5 or the web runner changes, and commit the result |

## Where to change what

**A message's wording:** `compiler/messages.pl`, then update the golden files that show it (`make golden-update`, and read the diff).

**A new built-in action** (as `circle` and `disc` were added):

1. `compiler/resolve.pl`: declare it with its argument types.
2. `compiler/codegen.pl`: how to call it.
3. `runtime/rb_platform.h`, and each platform file: what it does. The headless platform only traces it.
4. `docs/spec.md`: the Built-ins table.
5. `editors/tree-sitter-ruleboy/queries/highlights.scm`: the list of built-in actions.
6. Tests: a corner test using it, and a runtime test if it draws pixels.

**New syntax:** `lexer.pl` and `parser.pl` (and `ast.pl`'s documentation), then `resolve.pl` or `check.pl`, `interp.pl`, `ir.pl` and `codegen.pl`; the spec, including its grammar; the tree-sitter grammar and `make grammar`; parse and check golden tests, and a corner test.

**What a program means** (the semantics): the spec first. Then `interp/interp.pl` and the code generator, with a hand-written corner test that shows the change.
