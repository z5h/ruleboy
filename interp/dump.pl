/*  The canonical dump format (docs/implementation.md, "Dump format").

    The headless build of the generated C writes the same format, so
    change it only together with both producers.

        step 12 frame 3 phase collide
        fire collide:2
        action draw hero_pic 0 8 8
        fact player 2 1
        error key_conflict coin
*/

:- module(dump,
          [ write_blocks/2,         % +Stream, +Blocks
            write_block/2           % +Stream, +Block
          ]).

write_blocks(Out, Blocks) :-
    forall(member(B, Blocks), write_block(Out, B)).

write_block(Out, block(Step, Frame, Phase, Fires, Actions, Facts, Errors)) :-
    format(Out, "step ~d frame ~d phase ~w~n", [Step, Frame, Phase]),
    forall(member(N, Fires), format(Out, "fire ~w~n", [N])),
    forall(member(action(N, Vs), Actions),
           ( format(Out, "action ~w", [N]), write_values(Out, Vs), nl(Out) )),
    forall(member(T-Vs, Facts),
           ( format(Out, "fact ~w", [T]), write_values(Out, Vs), nl(Out) )),
    forall(member(E, Errors), write_error(Out, E)).

write_values(Out, Vs) :-
    forall(member(V, Vs), format(Out, " ~w", [V])).

write_error(Out, saturate(T, F)) :- !, format(Out, "error saturate ~w ~w~n", [T, F]).
write_error(Out, E) :-
    E =.. [Code|Args],
    format(Out, "error ~w", [Code]),
    write_values(Out, Args),
    nl(Out).
