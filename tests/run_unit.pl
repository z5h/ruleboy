% Loads every plunit file in tests/unit/ and runs all tests.
% Exits 0 when all pass, 1 otherwise. Used by `make test`.

:- use_module(library(plunit)).

:- initialization(main, main).

main :-
    source_file(main, Self),
    file_directory_name(Self, Dir),
    directory_file_path(Dir, 'unit/*.pl', Pattern),
    expand_file_name(Pattern, Files),
    maplist([F]>>load_files(F, []), Files),
    length(Files, N),
    format("Loaded ~d unit test file(s).~n", [N]),
    (   run_tests
    ->  halt(0)
    ;   halt(1)
    ).
