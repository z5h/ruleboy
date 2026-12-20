% Golden tests: runs a compiler command on each input and compares the
% output with a checked-in .expected file.
%
%   swipl tests/run_golden.pl            run all, exit 1 on any difference
%   swipl tests/run_golden.pl --update   rewrite .expected files
%
% Review every rewritten .expected file by hand (git diff) before
% committing: goldens are only as good as that review.
%
% Suites (run from the repository root), one per compiler command:
%   parse   tests/parse/*.rboy     -> tests/parse/NAME.expected
%           examples/*.rboy        -> tests/parse/examples/NAME.expected
%   check   tests/check/*.rboy     -> tests/check/NAME.expected
%           examples/*.rboy        -> tests/check/examples/NAME.expected
%   report  tests/report/*.rboy    -> tests/report/NAME.expected
%           examples/*.rboy        -> tests/report/examples/NAME.expected
%   interp  tests/diff/corners/*.rboy -> tests/diff/corners/NAME.expected,
%           with the input script NAME.inputs if there is one. These are
%           the semantic corner tests: their expected dumps are written
%           and checked by hand against the spec, so never --update them
%           blindly.
%
% A first line `# golden: pos store_budget=100` passes options (see case_options).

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
    expand_file_name('examples/*.rboy', Es),
    findall(Case,
            ( member(Suite, [parse, check, report]),
              suite_case(Suite, Es, Case) ),
            Cases0),
    expand_file_name('tests/diff/corners/*.rboy', Cs),
    findall(case(interp, In, Exp),
            ( member(In, Cs),
              file_name_extension(Base, rboy, In),
              file_name_extension(Base, expected, Exp) ),
            Cases1),
    append(Cases0, Cases1, Cases).

%   Suite tests/<suite>/*.rboy, plus every example with its expected output
%   in tests/<suite>/examples/.
suite_case(Suite, Examples, case(Suite, In, Exp)) :-
    format(atom(Pattern), 'tests/~w/*.rboy', [Suite]),
    expand_file_name(Pattern, Ins),
    (   member(In, Ins),
        file_name_extension(Base, rboy, In),
        file_name_extension(Base, expected, Exp)
    ;   member(In, Examples),
        file_base_name(In, B),
        file_name_extension(Name, rboy, B),
        format(atom(Exp), 'tests/~w/examples/~w.expected', [Suite, Name])
    ).

run_case(Mode, case(Cmd, In, Exp), F0, F) :-
    case_options(In, Options0),
    file_name_extension(Base, rboy, In),
    file_name_extension(Base, inputs, Inputs),
    (   Cmd == interp, exists_file(Inputs)
    ->  Options = [inputs(Inputs)|Options0]
    ;   Options = Options0
    ),
    setup_call_cleanup(
        open_null_stream(Null),
        with_output_to(string(Got),
                       ( current_output(Out),
                         run_command(Cmd, In, [msg_stream(Null)|Options], Out, _) )),
        close(Null)),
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

%   First line `# golden: pos store_budget=100 cost_limit=50` gives the
%   options [pos(true), store_budget(100), cost_limit(50)].
case_options(In, Options) :-
    setup_call_cleanup(open(In, read, S, [encoding(utf8)]),
                       read_line_to_string(S, First),
                       close(S)),
    (   string_concat("# golden:", Rest, First)
    ->  split_string(Rest, " ", " ", Words0),
        exclude(==(""), Words0, Words),
        maplist(golden_option, Words, Options)
    ;   Options = []
    ).

golden_option(W, O) :-
    (   split_string(W, "=", "", [K, V])
    ->  atom_string(Key, K), number_string(N, V), O =.. [Key, N]
    ;   atom_string(Key, W), O =.. [Key, true]
    ).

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
