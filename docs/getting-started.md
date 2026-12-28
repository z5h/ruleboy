# Getting started

This guide builds a small game, **Star catch**, in five steps. You move a basket along the bottom of the screen and catch the stars that fall from the sky. Each step adds one or two ideas and ends with a game you can play.

You don't need to have programmed before. If you have, some of this will feel strange at first: there are no loops, no `if`, and no variables that you change. That's on purpose, and by the end you'll see why it works.

Every step is a complete program in [`docs/tutorial/`](tutorial/). Type it in yourself if you can; that's the best way to learn it.

## Before you start

You need the `ruleboy` compiler. The [README](../README.md#try-it) says how to get it. `make dist` puts it in the project folder, as the file `ruleboy`. Copy it into a folder on your PATH, such as `~/.local/bin` or `/usr/local/bin`, so you can type `ruleboy` anywhere. (Or, from the project folder, type `./ruleboy` instead of `ruleboy`.)

Make a folder for your game, and save each step there as you type it in. Then, to play a program in your browser:

```
ruleboy run star.rboy
```

To play one of the finished steps instead, give its path: `ruleboy run docs/tutorial/step1.rboy` from the project folder.

`run` checks the program, builds it, and opens a page where it runs. The page is saved as `out/star/star.html`, in the folder you ran the command in. All the commands are listed in [Commands](commands.md).

The page shows the Arduboy's screen, with buttons to its left. Under it are your program and, beside that, a panel that shows what each rule did. Use the arrow keys for the Arduboy's arrows, Z or A for its A button, and X or S for B; a small table beside the screen reminds you. P pauses and N steps one frame at a time.

If something is wrong with the program, `ruleboy` says what and where instead, like this:

```
star.rboy:17:20: `Y` is used here, but no head or earlier condition gives it a value.
```

That means line 17, column 20. Fix that spot and run it again.

## The big idea

A Ruleboy game is made of **facts** and **rules**.

- A **fact** is one small thing that is true right now: "the basket is at x = 58", "there is a star at (40, 12)", "the score is 3". All the facts together are the game's whole state. Nothing else is remembered.
- A **rule** says what changes when certain facts are there: "if the left arrow is held and the basket is at X, then the basket is now at X − 2".

The Arduboy shows a new picture many times a second. Each picture is a **frame**. In every frame, Ruleboy runs your rules in a few **phases**, in an order you choose: for example, first move things, then check what hit what, then draw. That's all a game is: facts, and rules that change them, frame after frame.

## Step 1: a basket on the screen

```ruleboy
fps 30.

state basket(x: 0..116) cap 1.

sprite basket_pic = art
  "#..........#"
  "#..........#"
  "############"
  ".##########.".

phases draw.

start: first.
  -first => basket(58).

draw:
  basket(X) => draw(basket_pic, X, 60).
```

Line by line:

- `fps 30.` The game runs at 30 frames per second. Every declaration and every rule ends with a full stop, even when it takes several lines.
- `state basket(x: 0..116) cap 1.` declares a kind of fact, called a **fact type**. A basket fact has one **field**, `x`, a whole number from 0 to 116. (The screen is 128 pixels wide and the basket is 12, so 116 is as far right as it fits.) `cap 1` means there is at most one basket.
- `sprite basket_pic = art …` is a picture, drawn with text: `#` is a lit pixel and `.` an unlit one.
- `phases draw.` lists the phases of each frame. For now there is just one, `draw`.
- `start: first.` begins the rules of `start`, a phase that runs once, when the game is switched on. `first` is a **flag**: a fact that Ruleboy puts there when the phase begins.
- `-first => basket(58).` is a rule. Before the `=>` are its **heads**, the facts it needs. After it is its **body**, what it does. The `-` means "remove this fact". So: when `first` is there, remove it and add a basket at x = 58. Because `first` is there only once, this rule runs only once.
- `draw:` begins the rules of the `draw` phase. It ends with a colon, not a full stop, because the rules after it belong to it.
- `basket(X) => draw(basket_pic, X, 60).` For the basket, whatever its x, draw the picture there, 60 pixels down. `X` is a **variable**: names that start with a capital letter take their value from the fact that matched. This rule has no `-`, so it removes nothing and runs again every frame. That's how drawing works: the screen is cleared at the start of every frame, and the draw rules paint everything again.

Save it as `star.rboy` and run it with `ruleboy run star.rboy`. You should see the basket at the bottom of the screen. It can't move yet.

## Step 2: moving the basket

The Arduboy tells your rules which buttons are down by adding facts at the start of every frame: `held(left)` while the left arrow is held down, `pressed(left)` in the frame it goes down, and `released(left)` in the frame it comes up. These facts last one frame. Facts like these, which Ruleboy adds and clears by itself, are called **events**. Flags are events too.

Add a phase before `draw`:

```ruleboy
phases move, draw.
```

and its rules:

```ruleboy
move:
  held(left),  -basket(X) => onscreen(draw(basket_pic, X - 2, 60)) | basket(X - 2).
  held(right), -basket(X) => onscreen(draw(basket_pic, X + 2, 60)) | basket(X + 2).
```

Read the first rule aloud: *when left is held, and there's a basket at X, and the basket would still be on the screen at X − 2, then remove that basket and add one at X − 2.*

- A rule can have several heads, separated by commas. All of them must match for the rule to run.
- Between `=>` and `|` is the rule's **guard**: conditions that must be true too. `onscreen(draw(basket_pic, X - 2, 60))` is a built-in **function**: it is true when drawing the basket at (X − 2, 60) would put all of it on the screen. Inside `onscreen`, `draw(…)` doesn't draw anything; it only says which pixels to look at. Ruleboy knows what `basket_pic` looks like, so you don't have to work out its size. If it's false, the rule does nothing, so the basket stops at the edge.
- "Moving" the basket is really replacing it: the old fact is removed and a new one is added. There is no way to change a fact in place.

There is one more thing to know, and it matters a lot later: **a fact added in a phase can't be seen until the next phase.** The new basket shows up in `draw`, not in the rest of `move`. So if both arrows are held, the first rule removes the basket and adds a new one, and the second rule finds no basket left: the first rule wins.

Run it and move the basket with the arrows.

## Step 3: falling stars

```ruleboy
state star(x: 0..124, y: 0..63) cap 3.
```

A star has two fields, its position. `cap 3` means there can be at most three stars at once. Every fact type needs a limit like this, because the Arduboy has very little memory and Ruleboy sets aside the space for every fact before the game starts.

The stars get their own phase, between moving and drawing:

```ruleboy
phases move, fall, draw.
```

```ruleboy
fall: tick.
  # Once a second, a new star appears at the top, at most three at a time.
  -tick => every(30), count(star(_, _)) < 3 | star(random(0, 124), 0).
  # Every other frame, each star falls one pixel.
  -star(X, Y) => every(2), Y < 60 | star(X, Y + 1).
  # A star that reaches the ground disappears.
  -star(X, Y) => Y >= 60 | true.
```

Lines starting with `#` are comments, for people to read. Ruleboy ignores them.

- `fall: tick.` gives the phase a flag, `tick`, which is added every time the phase runs. The first rule removes it, so it can run at most once per frame.
- `every(30)` is true once every 30 frames: once a second at 30 fps.
- `count(star(_, _))` is the number of stars. `_` means "any value, I don't care which". A fact type used inside a guard like this is a **query**: it asks about facts without matching them as heads.
- `random(0, 124)` is a random whole number from 0 to 124.
- The second rule has a star as its head, so it runs once for *every* star. Each star is replaced by one a pixel lower.
- The third rule removes a star that reached the ground. Its body is `true`, which means "nothing else to do".

Why does the second rule need `Y < 60`? Without it, both star rules could match a star on the ground. The first rule in the phase would win, and the star would keep sinking. With opposite guards, exactly one of them fits.

Finally, draw the stars, with a new sprite:

```ruleboy
sprite star_pic = art
  ".#."
  "###"
  ".#.".
```

```ruleboy
  star(X, Y) => draw(star_pic, X, Y).
```

## Step 4: catching stars

Now the stars need to land in the basket. Two new fact types:

```ruleboy
state score(n: 0..9999) cap 1.
state caught cap 1.
```

The score is a whole number from 0 to 9999. If it ever tried to go higher, it would stay at 9999: a number that doesn't fit its range is moved to the nearest end. `caught` has no fields at all: it's a **signal**, a fact that is either there or not. We'll use it to play a sound.

The score starts at zero, so the `start` rule adds it too:

```ruleboy
  -first => basket(58), score(0).
```

A new phase, `catch`, comes after the stars fall:

```ruleboy
phases move, fall, catch, draw.
```

```ruleboy
catch:
  basket(B), -star(X, Y), -score(N) => touches(draw(star_pic, X, Y), draw(basket_pic, B, 60))
    | score(N + 1), caught.
```

This rule has three heads: the basket (which it keeps), a star (which it removes) and the score (which it replaces). The guard uses another built-in function, `touches`: it is true when the star drawn at (X, Y) and the basket drawn at (B, 60) would light at least one pixel in common. Only lit pixels count, so a star that falls into the basket's open top is caught when it reaches the bottom, or when it clips a side. `touches` works with every drawing action, so `touches(disc(X, Y, 3), line(0, 50, 127, 50))` asks whether a ball touches a line. A rule can be split over several lines; it ends at the full stop.

Then, in `draw`, show the score and play a sound:

```ruleboy
sound blip = [1500:30, 2000:50].
```

```ruleboy
  score(N) => text(0, 0, "Score"), number(36, 0, N).
  -caught => sound(blip).
```

A sound is a list of notes, each a pitch in Hz and a length in milliseconds. The `caught` signal is added in `catch` and removed in `draw` while the sound plays, so the sound plays once per catch.

Pitches can also be written as note names, like `'C'`, `'F#1'` or `'Bb-1'`, with `'-'` for a rest and `'kick'`, `'snare'` and `'hat'` for drums. For music, a rule such as `game(playing) => song(tune).` plays a sound over and over, and picks it up again after each sound effect; see Sounds and `song` in the [spec](spec.md).

Here's a question to think about. If two stars land in the basket in the same frame, the first catch removes the score and adds a new one, which the rest of the phase can't see yet. So the second star waits. It's caught a frame later, while it's still at the bottom of the basket.

## Step 5: missing, and playing again

The last step makes it a real game: three missed stars and it's over, and A starts a new game. It changes most parts of the program, so each part that changes is shown whole. If you get lost, the finished game is in [`tutorial/step5.rboy`](tutorial/step5.rboy).

### New declarations

Add these after `fps 30.`:

```ruleboy
enum mode = playing | over.
```

An **enum** is a type with a few named values. The game is either `playing` or `over`.

Add three fact types after `caught` from step 4: the number of misses, whether the game is on, and a signal for a missed star.

```ruleboy
state misses(n: 0..3) cap 1.
state game(m: mode) cap 1.
state missed cap 1.
```

And a second sound, after `blip`:

```ruleboy
sound thud = [200:120].
```

### Starting, and starting again

Starting again needs a second built-in phase, `restart`. It runs once when the game is switched on, right after `start`, and again after any frame in which a rule says `restart`. Everything a new game needs is set up here, so **delete the `start` rule from step 4** (both lines, `start: first.` and `-first => …`) and put this in its place:

```ruleboy
restart:
  -all{basket, star, score, misses, game} =>
    basket(58), score(0), misses(0), game(playing).
```

`-all{…}` is a special head. It removes *every* fact of the listed types, and it always matches, even when there are none. So this rule clears the old game and sets up a new one.

A program can have both phases. `start` is for things set up only once, when the game is switched on; `restart` for things set up again for every game. Anything `restart` doesn't clear carries over to the next game. A best score could work that way: `start` adds it, and `restart` leaves it alone.

### Stopping when the game is over

The rules that move things should only run while the game is on, so they get a new first head, `game(playing)`. Here is the whole `move` phase now:

```ruleboy
move:
  game(playing), held(left),  -basket(X) => onscreen(draw(basket_pic, X - 2, 60)) | basket(X - 2).
  game(playing), held(right), -basket(X) => onscreen(draw(basket_pic, X + 2, 60)) | basket(X + 2).
  game(over), pressed(a) => restart.
```

The last rule is new: when the game is over and A is pressed, it calls the action `restart`.

The `fall` phase changes in two ways. Its rules get `game(playing)` too, and the last rule, which made a star disappear at the ground, is replaced by one that counts a miss:

```ruleboy
fall: tick.
  # Once a second, a new star appears at the top, at most three at a time.
  game(playing), -tick => every(30), count(star(_, _)) < 3 | star(random(0, 124), 0).
  # Every other frame, each star falls one pixel.
  game(playing), -star(X, Y) => every(2), Y < 60 | star(X, Y + 1).
  # A star that reaches the ground is missed.
  game(playing), -star(X, Y), -misses(M) => Y >= 60 | misses(M + 1), missed.
```

Make sure the old rule (`-star(X, Y) => Y >= 60 | true.`) is gone. If it stayed, it would come first, win every time, and no miss would ever count.

The `catch` phase gets a second rule, which ends the game at the third miss:

```ruleboy
catch:
  basket(B), -star(X, Y), -score(N) => touches(draw(star_pic, X, Y), draw(basket_pic, B, 60))
    | score(N + 1), caught.
  -game(playing), misses(3) => game(over).
```

The catch rule doesn't need `game(playing)`: once the game is over, nothing moves, so no star can land in the basket.

### Drawing

Finally, the whole `draw` phase: it also shows the misses and the game-over box, and plays a sound for a miss.

```ruleboy
draw:
  basket(X) => draw(basket_pic, X, 60).
  star(X, Y) => draw(star_pic, X, Y).
  score(N) => text(0, 0, "Score"), number(36, 0, N).
  misses(M) => text(80, 0, "Miss"), number(110, 0, M).
  game(over) => erase(28, 22, 72, 20), text(37, 24, "Game over"), text(37, 32, "A: again").
  -caught => sound(blip).
  -missed => sound(thud).
```

`erase` draws a black box, so the text is easy to read over the stars.

Run it, and play.

## Looking inside

Pause the game with P, and step with N. The panel beside your program shows, phase by phase, every rule that changed something in the last frame: its text, how often it ran, and the facts it removed (`−`) and added (`+`). Under that is every fact in the game. Rules that only draw are counted, not listed. Lines of rules that ran are marked in the program.

When the game doesn't do what you expect, this is the place to look. Find the frame where it goes wrong, and see which rule ran, or which one didn't. Below the facts is a list of **Errors**: if a fact seems to vanish, look there. A fact is dropped, for example, when its type already has as many facts as its `cap` allows.

R starts the game again as if the Arduboy had just been switched on. That isn't the same as your `restart` rule: R throws away every fact, even ones your `restart` keeps on purpose, like a best score. The other keys are listed in [Commands](commands.md#the-web-page).

You can give a rule a name, so it's easier to spot there and in `ruleboy`'s messages: write the name and `@` in front of it, as in `catch_star @ basket(B), -star(X, Y), … => …`. A rule without a name is called after its phase and line, like `catch:50`.

## Things to try

- Make the basket faster, or the stars fall faster as the score grows (look at how `every(2)` could depend on the score).
- Add a best score that survives a new game. Which rule must not clear it?
- Make some stars worth more: give `star` a third field.
- Make stars fall at a slant: give `star` a direction, and move it with `dx` and `dy`, which tell you how far a step goes across and down at any angle. The [specification](spec.md#built-ins) lists these and the other built-in functions, like `distance` and `angle`.
- Run `ruleboy report star.rboy`. It shows how much memory each fact type uses, and how much work each rule may do in a frame. The Arduboy is small, and Ruleboy checks that your game fits.

## Putting it on an Arduboy

With an Arduboy plugged in and switched on:

```
ruleboy upload star.rboy
```

This needs `arduino-cli` and two Arduboy libraries. `make setup` installs them in the project's `.arduino/` folder, and `ruleboy` finds them there. If something is missing, `ruleboy` says how to install it. Without an Arduboy, `ruleboy hex star.rboy` writes `out/star/build/star.ino.hex`, which the [Ardens](https://github.com/tiberiusbrown/Ardens) emulator can play.

## Compared with C++

Most Arduboy games are written in C++ with the Arduboy2 library. For comparison, [`tutorial/star_catch_native/star_catch_native.ino`](tutorial/star_catch_native/star_catch_native.ino) is Star catch written that way, by hand, as cleanly as we could. Here is catching a star in each:

```ruleboy
catch:
  basket(B), -star(X, Y), -score(N) => touches(draw(star_pic, X, Y), draw(basket_pic, B, 60))
    | score(N + 1), caught.
```

```cpp
    for (Star &s : stars) {
      if (s.live && arduboy.collide(Rect(s.x, s.y, 3, 3), Rect(basketX, basketY, 12, 4))) {
        s.live = false;
        score++;
        caught = true;
      }
    }
```

Arduboy2's `collide` compares the pictures' rectangles, so the C++ basket catches a star as soon as it reaches the rim. Comparing lit pixels, as `touches` does, would take a loop over both pictures.

The C++ version is about twice as long (102 lines to 44, not counting blank lines and comments), mostly because it has to say how: the array of stars, the `live` marker on each, the loops, the order in which everything happens each frame. In Ruleboy, the store, the loops and the order of a frame come from the facts and phases you declare.

The C++ version is smaller on the Arduboy: 9816 bytes of flash to Ruleboy's 15286, and 1250 bytes of RAM to 1278. The difference is Ruleboy's runtime and the more general code it generates; both versions leave most of the Arduboy's 28672 bytes free.

What Ruleboy gives in return: it checks before you play that the game fits in memory and can't take too long in a frame; the web runner shows every fact and every rule that ran; and every rule's effect is in one place, instead of spread through `loop()`.

## Where next

- [`examples/`](../examples/) has three bigger games: [coin_grab](../examples/coin_grab.rboy) (a maze with a ghost), [sky_guard](../examples/sky_guard.rboy) (stop the missiles) and [maze_walk](../examples/maze_walk.rboy) (a maze bigger than the screen), and [jukebox](../examples/jukebox.rboy), which plays songs with notes and drums.
- The [language specification](spec.md) explains every part of Ruleboy exactly.
