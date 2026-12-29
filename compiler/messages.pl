/*  All user-facing message texts.

    A message is msg(Severity, Code, Pos, Args), with Severity error or
    warning and Pos either pos(Line, Col) or none. Each text is one plain
    sentence a child can act on. Code is printed with backticks.

    Printed form:  file.rboy:12:31: `Z` is used here, but no head gives it a value.
*/

:- module(messages,
          [ msg_line/3,             % +File, +Msg, -String
            print_msgs/3,           % +Stream, +File, +Msgs
            print_text/3,           % +Stream, +Code, +Args
            print_report/2,         % +Stream, +Report
            print_flash/4           % +Stream, +Flash, +Max, +Groups
          ]).

%!  print_report(+Out, +Report)
%
%   The output of `ruleboy report` (see ruleboy.pl, report/3).

print_report(Out, report(Rows, Total, Budget, PhaseCosts, Frame, Limit, OnceCosts)) :-
    format(Out, "Memory: ~d of ~d bytes~n", [Total, Budget]),
    forall(member(row(N, St, Cap, B), Rows),
           ( storage_text(St, Cap, S),
             format(Out, "  ~w~t~16|~w~t~36|~t~d~41|~n", [N, S, B]) )),
    format(Out, "Matching cost: ~d of ~d checks per frame at worst~n", [Frame, Limit]),
    print_phase_costs(Out, PhaseCosts),
    (   OnceCosts == []
    ->  true
    ;   format(Out, "Run once, between frames (not counted above):~n", []),
        print_phase_costs(Out, OnceCosts)
    ).

%!  print_flash(+Out, +Flash, +Max, +Groups)
%
%   `ruleboy hex --sizes`: where the flash goes, from flash.pl's groups.

print_flash(Out, Flash, Max, Groups) :-
    format(Out, "Flash: ~d of ~d bytes~n", [Flash, Max]),
    forall(member(group(Key, Bytes, Items), Groups),
           ( msg_text(flash_group(Key), [], Label),
             format(Out, "  ~w~t~50|~t~d~56|~n", [Label, Bytes]),
             forall(member(N-B, Items),
                    ( item_label(N, L),
                      format(Out, "    ~w~t~50|~t~d~56|~n", [L, B]) )) )).

item_label(main, L) :- !, msg_text(flash_main, [], L).
item_label(N, L) :-
    atom_length(N, Len),
    (   Len > 44 -> sub_atom(N, 0, 43, _, N1), atom_concat(N1, '…', L) ; L = N ).

print_phase_costs(Out, PhaseCosts) :-
    forall(member(phase(Ph, PC, RCs), PhaseCosts),
           ( format(Out, "  phase ~w~t~36|~t~d~41|~n", [Ph, PC]),
             forall(member(R-C, RCs),
                    format(Out, "    ~w~t~36|~t~d~41|~n", [R, C])) )).

storage_text(set(D), _, S) :- !, format(string(S), "set, domain ~d", [D]).
storage_text(pool, Cap, S) :- format(string(S), "pool, cap ~d", [Cap]).

print_msgs(Out, File, Msgs) :-
    forall(member(M, Msgs),
           ( msg_line(File, M, Line),
             format(Out, "~s~n", [Line]) )).

%!  print_text(+Out, +Code, +Args)
%
%   A message that is about no file, such as the usage text.

print_text(Out, Code, Args) :-
    msg_text(Code, Args, Text),
    format(Out, "~w~n", [Text]).

msg_line(File, msg(Sev, Code, Pos, Args), Line) :-
    msg_text(Code, Args, Text),
    severity_prefix(Sev, Prefix),
    (   Pos = pos(L, C)
    ->  format(string(Line), "~w:~d:~d: ~w~w", [File, L, C, Prefix, Text])
    ;   format(string(Line), "~w: ~w~w", [File, Prefix, Text])
    ).

severity_prefix(error, "").
severity_prefix(warning, "warning: ").
severity_prefix(info, "").

