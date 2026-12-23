% Checks the documents against the code, so they can't drift apart:
%
%   - every ```ruleboy block in docs/getting-started.md is a run of
%     consecutive lines of one of docs/tutorial/*.rboy, and every one in
%     README.md of a tutorial step or an example;
%   - the spec's complete example is examples/coin_grab.rboy;
%   - every tutorial step and example checks with no errors or warnings.
%
%   swipl tests/run_docs.pl      exit 1 on any problem. Used by `make test`.

:- use_module(library(readutil)).
:- use_module(library(lists)).
:- use_module(library(apply)).
:- use_module('../compiler/ruleboy').

:- initialization(main, main).

main :-
    expand_file_name('docs/tutorial/*.rboy', Steps),
    expand_file_name('examples/*.rboy', Examples),
    append(Steps, Examples, Programs),
    findall(P, ( excerpt_problem('docs/getting-started.md', Steps, P)
               ; excerpt_problem('README.md', Programs, P)
               ; spec_example_problem(P)
               ; member(F, Programs), check_problem(F, P) ),
            Problems),
    (   Problems == []
    ->  length(Programs, N),
        block_count('docs/getting-started.md', NG),
        block_count('README.md', NR),
        format("Docs: ~d tutorial and ~d README code blocks and the spec's example match the code; ~d programs check cleanly.~n",
               [NG, NR, N]),
        halt(0)
    ;   forall(member(P, Problems), format("docs: ~w~n", [P])),
        halt(1)
    ).

%   A ```ruleboy block of Doc found in none of Files.
excerpt_problem(Doc, Files, Problem) :-
    file_lines(Doc, Lines),
    maplist(file_lines, Files, Texts),
    code_block(Lines, ruleboy, Line, Block),
    \+ ( member(T, Texts), append([_, Block, _], T) ),
    format(atom(Problem),
           "~w:~d: this code block is not in ~w; change the block or the program so they match",
           [Doc, Line, Files]).

block_count(Doc, N) :-
    file_lines(Doc, Lines),
    aggregate_all(count, code_block(Lines, ruleboy, _, _), N).

spec_example_problem(Problem) :-
    file_lines('docs/spec.md', Lines),
    (   append(_, ["## Complete example"|After], Lines),
        code_block(After, _, _, Block)
    ->  file_lines('examples/coin_grab.rboy', Example),
        Block \== Example,
        Problem = "docs/spec.md: the complete example differs from examples/coin_grab.rboy"
    ;   Problem = "docs/spec.md: no code block under \"## Complete example\""
    ).

%   Any output of `check` (an error or a warning) is a problem.
check_problem(File, Problem) :-
    with_output_to(string(Out),
                   ( current_output(S),
                     run_command(check, File, [], S, _) )),
    Out \== "",
    format(atom(Problem), "~w does not check cleanly:~n~w", [File, Out]).

%   code_block(+Lines, ?Lang, -LineNo, -Block): a fenced block, its
%   language (the word after ```, or '' for none), the line number of its
%   first line, and its lines. Backtracks over the blocks in order.
code_block(Lines, Lang, LineNo, Block) :-
    code_block(Lines, 1, Lang, LineNo, Block).

code_block(Lines, N0, Lang, LineNo, Block) :-
    append(Before, [Open|Rest], Lines),
    string_concat("```", L, Open),
    \+ sub_string(L, _, _, _, "`"),
    append(Block0, ["```"|After], Rest), !,
    length(Before, NB),
    Start is N0 + NB + 1,
    (   atom_string(Lang0, L),
        Lang = Lang0,
        LineNo = Start,
        Block = Block0
    ;   length(Block0, NBl),
        N1 is Start + NBl + 1,
        code_block(After, N1, Lang, LineNo, Block)
    ).

file_lines(File, Lines) :-
    read_file_to_string(File, Text, [encoding(utf8)]),
    split_string(Text, "\n", "", Lines0),
    (   append(Lines, [""], Lines0) -> true ; Lines = Lines0 ).
