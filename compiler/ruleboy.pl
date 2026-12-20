/*  Ruleboy compiler command line.

    swipl compiler/ruleboy.pl <command> file.rboy [options]

    Commands:
      parse   print the AST (developer command; --pos keeps positions)
      check, report, build, run, interp   (later milestones)
*/

:- module(ruleboy,
          [ run_command/5           % +Command, +File, +Options, +Out, -Status
          ]).

:- use_module(library(main)).
:- use_module(library(option)).
:- use_module(lexer).
:- use_module(parser).
:- use_module(ast).
:- use_module(resolve).
:- use_module(check).
:- use_module(messages).
:- use_module(library(pairs)).
:- use_module(library(apply)).

:- initialization(main, main).

main(Argv) :-
    argv_options(Argv, Positional, Options),
    (   Positional = [Cmd, File]
    ->  run_command(Cmd, File, Options, user_output, Status),
        halt(Status)
    ;   usage,
        halt(2)
    ).

usage :-
    format(user_error,
           "usage: swipl compiler/ruleboy.pl <parse|check|report|build|run|interp> file.rboy~n",
           []).

%!  run_command(+Command, +File, +Options, +Out, -Status)
%
%   Runs Command on File, writing results and messages to Out. Status is
%   0 on success, 1 when the program has errors, 2 for usage errors.

run_command(parse, File, Options, Out, Status) :- !,
    front_end(File, Result),
    (   Result = ok(Program)
    ->  write_program(Out, Program, Options),
        Status = 0
    ;   Result = errors(Msgs),
        print_msgs(Out, File, Msgs),
        Status = 1
    ).
run_command(check, File, _, Out, Status) :- !,
    front_end(File, Result),
    (   Result = ok(Program)
    ->  analyse(Program, _, Msgs)
    ;   Result = errors(Msgs)
    ),
    sort_msgs(Msgs, Sorted),
    print_msgs(Out, File, Sorted),
    (   memberchk(msg(error, _, _, _), Msgs) -> Status = 1 ; Status = 0 ).
run_command(Cmd, _, _, Out, 2) :-
    memberchk(Cmd-M, [report-'M3', interp-'M4',
                      build-'M5', run-'M7']), !,
    format(Out, "`~w` is not available yet (milestone ~w).~n", [Cmd, M]).
run_command(Cmd, _, _, Out, 2) :-
    format(Out, "Unknown command `~w`.~n", [Cmd]).

%!  analyse(+Program, -Checked, -Msgs)
%
%   Resolution and checks. All errors and warnings are collected.

analyse(Program, Checked, Msgs) :-
    resolve(Program, Syms, Msgs1),
    check(Program, Syms, Checked, Msgs2),
    append(Msgs1, Msgs2, Msgs).

%!  sort_msgs(+Msgs, -Sorted)
%
%   By position (file-level messages first), keeping the order of
%   messages at the same position.

sort_msgs(Msgs, Sorted) :-
    map_list_to_pairs(msg_key, Msgs, Keyed),
    keysort(Keyed, SortedPairs),
    pairs_values(SortedPairs, Sorted0),
    remove_dup_msgs(Sorted0, Sorted).

msg_key(msg(_, _, pos(L, C), _), L-C) :- !.
msg_key(_, 0-0).

remove_dup_msgs([], []).
remove_dup_msgs([M|Ms], [M|Rs]) :-
    exclude(==(M), Ms, Ms1),
    remove_dup_msgs(Ms1, Rs).

%!  front_end(+File, -Result)
%
%   Lexes and parses File. Result is ok(Program) or errors(Msgs); syntax
%   errors stop at the first one.

front_end(File, Result) :-
    (   exists_file(File)
    ->  catch(( parse_file(File, Program), Result = ok(Program) ),
              rb_error(Msg),
              Result = errors([Msg]))
    ;   Result = errors([msg(error, file_not_found, none, [])])
    ).
