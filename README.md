# Ruleboy

A small rule language for making games on the [Arduboy](https://www.arduboy.com/), a credit-card-sized game console.

**[Website](https://z5h.github.io/ruleboy/)** · **[Play Star catch in your browser](https://z5h.github.io/ruleboy/play/star_catch.html)**

## Bottom line up front

*This section is a quick summary for technical readers. If any term is unfamiliar, just skip to [the plain-language explanation](#what-is-it-in-plain-words) below.*

- **Language.** Programs are CHR-style multi-headed rules over a store of typed facts: `H1, …, Hn => Guard | Body.` A `-` on a head removes the matched fact; other heads are kept (simplification, simpagation and propagation in one form). Matching is committed-choice. Guards combine comparisons, existential queries over the store (with joins, `not`, `or` and `count`), named intermediate values, and built-in functions, including pixel-exact bounds and overlap tests between drawing primitives used as shapes (sprites, lines, rectangles, circles) and integer-exact geometry (compass-degree steps and angles, distances). There are no logic variables, no unification beyond pattern matching, and no general recursion.
- **Execution model.** Not a fixpoint. Each frame runs a fixed list of phases, and each phase is a single step over a snapshot of the store: removals are visible immediately, insertions only from the next phase. So every frame terminates, a rule can't retrigger itself, no propagation history is needed, and `not`/`count` have a deterministic meaning. Rule order within a phase decides conflicts. Input arrives as events that last one frame; phase-scoped flags give once-per-phase rules. The model is closer to Dedalus or Ceptre than to classic CHR.
- **Types and storage.** Values are small integers (each field has a range, such as `0..15`, that fits in 16 bits), enums, `bool`, and sprite and sound names. Every fact type has a static capacity (`cap N`, with `cap 1` for a singleton, or a `key` that covers every field), and the compiler chooses its storage: a bitset over the field domain, or a fixed pool of records. A memory budget and a worst-case matching cost per frame (from capacities and key-fixed fields) are checked at compile time, so a game that compiles fits the ATmega32U4: 2.5 KB of RAM and a fixed frame time.
- **Implementation.** A compiler in SWI-Prolog emits plain C++: one nested loop per head, fixed arrays, no heap. It builds with the Arduino toolchain against Arduboy2. The same generated code also compiles to WebAssembly for a single-page browser runner with a trace panel. An independent reference interpreter, also in Prolog, executes the spec's semantics, and differential tests compare its dumps with the generated code's, on the headless and WebAssembly builds alike. There is also a tree-sitter grammar for editors, and a standalone compiler binary.

```ruleboy
  game(playing), held(left),  -basket(X) => onscreen(draw(basket_pic, X - 2, 60)) | basket(X - 2).
```

*When the game is playing and left is held, replace the basket at X with one at X − 2, as long as the basket's picture still fits on the screen there.*

## What is it, in plain words?

A video game is a picture that changes many times a second. Each picture is a **frame**. Between two frames, the game works out what's different: the player pressed left, so the player moves; a ghost reached the player, so the game is over.

Most programming languages describe this as a list of instructions to carry out in order: check this button, add one to that number, go back and repeat. Ruleboy describes it differently, with two ingredients:

- **Facts** are small true statements about the game right now: *the player is at (3, 1)*, *there's a coin at (7, 1)*, *the score is 2*. All the facts together are the whole game. Nothing else is remembered.
- **Rules** say how facts change: *when the player is on a coin, remove the coin and add one to the score.*

You never say *when* a rule should run. Every frame, Ruleboy looks at all the facts, and every rule whose facts are there runs on its own. A rule can run once for each match: if there are five coins on the screen, the rule that draws a coin runs five times. You don't write loops; matching does the work.

To keep this predictable, each frame is split into a few **phases** that you name and put in order, for example *read the buttons*, *move*, *check collisions*, *draw*. In each phase, every rule gets one look at the facts. Anything a rule adds becomes visible in the next phase. So a game can never get stuck in a loop, and given the same buttons and the same random numbers, it always does exactly the same thing.

**If you've programmed before,** the change to get used to is that there are no variables to update and no `if` statements in order. You describe what's true and what changes, and the order of phases and rules decides who goes first. Programmers who know Prolog or CHR (Constraint Handling Rules) will recognise the rule form. The difference is that Ruleboy doesn't keep applying rules until nothing changes: it applies them once per phase, which suits a game that has to draw a new picture every 30th of a second.

**Why a new language for this?** The Arduboy is tiny: 2.5 kilobytes of memory, less than a millionth of a laptop's. Ruleboy knows every fact type's size in advance, so it can tell you, before you play, whether your game fits and whether it's fast enough. And because the whole game is facts, a browser can show you every fact, and every rule that ran, frame by frame, which makes it much easier to see why a game does what it does.

## Try it

On a Mac (other systems need the same tools from their own package managers), from this folder:

```
xcode-select --install   # clang, if you don't have it yet
brew install swi-prolog arduino-cli lld
make setup        # the Arduino AVR core, and the Arduboy libraries in .arduino/
make dist         # the compiler as one file, ./ruleboy
./ruleboy run examples/coin_grab.rboy
```

`run` opens the game in your browser, from the page it writes, `out/coin_grab/coin_grab.html`. Use the arrow keys, Z or A for the A button, and X or S for B. P pauses, N steps one frame, R starts again as if the Arduboy had just been switched on, and F shows only the game, as large as the window allows.

`./ruleboy` still needs SWI-Prolog installed, and it uses the Arduboy libraries from this folder's `.arduino/`, so keep the folder. Copy `ruleboy` into a folder on your PATH (such as `~/.local/bin`) to type just `ruleboy` anywhere; the [tutorial](docs/getting-started.md) does. Without `make dist`, run the compiler straight from its sources: `swipl compiler/ruleboy.pl run examples/coin_grab.rboy`.

Other commands: `check` (look for mistakes), `report` (memory and time each rule may take), `build` (the Arduino sketch), `hex` (the compiled game, which the [Ardens](https://github.com/tiberiusbrown/Ardens) emulator can play), and `upload` (put it on an Arduboy plugged in over USB). [Commands](docs/commands.md) explains them all, with their options and the web page's keys.

## Documentation

| Document | For |
| --- | --- |
| [Getting started](docs/getting-started.md) | Learning Ruleboy by building a small game, step by step |
| [Commands](docs/commands.md) | Every `ruleboy` command and option, and the web page's keys and panels |
| [Language specification](docs/spec.md) | Every part of the language, exactly |
| [Project layout](docs/project-layout.md) | Finding your way around the code: every folder and file, and what it does |
| [Implementation plan](docs/implementation.md) | How the compiler, runtime and tests are built, and why |
| [Editor support](editors/tree-sitter-ruleboy/README.md) | Syntax highlighting in Helix and similar editors |

## Status

Ruleboy works end to end: the compiler, the browser runner and the Arduboy build. Three example games and the tutorial game are tested on every change. It is still young: the language may change, and the error messages are still being reviewed with children. `upload` has not yet been tried on a real Arduboy; the games have been played in the Ardens emulator.

## License

Ruleboy is under the BSD 3-Clause license: see [LICENSE](LICENSE). The web runner draws text with the Arduboy2 library's font, under that library's own BSD license, which each web page includes.
