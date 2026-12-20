# Ruleboy language specification

Dec 19, 2026 · @Mark

## Overview

Ruleboy is a small rule language for simple Arduboy games. A game’s state is a set of typed facts. Each frame runs a fixed sequence of phases, and in each phase CHR-style rules remove and add facts. Programs compile to C++ with all storage sized at compile time.

```
state player(x: 0..15, y: 0..6) key().

phase input:
  pressed(left), -player(X, Y) => not wall(X - 1, Y) | player(X - 1, Y).
```

Read aloud: when left is pressed and there is no wall to the left, replace the player with one a tile further left.

**Goals**

- Learnable by children: one idea (facts and rules); no loops, pointers or explicit control flow.
- Predictable: deterministic, every frame terminates, and no rule can retrigger itself.
- Fits the ATmega32U4 (2.5 KB RAM, of which the screen buffer takes 1 KB; 32 KB flash): no heap.
- Inspectable: a desktop runner, built from the same generated code, shows the facts and the rules that fired in each phase.

**Non-goals:** fast or large games, general computation, logic variables, constraint solving, floating point.

**Relation to CHR.** Ruleboy keeps CHR’s multi-headed rules and committed-choice matching, written in a single rule form in which `-` marks the heads a rule removes. It changes the execution model: each phase is one step over the facts present when the phase starts, and facts added in a phase become visible only in the next phase. CHR instead runs rules to a fixpoint. The change guarantees termination, gives `not` and `count` a deterministic meaning, and removes the need for a propagation history. The model is closer to Dedalus and Ceptre than to CHR.

**Terms.** A *fact* is an instance of a *fact type* (CHR: a constraint). The *store* is the multiset of live facts. A *state* fact persists until a rule removes it. An *event* is a built-in fact the system adds at the start of each frame (the buttons and `started`, Built-ins). Rules may consume events but never add them, and every event left at the end of the frame is cleared.

## Lexical structure

Source files are UTF-8 with the extension `.rboy`. Identifiers and keywords are ASCII.

