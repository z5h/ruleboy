% Interpreter pieces with independent expected values: the xorshift16
% sequence (computed by hand and in Python) and input-script parsing.

:- use_module('../../interp/interp').
:- use_module('../../interp/inputs').
:- use_module(library(plunit)).

:- begin_tests(interp).

test(xorshift16_from_1) :-
    xorshift16(1, A), xorshift16(A, B), xorshift16(B, C),
    [A, B, C] == [33153, 24609, 59801].

test(script_header_and_lines) :-
    parse_script("seed 42\nframes 5\nR\n\n# comment\nAL\n-\n", S),
    S == script(42, 5, [[right], [left, a], []]).

test(script_without_header) :-
    parse_script("U\n", S),
    S == script(none, none, [[up]]).

test(frames_after_last_line_hold_nothing) :-
    frame_buttons(script(none, none, [[a]]), 3, Bs),
    Bs == [].

test(bad_letter, [throws(error(domain_error(button_letter, 'X'), _))]) :-
    parse_script("X\n", _).

:- end_tests(interp).
