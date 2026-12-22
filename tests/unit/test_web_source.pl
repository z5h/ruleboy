% The web page's highlighted source (compiler/web_source.pl).

:- use_module('../../compiler/parser').
:- use_module('../../compiler/resolve').
:- use_module('../../compiler/check').
:- use_module('../../compiler/web_source').
:- use_module(library(plunit)).

:- begin_tests(web_source).

maze_html(Lines, Html) :-
    File = 'examples/maze_walk.rboy',
    read_file_to_codes(File, Codes, []),
    parse_file(File, P),
    resolve(P, Syms, _),
    source_html(Codes, Syms, Html),
    split_string(Codes, "\n", "", Ls),
    length(Ls, Lines).

% The source is shown with white-space: pre, so any newline between the
% line elements would show as a blank line.
test(no_newlines_between_lines) :-
    maze_html(_, Html),
    \+ sub_atom(Html, _, _, _, '\n').

test(one_element_per_line) :-
    maze_html(Lines, Html),
    aggregate_all(count, sub_atom(Html, _, _, _, '<div class="ln"'), N),
    N =:= Lines - 1.

:- end_tests(web_source).