msg_text(Code, Args, Text) :-
    (   phrase(message(Code, Args), Parts)
    ->  maplist(part_string, Parts, Strings),
        atomics_to_string(Strings, Text)
    ;   format(string(Text), "Internal error: no message for ~q.", [Code-Args])
    ).

part_string(Fmt-Args, S) :- format(string(S), Fmt, Args).

%!  message(+Code, +Args)// is semidet.

% ---- the command line

message(usage, [Prog]) -->
    [ "Usage: ~w COMMAND game.rboy~n"-[Prog],
      "  check   look for mistakes~n"-[],
      "  report  check, then show the memory and the time each rule may take~n"-[],
      "  build   write the Arduboy sketch, out/game/game.ino~n"-[],
      "  web     write a web page that plays the game, out/game/game.html~n"-[],
      "  run     write the web page and open it~n"-[],
      "  upload  put the game on the Arduboy (plugged in and switched on)~n"-[],
      "  hex     write the .hex file, for Ardens or for uploading yourself~n"-[],
      "  interp  run the game in the test interpreter and print what happens~n"-[],
      "  parse   print the program as Ruleboy reads it~n"-[],
      "Options: -o DIR (instead of out), --debug, --profile, --store-budget N,~n"-[],
      "--cost-limit N; for hex and upload: --sizes (where the flash goes);~n"-[],
      "for upload: --port PORT; for interp: --inputs FILE, --seed N, --frames N."-[] ].
message(unknown_command, [Cmd, Prog]) -->
    [ "`~w` is not a command; run `~w` alone to see the commands."-[Cmd, Prog] ].

% ---- files

message(file_not_found, []) -->
    [ "I can't find this file."-[] ].
message(built, [Path]) -->
    [ "Wrote the sketch `~w`."-[Path] ].
message(web_built, [Path]) -->
    [ "Wrote the web page `~w`."-[Path] ].
message(no_arduboy_lib, [Path]) -->
    [ "I can't find the Arduboy2 library (`~w`), so run `make setup` first."-[Path] ].
message(no_tool, [Tool, Hint]) -->
    [ "I can't find `~w`, which the web runner needs; ~w."-[Tool, Hint] ].
message(web_compile_failed, [Output]) -->
    [ "The web build failed, which is a bug in Ruleboy; please report it with this output:~n~w"-[Output] ].
message(open_page, [Path]) -->
    [ "Open `~w` in a browser to play."-[Path] ].

% ---- the Arduboy (device.pl)

message(no_arduino_cli, []) -->
    [ "I can't find `arduino-cli`, which puts games on the Arduboy; install it (on a Mac: `brew install arduino-cli`)."-[] ].
message(no_avr_core, []) -->
    [ "arduino-cli can't build for the Arduboy yet; run `arduino-cli core update-index` and then `arduino-cli core install arduino:avr`."-[] ].
message(no_arduboy_libs, [Missing, Specs]) -->
    { atomic_list_concat(Missing, ' and ', Names),
      ( Missing = [_] -> Word = library ; Word = libraries ) },
    [ "arduino-cli doesn't have the ~w ~w yet; run `arduino-cli lib install ~w`."-[Names, Word, Specs] ].
message(need_rosetta, []) -->
    [ "The Arduino tools need Rosetta on this Mac; run `softwareupdate --install-rosetta`, then try again."-[] ].
message(too_big_flash, [Flash, Max]) -->
    [ "The game needs ~d bytes of the Arduboy's flash, but there are only ~d; make it smaller, for example with fewer sprites or less text."-[Flash, Max] ].
message(device_compile_failed, [Output]) -->
    [ "The Arduboy build failed, which is a bug in Ruleboy; please report it with this output:~n~w"-[Output] ].
message(hex_built, [Hex, Sizes]) -->
    { sizes_text(Sizes, Uses) },
    [ "Wrote `~w`~w."-[Hex, Uses] ].
