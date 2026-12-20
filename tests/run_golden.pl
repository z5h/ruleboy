% Golden tests: runs a compiler command on each input and compares the
% output with a checked-in .expected file.
%
%   swipl tests/run_golden.pl            run all, exit 1 on any difference
%   swipl tests/run_golden.pl --update   rewrite .expected files
%
% Review every rewritten .expected file by hand (git diff) before
% committing: goldens are only as good as that review.
%
% Suites (run from the repository root):
%   parse   tests/parse/*.rboy     -> tests/parse/NAME.expected
%           examples/*.rboy        -> tests/parse/examples/NAME.expected
%
% A first line `# golden: pos` keeps AST positions in the output.

:- use_module('../compiler/ruleboy').

:- initialization(main, main).

main(Argv) :-
    (   Argv == ['--update'] -> Mode = update ; Mode = check ),
    cases(Cases),
    foldl(run_case(Mode), Cases, 0, Failed),
    length(Cases, N),
    (   Mode == update
    ->  format("Updated ~d golden file(s).~n", [N]),
        halt(0)
    ;   Failed =:= 0
    ->  format("Golden tests: all ~d passed.~n", [N]),
        halt(0)
    ;   format("Golden tests: ~d of ~d failed.~n", [Failed, N]),
        halt(1)
    ).

cases(Cases) :-
    expand_file_name('tests/parse/*.rboy', Ps),
    expand_file_name('examples/*.rboy', Es),
    findall(case(parse, In, Exp),
            ( member(In, Ps),
              file_name_extension(Base, rboy, In),
              file_name_extension(Base, expected, Exp)
            ; member(In, Es),
              file_base_name(In, B),
              file_name_extension(Name, rboy, B),
              format(atom(Exp), 'tests/parse/examples/~w.expected', [Name])
            ),
            Cases).

run_case(Mode, case(Cmd, In, Exp), F0, F) :-
    case_options(In, Options),
    with_output_to(string(Got),
                   ( current_output(Out),
                     run_command(Cmd, In, Options, Out, _) )),
    (   Mode == update
    ->  file_directory_name(Exp, Dir),
        make_directory_path(Dir),
        setup_call_cleanup(open(Exp, write, S, [encoding(utf8)]),
                           write(S, Got),
                           close(S)),
        F = F0
    ;   exists_file(Exp),
        read_file_to_string(Exp, Want, [encoding(utf8)]),
        Want == Got
    ->  F = F0
    ;   format("FAIL ~w (~w)~n", [In, Exp]),
        (   exists_file(Exp)
        ->  read_file_to_string(Exp, Want, [encoding(utf8)]),
            show_diff(Want, Got)
        ;   format("  missing expected file; got:~n~s~n", [Got])
        ),
        F is F0 + 1
    ).

case_options(In, Options) :-
    setup_call_cleanup(open(In, read, S, [encoding(utf8)]),
                       read_line_to_string(S, First),
                       close(S)),
    (   First == "# golden: pos" -> Options = [pos(true)] ; Options = [] ).

show_diff(Want, Got) :-
    split_string(Want, "\n", "", Ws),
    split_string(Got, "\n", "", Gs),
    first_diff(Ws, Gs, 1).

first_diff([W|Ws], [G|Gs], N) :-
    W == G, !,
    N1 is N + 1,
    first_diff(Ws, Gs, N1).
first_diff(Ws, Gs, N) :-
    ( Ws = [W|_] -> true ; W = "<end>" ),
    ( Gs = [G|_] -> true ; G = "<end>" ),
    format("  line ~d~n  expected: ~s~n  got:      ~s~n", [N, W, G]).
