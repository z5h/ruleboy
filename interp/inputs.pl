/*  Input scripts for the interpreter and the headless build.

    Format (docs/implementation.md, "Input scripts"):

        seed 4242
        frames 600
        R
        RA
        -

    Header lines `seed N` and `frames N` are optional and come first.
    Each later line is one frame and lists the buttons held: L R U D A B,
    or `-` for none. Blank lines and lines starting with `#` are ignored.
*/

:- module(inputs,
          [ read_script/2,          % +File, -Script
            parse_script/2,         % +Text, -Script
            frame_buttons/3         % +Script, +Frame, -Buttons
          ]).

:- use_module(library(lists)).
:- use_module(library(apply)).

%!  read_script(+File, -Script)
%
%   Script = script(Seed, Frames, Lines). Seed and Frames are integers or
%   none; Lines is a list of button lists, one per frame, each button an
%   atom of the `button` enum (left, right, up, down, a, b).

read_script(File, Script) :-
    read_file_to_string(File, Text, []),
    parse_script(Text, Script).

parse_script(Text, script(Seed, Frames, Lines)) :-
    split_string(Text, "\n", " \t\r", Raw),
    exclude(ignored_line, Raw, Ls),
    header(Ls, none, Seed, none, Frames, Body),
    maplist(buttons_line, Body, Lines).

ignored_line("").
ignored_line(S) :- sub_string(S, 0, 1, _, "#").

header([L|Ls], S0, S, F0, F, Body) :-
    split_string(L, " ", "", [Word, Num]),
    number_string(N, Num),
    integer(N), !,
    (   Word == "seed" -> header(Ls, N, S, F0, F, Body)
    ;   Word == "frames" -> header(Ls, S0, S, N, F, Body)
    ;   domain_error(script_header, L)
    ).
header(Ls, S, S, F, F, Ls).

buttons_line("-", []) :- !.
buttons_line(S, Bs) :-
    string_chars(S, Cs),
    maplist(button_char, Cs, Bs0),
    order_buttons(Bs0, Bs).

button_char('L', left) :- !.
button_char('R', right) :- !.
button_char('U', up) :- !.
button_char('D', down) :- !.
button_char('A', a) :- !.
button_char('B', b) :- !.
button_char(C, _) :- domain_error(button_letter, C).

%   Buttons in `button` enum order, each once.
order_buttons(Bs0, Bs) :-
    include(held_in(Bs0), [left, right, up, down, a, b], Bs).

held_in(Bs, B) :- memberchk(B, Bs).

%!  frame_buttons(+Script, +Frame, -Buttons)
%
%   The buttons held in Frame (from 0); none after the last line.

frame_buttons(script(_, _, Lines), F, Bs) :-
    (   nth0(F, Lines, Bs0) -> Bs = Bs0 ; Bs = [] ).
