/*  Ruleboy compiler command line.

    swipl compiler/ruleboy.pl <command> file.rboy [options]

    Commands:
      parse   print the AST (developer command; --pos keeps positions)
      check   errors and warnings
      report  check, then the memory table and the cost of every rule
      build, run, interp   (later milestones)

    Options: --store-budget N (default 600 bytes), --cost-limit N (no
    default until calibrated in M6).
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
:- use_module(layout).
:- use_module(cost).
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
run_command(check, File, Options, Out, Status) :- !,
    checked_file(File, Options, Out, _, Status).
run_command(report, File, Options, Out, Status) :- !,
    checked_file(File, Options, Out, Checked, Status),
    (   Status == 0
    ->  report(Checked, Options, Report),
        print_report(Out, Report)
    ;   true
    ).
run_command(Cmd, _, _, Out, 2) :-
    memberchk(Cmd-M, [interp-'M4', build-'M5', run-'M7']), !,
    format(Out, "`~w` is not available yet (milestone ~w).~n", [Cmd, M]).
run_command(Cmd, _, _, Out, 2) :-
    format(Out, "Unknown command `~w`.~n", [Cmd]).

%!  checked_file(+File, +Options, +Out, -Checked, -Status)
%
%   Runs the front end and every check, printing errors and warnings.
%   Status is 1 if there is any error.

checked_file(File, Options, Out, Checked, Status) :-
    front_end(File, Result),
    (   Result = ok(Program)
    ->  analyse(Program, Options, Checked, Msgs)
    ;   Result = errors(Msgs)
    ),
    sort_msgs(Msgs, Sorted),
    print_msgs(Out, File, Sorted),
    (   memberchk(msg(error, _, _, _), Msgs) -> Status = 1 ; Status = 0 ).

%!  analyse(+Program, +Options, -Checked, -Msgs)
%
%   Resolution, checks, and then (if those found no errors) the memory
%   budget and cost limit. All errors and warnings are collected.

analyse(Program, Options, Checked, Msgs) :-
    resolve(Program, Syms, Msgs1),
    check(Program, Syms, Checked, Msgs2),
    append(Msgs1, Msgs2, Msgs12),
    (   memberchk(msg(error, _, _, _), Msgs12)
    ->  Msgs = Msgs12
    ;   report(Checked, Options, Report),
        limits(Report, Msgs3),
        append(Msgs12, Msgs3, Msgs)
    ).

%!  report(+Checked, +Options, -Report)
%
%   Report = report(MemoryRows, MemoryTotal, Budget, PhaseCosts,
%                   FrameCost, CostLimit, OnceCosts). CostLimit is none
%   until the limit is calibrated (M6), unless --cost-limit is given.
%   OnceCosts are start and restart, which are not part of a frame.

report(checked(Syms, Rules), Options,
       report(Rows, Total, Budget, PhaseCosts, Frame, Limit, OnceCosts)) :-
    syms_table(Syms, Pairs),
    memory_table(Pairs, Rows, Total),
    option(store_budget(Budget), Options, 600),
    frame_costs(Syms, Rules, PhaseCosts),
    foldl(add_phase_cost, PhaseCosts, 0, Frame),
    option(cost_limit(Limit), Options, none),
    once_costs(Syms, Rules, OnceCosts).

add_phase_cost(phase(_, C, _), A0, A) :- A is A0 + C.

limits(report(Rows, Total, Budget, PhaseCosts, Frame, Limit, _), Msgs) :-
    (   Total > Budget
    ->  Msgs1 = [msg(error, store_budget, none, [Total, Budget, Rows])]
    ;   Msgs1 = []
    ),
    (   integer(Limit), Frame > Limit
    ->  Msgs2 = [msg(error, cost_limit, none, [Frame, Limit, PhaseCosts])]
    ;   Msgs2 = []
    ),
    append(Msgs1, Msgs2, Msgs).

opt_type(pos, pos, boolean).
opt_type(store_budget, store_budget, nonneg).
opt_type(cost_limit, cost_limit, nonneg).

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
