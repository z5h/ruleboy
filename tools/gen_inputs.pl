/*  Random input scripts with fixed seeds, for the differential tests.

    swipl tools/gen_inputs.pl SEED [FRAMES]    one script to stdout

    Plan: docs/implementation.md, "Input scripts". Each button state is
    held for 1 to 8 frames, so presses and releases both occur. The
    generator is a fixed LCG, not library(random), so a seed gives the
    same script on every SWI-Prolog version.
*/

:- module(gen_inputs,
          [ script_text/3           % +Seed, +Frames, -Text
          ]).

:- use_module(library(lists)).

:- initialization(main, main).

main(Argv) :-
    (   Argv = [S|Rest],
        atom_number(S, Seed),
        (   Rest = [F] -> atom_number(F, Frames) ; Rest == [], Frames = 600 )
    ->  script_text(Seed, Frames, Text),
        write(Text)
    ;   format(user_error, "usage: swipl tools/gen_inputs.pl SEED [FRAMES]~n", []),
        halt(2)
    ).

%!  script_text(+Seed, +Frames, -Text)
%
%   A script with header `seed Seed` and `frames Frames` and one line
%   per frame. The script's seed also seeds the game's generator.

script_text(Seed, Frames, Text) :-
    R0 is (Seed * 2654435761 + 1) mod 4294967296,
    phrase(frames(Frames, R0), Lines),
    atomic_list_concat(Lines, '\n', Body),
    format(atom(Text), "seed ~d~nframes ~d~n~w~n", [Seed, Frames, Body]).

frames(N, _) --> { N =< 0 }, !.
frames(N, R0) -->
    { next(R0, R1, X1), Hold is 1 + X1 mod 8,
      next(R1, R2, X2), state(X2, Line),
      K is min(N, Hold), N1 is N - K,
      length(Ls, K), maplist(=(Line), Ls) },
    Ls,
    frames(N1, R2).

%   Mostly a direction or nothing, sometimes A or B, now and then two
%   buttons at once.
state(X, Line) :-
    I is X mod 16,
    nth0(I, ['-', '-', '-', 'L', 'R', 'U', 'D', 'L', 'R', 'U', 'D',
             'A', 'B', 'LA', 'RU', 'LRUDAB'], Line).

next(R0, R, X) :-
    R is (R0 * 1103515245 + 12345) mod 2147483648,
    X is R >> 16.
