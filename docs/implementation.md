# Ruleboy implementation plan

Dec 19, 2026 · @Mark

How to build the Ruleboy compiler, runtime and tools described in Doc. The compiler is written in SWI-Prolog; it emits plain C++ that builds with the Arduino toolchain for the device, with clang to WebAssembly for the web runner, and with a C compiler for the headless tests.

## Approach

The whole project consists of four pieces: a Prolog compiler, a small hand-written C runtime, a Prolog reference interpreter, and the tests that tie them together.

**Why SWI-Prolog.** The language is still changing, and this is the fastest way to change the compiler.

- DCGs map almost directly onto the spec’s EBNF.
- The AST is plain terms, so name resolution, type checking, scope rules, layout and the cost formula are short relational code.
- Code generation is template-driven C, written with `format/2`.
- SWI-Prolog has native Apple Silicon builds, installs with one command on every platform, and can produce a saved state or run in WebAssembly if it ever needs to ship.

**What gets built**

| Piece | Language | Purpose |
| --- | --- | --- |
| Compiler (`ruleboy`) | SWI-Prolog | `.rboy` → Arduino sketch folder; checks, memory and cost reports |
| Runtime | C/C++ | Platform layer: screen, buttons, sound, sprites, PRNG, error flag, trace hooks |
| Reference interpreter | SWI-Prolog | Executes the spec’s operational semantics directly; the test oracle |
| Web runner | C → WebAssembly, plus JavaScript | The generated code plus a web platform layer, in one HTML page with a store viewer |

**Principles**

- **The spec is the source of truth.** When it is ambiguous, record the question in the spec’s Open questions instead of guessing.
- **Two independent implementations of the semantics.** The interpreter is written from the spec, not from the code generator. They share only the front end and the layout decisions.
- **Generated code is boring.** Plain C with nested loops and fixed arrays, readable enough to debug in the Ardens emulator.
- **Same code everywhere.** The device and the web runner compile the same generated C, and differ only in the platform layer.
- **Errors are for children.** Every compiler message names a line and says what to do, in one plain sentence.

## Architecture

*Diagram: One generated C program runs everywhere; an independent interpreter checks it (build pipeline · compiler, three builds, test oracle)*

The code generator and the interpreter share only the front end and the layout decisions, so they agree on canonical order but are otherwise independent until difftest compares their dumps.

## Repository layout

[Project layout](project-layout.md) describes every folder and file, and where to make common changes.

The compiler writes a self-contained sketch folder, for example `out/coin_grab/`, holding `coin_grab.ino` plus copies of the runtime files. The Arduino toolchain needs nothing else, and the folder can be zipped and shared. `ruleboy web` also writes `out/coin_grab/coin_grab.html`, a single page that plays the game in a browser.

## Compiler front end

The front end turns source text into a checked AST, reporting every error with a line and column.

### Lexer

- Read the file with `read_file_to_codes/3` and tokenize with a DCG over codes, tracking line and column.
- Tokens are `tok(Kind, Value, pos(Line, Col))`. Kinds: `name`, `var`, `anon`, `int`, `char`, `string`, `kw`, `punct`, `eof`.
- Comments and whitespace are dropped here. Keywords are recognized after scanning a name.
- Lexical errors (bad character, unterminated string) throw `rb_error(lex(What), Pos)`.

### Parser

A naive DCG backtracks and fails silently, which makes useless error messages. The parser is therefore deterministic over the token list:

- Each production commits with a cut once its first token identifies it.
- `expect(Kind, Value)//` consumes the expected token or throws `rb_error(syntax(expected(What), found(Tok)), Pos)`.
- Expression precedence follows the spec, lowest first: `,` (only in guards and groups; the only conjunction), `or`, `not`, comparisons, `+ -`, `* / %`, unary `-`.
- A guard is found by scanning for a top-level `|` after `=>`, counting brackets.
- Parse errors stop at the first error. That is acceptable for syntax, because later errors are usually consequences of the first.

### AST

Plain terms. Every node, expressions included, carries `pos(L, C)` as its last argument, so later passes can point at the exact token. `compiler/ast.pl` documents the full set; the main shapes are:

```
program(Decls)
fact_type(state, Name, Fields, Opts, Pos)       % Opts: cap(N) or cap(name(C, P)), key(Fs)
field(Name, Type, Pos)                           % Type: bool | sprite | sound | range(Lo,Hi) | enum(E)
sprite(Name, Frames, Pos)                        % one frame per declaration; resolve merges consecutive frames
phase_block(Phase, Flags, Rules, Pos)            % Flags: flag(Name, Pos)
rule(Name, Phase, Heads, Guard, Body, Pos)      % Phase = none for a rule outside any phase block
head(Removed, Type, Args, Pos)                   % Removed: true | false
all(Types, Pos)                                  % the head -all{T, ...}
% body items
call(F, Args, Pos)  grid(Legend, Rows, Pos)  list(Legend, Rows, Pos)   % legend(Char, Type, Pos), row(S, Pos)
% expressions
int(N, P)  bool(B, P)  var(V, P)  anon(P)  name(N, P)  str(S, P)
bin(Op, A, B, P)  neg(E, P)  not(E, P)  call(F, Args, P)  count(Group, P)  group(Conds, P)
```

The parser does not decide whether `f(…)` is a query, function, insertion or action; resolve does. Some errors the grammar would reject are parsed anyway so that the checker can explain them: a rule outside a phase block, a rule with no heads, and a string in an expression.

`swipl compiler/ruleboy.pl parse file.rboy [--pos]` prints the AST, one declaration per line, without positions unless `--pos` is given. The parse golden tests use this output.

### Resolution and checks

These run in two passes over the AST and collect *all* errors into a list instead of stopping at the first. Each error is `msg(Severity, Code, Pos, Args)`.

1. **Resolve:** build the symbol table; classify each `name(N)` and `call(F, Args)` as a constant, enum value, fact type (a query), function or action; type enum values by their expected type; merge consecutive sprite frames.
2. **Scope:** bind head variables left to right; walk guard groups left to right, binding query-local variables at bare argument positions. Then apply the scope rules: `not`, `count` and each `or` operand are their own scope, the guard's top-level locals (query arguments and `V = e`) are visible in the body, and query locals bind only at bare arguments.
3. **Types:** infer expression types; check field types, comparisons and the `bool` contexts.
4. **Spec rules:** every error and warning listed in the spec’s Static checks, except the memory and cost limits, which are checked after layout.

