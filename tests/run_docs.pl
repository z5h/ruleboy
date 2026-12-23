% Checks the documents against the code, so they can't drift apart:
%
%   - every ```ruleboy block in docs/getting-started.md is a run of
%     consecutive lines of one of docs/tutorial/*.rboy, and every one in
%     README.md of a tutorial step or an example;
%   - in the tutorial, the blocks under "## Step N" come from stepN.rboy,
%     and together show every line that stepN.rboy adds to step N-1
%     (blank lines and top-level comments aside), so a reader who follows
%     the text ends up with the step's program;
%   - the website's code samples (site/index.html) are runs of lines of a
%     tutorial step or an example, and its game page exists;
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
               ; step_problem('docs/getting-started.md', P)
               ; excerpt_problem('README.md', Programs, P)
               ; site_problem(Programs, P)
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

%   A tutorial step whose section shows a block from another file, or
%   leaves out a line that the step adds.
step_problem(Doc, Problem) :-
    file_lines(Doc, Lines),
    step_section(Lines, N, Section),
    format(atom(File), 'docs/tutorial/step~d.rboy', [N]),
    file_lines(File, Program),
    (   code_block(Section, ruleboy, _, Block),
        \+ append([_, Block, _], Program),
        format(atom(Problem),
               "~w, Step ~d: a code block is not in ~w:~n~w",
               [Doc, N, File, Block])
    ;   added_lines(N, Program, Added),
        findall(B, code_block(Section, ruleboy, _, B), Blocks),
        append(Blocks, Shown),
        member(L, Added),
        \+ memberchk(L, Shown),
        format(atom(Problem),
               "~w, Step ~d: ~w adds this line, but no code block in the step shows it:~n~w",
               [Doc, N, File, L])
    ).

%   step_section(+Lines, -N, -Section): the lines under "## Step N: …",
%   up to the next "## " heading.
step_section(Lines, N, Section) :-
    append(_, [Heading|Rest], Lines),
    string_concat("## Step ", T, Heading),
    split_string(T, ":", "", [NS|_]),
    number_string(N, NS),
    (   append(Section, [Next|_], Rest),
        string_concat("## ", _, Next)
    ->  true
    ;   Section = Rest
    ).

%   The lines of step N's program that step N-1's doesn't have, except
%   blank lines and comments at the start of a line.
added_lines(N, Program, Added) :-
    N0 is N - 1,
    format(atom(Prev), 'docs/tutorial/step~d.rboy', [N0]),
    (   exists_file(Prev) -> file_lines(Prev, Before) ; Before = [] ),
    include(new_code_line(Before), Program, Added).

new_code_line(Before, L) :-
    \+ string_concat("#", _, L),
    split_string(L, "", " ", [S]), S \== "",
    \+ memberchk(L, Before).

%   A code sample on the website that isn't in Files, or a missing game
%   page. Samples are <code class="language-ruleboy"> elements, with
%   &lt; &gt; &amp; for < > &.
site_problem(Files, Problem) :-
    Site = 'site/index.html',
    read_file_to_string(Site, Page, [encoding(utf8)]),
    maplist(file_lines, Files, Texts),
    (   site_sample(Page, Sample),
        split_string(Sample, "\n", "", Block),
        \+ ( member(T, Texts), append([_, Block, _], T) ),
        format(atom(Problem), "~w: this code sample is not in ~w:~n~w",
               [Site, Files, Sample])
    ;   \+ site_sample(Page, _),
        format(atom(Problem), "~w: no ruleboy code sample found", [Site])
    ;   \+ exists_file('site/play/star_catch.html'),
        Problem = "site/play/star_catch.html is missing; run make site"
    ).

site_sample(Page, Sample) :-
    Open = "<code class=\"language-ruleboy\">",
    sub_string(Page, B, _, _, Open),
    string_length(Open, LO),
    Start is B + LO,
    sub_string(Page, Start, _, 0, From),
    sub_string(From, Len, _, _, "</code>"), !,
    sub_string(From, 0, Len, _, Escaped),
    unescape(Escaped, Sample).

unescape(S0, S) :-
    foldl(replace, ["&lt;"-"<", "&gt;"-">", "&amp;"-"&"], S0, S).

replace(From-To, S0, S) :-
    atomic_list_concat(Parts, From, S0),
    atomic_list_concat(Parts, To, A),
    atom_string(A, S).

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