message(uploaded, [Port, Sizes]) -->
    { sizes_text(Sizes, Uses) },
    [ "The game is on the Arduboy (`~w`)~w."-[Port, Uses] ].
message(no_avr_nm, []) -->
    [ "I can't find `avr-nm`, which comes with arduino-cli's AVR compiler, so I can't show where the flash goes; check that `arduino-cli core install arduino:avr` worked."-[] ].
message(flash_main, []) -->
    [ "main (the phases and most rules)"-[] ].
message(flash_group(rules), []) --> [ "your rules (the generated code)"-[] ].
message(flash_group(sprites), []) --> [ "sprites"-[] ].
message(flash_group(sounds), []) --> [ "sounds"-[] ].
message(flash_group(text), []) --> [ "text in `text` actions"-[] ].
message(flash_group(grids), []) --> [ "grids and lists"-[] ].
message(flash_group(runtime), []) --> [ "Ruleboy's runtime (drawing, text, maths, songs)"-[] ].
message(flash_group(font), []) --> [ "the font: the characters `text` and `number` use"-[] ].
message(flash_group(arduboy2), []) --> [ "Arduboy2 library (screen, buttons, sprites)"-[] ].
message(flash_group(tones), []) --> [ "ArduboyTones library (sound)"-[] ].
message(flash_group(core), []) --> [ "Arduino core (USB, timers), in every game"-[] ].
message(flash_group(libc), []) --> [ "C library (long maths, start-up)"-[] ].
message(flash_group(other), []) --> [ "other"-[] ].
message(flash_group(unnamed), []) --> [ "unnamed (interrupt table, padding)"-[] ].
message(no_arduboy, []) -->
    [ "I can't find an Arduboy; plug it in with a USB cable that carries data, switch it on, and try again."-[] ].
message(many_arduboys, [Ports]) -->
    [ "I found more than one board (~w); choose one with `--port`."-[Ports] ].
message(upload_failed, [Port, Output]) -->
    [ "I couldn't send the game to the Arduboy on `~w`; turn it off, hold UP while you turn it on, and try again. What arduino-cli said:~n~w"-[Port, Output] ].

% ---- lexical errors

message(bad_char, [Code]) -->
    { show_code(Code, S) },
    [ "The character ~w can't be used in a Ruleboy program."-[S] ].
message(unterminated_string, []) -->
    [ "This string has no closing `\"`; end it on the same line."-[] ].
message(bad_escape, [Esc]) -->
    [ "`~w` is not an escape Ruleboy knows; write `\\\\` for a backslash."-[Esc] ].
message(bad_number, [Text]) -->
    [ "`~w` is not a number; numbers look like `42`, `0x2A` or `0b101010`."-[Text] ].
message(underscore_name, [Text]) -->
    [ "`~w` can't start with `_`: names start with a small letter, variables with a capital letter, and `_` stands alone."-[Text] ].
message(bad_char_literal, []) -->
    [ "A character is one symbol between single quotes, like `'#'` or `'\\''`."-[] ].

% ---- syntax errors

message(expected, [punct('.'), Found]) --> !,
    { describe_token(Found, F) },
    [ "There should be a `.` before ~w, to end the rule or declaration before it."-[F] ].
message(expected, [What, Found]) -->
    { describe_expected(What, W),
      describe_token(Found, F) },
    [ "Here I expected ~w, but found ~w."-[W, F] ].
message(chained_comparison, []) -->
    [ "Comparisons can't be chained; write `A < B, B < C` instead."-[] ].
message(head_arith, [Op]) -->
    [ "A head can't do arithmetic like `~w`; use a new variable here and compare it in the guard, like `Z == X + 1`."-[Op] ].
message(key_empty, []) -->
    [ "A key names at least one field; to allow just one of these facts, write `cap 1` instead."-[] ].
message(bound_arith, [Op]) -->
    [ "A range can't do arithmetic like `~w`; make a constant with `const` and use its name here."-[Op] ].