- **Comments** run from `#` to the end of the line.
- **Names** start with a lowercase letter: `[a-z][A-Za-z0-9_]*`. They name fact types, fields, enums and enum values, constants, sprites, sounds, maps, phases, rules and built-ins.
- **Variables** start with an uppercase letter: `[A-Z][A-Za-z0-9_]*`. A lone `_` is the anonymous variable; each `_` is distinct.
- **Integers:** decimal `42`, hexadecimal `0x2A`, binary `0b101010`. There are no negative literals; `-` is an operator.
- **Characters:** one character in single quotes, `'#'`, used only in map legends.
- **Strings:** `"..."`, used only in sprite and map rows and as the text argument of `text`.
- **Escapes.** Characters and strings use SWI-Prolog’s quoted-text escapes: `\n \t \\ \' \"`, `\xHH\`, octal `\NNN\`, `\uXXXX` and the rest of SWI-Prolog’s list. A quote can also be doubled: `''''` and `'\''` are both the quote character, and `"say ""hi"""` contains quotes. Quoted text must end on the line where it starts, so a backslash before a line break is not allowed.
- **Keywords** (reserved): `art bool cap const count enum false fps i8 i16 init keep key map not or phase phases sound sprite state true u8 u16`. The one exception: `sound` is also the name of the `sound(s)` action, so it may start a body item.
- **Operators and punctuation:** `=> | @ -> .. , . : = ( ) { } [ ] + - * / % == != < <= > >=`. A `-` directly before a head marks that head as removed; elsewhere `-` is subtraction or negation.
- Every declaration, rule and initial fact ends with `.`.

## Types, values and expressions

All values are small integers or named values; there are no floats, strings or compound terms in facts.

| Type | Values | Storage |
| --- | --- | --- |
| `i8`, `u8` | −128…127, 0…255 | 1 byte |
| `i16`, `u16` | −32768…32767, 0…65535 | 2 bytes |
| `lo..hi` (range) | lo…hi; each bound is a whole number or a named constant, optionally negated, within i16 | smallest of the above that fits |
| `bool` | `true`, `false` | 1 byte |
| enum | its declared values (≤ 256) | 1 byte |
| `sprite`, `sound` | declared sprite or sound names | 1 byte |

**Arithmetic.** Integer expressions are evaluated as signed 32-bit integers; the compiler may use narrower C types where it can prove the range fits. `/` truncates toward zero; `%` takes the sign of the dividend. Division or remainder by zero yields 0 and sets the error flag. 32-bit overflow wraps and sets the error flag.

**Storing.** A value stored into a field is saturated to the field’s range: `u8` gets 0…255, `0..15` gets 0…15. The runner reports each saturation as a warning.

**Comparisons** `== != < <= > >=` compare exact integer values, so mixing `i8` and `u8` is safe. Enums, `sprite` and `sound` support only `==` and `!=`, with both sides of the same type. There is no conversion between integers, `bool` and enums.

**Boolean operators.** `,` is the only conjunction (*and*); `or` and `not` are the other operators. All evaluate left to right with short-circuiting. Because `,` binds more loosely than `or`, write `(A, B) or C` for “A and B, or C”.

**Queries** read the store and may appear in any rule expression:

- `f(a1, …, an)`, where `f` is a fact type, is `true` if a readable fact of type `f` matches. Each argument is an expression (compared for equality), `_`, or a variable not yet bound. Such a variable is *local*: it takes its value from the matching fact. A zero-field type is written bare: `got_coin`.
- **Groups.** In a guard, and inside parentheses, `,` means *and* and forms a *group*. A local variable bound by a query may be used in any later condition of its group. The group is true if some values of its local variables make every condition true. Evaluation runs left to right and stops at the first solution, so a rule fires once however many solutions exist. Example: `ghost(GX, GY), abs(GX - X) + abs(GY - Y) < 2` means some ghost is near.
- **Negation.** `not` binds tighter than `,`, so a negated group needs parentheses: `not (ghost(GX, GY), abs(GX - X) + abs(GY - Y) < 2)` means no ghost is near.
- **Counting.** `count(c1, …, ck)` is the number of solutions of the group, e.g. `count(coin(_, _))` or `count(ghost(GX, _), GX > 8)`.
- **Joins.** A group may combine several queries: `ghost(GX, GY), coin(GX, CY), CY > GY`.
- **Scope.** A local variable is bound only as a bare argument of a query. It may not be used before that query, outside its group, in an `or` operand that does not bind it, or in the rule body. Each operand of `or` and each `not` is its own scope.

Which facts are readable is defined under Operational semantics.

**Name resolution.** An enum value is resolved by the type expected at its position, so `left` may belong to both `button` and a user enum `dir`. A value whose expected type is unknown is an error.

**Precedence**, highest first: unary `-`; `* / %`; `+ -`; comparisons (non-associative); `not`; `or`; then `,` in guards and groups.

## Declarations

Declarations may appear in any order. Apart from enum values and the frames of an animated sprite, every name is unique across fact types, enums, constants, sprites, sounds, maps, phases and rules.

**Constants.** `const tile = 8.` The value is a constant integer expression and is inlined.

**Enums.** `enum mode = playing | won | lost.` The built-in enum `button` is `left | right | up | down | a | b`.

**Fact types.**

```
state name(field: type, …) [cap N] [key(field, …)] [keep].
```

- A type with no fields omits the parentheses: `state got_coin key().`
- Every declared type is a state type. The only events are the built-in ones (Built-ins). A one-time signal, such as “a coin was collected”, is a state fact that a later phase removes: `-got_coin => sound(blip).`
- `cap N` (1 ≤ N ≤ 255) is the maximum number of live facts of the type. It is required unless implied: `key()` implies 1, and set storage (Compilation) implies the domain size.
- `key(f1, …)` allows at most one live fact per combination of those field values. `key()` allows at most one fact of the type (a singleton). An insertion that would break the key is dropped at commit.
- `keep` means facts of this type survive `restart`. Use it for progress and powerups that carry over to the next game (Operational semantics, Restart).

**Sprites.**

```
sprite coin_pic = art
  ".##."
  "####"
  ".##.".

sprite bat_pic = art      # frame 1
  "#..#"
  ".##.".
sprite bat_pic = art      # frame 2
  ".##."
  "#..#".
```

- Rows must have equal length; `#` is a lit pixel, `.` or space an unlit one. The maximum size is 128×64.
- Drawing sets lit pixels to white and leaves unlit pixels unchanged.
- **Animation.** Consecutive declarations with the same name are the frames of one animated sprite, and all must have the same size. With n frames, each frame is shown for p = max(1, fps / n) frames (integer division), so one cycle lasts about a second. `draw` shows frame (`frame` / p) mod n, so every copy of a sprite animates in step.
- Declaring a name again anywhere other than directly after its previous frame is an error. This catches accidental duplicates.

**Sounds.** `sound blip = [1200:40, 1800:60].` Each note is frequency in Hz : duration in ms; frequency 0 is a rest.

**Frame rate.** `fps 30.` Range 1…60; the default is 60.

**Phases.** `phases input, move, collide, draw.` declares the phases run each frame, in order (1 to 16). Exactly one `phases` declaration is required. Rules attach to a phase through `phase name:` blocks (Rules).

**Maps.**

```
map level1 { '#' -> wall, 'c' -> coin, '@' -> player }
  "#########"
  "#@..c...#"
  "#########".
```

- A map is level data. It places nothing until `load(level1)` runs, either in `init` or in a rule body.
- Loading places one fact per legend character at (column, row), counting from (0, 0) at the top left, in row-major order. Each legend type must have exactly two integer or range fields, taken as (x, y). Characters not in the legend place nothing.
- Loaded facts are ordinary insertions: they obey `cap` and `key`, and become visible in the next step.

**Initial facts.**

```
init:
  best_level(1).
  level(1).
  game(choosing).
```

- An `init:` block lists state facts with constant arguments, and may contain `load(map).` entries. Several blocks are combined in source order.
- `init` runs at power-on and again after every `restart`. On a restart, facts of `keep` types are not inserted again, so a kept value always wins over its initial value.
- Events in `init`, and initial facts that exceed a `cap` or break a `key`, are compile errors.

**Starting from earlier play.** `init` itself takes no parameters. A game that starts from earlier progress keeps that progress in `keep` facts and reads them with ordinary rules, triggered by the `started` event or by a menu mode. A level selector that offers every level reached so far:

```
state best_level(n: u8) key() keep.
state level(n: u8) key().
state game(m: mode) key().

phase menu:
  game(choosing), pressed(up), -level(L), best_level(B) => L < B | level(L + 1).
  game(choosing), pressed(down), -level(L) => L > 1 | level(L - 1).
  pressed(a), -game(choosing), level(1) => game(playing), load(level1).
  pressed(a), -game(choosing), level(2) => game(playing), load(level2).

phase progress:
  level(L), -best_level(B) => L > B | best_level(L).
```

Powerups that survive a restart are the same pattern: declare them `keep`.

## Rules

A rule says: when these facts are present and the guard holds, remove the facts marked `-`, add new facts and perform actions.

```
phase input:
  move_left @ pressed(left), -player(X, Y) => not wall(X - 1, Y) | player(X - 1, Y).
```

**Form.** `H1, …, Hn => G | B.`

- A head written `-f(…)` is removed when the rule fires; any other head is only matched. CHR’s three forms are special cases: every head marked (simplification), some marked (simpagation), none marked (propagation).
- `G |` may be omitted; the guard is then `true`.
- `name @` is optional and names the rule in traces and diagnostics. The default name is `phase:line`.
- Every rule belongs to the phase of the enclosing `phase name:` block. A phase may have several blocks; their rules are concatenated in source order.

**Heads.**

- A rule has at least one head. There is no fixed maximum; instead the compiler checks each phase’s worst-case matching cost (Compilation).
- Heads are matched in the order written, which is also the loop order of the generated code. Putting heads that bind variables before heads that use them keeps the cost low.
- A head is a pattern `f(a1, …, an)`, optionally preceded by `-`. Each argument is a variable, `_`, an integer literal (optionally negated), `true`, `false`, an enum value, a constant, or a sprite or sound name. Heads contain no arithmetic; write `X == Y + 1` in the guard instead.
- The first occurrence of a variable binds it; each later occurrence in the heads requires equality.
- Different heads match different facts.
- Heads match state facts and events alike.

**Guard.** A comma-separated group of conditions, all of which must hold. Conditions may use variables bound by the heads, `frame`, `every`, `random` and queries. A query may bind local variables for the conditions after it (Types, Queries).

**Body.** Either `true` or a comma-separated list of items, executed left to right:

- An insertion `f(e1, …, en)` with expressions over head-bound variables. The new fact becomes readable in the next phase.
- An action, such as `draw(hero_pic, X * tile, Y * tile)` or `load(level2)` (Built-ins). Actions take effect immediately, except `restart`, which takes effect at the end of the frame.

Every variable used in the body must be bound by a head.

**State-growth restriction.** A rule that removes nothing may insert facts only if at least one of its heads is an event.

- Reason: such a rule whose heads are all state facts matches again every frame, so it would insert a new fact every frame. An event lasts only one frame, so a rule with an event head fires at most once per match and frame.
- Rules that remove nothing may always perform actions, which is how drawing works.
- A rule body may not insert an event.

**Conditional drawing.** Actions obey guards like everything else, so what is drawn can depend on any condition. For an either/or picture, give the two rules opposite guards: sprites are drawn with transparent unlit pixels, so drawing both would overlay them.

```
player(X, Y) => ghost(GX, GY), abs(GX - X) + abs(GY - Y) < 2
                | draw(scared_pic, X * tile, Y * tile).
player(X, Y) => not (ghost(GX, GY), abs(GX - X) + abs(GY - Y) < 2)
                | draw(hero_pic, X * tile, Y * tile).
```

The “else” case needs the negated group. With `ghost` as a head, the guard could only say that *this* ghost is not near, not that *no* ghost is.

**Head or query?**

- Use a **head** to use the matched fact’s values in the body, to remove it with `-`, or to act once per match. With two ghosts near, `player(X, Y), ghost(GX, GY) => …` fires twice.
- Use a **query** to ask whether or how many: it fires the rule at most once.

## Operational semantics

Each frame runs the phases in order, and each phase is a single step. Removals take effect at once; insertions become readable only in the next step.

### Frame

1. Wait for the next frame tick, as set by `fps`.
2. Insert the input events: `pressed(b)` for each button that went down since the last frame, `released(b)` for each that went up, and `held(b)` for each button that is down now. In frame 0 and in the first frame after a restart, also insert `started`.
3. Clear the screen buffer.
4. For each phase p1 … pn in order: run one step, then commit it.
5. Clear every remaining event.
6. Send the screen buffer to the display and increment `frame`.
7. If any rule called `restart` during the frame, restart now (below).

### Visibility

- A fact inserted by a rule is visible from the step after the one that inserted it until it is removed. Initial facts are visible from the first step of frame 0.
- Events are visible from the first step of their frame until they are removed or the frame ends. An event that no rule removes is seen by every phase of its frame; one that a rule removes is gone for the rest of the frame.
- After the last phase’s commit, every remaining event is cleared.

### Restart

A restart clears the game but keeps what is marked `keep`:

1. Remove every fact whose type is not `keep`. (Events are already gone: they were cleared at the end of the frame.)
2. Run `init` in source order. Facts of `keep` types are skipped; `load` entries and all other facts are inserted under the usual `cap` and `key` rules.
3. The next frame inserts `started` along with the input events.

`frame` and the random generator are not reset.

### Step

Let S be the facts visible when the step starts. During the step, the *readable* facts are S minus the facts removed so far in this step. Heads, guards, queries and `count` all see only readable facts.

1. Take the phase’s rules in source order.
2. For each rule, enumerate head tuples in canonical order (below). A tuple fires if every head matches a readable fact, the heads’ facts are distinct, and the guard is true.
3. When a tuple fires, its removed-head facts are removed at once. Its body items then execute left to right: insertions create new facts that are not readable during this step, and actions take effect immediately.
4. Tuples that include a fact removed earlier in the step are skipped.

**Commit.** New facts become visible, in canonical order. A new fact is dropped, and the error flag set, if its key is already held by a visible fact or by an earlier new fact. After the last phase’s commit, all events are cleared.

**Canonical order.** Tuples are ordered lexicographically by the heads as written, left to right.

- Each pool-stored type is enumerated in ascending slot order. A new fact takes the lowest free slot at the moment it is inserted, and a removed fact’s slot is free immediately.
- Each set-stored type is enumerated in ascending order of its field values, with the first field most significant. Which types are set-stored is defined under Compilation.

Canonical order is part of the semantics so that the device and the desktop runner always agree.

**Insertion into a full pool** drops the new fact and sets the error flag.

### Properties

- **Termination.** Within a step the readable set only shrinks, so each rule enumerates a subset of a finite tuple space. Each body is finite.
- **Determinism.** A step is a function of the store, the inputs and the random-generator state.
- **No propagation history.** Enumeration visits each tuple at most once per step, so no tuple can fire twice in a step. Across frames, rules that remove nothing fire again every frame by design; the state-growth restriction keeps that from inserting facts without bound.
- **No self-retriggering.** A rule’s insertions are not readable until the next step.
- **Bounded memory.** Every type has a fixed capacity.

### Consequences for programmers

- A change shows up in the next phase. A chain of reactions advances one rule per phase, so a three-step chain takes up to three phases.
- When two rules in a phase could remove the same fact, the earlier rule wins. For example, if left and right are both pressed, the first movement rule removes the player and the second finds nothing to match.
- A later rule in the same phase sees removals made by earlier rules. For example, after the last coin is collected, a `not coin(_, _)` guard further down that phase is already true.

## Built-ins

**System events.** These are the only events. The system adds them at the start of each frame; rules can match and remove them but not insert them. The button events have key(b), hence cap 6, and `started` has cap 1.

| Event | Present when |
| --- | --- |
| `pressed(b: button)` | button b went down since the previous frame |
| `released(b: button)` | button b went up since the previous frame |
| `held(b: button)` | button b is down now; produced every frame |
| `started` | frame 0, and the first frame after each `restart` |

**Values**

| Name | Type | Meaning |
| --- | --- | --- |
| `frame` | u16 | frames since start; wraps at 65536 |
| `width`, `height` | integer | 128 and 64, the screen size in pixels |

**Functions**

| Call | Result |
| --- | --- |
| `abs(e)` | absolute value |
| `min(a, b)`, `max(a, b)` | smaller or larger value |
| `random(lo, hi)` | integer in lo…hi inclusive, from a 16-bit xorshift generator |
| `every(n)` | `true` when `frame % n == 0` |

The random generator is seeded from hardware noise on the device, and from a chosen seed in the runner so that runs can be replayed. Calls are made in canonical order, so a given seed always produces the same game.

**Actions** (body only). Coordinates are pixels from the top left; anything off screen is clipped.

| Action | Effect |
| --- | --- |
| `draw(s, x, y)` | draw sprite s, at its current animation frame, with its top-left corner at (x, y) |
| `fill(x, y, w, h)` | filled white rectangle |
| `erase(x, y, w, h)` | filled black rectangle |
| `rect(x, y, w, h)` | rectangle outline |
| `line(x1, y1, x2, y2)` | line |
| `pixel(x, y)` | one white pixel |
| `text(x, y, "…")` | text in the 6×8 built-in font |
| `number(x, y, e)` | the decimal value of e |
| `sound(s)` | start sound s, replacing any sound already playing |
| `load(m)` | insert the facts of map m |
| `restart` | restart at the end of this frame |

The screen is cleared at the start of each frame, so every visible object is drawn each frame, usually by rules in the last phase that remove nothing. Later drawing covers earlier drawing.

## Static checks

The compiler rejects a program with any error below. Each message gives the file, line and column and one plain sentence, written for a child to read, such as: “coin_grab.rboy:12:31: `Z` is used here, but no head gives it a value.”

**Errors**

- Unknown name, wrong number of arguments, or an argument of the wrong type.
- An enum value that does not belong to the expected enum, or whose expected type is unknown.
- A variable in a guard or body that no head binds, outside a query. A local variable bound anywhere but as a bare query argument, or used outside its scope (Types, Queries).
- A rule with no heads.
- A rule outside a `phase` block, or a `phase` block naming an undeclared phase.
- A rule that removes nothing, inserts a fact and has no event head.
- A state type without `cap` that has neither `key()` nor set storage.
- In `init`: an event, a non-constant argument, or a fact that exceeds a `cap` or breaks a `key`. Facts placed by a `load` in `init` count too, since map contents are known when compiling.
- A map legend type without exactly two integer or range fields, or a map cell outside a range field.
- Sprite rows of unequal length; a sprite larger than 128×64; animation frames of different sizes; a sprite row character other than `#`, `.` or space.
- A name declared twice, except consecutive frames of one sprite. Built-in names (the system events, `button` and its values, `frame`, `width`, `height`, the functions and the actions) cannot be declared.
- A string anywhere except in sprite and map rows or as the text of `text`.
- A rule body that inserts an event (`pressed`, `released`, `held`, `started`).
- Declaration limits: more than one `fps`, or one outside 1…60; no `phases` declaration, more than one, more than 16 phases, or a phase named twice; `cap` outside 1…255; a `key` naming a field the type does not have; an enum with more than 256 values; a range bound outside i16, or a range whose low bound is above its high bound; a sound frequency or duration outside 0…65535.
- Store memory above the budget. The message lists the bytes used by each type.
- A frame whose worst-case matching cost exceeds the limit. The message lists the cost of each rule (Compilation). Until the limit is calibrated on hardware there is no default; it is enforced only when given with `--cost-limit`.

**Warnings**

- A fact type that rules match but nothing ever inserts (not `init`, not a map, not a rule, not the system).
- A fact type that is inserted but never matched or queried.
- Two rules in one phase that can remove the same fact with different patterns. The warning names the earlier rule, which wins. Rules that remove it with the same pattern (equal up to renaming variables, like the four movement rules in the complete example) are the deliberate “first rule wins” idiom and get no warning.
- A query-local variable used only once. It is probably a misspelled head variable; if not, write `_`.
- A guard that is always false, or constant arithmetic that overflows.

## Compilation to C for ATmega32U4

The compiler emits one C++ sketch (`.ino`) that uses the Arduboy2 and ArduboyTones libraries and builds with the standard Arduino toolchain. The same file runs on the device and in the Ardens emulator.

**Desktop runner.** The same generated code is compiled for the desktop against a small platform layer (screen, buttons, sound) with tracing switched on. Because the code is shared, the runner’s semantics match the device’s by construction. The runner shows the store after each step, the rules that fired, and every error-flag event, with its rule, phase and frame.

**Storage.** Each fact type uses one of two layouts, chosen by a fixed rule so that canonical order is the same everywhere.

- **Set storage** is used for a state type whose `key` covers all of its fields, whose fields are all ranges, enums or `bool`, whose domain (the product of the field domain sizes) is at most 1024, and which has no `cap` smaller than its domain. It uses two bit-planes over the domain: *live* and *born*.
- **Pool storage** is used for every other type: an array of `cap` records, plus 2 flag bits per slot (*live*, *born*).

**Rule code.** Each rule compiles to nested loops, one per head, in written order.

- Constant arguments and already-bound variables become tests inside the loop. A query on a set-stored type is a single bit test.
- When a firing removes the fact of an outer loop, execution resumes at that loop’s next iteration.
- No per-tuple history is kept.

```
// input:1  game(playing), pressed(left), -player(X, Y) => not wall(X - 1, Y) | player(X - 1, Y).
for (uint8_t i = 0; i < GAME_CAP; i++) {
  if (!game_readable(i) || game[i].m != MODE_PLAYING) continue;
  for (uint8_t j = 0; j < PRESSED_CAP; j++) {
    if (!pressed_readable(j) || pressed[j].b != BUTTON_LEFT) continue;
    for (uint8_t k = 0; k < PLAYER_CAP; k++) {
      if (!player_readable(k)) continue;
      int32_t X = player[k].x, Y = player[k].y;
      if (wall_has(X - 1, Y)) continue;
      player_remove(k);
      player_insert(X - 1, Y);   // born: not readable until commit
    }
  }
}
```

**Matching cost.** Every step enumerates every rule’s tuples again. Ruleboy cannot use CHR’s active-constraint optimization, which tries only tuples that include a newly added fact. Rules that remove nothing (drawing, for example) must fire every frame, and guards using `every`, `random` or `not` can change value while no fact changes. So the cost of a rule depends on its heads, not on what changed.

For head i in written order:

- s\_i is the number of candidates scanned: 1 for a set-stored head with all fields fixed by constants or earlier heads, and otherwise the head’s capacity (or, for a set-stored head, the size of its unfixed domain).
- m\_i is the maximum number of matches: 1 if the head’s key fields are all fixed, otherwise s\_i.
- Guard queries count as further levels after the heads, in written order, costed the same way. A group stops at its first solution, so this is an upper bound.

The worst-case number of checks for a rule with n levels (heads plus guard queries) is:

```latex
\mathrm{cost}(r) = \sum_{i=1}^{n} s_i \prod_{j<i} m_j
```

For the rule above, cost = 1 + 6 + 1 + 1 = 9. The compiler reports the cost of every rule and of every frame, and stops with an error when a frame exceeds the limit, which is set by a compiler flag. The number of heads affects only this cost, so there is no fixed head limit.

**Commit.** For each type: apply the key check to born facts in canonical order and turn the born facts that pass into live ones. After the last phase, clear the event types.

**Main loop.**

```
void loop() {
  if (!arduboy.nextFrame()) return;
  arduboy.pollButtons();
  insert_input_events();        // plus started after power-on or restart
  arduboy.clear();
  step_input();   commit();
  step_ghosts();  commit();     // one call pair per declared phase
  step_collide(); commit();
  step_draw();    commit();
  clear_events();
  arduboy.display();
  if (restart_requested) restart();
}
```

**Memory.**

- Pool type: cap × record size, plus ⌈2 × cap / 8⌉ flag bytes.
- Set type: 2 × ⌈domain / 8⌉ bytes.
- The store must fit a configurable budget, set by a compiler flag; the default is 600 bytes.

Sprites, maps and sounds live in flash and use no store RAM. For the complete example below, the store needs 99 bytes:

| Type | Layout | Bytes |
| --- | --- | --- |
| `pressed`, `released`, `held`, `started` | pool, cap 6, 6, 6, 1 | 25 |
| `wall(0..15, 0..6)` | set, domain 112 | 28 |
| `coin(0..15, 0..6)` | set, domain 112 | 28 |
| `score`, `best`, `game` | pool, cap 1 each | 6 |
| `got_coin`, `caught` | set, domain 1 each | 4 |
| `ghost` | pool, cap 2 | 5 |
| `player` | pool, cap 1 | 3 |

**Runtime errors.** Dropped insertions (pool full or key conflict), division by zero and 32-bit overflow set the error flag. In debug builds a small marker blinks in the top-right corner of the screen.

## Grammar (EBNF)

Terminals `name`, `var`, `int`, `char` and `string` are defined under Lexical structure. Names are resolved by kind after parsing; for example, `f(…)` in an expression is a function call or a query depending on what `f` names.

```
program     = { item } ;
item        = const_decl | enum_decl | fact_decl | sprite_decl | sound_decl
            | map_decl | fps_decl | phases_decl | init_block | phase_block ;

const_decl  = "const" name "=" expr "." ;
enum_decl   = "enum" name "=" name { "|" name } "." ;
fact_decl   = "state" name [ "(" field { "," field } ")" ]
              { "cap" int | "key" "(" [ name { "," name } ] ")" | "keep" } "." ;
field       = name ":" type ;
type        = "i8" | "u8" | "i16" | "u16" | "bool" | "sprite" | "sound"
            | bound ".." bound
            | name ;                                   (* an enum *)
bound       = [ "-" ] ( int | name ) ;                (* name: a constant *)
sprite_decl = "sprite" name "=" "art" string { string } "." ;
sound_decl  = "sound" name "=" "[" note { "," note } "]" "." ;
note        = int ":" int ;                           (* Hz : ms *)
map_decl    = "map" name "{" legend { "," legend } "}" string { string } "." ;
legend      = char "->" name ;
fps_decl    = "fps" int "." ;
phases_decl = "phases" name { "," name } "." ;

init_block  = "init" ":" { fact_term "." } ;          (* load(m) is written here too *)
fact_term   = name [ "(" expr { "," expr } ")" ] ;

phase_block = "phase" name ":" { rule } ;
rule        = [ name "@" ] head { "," head } "=>" [ group "|" ] body "." ;
head        = [ "-" ] pattern ;                       (* "-" = removed *)
pattern     = name [ "(" harg { "," harg } ")" ] ;
harg        = var | "_" | [ "-" ] int | "true" | "false" | name ;
body        = "true" | item_call { "," item_call } ;
item_call   = ( name | "sound" ) [ "(" arg { "," arg } ")" ] ;
                                                      (* insertion or action; "sound" = the sound action *)
arg         = expr | string ;                         (* string: text only *)

group       = expr { "," expr } ;                     (* "," = and; scopes locals *)
expr        = not_expr { "or" not_expr } ;
not_expr    = "not" not_expr | cmp_expr ;
cmp_expr    = add_expr [ ( "==" | "!=" | "<" | "<=" | ">" | ">=" ) add_expr ] ;
add_expr    = mul_expr { ( "+" | "-" ) mul_expr } ;
mul_expr    = unary { ( "*" | "/" | "%" ) unary } ;
unary       = "-" unary | primary ;
primary     = int | "true" | "false" | var | name
            | name "(" qarg { "," qarg } ")"            (* call or query *)
            | "count" "(" group ")"
            | "(" group ")" ;
qarg        = expr | "_" ;
```

The parser finds the guard by looking for a top-level `|` after `=>`. Expressions never contain `|` (they use `or`), so this is unambiguous. Parentheses around a single condition are ordinary grouping; parentheses around a comma list form a group, whose `,` binds more loosely than `or`.

## Complete example

Coin grab: walk a maze collecting coins while a ghost chases you. The level is 16 × 7 tiles of 8 pixels, with the bottom 8 pixel rows left free for the score.

```
# Coin grab: collect every coin; don't let the ghost catch you.

fps 30.
const tile = 8.

enum mode = playing | won | lost.

state player(x: 0..15, y: 0..6) key().
state ghost(x: 0..15, y: 0..6) cap 2.
state wall(x: 0..15, y: 0..6) key(x, y).
state coin(x: 0..15, y: 0..6) key(x, y).
state score(n: u8) key().
state best(n: u8) key() keep.
state game(m: mode) key().
state got_coin key().
state caught key().

sprite hero_pic = art
  "..####.."
  ".#....#."
  "#.#..#.#"
  "#......#"
  "#.#..#.#"
  "#..##..#"
  ".#....#."
  "..####..".
sprite scared_pic = art
  "..####.."
  ".#....#."
  "#.#..#.#"
  "#......#"
  "#..##..#"
  "#.#..#.#"
  ".#....#."
  "..####..".
sprite ghost_pic = art      # frame 1
  "..####.."
  ".######."
  "##.##.##"
  "########"
  "########"
  "########"
  "########"
  "#.#..#.#".
sprite ghost_pic = art      # frame 2: the hem ripples
  "..####.."
  ".######."
  "##.##.##"
  "########"
  "########"
  "########"
  "########"
  ".#.##.#.".
sprite coin_pic = art
  ".##."
  "####"
  "####"
  ".##.".

sound blip = [1200:40, 1800:60].
sound boom = [300:120, 0:40, 150:200].

map maze { '#' -> wall, 'c' -> coin, '@' -> player, 'g' -> ghost }
  "################"
  "#@.....c.......#"
  "#.###.####.###.#"
  "#c#.........#c.#"
  "#.#.##g###..#..#"
  "#.c.######.c...#"
  "################".

phases input, ghosts, collide, draw.

init:
  best(0).            # keep: inserted at power-on only
  score(0).
  game(playing).
  load(maze).

phase input:
  # One tile per press, unless a wall is in the way.
  game(playing), pressed(left),  -player(X, Y) => not wall(X - 1, Y) | player(X - 1, Y).
  game(playing), pressed(right), -player(X, Y) => not wall(X + 1, Y) | player(X + 1, Y).
  game(playing), pressed(up),    -player(X, Y) => not wall(X, Y - 1) | player(X, Y - 1).
  game(playing), pressed(down),  -player(X, Y) => not wall(X, Y + 1) | player(X, Y + 1).
  # When the game is over, A records the best score and starts again.
  game(M), pressed(a), score(N), -best(B) => M != playing | best(max(B, N)), restart.

phase ghosts:
  # Twice a second, each ghost steps toward the player.
  # The first rule that fits removes the old ghost, so each ghost moves once.
  game(playing), player(PX, _), -ghost(X, Y) => every(15), PX < X, not wall(X - 1, Y) | ghost(X - 1, Y).
  game(playing), player(PX, _), -ghost(X, Y) => every(15), PX > X, not wall(X + 1, Y) | ghost(X + 1, Y).
  game(playing), player(_, PY), -ghost(X, Y) => every(15), PY < Y, not wall(X, Y - 1) | ghost(X, Y - 1).
  game(playing), player(_, PY), -ghost(X, Y) => every(15), PY > Y, not wall(X, Y + 1) | ghost(X, Y + 1).

phase collide:
  player(X, Y), -coin(X, Y), -score(N) => score(N + 1), got_coin.
  player(X, Y), ghost(X, Y), -game(playing) => game(lost), caught.
  -game(playing) => not coin(_, _) | game(won).

phase draw:
  wall(X, Y)   => fill(X * tile, Y * tile, tile, tile).
  coin(X, Y)   => draw(coin_pic, X * tile + 2, Y * tile + 2).
  ghost(X, Y)  => draw(ghost_pic, X * tile, Y * tile).
  # The hero looks scared when a ghost is next to it.
  player(X, Y) => ghost(GX, GY), abs(GX - X) + abs(GY - Y) < 2
                  | draw(scared_pic, X * tile, Y * tile).
  player(X, Y) => not (ghost(GX, GY), abs(GX - X) + abs(GY - Y) < 2)
                  | draw(hero_pic, X * tile, Y * tile).
  score(N)     => text(0, 56, "Score"), number(36, 56, N).
  best(B)      => text(72, 56, "Best"), number(102, 56, B).
  game(won)    => erase(32, 20, 64, 24), text(40, 22, "You win!"), text(40, 32, "A: again").
  game(lost)   => erase(32, 20, 64, 24), text(40, 22, "Caught!"), text(40, 32, "A: again").
  -got_coin    => sound(blip).
  -caught      => sound(boom).
```

Points this example shows:

- **Collisions with walls** are guards: `not wall(X - 1, Y)`. If the guard fails, nothing happens.
- **One move per ghost:** rule order plus removal means the first applicable direction wins.
- **Same-phase removal:** in `collide`, the win rule sees the last coin already gone.
- **Signals for effects:** `collide` adds `got_coin`, and `draw` removes it as it plays the sound, so the sound plays once.
- **Conditional drawing:** the two hero rules have opposite guards, so exactly one picture is drawn.
- **Animation:** `ghost_pic` is declared twice, so at 30 fps each of its two frames shows for 15 frames.
- **Restart with `keep`:** `best` survives `restart`, and its initial `best(0)` is inserted only at power-on.

## Open questions

- [ ] **Saved data (to do).** Extend `keep` so marked facts also survive power-off by storing them in EEPROM.

* **Budgets.** The default store budget (600 bytes) and the frame matching-cost limit need calibrating on hardware, by measuring cycles per tuple check and flash per rule.
* **Head reordering.** The compiler could reorder heads to lower the cost, but that changes canonical order. It is safe only for rules that remove nothing and perform no actions.
* **Animation speed.** Every animation cycles in about a second. Some sprites may need their own speed, for example an `every N` option on the first frame.
* **Saturation or wrap-around.** Stores saturate; screen-wrapping games would want wrap-around. Possibly a per-field option.
* **Key conflicts.** Dropping the new fact is safe but silent on the device. Replacing the old fact is the alternative.
* **Arduboy FX.** The external flash could hold large maps and sprite sheets.
* **Queries in rule bodies (M3).** The cost formula counts guard queries only. A query inside a body expression, such as `number(0, 0, count(coin(_, _)))`, also scans facts but is not counted. Should body queries be further levels, or be costed once per firing?
