# Ruleboy language specification

This document says exactly what a Ruleboy program means. It is written for someone who is happy to look up a word now and then; most terms are explained where they first appear, and the [Glossary](#glossary) at the end collects them. If you're new to Ruleboy, start with [Getting started](getting-started.md), which teaches the same ideas by building a game.

The sections build on each other: what the text of a program looks like, then values, declarations and rules, then exactly how a game runs. Two sections are mainly for the curious: [Compilation](#compilation), which explains the memory and speed limits the compiler checks, and the [Grammar](#grammar-ebnf), which is the precise form of the syntax.

## Overview

Ruleboy is a small language for simple games on the Arduboy.

A game works by having a **state** at every moment: a collection of **facts**, such as "the player is at (3, 1)", "there is a wall at (4, 1)" and "the score is 2". The facts are everything the game knows; nothing else is remembered.

We set how often the state changes and the screen is updated with `fps`, the number of **frames** per second. A frame is one big step in which we can change the state and draw on the screen. Each frame begins with facts for the buttons being pressed, and a blank screen. It ends with the picture we drew being shown.

A frame is made of **phases**, which we name and put in order, such as `input, move, collide, draw`. In each phase, **rules** look at the facts once: a rule whose facts are there can remove some of them, add new ones, and draw. Facts added in a phase can be seen from the next phase on, so each phase works from what the phases before it decided.

The compiler turns a program into C++ for the Arduboy, with all of its memory set aside before the game starts.

```
state player(x: 0..15, y: 0..6) cap 1.

input:
  pressed(left), -player(X, Y) => not wall(X - 1, Y) | player(X - 1, Y).
```

Read aloud: *when left is pressed, and there is no wall to the left of the player, replace the player with one a tile further left.*

**Goals**

- **Learnable by children.** There is one idea, facts and rules. There are no loops, no pointers, and no `if`s or jumps that decide what runs next.
- **Predictable.** A game does exactly the same thing given the same buttons and random numbers. Every frame finishes, and no rule can set itself off again.
- **Fits the Arduboy.** Its chip, the ATmega32U4, has 2.5 KB of memory (of which the screen takes 1 KB) and 32 KB of flash for the program. Ruleboy uses no heap: no memory is handed out while the game runs.
- **Easy to look inside.** A web page built from the same generated code shows the facts, and the rules that fired, in every phase.

**Not goals:** fast or large games, general-purpose computing, logic variables, constraint solving, or fractions (all numbers are whole).

**Relation to CHR.** Ruleboy grew out of CHR (Constraint Handling Rules), a rule language that adds and removes facts much as Ruleboy does. It keeps CHR's rules with several heads, and its *committed choice*: once a rule fires, that's final, and nothing is undone or retried. Ruleboy writes CHR's three kinds of rule in one form, marking with `-` the heads a rule removes. What it changes is *when* rules run. CHR keeps applying rules until none applies any more (a *fixpoint*). Ruleboy instead takes one step per phase, over the facts present when the phase starts; facts added in a phase become visible only in the next phase. This guarantees that every frame finishes, gives `not` and `count` a definite meaning, and removes the need for CHR's *propagation history* (its record of which rules have already fired on which facts). In this respect Ruleboy is closer to the languages Dedalus and Ceptre than to CHR.

**Terms**

- A **fact** is one instance of a **fact type**, much as "the player is at (3, 1)" is an instance of "the player is somewhere". (CHR calls facts *constraints*.)
- The **store** is all the facts alive right now. It is a *multiset*: the same fact can be there more than once, unless a key forbids it. A fact stays until a rule removes it.
- An **event** is a fact that Ruleboy adds by itself: the button events at the start of each frame, and a phase's **flags** when the phase starts. Rules may remove events but never add them, and Ruleboy clears them again: button events at the end of the frame, flags at the end of their phase.

## Lexical structure

This section describes the words and symbols a program is made of. Source files are text files in UTF-8 with the extension `.rboy`. Names, variables and keywords use only ASCII characters (no accented letters).

- **Comments** run from `#` to the end of the line. They are for people; the compiler ignores them.
- **Names** start with a lowercase letter, then letters, digits or `_`: `player`, `coin_pic`, `x2`. They name fact types, flags, fields, enums and their values, constants, sprites, sounds, phases, rules and built-ins.
- **Variables** start with an uppercase letter, then letters, digits or `_`: `X`, `Score`, `GX`, `Y_2`. A lone `_` is the *anonymous variable*, meaning "any value, and I don't need it"; each `_` is a different variable.
- **Whole numbers** are written in decimal `42`, hexadecimal `0x2A` or binary `0b101010`. There are no negative numbers as such: `-5` is the operator `-` applied to `5`.
- **Characters** are one character in single quotes, `'#'`, and are used only in grid and list legends.
- **Note names** (`note_name` in the grammar) are two or more characters in single quotes, `'C#1'` or `'kick'`, and are used only in sounds (see [Declarations](#declarations)). A note of one character, such as `'C'` or `'-'`, is written like a character.
- **Strings** are text in double quotes, `"..."`, used only in sprite, grid and list rows and as the text of `text`.
- **Escapes.** Characters and strings use SWI-Prolog's escapes for special characters: `\n \t \\ \' \"`, `\xHH\`, octal `\NNN\`, `\uXXXX`, and the rest of SWI-Prolog's list. A quote can also be written twice: `''''` and `'\''` are both the quote character, and `"say ""hi"""` contains quotes. Quoted text must end on the line where it starts, so a backslash before a line break is not allowed.
- **Keywords** are reserved words that can't be used as names: `all art bool cap const count enum false fps grid list not or phases sound sprite state true`. One exception: `sound` is also the name of the `sound(s)` action, so it may start a body item.
- **`key`** is not reserved. Right after the fields of a fact declaration, `key(…)` is the key option; anywhere else `key` is an ordinary name, so a game can declare `state key(x: 0..15, y: 0..6) key(x, y).`
- **Operators and punctuation:** `=> | @ -> .. , . : = ( ) { } [ ] + - * / % == != < <= > >=`. A `-` directly before a head marks that head as removed; anywhere else, `-` is subtraction or negation.
- Every declaration, rule and flag list ends with a full stop, `.`.

## Types, values and expressions

All values are small whole numbers or names. Facts can't hold fractions, text or other facts.

### Types

| Type | Values | Memory |
| --- | --- | --- |
| `lo..hi` (a range) | the whole numbers from lo to hi, both included | 1 byte if it fits in −128…127 or in 0…255; otherwise 2 bytes |
| `bool` | `true`, `false` | 1 byte |
| an enum | its declared values (at most 256) | 1 byte |
| `sprite`, `sound` | the names of declared sprites or sounds | 1 byte |

Numbers in facts always have a range: write the smallest and largest values the field should ever hold, such as `lives: 0..3`, `x: 0..max_x` or `score: 0..9999`. Each bound is a whole number, a named constant, or one of the screen constants `width`, `height`, `max_x` and `max_y`, possibly negated. A range must fit in −32768…32767 or in 0…65535, the most that 2 bytes can hold: `0..60000` and `-100..100` are fine, `-1..40000` is not. A range that is no bigger than it needs to be documents your intent, saves memory, and lets Ruleboy warn you when a value goes out of it (see [Storing](#storing)).

### Arithmetic

Expressions are worked out as signed 32-bit whole numbers (−2147483648…2147483647); the compiler may use smaller C types where it can prove the result fits.

- `/` divides and drops any remainder, rounding toward zero: `7 / 2` is 3 and `-7 / 2` is −3.
- `%` is the remainder, and is never negative: `a % b` is the number from 0 up to (but not including) the size of b that differs from a by a whole multiple of b. So `7 % 3` is 1, `-1 % 2` is 1 and `-7 % 3` is 2. The sign of b doesn't matter: `-7 % -3` is 2 too. This makes `%` good for wrapping around: when X is 0, `(X - 1) % width` is 127, the right edge of the screen. `/` rounds toward zero, so `-7 / 2` is −3 while `-7 % 2` is 1.
- Dividing by zero, or taking a remainder by zero, gives 0 and sets the *error flag*, a marker that something went wrong (see Runtime errors under [Compilation](#compilation)).
- A result outside the 32-bit range, too big or too small, wraps around and sets the error flag.

### Storing

A value stored into a field is **saturated** to the field's range: it is clamped to the nearest value that fits. A `0..255` field gets 0…255, so storing 300 stores 255 and storing −4 stores 0; a `0..15` field gets 0…15. The web runner reports each saturation as a warning, because it usually means a missing guard.

### Comparisons

`== != < <= > >=` (equal, not equal, less, less or equal, greater, greater or equal) compare the exact values, so comparing fields with different ranges, such as `-5..5` and `0..255`, is safe. Enum values, sprites and sounds can only be compared with `==` and `!=`, and both sides must be of the same type. There is no conversion between numbers, `bool` and enums.

### Boolean operators

`,` is the only way to write *and*; `or` and `not` are the others. All are evaluated from left to right, and stop as soon as the answer is known: in `A or B`, if `A` is true, `B` isn't looked at. Because `,` binds more loosely than `or`, write `(A, B) or C` for "A and B, or C".

### Queries

A **query** asks the store a question, and may appear in any expression of a rule.

- `f(a1, …, an)`, where `f` is a fact type, is true if a readable fact of type `f` matches. (Which facts are *readable* is defined under [Operational semantics](#operational-semantics).) Each argument is an expression, compared for equality with the fact's field; or `_`; or a variable that has no value yet. Such a variable is **local**: it takes its value from the fact that matched. As in heads, a local named again in the same query must equal that value, so `g(X, X)` matches facts whose two fields are equal. A type with no fields is written bare: `got_coin`.
- **Groups.** In a guard, and inside parentheses, conditions separated by `,` form a **group**, and must all hold. A local bound by a query may be used in any later condition of its group. The group is true if *some* values of its locals make every condition true. Evaluation runs left to right and stops at the first such values (the first *solution*), so a rule fires once however many solutions exist. Example: `ghost(GX, GY), abs(GX - X) + abs(GY - Y) < 2` means *some ghost is near*.
- **Negation.** `not` binds more tightly than `,`, so a negated group needs parentheses: `not (ghost(GX, GY), abs(GX - X) + abs(GY - Y) < 2)` means *no ghost is near*.
- **Counting.** `count(c1, …, ck)` is the number of solutions of the group: `count(coin(_, _))` is the number of coins, and `count(ghost(GX, _), GX > 8)` the number of ghosts right of column 8.
- **Joins.** A group may combine several queries, usually linked by shared locals: `ghost(GX, GY), coin(GX, CY), CY > GY` means *some ghost has a coin below it in the same column*.
- **Naming a value.** A condition of a group may be `V = e`, where V is a variable with no value yet. It is always true, and gives V the value of e for the conditions after it. It is evaluated in written order like any other condition, so `S = random(0, 127)` draws its number at that point. Example: `X = SX + (TX - SX) * Y / 56, (X - BX) * (X - BX) <= R * R`. Writing `V = e` when V already has a value is an error; to compare, write `V == e`.
- **Scope.** A local gets its value only as a bare argument of a query, or from `V = e`. It may not be used before that point, outside its group, or in an `or` operand that doesn't give it a value. Each operand of `or`, each `not` and each `count` is its own scope.
- **Locals in the body.** The locals bound by the guard's own conditions (not those inside `not`, `or`, `count` or parentheses) may also be used in the rule's body. The body sees the values of the solution that made the guard true, which is the first one in canonical order (see [Step](#step)). So `player(X, Y) => ghost(GX, GY), abs(GX - X) < 3 | line(X, Y, GX, GY).` draws one line, to the first near ghost. To act on every match, make it a head instead.

### Name resolution

An enum value is read according to the type expected where it appears, so `left` may belong both to the built-in `button` and to your own enum `dir`. A value whose expected type is unknown is an error.

### Precedence

How tightly operators bind, tightest first: unary `-`; then `* / %`; then `+ -`; then the comparisons (which can't be chained: `A < B < C` is an error); then `not`; then `or`; and loosest, `,` in guards and groups. So `not X + 1 > Y or Z` means `(not ((X + 1) > Y)) or Z`.

## Declarations

Declarations may appear in any order. Apart from enum values and the frames of an animated sprite, every name must be different from every other: fact types (flags included), enums, constants, sprites, sounds, phases and rules all share one set of names.

**Constants.** `const tile = 8.` gives a name to a value. The value is a *constant* whole-number expression: one the compiler can work out before the game runs, from numbers, other constants, the screen constants `width`, `height`, `max_x` and `max_y`, and the size of a sprite, `width(p)` or `height(p)` (see [Built-ins](#built-ins)). It is copied in wherever the name is used.

**Enums.** `enum mode = playing | won | lost.` declares a type with exactly these values. The built-in enum `button` is `left | right | up | down | a | b`.

**Fact types.**

```
state name(field: type, …) [cap N] [key(field, …)].
```

- A type with no fields leaves out the parentheses: `state got_coin cap 1.`
- Every declared type is a *state* type: its facts stay until removed. The only events are the button events and flags (see [Built-ins](#built-ins)). A one-time signal, such as "a coin was collected", is a state fact that a later phase removes: `-got_coin => sound(blip).`
- `cap N` (1 ≤ N ≤ 255) is the most facts of this type that can be alive at once. N is a whole number or a named constant, such as `const balls = 5.` `cap 1` says there is at most one, like the player or the score (a *singleton*). Adding a fact when all N places are taken, by facts that are alive or were added earlier in the same step, drops the new fact (see Adding to a full pool, under [Step](#step)). So to replace a singleton, remove the old one in the same rule: `-score(S) => score(S + 1).` `cap` is required, unless the type uses set storage (see [Storage](#storage)), which implies the size of the type's domain.
- `key(f1, …)` names one or more fields, and allows at most one fact for each combination of those fields' values; `key(x, y)` allows one wall per square. An insertion that would break the key is dropped when the step commits.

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

- All rows must be the same length. `#` is a lit pixel, and `.` or a space an unlit one. The largest sprite is 128×64, the whole screen.
- Drawing a sprite lights its lit pixels and leaves the rest of the screen as it was, so unlit pixels are see-through.
- **Animation.** Declarations with the same name, one directly after another, are the frames of one animated sprite, and must all be the same size. With n frames, each is shown for p = max(1, fps / n) frames (dividing whole numbers), so one cycle takes about a second. `draw` shows frame (`frame` / p) mod n, so every copy of a sprite animates in step.
- Declaring a name again anywhere other than directly after its previous frame is an error. This catches accidental duplicates.

**Sounds.** `sound blip = [1200:40, 1800:60].` Each note is a pitch, a colon, and a length in milliseconds (ms) from 0 to 65535. The Arduboy's speaker plays one *square wave* (a buzzy beep) at a time, so a sound is a list of beeps played one after another. The pitch can be written in three ways:

- **A number:** the pitch in Hz (beeps per second). It must be 0, for a rest (silence), or from 16 to 32767, the pitches the Arduboy can play.
- **A note name in quotes:** a letter `A` to `G`, then `#` (sharp, one semitone higher) or `b` (flat, one semitone lower) if wanted, then the octave, which may be negative: `'C'`, `'F#1'`, `'Bb-1'`. Octave 0 runs from middle C up to the B above it, and is what you get with no octave, so `'C#'` and `'C#0'` are the same note. Octave 1 is the next one up, and −1 the one below. The pitch is 440 × 2^((n − 9) / 12) Hz, rounded to the nearest whole number, where n is the number of semitones above middle C: 12 × the octave, plus 0 2 4 5 7 9 11 for C D E F G A B, plus 1 for `#` or −1 for `b`. So `'A'` is 440 Hz and `'C'` 262 Hz. Notes go from `'C-4'` (16 Hz) to `'B6'` (31609 Hz).
- **A rest or a drum in quotes:** `'-'` is a rest, the same as pitch 0. `'kick'` and `'hat'` (hi-hat) are drums. The speaker has no real drum sound, so each drum is a quick burst of beeps (a falling sweep for the kick, a hiss of quickly changing high pitches for the hat) lasting 20 ms (the kick) or 10 ms (the hat), then silence for the rest of the note's length. A drum shorter than its burst is cut short.

A note of length 0 lasts no time and plays nothing.

```
sound tune = ['C':200, 'E':200, 'G':200, 'C1':400, '-':100,
              'kick':150, 'hat':150, 'kick':150, 'hat':150].
```

**Frame rate.** `fps 30.` sets the frames per second, from 1 to 60. The default is 60.

**Phases.** `phases input, move, collide, draw.` lists the phases each frame runs, in order (1 to 16 of them). A program needs exactly one `phases` declaration. Two more phases are built in and are not listed: `start`, which runs once at power-on, and `restart`, which runs right after it and again whenever a rule calls `restart` (see [Operational semantics](#operational-semantics)). Rules join a phase through phase blocks ([Rules](#rules)).

## Rules

A rule says: *when these facts are present and the guard holds, remove the facts marked `-`, add new facts, and perform actions.*

```
input:
  move_left @ pressed(left), -player(X, Y) => not wall(X - 1, Y) | player(X - 1, Y).
```

**Phase blocks.** A phase block is a phase's name and `:`, followed by its rules. It ends at the next phase block or declaration.

- Every rule belongs to the phase of its block. A phase may have several blocks; their rules are joined in the order they appear in the file.
- The name may be followed by **flags**: names separated by commas and ending with `.`, as in `start: first.` Each flag is a fact with no fields that Ruleboy adds when the phase starts, so the phase's rules see it straight away.
- A rule takes a flag with `-flag`. Since each flag is there once, this is how to make a rule fire at most once in a phase, or to let whichever of several rules fires first win. Flags still there at the end of the phase are cleared.
- Naming a flag in a phase header declares it; the same flag may appear in several headers. Like the button events, flags are events: a rule can't add them.

**Form.** `H1, …, Hn => G | B.`

- The **heads** `H1, …, Hn` are the facts the rule needs. A head written `-f(…)` is removed when the rule fires; any other head is only looked at. CHR's three kinds of rule are special cases: every head removed (CHR's *simplification*), some removed (*simpagation*), none removed (*propagation*).
- `G` is the **guard**: conditions that must also hold. `G |` may be left out, and the guard is then `true`.
- `B` is the **body**: what the rule does when it fires.
- **Naming a rule.** A rule may start with a name and `@`, like `move_left @` above. The name appears in the web runner, in `report`, and in the compiler's messages. A rule without a name is called after its phase and line, like `input:13`.

**Heads.**

- A rule has at least one head. There is no fixed maximum. Instead, the compiler checks the most work each phase can take (see [Matching cost](#matching-cost)).
- Heads are matched in the order written, which is also the order of the loops in the generated code. Putting heads that give variables values before heads that use them keeps the cost low.
- A head is a pattern `f(a1, …, an)`, possibly with a `-` before it. Each argument is a variable, `_`, a whole number (possibly negated), `true`, `false`, an enum value, a constant, or a sprite or sound name. Heads contain no arithmetic: to require that X is one more than Y, write `X == Y + 1` in the guard.
- The first time a variable appears, it takes the value from the fact; each later appearance in the heads must have the same value. So `player(X, Y), coin(X, Y)` matches a player and a coin on the same square.
- Different heads match different facts: `ghost(X, Y), ghost(X, Y)` needs two ghosts on the same square.
- Heads match state facts and events alike.
- **Clearing.** The head `-all{t1, …, tk}` removes every readable fact of the listed types when the rule fires. It always matches, exactly once, even when there is nothing to remove, and gives no variables values. A type it lists may not appear in another head of the same rule.

**Guard.** Conditions separated by commas, which form a group and must all hold. They may use the variables of the heads, `frame`, `every`, `random` and queries. A query or a `V = e` condition may give local variables values for the conditions after it and for the body (see [Queries](#queries)).

**Body.** Either `true`, or nothing (`=> .`), or items separated by commas, carried out from left to right:

- An **insertion** `f(e1, …, en)` adds a new fact, with fields worked out from the expressions. The new fact becomes readable in the next phase.
- A **grid** or **list** (below) adds many facts at once.
- An **action**, such as `draw(hero_pic, X * tile, Y * tile)` (see [Built-ins](#built-ins)), does something. Actions happen immediately, except `restart`, which happens at the end of the frame.

Every variable used in the body must get its value from a head or from the guard's own conditions (see Locals in the body, under [Queries](#queries)). A body may not add an event.

**Grids and lists** write level data as text.

```
grid { '#' -> wall, 'c' -> coin, '@' -> player }
  "#########"
  "#@..c...#"
  "#########"
```

- A grid adds one fact for each legend character it contains, at (column, row), counting from (0, 0) at the top left, row by row. Each type in the legend must have exactly two fields, each a whole number type or a range, used as (x, y).
- `list { 'c' -> coin_at } "..c..c"` is the one-row form. It adds one fact for each legend character, at its column x, and each legend type must have exactly one whole number or range field.
- Characters not in the legend place nothing.
- These are ordinary insertions: they obey `cap` and `key`, and become visible in the next step.
- To replace a level, clear the old one and add the new one in the same rule or phase: `-all{wall, coin, player} => grid { … } ….` The new facts aren't readable until the next step, so the clearing never removes them.

**State-growth restriction.** A rule that matches no event and removes none of the facts it matches may only add facts of a type that it clears with `-all{…}`, or whose number its guard limits. Rules in `start` and `restart` don't have to follow this, because those phases don't run every frame: each run is set off once, at power-on or by a `restart`.

- Why: such a rule matches again in every frame, so it would add new facts in every frame, without end. An event is there for one frame (a flag for one phase), so a rule with an event as a head fires at most once per match. Clearing a type and refilling it keeps its size bounded, and so does a limit in the guard.
- A guard **limits** a type t when one of its own conditions (not one inside `not`, `or` or parentheses) is `not t(_, …)`, or a comparison `a < e`, `a <= e` or `a == e` (or the same with the sides swapped, such as `e > a`) in which e doesn't mention t and a *grows with t*. For example, `time(T) => every(5), count(ball(_, _, _)) < T | ball(…).` adds a ball every 5 frames, but only while there are fewer balls than T. `every(5)` alone isn't a limit: it slows the growth but doesn't stop it.
- An expression **grows with t** if it goes up by at least 1 for each new fact of t, whatever the other facts are. The compiler knows that: `count(t(_, …))` grows with t, if every argument is `_` (so that every new fact is counted); a + b and `max(a, b)` grow with t if one side does and the other doesn't mention t or also grows with it; a − b grows with t if a does and b doesn't mention t; a × k and k × a grow with t if a does and k is a positive whole number. So `count(rock(_)) + count(bird(_)) * count(nest(_)) < 10` limits `rock`, but not `bird`: while there are no nests, the product is 0 however many birds there are.
- There is no way to decide in general whether a condition limits a type. If a guard has a comparison whose a side mentions t, but the compiler can't show that a grows with t, it warns and accepts the rule. If it doesn't limit t after all, t's facts pile up until its `cap` is reached, and further insertions are dropped (see [Step](#step)).
- Any rule may perform actions; that's how drawing works.

**Conditional drawing.** Actions obey guards like everything else, so what is drawn can depend on any condition. For an either/or picture, give two rules opposite guards. Sprites are see-through where unlit, so drawing both would show both on top of each other.

```
player(X, Y) => ghost(GX, GY), abs(GX - X) + abs(GY - Y) < 2
                | draw(scared_pic, X * tile, Y * tile).
player(X, Y) => not (ghost(GX, GY), abs(GX - X) + abs(GY - Y) < 2)
                | draw(hero_pic, X * tile, Y * tile).
```

The "else" case needs the negated group. With `ghost` as a head, the guard could only say that *this* ghost is not near, not that *no* ghost is.

**Head or query?**

- Use a **head** to use the matched fact's values in the body, to remove it with `-`, or to act once for every match. With two ghosts near, `player(X, Y), ghost(GX, GY) => …` fires twice.
- Use a **query** to ask *whether* or *how many*: it makes the rule fire at most once.

**Why phases?** Phases don't let you do anything you couldn't do without them: with flags, a single phase could run any sequence of steps, keeping track of where it is in flag facts. They exist because every game frame has the same shape (read the buttons, update, draw, show), and the phase list states that shape once. Every frame runs every phase exactly once, the screen is shown after the last, and the compiler can limit the work in a frame. Use phases for the shape of a frame, and ordinary facts such as `game(playing)` for the modes of your game.

## Operational semantics

This section says exactly how a program runs. ("Operational semantics" is the name for a description of a language's meaning in terms of the steps it takes.)

Each frame runs the phases in order, and each phase is a single **step**. `start` and `restart` are single steps too, run outside frames. Removals take effect at once; insertions become readable only in the next step.

**Running a phase** means: add its flags, run one step, commit the step (see [Step](#step)), then clear the phase's remaining flags.

### Power-on

1. Run `start`, then `restart`.
2. Run frames, starting from frame 0.

### Frame

1. Wait for the next frame's time, as set by `fps`.
2. Add the button events: `pressed(b)` for each button that went down since the last frame, `released(b)` for each that came up, and `held(b)` for each button that is down now.
3. Clear the screen.
4. Run each phase p1 … pn in order.
5. Clear every button event that is left.
6. Show the screen, and add one to `frame`.
7. If any rule called `restart` during the frame, run `restart`. A rule that calls `restart` while the `restart` phase itself runs (at power-on, or after a frame) asks for one more `restart`, after the next frame.

### Restart

`restart` is an ordinary phase that the `restart` action sets off. Nothing else is removed: a fact lasts until a rule removes it, so the `restart` rules decide what a new game resets, and everything else, such as a best score, carries over. `frame` and the random number generator are not reset.

### Visibility

- A fact added by a rule is visible from the step after the one that added it, until it is removed.
- Button events are visible from the first step of their frame until they are removed or the frame ends. A button event that no rule removes is seen by every phase of its frame.
- Flags are visible only in the step of their phase.

### Step

Let S be the facts visible when the step starts. During the step, the **readable** facts are S minus the facts removed so far in this step. Heads, guards, queries and `count` all see only readable facts.

1. Take the phase's rules in the order they appear in the file.
2. For each rule, go through the possible combinations of facts for its heads (*head tuples*) in canonical order (below). A tuple **fires** if every head matches a readable fact, the heads' facts are all different, and the guard is true.
3. When a tuple fires, its removed heads' facts, and the facts its `-all{…}` heads clear, are removed at once. Then its body items are carried out, left to right: insertions create new facts that aren't readable during this step, and actions happen immediately.
4. A tuple that includes a fact removed earlier in the step is skipped.

**Commit.** At the end of the step, the new facts become visible, in canonical order. A new fact is dropped, and the error flag set, if its key is already taken by a visible fact or by an earlier new fact.

**Canonical order.** The order in which tuples are tried is part of the language, so that the Arduboy and the web runner always agree. Tuples are ordered by their first head's fact, then by the second head's, and so on, as written (*lexicographic order*, like words in a dictionary). An `-all{…}` head adds nothing to the order: it matches exactly once. Within one type:

- A pool-stored type (see [Storage](#storage)) is gone through in ascending slot order. A pool is a row of numbered slots. A new fact takes the lowest free slot at the moment it is added, and a removed fact's slot is free again immediately.
- A set-stored type is gone through in ascending order of its field values, the first field counting most: (0, 5) comes before (1, 0).

**Adding to a full pool** drops the new fact and sets the error flag.

**Evaluation order.** Expressions are worked out left to right. A query's arguments are worked out once, before it looks at any fact, so `coin(random(0, 15), Y)` draws one number.

### Properties

- **Every frame finishes.** Within a step, the readable facts only ever get fewer, so each rule tries a shrinking, finite set of tuples, and each body is finite.
- **Determinism.** A step's result depends only on the store, the buttons and the random number generator.
- **No propagation history.** Each tuple is tried at most once per step, so no tuple can fire twice in a step. Across frames, rules that remove nothing fire again every frame, on purpose; the state-growth restriction stops them from adding facts without end.
- **No rule sets itself off.** A rule's insertions aren't readable until the next step.
- **Bounded memory.** Every fact type has a fixed capacity.

### Consequences for programmers

- A change shows up in the next phase. A chain of reactions moves one rule per phase, so a chain of three takes up to three phases.
- When two rules in a phase could remove the same fact, the earlier rule wins. For example, if left and right are both pressed, the first movement rule removes the player, and the second finds no player to match.
- A later rule in the same phase does see removals made by earlier rules. For example, once the last coin is collected, a `not coin(_, _)` guard further down that phase is already true.

## Built-ins

**Events.** The button events below and the flags of phase headers are the only events. Rules can match and remove events but can't add them. The button events have `key(b)`, and so a cap of 6.

| Event | Present when |
| --- | --- |
| `pressed(b: button)` | button b went down since the previous frame |
| `released(b: button)` | button b came up since the previous frame |
| `held(b: button)` | button b is down now; added in every frame it is down |

**Phases.** `start` (once, at power-on) and `restart` (after `start`, and after any frame in which a rule called `restart`).

**Values**

| Name | Type | Meaning |
| --- | --- | --- |
| `frame` | whole number, 0…65535 | the number of frames since power-on; after 65535 it goes back to 0 |
| `width`, `height` | whole number | 128 and 64, the screen's size in pixels |
| `max_x`, `max_y` | whole number | 127 and 63, the x of the rightmost column and the y of the bottom row |

These four are the *screen constants*: they may also be used in constants, range bounds and `cap`.

**Functions**

| Call | Result |
| --- | --- |
| `abs(e)` | the absolute value of e: e without its minus sign |
| `min(a, b)`, `max(a, b)` | the smaller or the larger value |
| `random(lo, hi)` | a whole number from lo to hi, both included, from a 16-bit *xorshift* random number generator |
| `every(n)` | `true` when `frame % n == 0`, that is, once every n frames |

**Functions about pictures.** Here p is a sprite name. A sprite's size is known before the game runs, so these save working out sizes by hand.

| Call | Result |
| --- | --- |
| `width(p)`, `height(p)` | the size of sprite p, in pixels. These two may also be used in constants: `const right_edge = width - width(basket_pic).` |

**Functions about shapes.** Inside `touches`, `onscreen` and `offscreen`, a drawing action (`pixel`, `line`, `rect`, `fill`, `circle`, `disc` or `draw`) stands for a *shape*: the pixels it would light on a screen as big as the whole numbers go (see [Shapes](#shapes)). Nothing is drawn.

| Call | Result |
| --- | --- |
| `touches(s1, s2)` | `true` when shapes s1 and s2 have at least one pixel in common. `touches(draw(star_pic, X, Y), draw(basket_pic, B, 60))` is true when a lit pixel of the star would land on a lit pixel of the basket |
| `onscreen(s)` | `true` when every pixel of shape s is on the screen. `onscreen(draw(basket_pic, X, 60))` is true when drawing the basket at (X, 60) would not cut any of it off |
| `offscreen(s)` | `true` when no pixel of shape s is on the screen. `offscreen(draw(rock_pic, X, Y))` is true once the rock has gone completely out of sight |

- A shape partly on the screen is neither `onscreen` nor `offscreen`, so `offscreen(s)` is not the same as `not onscreen(s)`.
- Only a sprite's lit pixels count, at its current animation frame, so the empty corners of a round picture touch nothing. For a sprite's whole rectangle, use `fill(X, Y, width(p), height(p))`.
- Pixels off the screen count too, so two shapes can touch far off the screen.
- A shape with no pixels, like `fill(X, Y, 0, 5)`, touches nothing, and counts as both on the screen and off it.
- Shapes may appear only as the arguments of `touches`, `onscreen` and `offscreen`.
- Everything here is worked out exactly, so it never overflows.

**Functions about distances and angles.** An *angle* is a whole number of degrees, measured like a compass: 0 is up, 90 is right, 180 is down and 270 is left. Any whole number works as an angle: 360 is the same as 0, and −90 the same as 270.

| Call | Result |
| --- | --- |
| `dx(len, a)`, `dy(len, a)` | how far a step of length len in direction a goes across (x) and down (y). `dx(10, 90)` is 10 and `dy(10, 90)` is 0; `dy(10, 0)` is −10, because y grows downward on the screen. To move something 3 pixels in direction A: `ship(X + dx(3, A), Y + dy(3, A))` |
| `angle(x1, y1, x2, y2)` | the direction from (x1, y1) to (x2, y2), from 0 to 359, rounded to the nearest degree; 0 if the two points are the same. With `dx` and `dy`, it makes one thing move toward another |
| `distance(x1, y1, x2, y2)` | the straight-line distance between the two points, rounded to the nearest whole number |
| `manhattan(x1, y1, x2, y2)` | `abs(x2 - x1) + abs(y2 - y1)`: the distance when you can only go across and down, as on a grid |

Exactly how these round, so that every platform gets the same numbers:

- In `angle`, `distance` and `manhattan`, the difference across (x2 − x1) and then the difference down (y2 − y1, or y1 − y2 for `angle`) are worked out like any subtraction, so an overflow there is an error, as usual (see [Arithmetic](#arithmetic)).
- `dx` and `dy` use a table of 91 sines: S(d) is sin(d°) × 16384, rounded to the nearest whole number, for d from 0 to 90. For any angle a, first take a % 360 (from 0 to 359); call that b. Then sin a is S(b) if b ≤ 90, S(180 − b) if b ≤ 180, −S(b − 180) if b ≤ 270, and −S(360 − b) otherwise; and cos a is sin(a + 90). `dx(len, a)` is len × sin a / 16384, and `dy(len, a)` is −len × cos a / 16384, each rounded to the nearest whole number, halves away from zero. The only results too big for 32 bits are `dx(-2147483648, 270)` and `dy(-2147483648, 0)` (and the same angles plus any multiple of 360), which would be 2147483648; they overflow as usual.
- `angle` works with e = x2 − x1 (how far right) and n = y1 − y2 (how far up). It uses a table of 90 tangents: T(k) is tan((k + ½)°) × 65536, rounded to the nearest whole number, for k from 0 to 89. For two whole numbers u > 0 and v ≥ 0, let D(u, v) be the number of k for which v × 65536 ≥ u × T(k): the angle whose tangent is v / u, rounded to the nearest degree (halves up). Then the result is D(n, e) when e ≥ 0 and n > 0; 90 + D(e, −n) when e > 0 and n ≤ 0; 180 + D(−n, −e) when e ≤ 0 and n < 0; 270 + D(−e, n) when e < 0 and n ≥ 0; and 0 when e and n are both 0. A result of 360 becomes 0. The products are worked out exactly.
- `distance` is the square root of dx² + dy², worked out exactly and then rounded to the nearest whole number (a square root of a whole number is never exactly halfway). A result above 2147483647 overflows as usual.
- `manhattan` is exactly the expression `abs(x2 - x1) + abs(y2 - y1)`, overflow and all.

On the Arduboy, the random number generator starts from electrical noise, so each game is different. In the web runner and the tests it starts from a number called the *seed*, so that a game can be played again exactly. The web runner picks a seed at random and shows it under the screen; add `?seed=N` to the page's address to play with seed N again. Calls happen in canonical order, so a given seed always produces the same game.

**Actions** (in bodies only). Coordinates are in pixels from the top-left corner. Each drawing action lights the pixels of its shape (see [Shapes](#shapes)) that are on the screen; the rest are simply not drawn (*clipped*).

| Action | Effect |
| --- | --- |
| `draw(s, x, y)` | draw sprite s, at its current animation frame, with its top-left corner at (x, y) |
| `fill(x, y, w, h)` | a filled white rectangle, w wide and h high |
| `erase(x, y, w, h)` | a filled black rectangle |
| `rect(x, y, w, h)` | a rectangle's outline |
| `line(x1, y1, x2, y2)` | a line |
| `pixel(x, y)` | one white pixel |
| `circle(x, y, r)` | a circle's outline, with its centre at (x, y) and radius r |
| `disc(x, y, r)` | a filled white circle, with its centre at (x, y) and radius r |
| `text(x, y, "…")` | text, in the built-in font: each character is 6 pixels wide and 8 high |
| `number(x, y, e)` | the value of e, in decimal |
| `sound(s)` | start playing sound s, replacing any sound already playing |
| `song(s)` | keep playing sound s as a song, over and over, under the sounds (see below) |
| `restart` | run the `restart` phase at the end of this frame |
| `invert` | show this frame's picture inverted: lit pixels black, the rest white |

The screen is cleared at the start of each frame, so everything visible is drawn again in every frame, usually by rules in the last phase that remove nothing. Later drawing covers earlier drawing.

`invert` is cleared at the start of each frame too, so it lasts only for the frame in which a rule calls it; calling it more than once in a frame is the same as once. To keep the screen inverted, call it in every frame from a rule that removes nothing, such as `dark => invert.` while a `dark` fact is there; for a flash, call it for a few frames. It changes only what you see: drawing, `touches`, `onscreen` and `offscreen` work as usual. Like drawing, an `invert` in `start` or `restart` has no effect, because those run between frames.

`song` works the same way: a song plays while some rule calls `song` in every frame, such as `game(playing) => song(tune).`, and stops in the first frame with no call. If a frame calls it more than once, the last call wins. Any sound can be a song; it plays from its start, and when it ends it starts again. The song has a clock that starts in the frame where it is first called. Calling a different song starts that one from its start, with a new clock. A `sound` cuts the song off while the sound plays; when the sound ends, the song carries on where its clock says it is, as if it had kept playing quietly underneath. A `song` in `start` or `restart` has no effect.

### Shapes

These are the pixels of each shape on a screen as big as the whole numbers go: from −2147483648 to 2147483647 across and down. Drawing lights the ones on the real screen; `touches`, `onscreen` and `offscreen` look at all of them. A shape that would reach past the whole numbers, like a very wide `fill`, has no pixels out there, and those pixels don't count. The pixels are exactly those that Arduboy2's own drawing functions light, which are named in brackets.

| Shape | Pixels |
| --- | --- |
| `pixel(x, y)` | the pixel (x, y) |
| `fill(x, y, w, h)` | every pixel (px, py) with x ≤ px < x + w and y ≤ py < y + h; none if w ≤ 0 or h ≤ 0 (`fillRect`) |
| `rect(x, y, w, h)` | the pixels of `fill(x, y, w, h)` on its edge: those with px = x, px = x + w − 1, py = y or py = y + h − 1 (`drawRect`) |
| `line(x1, y1, x2, y2)` | in each column from the left end to the right end, one pixel: the one nearest to the straight line from the centre of one end pixel to the centre of the other. When two are equally near, it is the one nearer the left end's row. A *steep* line, one that goes further up or down than across, works the same with rows instead of columns, from the top end to the bottom end (`drawLine`, Bresenham's algorithm) |
| `circle(x, y, r)` | an outline, with its centre at (x, y) and radius r (`drawCircle`, the *midpoint* circle algorithm) |
| `disc(x, y, r)` | a filled circle: for r ≥ 1, each pixel (x + a, y + b) with a² + b² − max(\|a\|, \|b\|) < r²; for r = 0, the one pixel (x, y) (`fillCircle`) |
| `draw(p, x, y)` | the lit pixels of sprite p, at its current animation frame, with its top-left corner at (x, y) |

A negative radius gives a circle or disc no pixels, and a radius above 255 counts as 255. A line whose two ends are the same pixel is that one pixel.

Some shapes take longer to compare than others. `touches` with a sprite may look at each of its pixels. Two lines that run nearly side by side for a long way take the longest: the time grows with how far they run together. Lines that cross, or that stay a few hundred pixels long, are quick.

## Static checks

"Static" means: checked before the game runs. The compiler refuses a program with any of the errors below. Each message gives the file, line and column, and one plain sentence written for a child to read, such as:

```
coin_grab.rboy:12:31: `Z` is used here, but no head or earlier condition gives it a value.
```

**Errors**

- An unknown name, the wrong number of arguments, or an argument of the wrong type.
- An enum value that doesn't belong to the expected enum, or whose expected type is unknown.
- A variable in a guard or body that nothing gives a value to: no head, query argument or `V = e` before it. A local used outside its scope (see [Queries](#queries)). `V = e` where V already has a value.
- A rule with no heads.
- A rule outside a phase block; a phase block naming a phase that is neither declared nor `start` or `restart`; `start` or `restart` in the `phases` list.
- A rule outside `start` and `restart` that matches no event, removes no matched fact, and adds a type it neither clears with `-all{…}` nor limits in its guard (the state-growth restriction, under [Rules](#rules)).
- An `-all{…}` head listing something that isn't a fact type, or a type that another head of the same rule also matches.
- A state type without `cap` that doesn't use set storage. A `key()` that names no fields (for at most one fact, write `cap 1`).
- In a grid or list: a legend type without exactly two (grid) or one (list) whole number or range fields; a legend character listed twice; a character whose column or row is outside the range of its field; more facts of one type than its `cap`, or two facts with the same key. A list with more than one row.
- Sprite rows of different lengths; a sprite larger than 128×64; animation frames of different sizes; a character in a sprite row other than `#`, `.` or a space.
- A name declared twice, except the consecutive frames of one sprite. A constant, enum, fact type, flag, sprite or sound can't have a built-in name: the button events, `button` and its values, `start` and `restart`, `frame`, the screen constants, the functions and the actions. Phases and rules may reuse them, because their names are never used as values (a phase called `draw` is common), and so may the values of your own enums (see [Name resolution](#name-resolution)).
- A string anywhere except in sprite, grid and list rows or as the text of `text`.
- An argument of `touches`, `onscreen` or `offscreen` that isn't a shape; an action anywhere else in an expression.
- A rule body that adds an event (a button event or a flag).
- Declaration limits: more than one `fps`, or one outside 1…60; no `phases` declaration, more than one, more than 16 phases, or a phase listed twice; a `cap` outside 1…255; a `key` naming a field the type doesn't have; an enum with more than 256 values; a range bound outside −32768…65535, a range that fits neither in −32768…32767 nor in 0…65535, or a range whose low bound is above its high bound; a sound's pitch in Hz that is neither 0 nor 16…32767, a note name that isn't a note, rest or drum, a note outside `'C-4'`…`'B6'`, or a length outside 0…65535.
- Store memory above the budget. The message lists the bytes each type uses (see [Memory](#memory)).
- A frame whose worst-case matching cost is above the limit. The message lists the cost of each rule (see [Matching cost](#matching-cost)). The default limit is 160000 / fps checks (2666 at 60 fps).

**Warnings** point at likely mistakes, but don't stop the program.

- A fact type that rules match but nothing ever adds (no rule, grid or list).
- A fact type or flag that is added but never matched or queried.
- Two rules in one phase that can remove the same fact with different patterns. The warning names the earlier rule, which wins. Rules that remove it with the same pattern (the same up to renaming variables, like the four movement rules in the complete example) are the deliberate "first rule wins" pattern and get no warning.
- A query local used only once. It is probably a misspelled head variable; if not, write `_`.
- A `V = e` whose V is never used.
- A guard that is always false, or arithmetic on constants that overflows.
- A guard that compares a count of a type the rule adds, when the compiler can't tell whether it limits that type (see State-growth restriction, under [Rules](#rules)).

## Compilation

The compiler turns a program into one C++ file (an Arduino *sketch*, `.ino`) that uses the Arduboy2 and ArduboyTones libraries and builds with the standard Arduino tools. The same file runs on the Arduboy and in the Ardens emulator.

The **web runner** compiles the same generated code to WebAssembly, with a small layer for the screen, buttons and sound, and with tracing switched on, all in one web page. Because the code is shared, the web runner behaves exactly like the Arduboy. For the latest frame, it shows phase by phase the rules that fired and the facts they removed and added, then every fact in the store; and it lists every error, with its rule, phase and frame.

This section describes the parts of compilation that a game author can see: how facts are stored, how much memory they take, and how much work rules may do.

### Storage

Each fact type is stored in one of two ways, chosen by a fixed rule, so that canonical order is the same everywhere.

- **Set storage** is used for a state type whose `key` covers all of its fields, whose fields are all ranges, enums or `bool`, whose *domain* (the number of different facts possible: the product of the number of values of each field) is at most 1024, and which has no `cap` smaller than its domain. It uses two bits for each possible fact, one saying whether it is *live* and one whether it was *born* in the current step. A set is fast: asking whether a fact is there is a single bit test.
- **Pool storage** is used for every other type: a row of `cap` slots, each holding one fact's fields, plus the same two bits per slot.

For example, `state wall(x: 0..15, y: 0..6) key(x, y).` is a set: 16 × 7 = 112 possible walls, at 2 bits each. `state ghost(x: 0..15, y: 0..6) cap 2.` is a pool of 2 slots.

### Memory

- A pool type takes cap × (the bytes of one fact's fields), plus ⌈2 × cap / 8⌉ bytes of flags (⌈…⌉ means rounded up).
- A set type takes 2 × ⌈domain / 8⌉ bytes.
- All the types together, the *store*, must fit in a budget, set by the compiler option `--store-budget N`; the default is 1000 bytes. (The Arduboy's libraries and Ruleboy's runtime use about 1216 of the 2560 bytes of RAM, and the rest is needed for the *stack*, the memory a running program uses for its calculations.)

Sprites, sounds, grids and lists are kept in flash, and take no store memory. For the complete example below, the store needs 98 bytes:

| Type | Storage | Bytes |
| --- | --- | --- |
| `pressed`, `released`, `held` | pool, cap 6 each | 24 |
| `wall(0..15, 0..6)` | set, domain 112 | 28 |
| `coin(0..15, 0..6)` | set, domain 112 | 28 |
| `score`, `best`, `game` | pool, cap 1 each | 6 |
| `got_coin`, `caught` | pool, cap 1 each | 2 |
| `first` (a flag) | set, domain 1 | 2 |
| `ghost` | pool, cap 2 | 5 |
| `player` | pool, cap 1 | 3 |

`ruleboy report` prints this table for any program.

### Rule code

Each rule becomes nested loops, one per head, in the order written. Constant arguments and variables that already have values become tests inside the loops; a query on a set-stored type is a single bit test. When a firing removes the fact of an outer loop, that loop moves on to its next fact. No record is kept of which tuples have fired. For example:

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

### Matching cost

Every step tries every rule's tuples again. Ruleboy can't use CHR's usual shortcut of trying only tuples that include a newly added fact: rules that remove nothing (drawing, for example) must fire in every frame, and guards using `every`, `random` or `not` can change while no fact changes. So the cost of a rule depends on its heads, not on what changed. The compiler works out the most *checks* (facts looked at) each rule can make, from the capacities of its types.

Number the levels of a rule: its heads, in the order written, then the queries of its guard. For level i:

- A field is *fixed* if the head or query gives it as a constant or an expression, or as a variable that got its value at an earlier level. (`_`, and a variable getting its value here, leave it unfixed.)
- s\_i is the number of candidates looked at: 1 for a set-stored type whose fields are all fixed, and otherwise the type's capacity (or, for a set-stored type, the size of the part of its domain that isn't fixed).
- m\_i is the most matches it can have: 1 if the type's key fields are all fixed, and otherwise s\_i.
- An `-all{…}` head is a level with s\_i the sum of its types' capacities (it looks at every fact to clear it) and m\_i = 1.
- The guard's queries are costed the same way, as further levels. A group stops at its first solution, so this is an upper limit.

Level i is reached at most m\_1 × … × m\_(i−1) times, and each time looks at s\_i candidates, so the worst case for a rule with n levels is the following, plus the cost of its body queries (below):

```math
\mathrm{cost}(r) = \sum_{i=1}^{n} s_i \prod_{j<i} m_j
```

For the rule above, cost = 1 + 6 + 1 + 1 = 9: one `game` fact, six possible `pressed` events, one player, and one bit test for the wall.

Queries in the body run once per firing, and a rule fires at most once per head tuple. So each outermost query, `count(…)` or group in the body is costed as its own chain of levels, and that cost, multiplied by the product of the heads' m\_i (guard queries add no firings), is added to the rule's cost. For `player(X, Y) => number(X, Y, count(wall(_, _))).`, with `player` having `cap 1` and `wall` a set of domain 112, cost = 1 + 1 × 112 = 113.

The compiler reports the cost of every rule and every frame (`ruleboy report`), and refuses a program in which a frame costs more than the limit, which the compiler option `--cost-limit N` sets. The default, 160000 / fps checks, lets matching use about half of each frame at roughly 50 processor cycles per check, leaving the rest for drawing and the display. `start` and `restart` run between frames; their costs are reported separately and don't count toward a frame. The number of heads only matters through this cost, so there is no fixed limit on heads.

### Runtime errors

Dropped insertions (a full pool or a key conflict), division by zero and 32-bit overflow set the error flag, and the game carries on. In a debug build (`ruleboy build --debug`), a small marker blinks in the top-right corner of the screen. The web runner lists every such error with its rule, phase and frame.

## Grammar (EBNF)

This is the exact form of a program, in EBNF notation: `=` defines a rule of the grammar, `|` separates choices, `[ … ]` is optional, `{ … }` repeats zero or more times, words in quotes are written exactly as shown, and `(* … *)` is a comment. The terminals `name`, `var`, `int`, `char`, `note_name` and `string` are defined under [Lexical structure](#lexical-structure). Names are sorted into kinds after parsing: for example, `f(…)` in an expression is a function call or a query depending on what `f` names.

```
program     = { item } ;
item        = const_decl | enum_decl | fact_decl | sprite_decl | sound_decl
            | fps_decl | phases_decl | phase_block ;

const_decl  = "const" name "=" expr "." ;
enum_decl   = "enum" name "=" name { "|" name } "." ;
fact_decl   = "state" name [ "(" field { "," field } ")" ]
              { "cap" ( int | name ) | "key" "(" name { "," name } ")" } "." ;
                                                      (* "key": a name, read as the option only here;
                                                         cap's name: a constant *)
field       = name ":" type ;
type        = "bool" | "sprite" | "sound"
            | bound ".." bound
            | name ;                                   (* an enum *)
bound       = [ "-" ] ( int | name ) ;                (* name: a constant or screen constant *)
sprite_decl = "sprite" name "=" "art" string { string } "." ;
sound_decl  = "sound" name "=" "[" note { "," note } "]" "." ;
note        = ( int | char | note_name ) ":" int ;     (* pitch : ms *)
fps_decl    = "fps" int "." ;
phases_decl = "phases" name { "," name } "." ;

phase_block = name ":" [ name { "," name } "." ] { rule } ;   (* flags *)
rule        = [ name "@" ] head { "," head } "=>" [ group "|" ] body "." ;
head        = "-" "all" "{" name { "," name } "}"     (* clear these types *)
            | [ "-" ] pattern ;                       (* "-" = removed *)
pattern     = name [ "(" harg { "," harg } ")" ] ;
harg        = var | "_" | [ "-" ] int | "true" | "false" | name ;
body        = "true" | [ body_item { "," body_item } ] ;
body_item   = item_call | grid | list ;
item_call   = ( name | "sound" ) [ "(" arg { "," arg } ")" ] ;
                                                      (* insertion or action; "sound" = the sound action *)
arg         = expr | string ;                         (* string: text only *)
grid        = "grid" legends string { string } ;
list        = "list" legends string ;
legends     = "{" legend { "," legend } "}" ;
legend      = char "->" name ;

group       = cond { "," cond } ;                     (* "," = and; scopes locals *)
cond        = var "=" expr                            (* names a value *)
            | expr ;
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

A phase block's flag list is told apart from its first rule because a flag list has no `=>` before its `.`. The guard is found by looking for a `|` after `=>` that isn't inside brackets; expressions never contain `|` (they use `or`), so this is never ambiguous. Parentheses around a single condition just group it; parentheses around a list of conditions separated by commas form a group, whose `,` binds more loosely than `or`.

## Complete example

Coin grab: walk a maze collecting coins while a ghost chases you. The level is 16 × 7 squares (*tiles*) of 8 pixels, leaving the bottom 8 rows of pixels free for the score.

```ruleboy
# Coin grab: collect every coin; don't let the ghost catch you.

fps 30.
const tile = 8.

enum mode = playing | won | lost.

state player(x: 0..15, y: 0..6) cap 1.
state ghost(x: 0..15, y: 0..6) cap 2.
state wall(x: 0..15, y: 0..6) key(x, y).
state coin(x: 0..15, y: 0..6) key(x, y).
state score(n: 0..255) cap 1.
state best(n: 0..255) cap 1.
state game(m: mode) cap 1.
state got_coin cap 1.
state caught cap 1.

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

phases input, ghosts, collide, draw.

start: first.
  -first => best(0).

restart:
  -all{score, game, wall, coin, player, ghost} =>
    score(0), game(playing),
    grid { '#' -> wall, 'c' -> coin, '@' -> player, 'g' -> ghost }
      "################"
      "#@.....c.......#"
      "#.###.####.###.#"
      "#c#.........#c.#"
      "#.#.##g###..#..#"
      "#.c.######.c...#"
      "################".

input:
  # One tile per press, unless a wall is in the way.
  game(playing), pressed(left),  -player(X, Y) => not wall(X - 1, Y) | player(X - 1, Y).
  game(playing), pressed(right), -player(X, Y) => not wall(X + 1, Y) | player(X + 1, Y).
  game(playing), pressed(up),    -player(X, Y) => not wall(X, Y - 1) | player(X, Y - 1).
  game(playing), pressed(down),  -player(X, Y) => not wall(X, Y + 1) | player(X, Y + 1).
  # When the game is over, A records the best score and starts again.
  game(M), pressed(a), score(N), -best(B) => M != playing | best(max(B, N)), restart.

ghosts:
  # Twice a second, each ghost steps toward the player.
  # The first rule that fits removes the old ghost, so each ghost moves once.
  game(playing), player(PX, _), -ghost(X, Y) => every(15), PX < X, not wall(X - 1, Y) | ghost(X - 1, Y).
  game(playing), player(PX, _), -ghost(X, Y) => every(15), PX > X, not wall(X + 1, Y) | ghost(X + 1, Y).
  game(playing), player(_, PY), -ghost(X, Y) => every(15), PY < Y, not wall(X, Y - 1) | ghost(X, Y - 1).
  game(playing), player(_, PY), -ghost(X, Y) => every(15), PY > Y, not wall(X, Y + 1) | ghost(X, Y + 1).

collide:
  player(X, Y), -coin(X, Y), -score(N) => score(N + 1), got_coin.
  player(X, Y), ghost(X, Y), -game(playing) => game(lost), caught.
  -game(playing) => not coin(_, _) | game(won).

draw:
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

What this example shows:

- **Walls block movement** through guards: `not wall(X - 1, Y)`. If the guard is false, nothing happens.
- **One move per ghost:** the rules' order, plus removal, means the first direction that fits wins.
- **Removal in the same phase:** in `collide`, the win rule already sees the last coin gone.
- **Signals for effects:** `collide` adds `got_coin`, and `draw` removes it as it plays the sound, so the sound plays once.
- **Conditional drawing:** the two hero rules have opposite guards, so exactly one picture is drawn.
- **Animation:** `ghost_pic` is declared twice, so at 30 fps each of its two frames shows for 15 frames.
- **Start and restart:** `start` sets `best` once, through its flag `first`. `restart` runs after `start` and after every game: it clears and refills the level, the score and the mode. Nothing removes `best`, so it carries over from game to game.

## Open questions

These are things the language doesn't do yet, or may do differently later. Nothing here changes what a program means today.

* **Saved data.** Let chosen fact types survive power-off by storing them in EEPROM (the Arduboy's small permanent memory).

* **Budgets.** The defaults (1000 bytes; 160000 / fps checks) come from the device build: measured RAM and stack use, and cycles per check counted in the compiled machine code. Confirm the cost limit on hardware with `ruleboy build --profile`.
* **Head reordering.** The compiler could reorder heads to lower the cost, but that changes canonical order. It is safe only for rules that remove nothing and perform no actions.
* **Animation speed.** Every animation cycles in about a second. Some sprites may need their own speed, for example an `every N` option on the first frame.
* **Saturation or wrap-around.** Stored values saturate; games where things leave one edge of the screen and come back at the other would want wrap-around instead. Possibly a per-field option.
* **Key conflicts.** Dropping the new fact is safe but silent on the device. Replacing the old fact is the alternative.
* **Arduboy FX.** The FX model's extra flash could hold large grids and sprite sheets.

## Glossary

- **Action:** something a rule body does besides adding facts, such as `draw` or `sound`.
- **Angle:** a direction in whole degrees, like a compass: 0 up, 90 right, 180 down, 270 left.
- **Body:** the part of a rule after `=>` (and after the guard, if there is one): what the rule does when it fires.
- **Canonical order:** the fixed order in which tuples are tried and new facts committed; part of the language, so every platform agrees.
- **Cap:** the most facts of a type that can be alive at once.
- **CHR (Constraint Handling Rules):** the rule language Ruleboy's rules come from.
- **Commit:** the end of a step, when the facts added during it become visible.
- **Domain:** all the different facts a type could have; its size is the product of the number of values of each field.
- **Enum:** a type with a fixed list of named values.
- **Error flag:** a marker set when something goes wrong at runtime (a dropped fact, a division by zero, an overflow); the game carries on.
- **Event:** a fact Ruleboy adds and clears by itself: the button events and flags.
- **Fact:** one instance of a fact type: one true statement about the game right now.
- **Fact type:** a kind of fact, declared with `state`, with named fields.
- **Field:** one named value of a fact, such as `x`.
- **Fire:** a rule *fires* on a tuple when the heads match and the guard is true; its body is then carried out.
- **Flag:** an event with no fields, added when its phase starts and cleared when it ends.
- **Frame:** one picture of the game; every frame runs every phase once.
- **Function:** a built-in name that works out a value from the values in its brackets, such as `abs(X)` or `distance(X, Y, 0, 0)`. Unlike a query, it doesn't look at the facts.
- **Group:** conditions separated by commas, which must all hold; locals bound in it are visible to its later conditions.
- **Guard:** conditions between `=>` and `|` that must be true for a rule to fire.
- **Head:** a fact pattern before `=>`, which must match a fact for the rule to fire; with `-`, the fact is removed. (`-all{…}` is a special head that always matches.)
- **Hz (hertz):** how many times a second something repeats; a sound's pitch is the number of beeps per second.
- **Key:** fields that may not repeat: at most one fact per combination of their values.
- **Local:** a variable that gets its value inside an expression, from a query or `V = e`, rather than from a head.
- **Phase:** a named part of each frame, in which the rules of that phase each get one look at the facts.
- **Pool:** storage as a row of slots, one fact per slot.
- **Query:** a fact pattern used inside an expression, asking whether matching facts exist.
- **Range:** the type of a number field, `lo..hi`: the whole numbers from lo to hi.
- **Readable:** a fact that rules can see in the current step: visible when the step began and not yet removed.
- **Remainder:** what `%` gives: what is left over after taking away as many whole copies of the divisor as fit. In Ruleboy it is never negative.
- **Rest:** a silent note, pitch 0 or `'-'`.
- **Saturate:** clamp a value to the nearest one that fits a field's range.
- **Screen constants:** `width`, `height`, `max_x` and `max_y`, the screen's size and its last column and row (128, 64, 127 and 63).
- **Shape:** the pixels a drawing action would light, used by `touches`, `onscreen` and `offscreen` to compare things without drawing them.
- **Set:** storage as two bits (live and born) per possible fact; for small domains whose key covers every field.
- **Semitone:** the smallest step between notes; twelve of them make an octave, which doubles the pitch.
- **Signal:** a fact with no fields used to pass a message to a later phase, such as `got_coin`.
- **Singleton:** a fact type with `cap 1`, so at most one of its facts is alive at a time, such as the player.
- **Song:** a sound played over and over by `song(s)`, under the other sounds.
- **Step:** one pass of a phase's rules over the facts; a phase runs as one step.
- **Store:** all the facts alive right now.
- **Tuple:** one combination of facts, one for each head of a rule.
- **Variable:** a name starting with an uppercase letter, which takes its value from a fact or an expression; `_` is a variable whose value is never used.