message(head_call,[Name]) -->
    [ "A head can't contain `~w(...)`; use a new variable here and compare it in the guard."-[Name] ].
message(anon_not_arg, []) -->
    [ "`_` can only stand for an argument of a fact, like `coin(_, Y)`."-[] ].

% ---- names and declarations (resolve.pl)

message(dup_name, [N, Line]) -->
    [ "`~w` is already declared on line ~d; pick a different name."-[N, Line] ].
message(listed_twice, [N]) -->
    [ "`~w` is listed twice here; keep one."-[N] ].
message(builtin_name, [N]) -->
    [ "`~w` is a built-in name, so pick a different name."-[N] ].
message(unknown_name, [N]) -->
    [ "I don't know what `~w` is; check the spelling, or declare it."-[N] ].
message(const_cycle, [N]) -->
    [ "The constant `~w` is defined using itself."-[N] ].
message(const_not_number, [N]) -->
    [ "`~w` is not a number, so it can't be used to make a constant."-[N] ].
message(const_nonconst, []) -->
    [ "A constant can only use numbers, other constants, `width`, `height`, a sprite's `width(…)` or `height(…)`, and `+ - * / %`."-[] ].
message(size_needs_sprite, [F]) -->
    [ "`~w(…)` takes one sprite name, like `~w(player_pic)`."-[F, F] ].
message(enum_value_twice, [V]) -->
    [ "`~w` appears twice in this enum."-[V] ].
message(enum_too_big, [N, Count]) -->
    [ "An enum can have at most 256 values, but `~w` has ~d."-[N, Count] ].
message(field_twice, [F]) -->
    [ "There is already a field called `~w` in this fact."-[F] ].
message(not_a_type, [N]) -->
    [ "`~w` is not a type; use a range like `0..15`, `bool`, `sprite`, `sound` or an enum."-[N] ].
message(unknown_type, [N]) -->
    [ "There is no type called `~w`; declare it with `enum ~w = ...`, or use a range like `0..15`."-[N, N] ].
message(c_type, [N, Lo, Hi]) -->
    [ "Ruleboy has no type `~w`; write the range of numbers you need, such as `~d..~d`."-[N, Lo, Hi] ].
message(range_too_wide, [Lo, Hi]) -->
    [ "The range ~d..~d is too big to store; a range must fit in -32768..32767 or in 0..65535."-[Lo, Hi] ].
message(range_empty, [Lo, Hi]) -->
    [ "This range is empty because ~d is bigger than ~d."-[Lo, Hi] ].
message(bound_not_const, [N]) -->
    [ "`~w` is not a constant, so it can't be the end of a range."-[N] ].
message(bound_range, [N]) -->
    [ "A range must stay between -32768 and 65535, but this end is ~d."-[N] ].
message(option_twice, [Opt]) -->
    [ "`~w` is given twice here; keep one."-[Opt] ].
message(cap_not_const, [N]) -->
    [ "`~w` is not a constant, so it can't be a `cap`; use a number or a `const`."-[N] ].
message(cap_range, [N]) -->
    [ "`cap` must be between 1 and 255, not ~d."-[N] ].
message(key_field, [F]) -->
    [ "This fact has no field called `~w`, so it can't be part of the key."-[F] ].
message(needs_cap, [N]) -->
    [ "Add `cap N` to say how many `~w` facts can exist at once."-[N] ].
message(fps_range, [N]) -->
    [ "`fps` must be between 1 and 60, not ~d."-[N] ].
message(fps_twice, []) -->
    [ "`fps` is already set earlier; keep one."-[] ].
message(phases_missing, []) -->
    [ "Add a `phases` line that lists the phases of each frame, like `phases input, draw.`"-[] ].
message(phases_twice, []) -->
    [ "`phases` is already declared earlier; list every phase in one `phases` line."-[] ].