In the code, `resolve.pl` does step 1 plus every check that concerns declarations alone, and `check.pl` does steps 2–4 for rules, where name resolution and type inference are interleaved (an enum value is typed by where it appears). `check` returns a *checked program* for the later passes: `checked(Syms, Rules)`, with every name classified (query, function, insertion, action, enum value, constant inlined), every head argument marked as a binding, an equality test or a constant, and every query argument that binds a local marked `bind(V, P)`. Its exact shape is documented at the top of `check.pl`. The interpreter and the IR both start from it.

`ruleboy check` prints errors and warnings sorted by position and exits with status 1 if there is any error. Each error and warning has a golden test in `tests/check/`; the examples must check clean (`tests/check/examples/`).

### Messages

All texts live in `messages.pl` as `message(Code, Args) --> …` rules, so their wording is easy to revise and to test. Each message is one sentence a child can act on. Example:

```
coin_grab.rboy:42:31: Z is used here, but no head gives it a value.
```

## Layout, cost and C code generation

After checking, the compiler decides storage, prices every rule, lowers rules to loop-nest plans and prints C.

### Layout (`layout.pl`)

- The built-in input event types (`pressed`, `released`, `held`) and the flags are added to the symbol table before layout, so they are handled like user types.
- Each type gets `set` or `pool` storage by the spec’s rule. Set storage needs a key covering all fields, all fields being ranges, enums or `bool`, and a domain of at most 1024.
- Field C types: the smallest of `int8_t`, `uint8_t`, `int16_t`, `uint16_t` that holds the range. Enums, `bool`, `sprite` and `sound` use `uint8_t`.
- Bytes per type follow the spec’s Memory formulas. `ruleboy report` prints the memory table and fails when the total exceeds `--store-budget` (default 1000; see Budgets under Open decisions).
- Golden test: `coin_grab.rboy` must report 98 bytes, matching the spec.

`layout.pl` depends on no other compiler module: it works on the resolved fact symbols, whose storage is `set(Domain)` or `pool`. `memory_table/3` gives the rows of the report, system types first and then user types in declaration order.

### Cost (`cost.pl`)

- Compute s\_i and m\_i for each level, heads first and then guard queries in written order, as defined in the spec’s Compilation section. Report the cost per rule, per phase and per frame.
- Fail when a frame exceeds `--cost-limit`, by default 160000 / fps checks (see Budgets under Open decisions).
- `ruleboy report` prints the memory table, then the cost of every phase and rule. `check`, `report` and later `build` all report the store budget and cost limit as errors; the messages list bytes per type and checks per rule, biggest first.
- Golden tests: the spec’s Rule code example (`input:1`, `game(playing), pressed(left), -player(X, Y) => not wall(X - 1, Y) | …`) costs 9 (1 + 6 + 1 + 1), and the `move_left` rule from the spec’s Rules section, which has no `game` head, costs 8 (6 + 1 + 1).

### IR (`ir.pl`)

Each rule becomes `plan(RuleId, Levels, Guard, Body)`:

- `Levels` holds one `scan(Type, Access, Tests, Binds)` per head, in written order. `Access` is `pool`, `set_point` (all fields fixed: one bit test) or `set_range` (loop over the unfixed fields). `Tests` are the equality checks for constants and already-bound variables.
- `Guard` is a tree of comparisons, `not`, `or`, groups, queries and `count`.
- `Body` is a list of `insert(Type, Exprs)` and `action(Name, Exprs)`.
- `Removed` records which levels are removed heads. After a firing that removes the fact at level k, control continues at level k’s next candidate.

### C output (`codegen.pl`)

- One `static void step_<phase>(void)` per phase, which runs that phase’s rules in source order.
- Head levels become nested `for` loops. A removal at level k jumps to a label at the end of level k’s loop body, so no deeper level runs on a removed fact.
- The rule's own guard is written inline inside the head loops, so the variables its queries and `V = e` conditions bind are in scope for the body; when it has a query, the firing ends with a `goto` past the query loops, so only the first solution fires. Every nested group (in brackets, `not`, `or`, a body expression) becomes a small `static bool` helper that loops over its queries and returns at the first solution. `not` negates the helper’s result; `count` loops without stopping early. `V = e` becomes an `int32_t` local, or just its evaluation if nothing uses V.
- Per-type generated functions: `T_readable(i)`, `T_insert(…)`, `T_remove(i)`, `T_has(…)` for queries, and `T_commit()`. Generating these per type avoids a generic runtime with `void*` records.
- Arithmetic uses `int32_t` locals. The helpers `rb_add`, `rb_sub` and `rb_mul` wrap `__builtin_*_overflow` and set the error flag. `rb_div` and `rb_rem` return 0 when dividing by zero and set the flag. `rb_sat(v, lo, hi)` saturates a value on insertion.
- `rb_commit_all()` calls each type’s commit in declaration order. After the last phase, `rb_clear_events()` empties the system event types.
- `run_start()` and `run_restart()` run the built-in phases like any other phase: add the flags, step, commit, clear the flags. `setup()` calls both; `loop()` calls `run_restart()` after a frame in which a rule called `restart`.
- Each rule function starts with a comment naming the rule and its `.rboy` line. (`#line` directives were considered, but they make errors in the generated code itself harder to find.)
- Every expression is evaluated into `int32_t` temporaries in written order, because C leaves the order of a call's arguments unspecified, and random numbers and error lines depend on it.
- A firing can only remove facts of its own removed heads (an `-all{…}` type cannot appear in another head), so before each candidate a loop re-checks only the outer levels that are removed heads, and stops if one is gone.
- **Commit** (`rb_commit`): for each type in dump order, apply the key check to the born facts in canonical order and turn those that pass into live ones. Input events and flags are never born.

### Main loop

Power-on and each frame follow the spec's Operational semantics step by step. Each `run_<phase>()` adds the phase's flags, runs its step, commits, clears its flags and (with tracing) writes the dump block. The code for `coin_grab`:

