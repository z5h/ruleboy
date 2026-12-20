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
:- use_module(messages).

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
run_command(Cmd, _, _, Out, 2) :-
    memberchk(Cmd-M, [check-'M2', report-'M3', interp-'M4',
                      build-'M5', run-'M7']), !,
    format(Out, "`~w` is not available yet (milestone ~w).~n", [Cmd, M]).
run_command(Cmd, _, _, Out, 2) :-
    format(Out, "Unknown command `~w`.~n", [Cmd]).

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