message(phases_too_many, [N]) -->
    [ "A game can have at most 16 phases, but this has ~d."-[N] ].
message(sprite_too_big, [W, H]) -->
    [ "A sprite can be at most 128 wide and 64 tall, but this one is ~d by ~d."-[W, H] ].
message(frame_size, [N, W, H, W1, H1]) -->
    [ "Every frame of `~w` must be ~d by ~d like the first frame, but this one is ~d by ~d."-[N, W, H, W1, H1] ].
message(sprite_row_empty, []) -->
    [ "A sprite row can't be empty; use `.` for an unlit pixel."-[] ].
message(sprite_rows_unequal, [W]) -->
    [ "Every row of a sprite must be ~d characters long, like the first row."-[W] ].
message(sprite_char, [Ch]) -->
    [ "Sprite rows can only use `#`, `.` and spaces, not `~w`."-[Ch] ].
message(sound_range, [V]) -->
    [ "A note's length must be between 0 and 65535 milliseconds, not ~d."-[V] ].
message(pitch_range, [V]) -->
    [ "A pitch must be 0 for silence, or between 16 and 32767 Hz, which the Arduboy can play, not ~d."-[V] ].
message(bad_note, [T]) -->
    [ "`'~w'` is not a note; write a letter A to G, then `#` or `b` if wanted, then the octave if not 0, like `'C'`, `'F#1'` or `'Bb-1'`; or a drum, `'kick'` or `'hat'`; or `'-'` for a rest."-[T] ].
message(note_range, [T]) -->
    [ "`'~w'` is too low or too high for the Arduboy to play; notes go from `'C-4'` to `'B6'`."-[T] ].
message(phase_builtin, [N]) -->
    [ "`~w` runs by itself, so don't list it in `phases`."-[N] ].
message(not_a_fact, [N, Kind]) -->
    { kind_name(Kind, K) },
    [ "`~w` is ~w, not a fact."-[N, K] ].
message(const_overflow, []) -->
    [ "This arithmetic is too big for 32 bits, so the result wraps around."-[] ].

% ---- rules, types and scopes (check.pl)

message(unknown_phase, [Ph]) -->
    [ "`~w` is not listed in `phases`, so its rules would never run."-[Ph] ].
message(rule_outside_phase, []) -->
    [ "This rule is not inside a phase; put a line like `input:` above it."-[] ].
message(no_heads, []) -->
    [ "A rule needs at least one fact before `=>`."-[] ].
message(arity, [N, W, G]) -->
    { values(W, VW) },
    [ "`~w` takes ~w, but this has ~d."-[N, VW, G] ].
message(type_mismatch, [Want, Got]) -->
    { describe_type(Want, W), describe_type(Got, G) },
    [ "This should be ~w, but it is ~w."-[W, G] ].
message(head_not_constant, [N]) -->
    [ "A head can only hold variables, numbers and fixed names, so `~w` can't go here."-[N] ].
message(unbound_var, [V]) -->
    [ "`~w` is used here, but no head or earlier condition gives it a value."-[V] ].
message(already_bound, [V]) -->
    [ "`~w` already has a value here; to compare, write `~w == …`."-[V, V] ].
message(local_out_of_scope, [V]) -->
    [ "`~w` only has a value inside the `not`, `or`, `count` or brackets where it was found."-[V] ].
message(name_unused, [V]) -->
    [ "`~w` is given a value here but never used; check the spelling, or remove it."-[V] ].
message(local_once, [V]) -->
    [ "`~w` is only used once; if it should match a head variable check the spelling, otherwise write `_`."-[V] ].
message(not_a_value, [N, Kind]) -->
    { kind_name(Kind, K) },
    [ "`~w` is ~w, so it can't be used as a value here."-[N, K] ].
message(not_callable, [N, Kind]) -->
    { kind_name(Kind, K) },
    [ "`~w` is ~w, so it can't take values in brackets."-[N, K] ].