```
void rb_power_on(void) {
  run_start();
  run_restart();
}

void rb_run_frame(uint8_t buttons) {
  rb_buttons(buttons);              // pressed, released and held masks
  for (uint8_t b = 0; b < RB_BUTTONS; b++) if ((rb_pressed_mask >> b) & 1) st_pressed_add(b);
  for (uint8_t b = 0; b < RB_BUTTONS; b++) if ((rb_released_mask >> b) & 1) st_released_add(b);
  for (uint8_t b = 0; b < RB_BUTTONS; b++) if ((rb_held_mask >> b) & 1) st_held_add(b);
  rb_invert_req = 0;                // `invert` lasts one frame
#if RB_SONGS
  rb_song_req = 0;                  // and so does `song`
#endif
  rb_plat_clear();
  run_input();                      // one call per declared phase
  run_ghosts();
  run_collide();
  run_draw();
  st_pressed_clear();
  st_released_clear();
  st_held_clear();
#if RB_SONGS
  rb_plat_song(rb_song_req);        // the last `song` of the frame, or 0
#endif
  rb_plat_display(rb_invert_req);   // set by the action `invert`
  rb_frames++;
  if (rb_restart_req) {
    rb_restart_req = 0;             // cleared first: a restart asked for during
    run_restart();                  // restart runs after the next frame
  }
}

#ifdef ARDUINO
void setup() {
  rb_plat_init(rb_fps);
  rb_seed(rb_plat_seed());
  rb_power_on();
}

void loop() {
#if RB_SONGS
  rb_plat_song_poll();              // pick the song up again after a sound
#endif
  if (!rb_plat_frame_ready()) return;
  rb_run_frame(rb_plat_buttons());
}
#endif
```

The headless and web platforms call `rb_power_on` and `rb_run_frame` themselves, with buttons from the input script or the keyboard.

```
// guard helper for: ghost(GX, GY), abs(GX - X) + abs(GY - Y) < 2
static bool g_draw_4(int32_t X, int32_t Y) {
  for (uint8_t i = 0; i < GHOST_CAP; i++) {
    if (!ghost_readable(i)) continue;
    int32_t GX = ghost[i].x, GY = ghost[i].y;
    if (rb_abs(rb_sub(GX, X)) + rb_abs(rb_sub(GY, Y)) < 2) return true;
  }
  return false;
}
```

### Assets (in `codegen.pl`)

- **Sprites:** stored in the Arduboy2 `Sprites` format: width, height, then one byte per column per 8-pixel page, least significant bit at the top. All of an animated sprite’s frames go in one array, and `draw` passes the frame index (`frame` / p) mod n to `Sprites::drawSelfMasked`.
- **Sounds:** an ArduboyTones `uint16_t` array of frequency/duration pairs ending with `TONES_END`, with frequency 0 as a rest. Note names, rests and drums are turned into pairs by `notes.pl` while resolving; a drum is a fixed burst of 1–2 ms tones (a falling sweep for `kick`; for `hat`, 10 tones of 1 ms over 5–10 kHz) cut or padded with a rest to the note's length. Pairs of 0 ms are left out, because ArduboyTones plays a 0 ms tone forever. Pitches stay in 16…32767 Hz: ArduboyTones reads bit 15 as "high volume", and its timer can't time lower pitches.
- **Grids and lists:** a PROGMEM list of `(type id, x, y)` triples (or `(type id, x)`) in row-major order, inserted one by one.
- **Strings:** PROGMEM, printed with the `F()` macro.
- **Font:** only the glyphs of the characters the game can print, from Arduboy2's `font5x7`, which the compiler carries (`embedded.pl`): the bytes of every `text` string except `\n` and `\r`, plus `0`–`9` and `-` when the game uses `number`. `rb_glyph_codes` lists them in ascending order, `rb_glyphs` has 5 bytes for each, and `rb_text.h` finds a character by binary search. A game carries 20–50 glyphs, about 150–300 bytes, instead of the whole 1280-byte font; the pixels are the same. `build` stops if a game prints text and Arduboy2 is not in `.arduino/` (`make setup`). `tests/runtime/test_text.c` checks the lookup against the whole font.

## Runtime and platform layers

Generated code calls only the functions in `rb_platform.h`. Each platform implements them once; everything else is generated or shared.

### Shared code (`rb_common.c`)

- **Frame driver:** turns the platform’s button bitmask into `pressed`, `released` and `held` events by comparing it with the previous frame. This is done here, not per platform, so that every platform derives the events the same way.
- **PRNG:** xorshift16 with the shifts 7, 9, 8 (`x ^= x << 7; x ^= x >> 9; x ^= x << 8;`), seed never 0. `random(lo, hi)` is `lo + x % (hi - lo + 1)`. The interpreter implements the identical algorithm.
- Integer helpers, the error flag, the `frame` counter and the step counter.
- **Shapes** (`rb_touches`, `rb_onscreen`, `rb_offscreen`, in `rb_shapes.h`; `offscreen` asks whether the shape has a pixel in the part of its box that is on the screen): the generated code passes each shape as an `rb_shape`, the drawing action's kind and arguments (for `draw`, the sprite data and its current frame, from the sketch's `rb_sprite_shape`). Coordinates stay 32-bit: pixels past the whole numbers don't count (spec, Shapes), so bounding boxes are just cut to that range. Every kind tests one pixel in constant time, using closed forms checked against Arduboy2's loops (a line's pixel in each column is `ceil((i·dn − dm/2) / dm)` steps from its start; a disc holds (a, b) when a² + b² − max(a, b) < r²). For each pair of kinds, `rb_touches` walks only the cheaper shape inside the other's box: a fill or rect edge is a box test, a line against a bounded shape walks at most 511 steps, circles and sprites walk their own pixels, and two lines are halved, without recursion, while each half still reaches the other line. `ruleboy build` writes `RB_SH_KINDS` into `rb_config.h`, one bit per kind the game uses, so the code for the other kinds is left out: comparing sprites costs about 2 KB of flash, and all seven kinds about 7.7 KB. The interpreter's version is `interp/shapes.pl`, written separately in plain integers. `tests/runtime/test_shapes.c` compares `rb_touches`, `rb_onscreen` and the drawing of lines, rects and fills with pixels drawn by copies of Arduboy2's routines, and `tests/unit/test_shapes.pl` does the same for the interpreter.
- **Distances and angles** (`rb_dx`, `rb_dy`, `rb_angle`, `rb_distance`, `rb_manhattan`): integer-only, exactly as the spec defines them. The sine and tangent tables live in flash (`PROGMEM`, 182 and 360 bytes), and the same numbers are in `arith.pl`, which the interpreter uses; a unit test checks both against the spec's formulas. Sums that could overflow are done in 64 bits. 32-bit division and 64-bit arithmetic are slow on the AVR (each `dx` once cost about 80 µs), so `dx` and `dy` skip the `% 360` for an angle already in −360…359 and use a 16 × 16 multiply when the length fits 16 bits; `tests/runtime/test_trig.c` checks these shortcuts against the formula in 64 bits. `angle` finds its degree by binary search in the tangent table, and `distance` takes an integer square root. Steps that can overflow run in the same order as in `arith.pl`, so the error lines match. The linker drops whatever a game doesn't use. The sketch gives each sprite's size with `rb_sprite_w` and `rb_sprite_h`, so a sprite stored in a field works too.

### Platform interface (`rb_platform.h`)

| Group | Functions |
| --- | --- |
| Lifecycle | `rb_plat_init(fps)`, `rb_plat_frame_ready()`, `rb_plat_buttons()`, `rb_plat_seed()` |
| Screen | `rb_plat_clear()`, `rb_plat_display(invert)`, `rb_draw_sprite(img, frame, x, y)`, `rb_fill`, `rb_erase`, `rb_rect`, `rb_line`, `rb_pixel`, `rb_text(x, y, pstr)`, `rb_number(x, y, v)` |
| Sound | `rb_sound(tones)`, `rb_plat_song(tones or 0)`, `rb_plat_song_poll()` (the last two only with `RB_SONGS`) |
| Trace | `rb_trace_step(frame, phase)`, `rb_trace_rule(rule)`, `rb_trace_fire(rule)`, `rb_trace_begin(kind, name)`, `rb_trace_int(v)`, `rb_trace_name(s)`, `rb_trace_str(s)`, `rb_trace_end()`, `rb_trace_error(code, type, field)`, `rb_trace_step_end()` |

`rb_trace_rule` names the rule about to be tried, so a runner can say which rule an error came from; it is not part of the dump. Off the device, `PROGMEM` is defined as nothing and `pgm_read_*` as plain reads, so asset data compiles unchanged. On the device the trace functions are empty inlines, which the compiler removes.

### Arduboy (`platform_arduboy.cpp`)

- Uses `Arduboy2Base`, `Sprites` and `ArduboyTones`. Not `Arduboy2`: text has its own routine (`rb_text.h`), and `Arduboy2`'s `print` support (a virtual `write`) would keep its whole 1280-byte font in flash. The one difference a player sees is that `Arduboy2Base` doesn't show the unit name, if one is set, after the boot logo. A `--profile` build uses `Arduboy2`, to print the frame time.
- `setFrameRate(fps)` and `nextFrame()` pace the frames. Buttons come from `buttonsState()`.
- With `-DRB_DEBUG` (`ruleboy build --debug`), a set error flag blinks a 3×3 marker in the top-right corner.
- With `-DRB_PROFILE` (`ruleboy build --profile`), the top-left corner shows the longest frame so far in microseconds, from the frame tick to just before `display()`. Compare it with 1000000 / fps.
- Coordinates arrive as `int32_t` and are used exactly, however far off the screen (`rb_draw.h`, shared with the web). A line lights the pixels of the whole line, Arduboy2's `drawLine` with no clipping, but only its columns (or rows) on the screen are visited: the first one's position comes from the closed form, in 32-bit steps, then the walk goes on as `drawLine` does. So a line partly off the screen has exactly the pixels `touches` sees. `rect` is four fills one pixel thick, as `drawRect` is four lines.
- `fill` and `erase` write the screen buffer directly, one masked byte per column and page (`rb_fill.h`), because Arduboy2's `fillRect` draws pixel by pixel. `tests/runtime/test_fill.c` checks it against a pixel-by-pixel reference; `make difftest` runs it.
- `text` and `number` likewise write at most two masked bytes per character column (`rb_text.h`), with Arduboy2's own font (the glyphs the game uses, from `Arduboy2::font5x7`; see Assets) and exactly the pixels of `print` at its defaults. `tests/runtime/test_text.c` checks it against a copy of Arduboy2's `write`, `drawChar` and `drawPixel`.
- `invert` uses the display's own invert command (`arduboy.invert`), sent after `display()` and only when the setting changes from the frame before, so it costs no drawing time.
- Songs share ArduboyTones with sounds; there is one speaker and one timer. `rb_plat_song` remembers the song, its length and the `millis()` when it was first asked for (a new song resets them, and stops the old one if it is the one sounding). Whenever nothing is playing (`rb_plat_song_poll`, called by `loop()` between frames, so the gap is well under a millisecond, and again at the end of each frame), it finds where the clock says the song is with `rb_song.h`: less than 20 ms into a tone, it plays the array from that tone with `tones()`; further in, just the rest of that tone with `tone()`, and the next poll carries on. So a `sound`, which simply replaces whatever is playing, cuts the song off, and the song comes back in time. Nothing polls while audio is off. `RB_SONGS` in `rb_config.h` is 1 only when the game calls `song`, so other games carry none of this code. `tests/runtime/test_song.c` checks `rb_song.h`.
- Build options reach every file through `rb_config.h`, which `build` writes into the sketch folder.
- Trace calls are compiled out with their strings (`RB_T`), so names cost no flash on the device.

### Web (`platform_web.c`, `web_runner.html`)

`ruleboy web game.rboy` writes `out/game/game.html`, one self-contained page; `ruleboy run` also opens it in the browser. (An SDL desktop runner was planned first; a page needs nothing installed to play, is easy to share, and makes the store viewer easy to build.)

- The generated sketch, `rb_common.c` and `platform_web.c` are compiled by clang for `wasm32` with `-ffreestanding -nostdlib` and linked by `wasm-ld` (Homebrew `lld`). No Emscripten and no C library: `platform_web.c` supplies the few memory functions the compiler may call. The `.wasm` is embedded in the page as base64.
- The screen is a 1024-byte buffer in the Arduboy2 layout, drawn in C exactly as on the device, pixel for pixel: `rb_fill.h`, the fills, rects and whole Bresenham lines of `rb_draw.h`, `drawSelfMasked` sprites, and its 5×7 font in a 6×8 cell that also clears the unlit pixels. The glyphs come from the sketch, as on the device, taken from the pinned Arduboy2 library in `.arduino/` (`make setup`), and the page carries that library's BSD license text.
- JavaScript copies the buffer to a canvas scaled 6×, inverted when the export `rb_web_inverted()` says the frame called `invert` (difftest checks those frames against the interpreter's dump), paces frames at `fps`, maps the arrow keys to the D-pad, Z or A to the A button and X or S to B (a button is down while any of its keys is), and plays sounds as a WebAudio square wave from the same tone arrays. The song (the import `rb_plat_song`, once a frame) has its own oscillator, scheduled by its clock about 0.4 s ahead each frame and stopped at the end of what was scheduled, so it stops by itself if frames stop. While a sound plays, a gain node in front of the song is set to 0 for exactly the sound's length, so the song goes on unheard underneath, as on the device. Pause and mute stop the song; it comes back where its clock says.
- Built with `-DRB_TRACE`: the trace calls are WebAssembly imports, from which the page rebuilds the canonical dump lines. The side panel shows the last frame phase by phase as changes: each rule that removed or added facts (its source text, how many times it fired), then the facts it removed (`−`) and added (`+`). Rules that only draw are summed into one muted line per phase, and phases where nothing happened are left out. Below that, the store after the frame, grouped by type, with large groups folded and new facts marked; then every error line with its rule, phase and frame. Events (`pressed`, `released`, `held`) are shown as the frame's buttons, not as changes.
- Layout: the buttons in a column left of the screen, with a legend of the game keys under them (shown in full view too), the status line under the screen, and below them the source and the panel side by side (wrapping onto two rows in a narrow window).
- The program's source is highlighted by the compiler's own lexer and symbol table (`web_source.pl`), so a name is coloured by what it is (phase, fact type, action, function, constant, asset). Lines of rules that fired in the last frame are marked with a count; clicking a rule in the panel scrolls to it.
- Runner keys: P pauses, N advances one frame while paused, R restarts from power-on, T toggles a running log of the rules that changed something, M mutes, and F switches between the full view (only the screen, scaled to the window at 2:1) and the screen with the source and panels. The view is kept in `localStorage`; `?view=full` or `?view=panels` overrides it without changing it. In full view the page calls the export `rb_web_trace(0)`, which sets `rb_trace_on` so that every `RB_T(...)` is skipped: no dump, no panel work, no error log (the error flag still shows in the status line). Leaving full view turns it back on; difftest checks that switching it off changes nothing else.
- Frame pacing: the page measures the display's refresh period. When it is within 4% of a whole fraction of the game's frame time (60 fps on a 60 or 120 Hz display, say), it runs one game frame every k refreshes, so motion is even and the speed is off by at most 4%; otherwise it runs the frames due by the clock, at most 4 per refresh. Clock-only pacing made a 60 fps game on a 60 Hz display run two frames in one refresh and none in the next, often. The screen is drawn once per refresh, and the status line shows the display's rate and which mode is in use.

### Headless (`platform_headless.c`)

- Reads an input script, runs a fixed number of frames with a given seed, and writes the canonical dump (see the testing section) to stdout: `game script.txt [--seed N] [--frames N]`.
- Built with `-DRB_PLATFORM_HEADLESS -DRB_TRACE`. Each runtime file is wrapped in its platform's `#ifdef`, so the sketch folder can hold all of them.
- It has no screen; drawing actions are logged as trace lines instead of rendered.
- This build is what the differential tests run.

## Reference interpreter and testing

The interpreter executes the spec’s operational semantics directly. The headless build of the generated C must produce exactly the same dump for the same program, inputs and seed.

### Interpreter (`interp/interp.pl`)

- It reuses the front end (lexer through `check.pl`, plus `arith.pl`) and `layout.pl`, because layout decides canonical order. It starts from the checked program. It must not use `ir.pl` or `codegen.pl`; independence from the code generator is the point.
- It follows the spec section by section: power-on, frame, visibility, step, commit, restart. Code comments cite spec headings.
- **Store:** per type, a map from slot (pool) or value index (set) to fact, each marked live or born. New facts take the lowest free slot, and removed slots are free at once, as the spec requires.
- **Matching:** enumerate head tuples in canonical order with backtracking. After a removal, re-check readability before each further tuple. Groups use `once/1` over their conjunction; `count` uses `aggregate_all(count, …)`.
- **Integers:** SWI-Prolog’s `//` truncates toward zero (the default `integer_rounding_function`), and `rem` takes the sign of the dividend, matching C. Emulate 32-bit wrap with ((v + 2³¹) mod 2³²) − 2³¹ and set the error flag when it changes the value. Saturate on insertion.
- **PRNG:** the same xorshift16 as the runtime, with its state threaded through the run. `random(lo, hi)` evaluates lo and hi, advances the generator, then returns `rb_add(lo, rb_rem(x, rb_add(rb_sub(hi, lo), 1)))`, so every flag those helpers set is part of the result. `every(n)` is `rb_rem(frame, n) == 0`.

### Dump format

One block per step (every phase run, including `start` and `restart`), written after the phase has run: its step, its commit, and the clearing of its flags.

```
step 12 frame 3 phase collide
fire collide:2
action draw hero_pic 0 8 8
action sound blip
fact player 2 1
fact coin 7 1
error key_conflict coin
error saturate score n
```

- Order: rules fired, then actions, both in execution order; then facts by type (system types first, then declaration order) and in canonical order within each type; then errors in the order they happened.
- `step` counts steps from 0 across the whole run. `frame` is the frame count when the phase runs, without wrapping: power-on `start` and `restart` show 0, and a `restart` after frame f shows f + 1.
- `fire` gives the rule name (`phase:line` when unnamed).
- `action` gives the action name and its evaluated arguments, with values printed as for facts. `draw` prints the sprite, the animation frame index (0 for a sprite with one frame), then x and y. `text` prints x, y and the text as it is, to the end of the line.
- `fact` lines list every fact in the store once the phase has run, so a phase's flags never appear; input events appear until the last phase of their frame. Values are integers, `true`/`false`, or enum, sprite and sound names.
- `error` lines: `pool_full T` and `key_conflict T` for dropped insertions, `div_zero`, `overflow`, and `saturate T field` for a value saturated on insertion. Saturation does not set the error flag; it is listed so that both producers must agree on it.
- Names are printed as names, not ids.

### Input scripts

```
seed 4242
frames 600
R
R
-
RA
```

Each line after the header is one frame and lists the buttons held (`L R U D A B`, or `-` for none). `seed` is optional (default 1; `--seed` overrides it), and seed 0 is replaced by 1 because xorshift never leaves 0. `frames` is optional and defaults to the number of frame lines; frames beyond the last line hold no buttons. `gen_inputs.pl` writes random scripts with fixed seeds, holding each button state for several frames so that presses and releases both occur.

### Test layers

| Layer | What it checks | Where |
| --- | --- | --- |
| Unit | each compiler module (plunit) | `tests/unit/` |
| Parse golden | AST or syntax error for each input | `tests/parse/` |
| Check golden | exact message text, line and column | `tests/check/` |
| Layout and cost | example memory (98 bytes) and rule costs (9 for `input:1`, 8 for `move_left`), as in the spec | `tests/unit/` |
| Semantic corners | small programs whose expected dumps were checked by hand against the spec | `tests/diff/corners/` |
| Differential | interpreter vs headless C, 20 random scripts × 600 frames per program | `tests/diff/`, `examples/` |
| Device smoke | `arduino-cli compile` succeeds; flash and RAM within limits; manual run in Ardens | CI plus manual |
| Documents | the tutorial's and README's code blocks are excerpts of real programs; the spec's complete example is `coin_grab.rboy`; the tutorial steps and examples check without warnings | `tests/run_docs.pl` |

The semantic corner tests should cover at least:

- event visibility across phases, removal of events, and clearing at the end of the frame
- removal visible within a step
- the key check at commit, and a full pool
- slot reuse after removal
- saturation, division by zero and overflow
- `start` and `restart`, flags, and `-all{…}` with a grid in the same step
- the animation frame index
- guard groups with joins, `not` and `count`
- two rules competing to remove the same fact

Each program is also built for the web and its `.wasm` run under node (`tools/wasm_dump.mjs`, with the page's own `rb_trace.js`), so the page's dump is checked too; without node, clang or wasm-ld that build is skipped with a notice. `difftest.pl` stops at the first differing line and prints the step plus the dumps around it. Every bug it finds becomes a corner test.

## Toolchain and commands

**Install (macOS)**

```
brew install swi-prolog arduino-cli lld
make setup        # AVR core, plus Arduboy2 and ArduboyTones in .arduino/
```

The Makefile sets `ARDUINO_DIRECTORIES_USER` to the project’s `.arduino/`, so the Arduino libraries are pinned per project and nothing is installed in the user’s sketchbook. Device builds use `out/arduino-work/` as arduino-cli's build folder (its object files, and its own copies of the `.hex` and `.elf`). To call `arduino-cli` by hand with the same libraries, set `ARDUINO_DIRECTORIES_USER=$PWD/.arduino` first.

On Apple Silicon, the Arduino AVR toolchain still needs Rosetta 2 (`softwareupdate --install-rosetta`).

**Compiler CLI**

```
swipl compiler/ruleboy.pl check  game.rboy                 # errors and warnings only
swipl compiler/ruleboy.pl report game.rboy                 # memory table and cost per rule
swipl compiler/ruleboy.pl build  game.rboy -o out/         # writes out/game/game.ino + runtime
swipl compiler/ruleboy.pl web    game.rboy -o out/         # writes out/game/game.html (web runner)
swipl compiler/ruleboy.pl run    game.rboy                 # writes the page and opens it in a browser
swipl compiler/ruleboy.pl interp game.rboy --inputs s.txt  # interpreter dump to stdout
```

Options: `--store-budget N` (default 1000), `--cost-limit N` (default 160000 / fps), `--seed N`, `-o DIR` (build output, default `out`), `--debug` (build: error marker), `--profile` (build: worst frame time on screen).

**Device**

```
swipl compiler/ruleboy.pl upload game.rboy                 # build, compile and send it to the Arduboy
swipl compiler/ruleboy.pl upload game.rboy --port /dev/cu.usbmodem1101
swipl compiler/ruleboy.pl hex    game.rboy                 # build and compile only: out/game/build/game.ino.hex
swipl compiler/ruleboy.pl hex    game.rboy --sizes         # and where the flash goes
```

`--sizes` (for `hex` and `upload`) runs `avr-nm -C -S -l` on the compiled `.elf`. `avr-nm` comes with arduino-cli's AVR compiler, whose folder `arduino-cli compile --show-properties` gives as `compiler.path`. `flash.pl`, which is pure and has unit tests, reads the output: every function and table in flash with its size (types `t`, `w` and `v`, plus `d`, whose starting values live in flash), aliases counted once. It sorts them into groups by name and source file: the game's rules (`main`, into which link-time optimisation folds the phases and most rules, and anything from the `.ino`), sprites (`spr_`), sounds (`snd_`), `text` strings (`str_`), grid and list tables (`plR_N`), Ruleboy's runtime (`rb_*`), the font, Arduboy2, ArduboyTones, the Arduino core (USB, timers), and the C library. What no symbol covers (the interrupt table, padding) is the total from arduino-cli minus the sum. Each group lists its five biggest pieces.

`device.pl` runs `arduino-cli` for both. If `ARDUINO_DIRECTORIES_USER` is not set, it sets it to the project's `.arduino/` when that folder holds the libraries: first the one next to the compiler's sources (recorded at load time, so the standalone compiler finds the folder it was built in), then one in the current folder. Otherwise the libraries are those of the user's Arduino installation. The AVR core is always arduino-cli's own.

- First it checks for `arduino-cli`, the `arduino:avr` core and the Arduboy2 and ArduboyTones libraries, and for each one missing says the command that installs it (the libraries at the versions `make setup` pins).
- It compiles with `--build-path OUT/arduino-work/NAME` and `--output-dir OUT/NAME/build`, and reports the flash and RAM the game uses, from arduino-cli's output. A game too big for the flash, and a Mac without Rosetta (the AVR tools are Intel binaries), get their own messages; any other compile failure is a bug in Ruleboy and shows arduino-cli's output.
- Without `--port`, it reads `arduino-cli board list --json` and takes the serial port where arduino-cli recognises a Leonardo or Micro, or whose USB ids are Arduino's Leonardo or Micro ids (running a game, or in the bootloader). No such port, or more than one, is reported. The upload itself is arduino-cli's: it resets the board into the bootloader at 1200 baud and sends the `.hex`.
- If the upload fails, the advice is Arduboy2's recovery: hold UP while switching on, which keeps the game from starting (and from disabling USB).
- *Still to confirm on hardware:* `upload` has not yet sent a game to a real Arduboy. Checked so far: the tool, core and library checks, the size report, the "no Arduboy" message, and a failed upload to a wrong port.

The `.hex` file (the one without `with_bootloader` in its name) also loads directly into Ardens.

**Web:** `web` and `run` compile the generated sketch with `-DRB_PLATFORM_WEB -DRB_TRACE` for `wasm32` (clang plus `wasm-ld` from Homebrew `lld`) and embed it in the page. The font's glyphs are in the generated sketch, as on the device (see Assets); the page carries Arduboy2's license text. The headless build uses `-DRB_PLATFORM_HEADLESS` and the host's `cc`.

**Make targets**

| Target | Runs |
| --- | --- |
| `make test` | plunit plus parse, check, and layout/cost golden tests |
| `make difftest` | semantic corners plus the differential tests, headless and web builds |
| `make device` | `arduino-cli compile` for the hand-written sketch and every example; hex files in `out/device/NAME/` |
| `make grammar` | the tree-sitter grammar: regenerate, test, parse every `.rboy` |
| `make dist` | the standalone compiler `ruleboy`, then `tools/dist_test.sh` (below) |
| `make site` | the website's game page, `site/play/star_catch.html`, from tutorial step 5 |

**Website (`site/`).** Plain files, published to https://z5h.github.io/ruleboy/ by `.github/workflows/pages.yml` (GitHub Pages, source "GitHub Actions") on every push to `main` that touches `site/`. Nothing is built on GitHub: the game page is made locally by `make site` and committed, because building it needs clang, `wasm-ld` and the Arduboy2 font. So rerun `make site` after changing tutorial step 5 or the web runner. `tests/run_docs.pl` checks that the code sample in `index.html` is still lines of a tutorial step or example.

**Standalone compiler (`make dist`).** `ruleboy` is one file, used as `ruleboy check game.rboy` and so on; run alone it lists the commands. It needs SWI-Prolog installed; `web` and `run` also need clang and `lld`, and `hex` and `upload` need `arduino-cli` with the AVR core and the Arduboy libraries. Each command says how to install what it is missing.

- It is a saved state (`swipl -o ruleboy -c`): a three-line shell script that runs SWI-Prolog, followed by a zip of the compiled program. SWI-Prolog's own script names the `swipl` of the build machine by its full path; `tools/dist_header.pl` rewrites it to run the `swipl` on the PATH (or `$SWIPL`), padded to the same length because the zip's offsets count from the start of the file. A `--stand_alone` build would not help: it still links SWI-Prolog's library, from `/Library/Frameworks` only.
- A saved state holds compiled code, which other SWI-Prolog versions may refuse to load (it is built with 11.1 today). After an SWI-Prolog upgrade, run `make dist` again.
- It reads no files of its own while it runs. `embedded.pl` reads the runtime files, the web runner's template and script, and Arduboy2's font and license when the compiler is loaded, and keeps them as facts, which the saved state carries. So `make setup` must have run before `make dist`.
- `tools/dist_test.sh` builds a compiler from a copy of the sources, deletes the copy, and runs `check`, `report`, `interp` and `web` on every example with it and with `swipl compiler/ruleboy.pl`. The output, sketch folders and web pages must be the same, byte for byte.

## Milestones

Build in this order. Each milestone ends with tests passing and a working command, so every step can be checked before the next begins.

- [ ] **M0 Toolchain.** Repo skeleton, `CLAUDE.md`, the Makefile, and a hand-written Arduboy sketch that compiles with `arduino-cli` and runs in Ardens.
  - Done when: `make device` builds the hand-written sketch.
- [x] **M1 Lexer and parser.** Tokens with positions, the deterministic parser, AST terms, syntax errors.
  - Done when: `coin_grab.rboy` and the spec’s snippets parse, and the parse golden tests pass, including error positions.
- [x] **M2 Resolution and checks.** Symbol table, enum typing, scopes, types, and the spec’s errors and warnings, with all message texts in `messages.pl`.
  - Done when: `ruleboy check` is clean on the example, and one check golden test exists per error and warning.
- [x] **M3 Layout and cost.** Storage decisions, the memory table, the cost model, `ruleboy report`.
  - Done when: the example reports 100 bytes (124 with the original event model), the spec’s `input:1` rule costs 9 and `move_left` costs 8.
- [x] **M4 Reference interpreter.** Spec semantics, the dump format, input scripts, `ruleboy interp`.
  - Done when: the semantic corner tests pass, with expected dumps verified by hand against the spec.
- [x] **M5 Code generation, headless.** IR, C output, the shared runtime, the headless platform.
  - Done when: `make difftest` passes on the corner tests and on `coin_grab` with 20 random scripts.
- [x] **M6 Device.** The Arduboy platform: sprites, text, sound, buttons, the debug error marker.
  - Done when: `coin_grab` plays correctly in Ardens, its RAM and flash are recorded, and the store budget and cost limit are calibrated.
- [x] **M7 Web runner.** WebAssembly platform and a single-page runner with pause, step, store viewer and trace; `ruleboy web` and `ruleboy run`.
  - Done when: `coin_grab` plays in a browser with the same behaviour as in Ardens, and the page's dump matches the headless build on the difftest scripts.
- [ ] **M8 Polish.** Review message wording with a child, write two or three more example games, and `make dist`.

M4 comes before M5 on purpose. Once the oracle exists, every code generator bug shows up as a dump difference, not as a puzzling game on the device.

## Working with Claude Code

Put the exported spec and this plan in `docs/`, and start the repository with this `CLAUDE.md`. Work one milestone per session, and ask for the milestone’s “done when” check at the end.

```markdown
# Ruleboy

A rule language for Arduboy games, compiled by SWI-Prolog to C++.

## Sources of truth
- docs/spec.md defines the language. docs/implementation.md defines the build.
- If the spec is ambiguous or seems wrong, stop and ask. Do not guess;
  record the question under "Open questions" in docs/spec.md.

## Commands
- make test       unit + golden tests (run before every commit)
- make difftest   interpreter vs generated C
- make device     arduino-cli compile of all examples
- swipl compiler/ruleboy.pl <check|report|build|run|interp> file.rboy

## Rules
- interp/ must not import compiler/ir.pl or compiler/codegen.pl.
  It may use the front end and layout.pl only.
- Generated C: fixed arrays, nested loops, no malloc, no C++ STL.
- All user-facing text lives in compiler/messages.pl. One plain sentence a
  child can act on, with file:line:col.
- Every bug fix adds a test: a golden test for compiler bugs, a semantic
  corner test for runtime differences.
- Keep the dump format stable; change it only together with both producers.
- Prolog style: no global mutable state (no assert/retract) in compiler
  passes; thread state through arguments. Errors are collected, not thrown,
  after parsing.
```

## Open decisions

- **Budgets (measured in M6).** The defaults come from the device build of `coin_grab` (Arduboy2 6.0.0, ArduboyTones 1.0.3, avr-gcc 7.3):
  - *RAM.* A program with a 28-byte store uses 1244 bytes of globals, so Arduboy2, ArduboyTones and the runtime take 1216 of the 2560 bytes. `-fstack-usage` gives frames of at most 30 bytes in generated code and about 90 bytes for the deepest library chain (printing a number); with a USB interrupt and return addresses, the worst case is about 230 bytes. The default store budget, 1000 bytes, leaves about 344 bytes of stack.
  - *Cycles.* Counted in the disassembly: a bit test (live or born) is about 30 cycles with its call, using a mask table in flash because AVR shifts by a variable amount one bit at a time; a pool candidate costs about 35 cycles and a set scan candidate about 50 (16-bit index arithmetic). The default cost limit lets matching use half of each frame at 50 cycles per check: 8000000 / fps / 50 = 160000 / fps checks.
  - *Still to confirm on hardware:* `ruleboy build --profile` shows the longest frame in microseconds. If the cost limit proves too loose or tight, change the constant in `ruleboy.pl` and in the spec.
  - *coin_grab:* store 100 bytes; flash 15652 bytes (54%); globals 1324 bytes (51%); frame cost 428 of 5333 at 30 fps. Plays correctly in Ardens. The `--profile` build typically shows 22888 µs of the 33333 µs frame; matching accounts for only about 1.3 ms of that, and the estimated cause is drawing about 70 walls with `fill`, which Arduboy2 draws pixel by pixel. Drawing is not part of the cost model. `fill` now writes whole bytes (`rb_fill.h`; flash 15754 bytes), and the reading dropped below 9000 µs, rising to 12232 µs on the "You win!" screen. Text is now the largest cost (Arduboy2 draws it pixel by pixel, an estimated 200 µs a character); M8 added a byte-wise text routine (`rb_text.h`; flash 16122 bytes): the reading dropped to 7284 µs on most frames and 8836 µs on the "You win!" screen.
- **Board package.** Generic `arduino:avr:leonardo` works for the original Arduboy. The community Arduboy board package would be needed for Arduboy FX flash features.
- **Faster edit loop.** The interpreter could drive the web page directly, skipping the C compile. Iteration would be quicker, but the interpreter would then be both oracle and product, which weakens the differential tests.
- **Parser error recovery.** Version 1 reports only the first syntax error. Recovering at `.` to report several is a later improvement.
- **Editor support.** Children read their program in the web runner, which the compiler highlights itself (`web_source.pl`). For editors there is a tree-sitter grammar, `editors/tree-sitter-ruleboy/`, used by Helix and its forks; Neovim and Zed use tree-sitter too.
  - It follows the spec's EBNF and only highlights; the compiler's parser stays the definition. `make grammar` regenerates `src/parser.c` (committed, since editors build from it), runs its corpus and highlight tests, and parses every `.rboy` file in the repository: a file that `ruleboy check` accepts must parse without errors. The compiler's parser deliberately accepts a little more (a rule with no heads, a string in a guard) so the checker can explain the mistake; tree-sitter may reject those.
  - Without symbols, tree-sitter cannot tell a constant from an enum value or a zero-field query, so a bare name used as a value is one colour. Calls are built-ins by name, and otherwise fact types.
  - No two highlight patterns match the same node, because editors disagree on which one wins.
  - VS Code would need a TextMate grammar; not written yet.
- **Language server and formatter (later).** Both should reuse this compiler’s lexer, parser, resolve and check passes, not reimplement them. Not needed yet, but these choices keep the door open, and each is a known gap to close before that work starts:
  - *Pure front end.* Passes take terms and return terms and messages, with no I/O or global state, so a long-running server can call them on every edit. (Already a CLAUDE.md rule.)
  - *Ranges, not just points.* Nodes carry a start `pos(L, C)`. Diagnostics, hover and go-to-definition need the end too; add end positions to tokens and nodes when the server is built.
  - *Comments.* The lexer drops comments. A formatter must keep them, so the lexer will need an option to emit comment tokens and the parser to attach them to the nearest declaration or rule.
  - *Original spelling.* Tokens store decoded values (`0x2A` becomes 42, escapes are decoded). A formatter that preserves the author’s spelling needs the raw source text of each token as well.
  - *Error recovery.* The parser stops at the first syntax error. A server wants every error plus a partial AST, so recovery at each `.` (see Parser error recovery) becomes required.
  - *Messages map to diagnostics.* `msg(Severity, Code, Pos, Args)` with the text from `messages.pl` maps directly onto an LSP diagnostic, so keep all text there.
- **Distribution.** A standalone saved state is enough for home use (`make dist`). It still needs SWI-Prolog installed, best the version that built it; a fully self-contained binary would need SWI-Prolog linked in statically. A browser IDE running SWI-Prolog in WebAssembly is possible later, but turning C into a `.hex` would still need a server or a local toolchain.