message(enum_wrong, [V, E]) -->
    [ "`~w` is not one of the values of `~w`."-[V, E] ].
message(enum_unknown_type, [V]) -->
    [ "I can't tell what kind of value `~w` is here; compare it with a variable, like `M == ~w`."-[V, V] ].
message(action_in_expr, [N]) -->
    [ "`~w` is an action, so it can only be used on its own in a rule body."-[N] ].
message(shape_in_expr, [N]) -->
    [ "`~w` can be a shape only inside `touches`, `onscreen` or `offscreen`; to draw it, put it on its own in the rule body."-[N] ].
message(not_a_shape, [F]) -->
    [ "`~w` needs a shape here, like `disc(X, Y, 3)` or `draw(ball_pic, X, Y)`."-[F] ].
message(insert_system, [N]) -->
    [ "`~w` is made by the game system, so a rule can't add it."-[N] ].
message(insert_flag, [N]) -->
    [ "`~w` is a flag, so only its phase header can add it."-[N] ].
message(all_overlap, [T]) -->
    [ "`-all` already removes every `~w`, so another head can't match one too."-[T] ].
message(not_insertable, [N, Kind]) -->
    { kind_name(Kind, K) },
    [ "`~w` is ~w; a rule body can only add facts and do actions."-[N, K] ].
message(text_needs_string, []) -->
    [ "The text to show must be a string in double quotes, like `\"Score\"`."-[] ].
message(string_not_allowed, []) -->
    [ "A string can only be the text of `text(x, y, \"...\")`, or a sprite, grid or list row."-[] ].
message(state_growth, [T, Pattern]) -->
    [ "This rule removes nothing, so it would add a `~w` every frame; limit how many in the guard, such as `count(~w) < 10`, remove a fact with `-`, match an event such as `pressed(a)`, or clear `~w` with `-all{~w}`."-[T, Pattern, T, T] ].
message(growth_unsure, [T]) -->
    [ "I can't tell whether this guard limits how many `~w` facts there are; if it doesn't, they will pile up until the `cap` is reached."-[T] ].
message(guard_false, []) -->
    [ "This condition is always false, so the rule never fires."-[] ].

% ---- interpreter input scripts

message(inputs_not_found, []) -->
    [ "I can't find this input script."-[] ].
message(bad_script, [What]) -->
    [ "`~w` is not a button line; use the letters L R U D A B, or `-` for none."-[What] ].

% ---- grids and lists

message(legend_twice, [Ch]) -->
    [ "`'~w'` is already in this legend; give each character one meaning."-[Ch] ].
message(legend_fields, [T, Shape, N]) -->
    { fields_word(N, W) },
    [ "A ~w can't place `~w`, because it needs exactly ~w."-[Shape, T, W] ].
message(list_rows, []) -->
    [ "A list has only one row; use `grid` for more rows."-[] ].
message(cell_range, [T, X, F, Lo, Hi]) -->
    [ "The `~w` in column ~d doesn't fit, because its field `~w` only goes from ~d to ~d."-[T, X, F, Lo, Hi] ].
message(place_cap, [Shape, T, Cap]) -->
    { facts(Cap, F) },
    [ "This ~w places too many `~w` facts, because there is room for only ~w."-[Shape, T, F] ].
message(place_key, [Shape, T]) -->
    [ "This ~w places two `~w` facts with the same key, so one would be dropped."-[Shape, T] ].

% ---- usage warnings

message(never_inserted, [T]) -->
    [ "Rules look for `~w`, but nothing ever adds one."-[T] ].
message(never_matched, [T]) -->
    [ "`~w` facts are added, but no rule ever looks for them."-[T] ].
message(same_fact, [T, Rule]) -->
    [ "This rule can remove the same `~w` as rule `~w`, which comes first and wins."-[T, Rule] ].

% ---- limits (spec, Static checks: memory and matching cost)

message(store_budget, [Total, Budget, Rows]) -->
    { findall(B-N, member(row(N, _, _, B), Rows), Ps0),
      sort(1, @>=, Ps0, Ps),
      maplist(count_text, Ps, Ss),
      atomic_list_concat(Ss, ', ', List) },
    [ "The facts need ~d bytes of memory but only ~d are allowed, so lower some caps or ranges (bytes per type: ~w)."-[Total, Budget, List] ].
message(cost_limit, [Frame, Limit, PhaseCosts]) -->
    { findall(C-N, ( member(phase(_, _, RCs), PhaseCosts), member(N-C, RCs) ), Ps0),
      sort(1, @>=, Ps0, Ps),
      maplist(count_text, Ps, Ss),
      atomic_list_concat(Ss, ', ', List) },
    [ "One frame can take ~d checks but the limit is ~d, so make some rules match fewer facts (checks per rule: ~w)."-[Frame, Limit, List] ].

%   Count-Name -> "name 14", for the lists in the limit messages.
count_text(Count-Name, S) :- format(string(S), "~w ~d", [Name, Count]).

kind_name(fact, "a fact").
kind_name(enum, "an enum").
kind_name(const, "a constant").
kind_name(sprite, "a sprite").
kind_name(sound, "a sound").
kind_name(value, "a built-in value").
kind_name(function, "a function").
kind_name(action, "an action").

describe_type(int, "a number").
describe_type(bool, "`true` or `false`").
describe_type(enum(E), T) :- format(string(T), "a `~w` value", [E]).
describe_type(sprite, "a sprite").
describe_type(sound, "a sound").
describe_type(str, "a string").
describe_type(any, "a value").
describe_type(err, "something else").

values(0, "no values") :- !.
values(1, "1 value") :- !.
values(N, S) :- format(string(S), "~d values", [N]).

fields_word(1, "one number field, for x") :- !.
fields_word(2, "two number fields, for x and y").

facts(1, "1") :- !.
facts(N, S) :- format(string(S), "~d", [N]).

%!  describe_expected(+What, -Text)

describe_expected(punct(P), T)  :- format(string(T), "`~w`", [P]).
describe_expected(kw(K), T)     :- format(string(T), "`~w`", [K]).
describe_expected(name, "a name").
describe_expected(int, "a whole number").
describe_expected(string, "a string in double quotes").
describe_expected(char, "a character in single quotes, like `'#'`").
describe_expected(type, "a type, such as `0..15`, `bool` or an enum").
describe_expected(bound, "a whole number or a constant").
describe_expected(note, "a note such as `'C#'`, a drum such as `'kick'`, or a pitch in Hz").
describe_expected(head,"a fact, such as `player(X, Y)`").
describe_expected(head_arg, "a variable, a number or a name").
describe_expected(expr, "a value or a condition").
describe_expected(body_item, "a fact to add or an action, such as `draw(...)`").
describe_expected(item, "a declaration, such as `state`, or a phase such as `input:`").

%!  describe_token(+Token, -Text)

describe_token(tok(eof, _, _), "the end of the file") :- !.
describe_token(tok(string, _, _), "a string") :- !.
describe_token(tok(char, C, _), T) :- !, format(string(T), "`'~w'`", [C]).
describe_token(tok(note, C, _), T) :- !, format(string(T), "`'~w'`", [C]).
describe_token(tok(_, V, _), T) :- format(string(T), "`~w`", [V]).

%   ", which uses ... of flash and ... of RAM" after a device build, or
%   nothing when arduino-cli did not say.
sizes_text(none, "").
sizes_text(sizes(F, MF, R, MR), T) :-
    format(string(T), ", which uses ~d of ~d bytes of flash and ~d of ~d bytes of RAM",
           [F, MF, R, MR]).

show_code(Code, S) :-
    (   Code > 32, Code \== 0'`, Code \== 127
    ->  format(string(S), "`~c`", [Code])
    ;   format(string(S), "with code ~d", [Code])
    ).
