/*  The program's source for the web runner: highlighted HTML and a table
    of rules.

    Plan: docs/implementation.md, "Web (platform_web.c, web_runner.html)".

    The highlighting is the compiler's own view of the code: the lexer's
    token spans (comments included) and the resolver's symbol table, so a
    fact type, an action and an enum value each get their own colour,
    exactly as the compiler reads them. No separate grammar to keep in
    step with the parser.

    The rule table lets the page show a rule's text instead of its name,
    point at it in the source, and tell rules that change the store from
    rules that only draw.
*/

:- module(web_source,
          [ source_html/3,          % +Codes, +Syms, -Html
            rules_json/4            % +Codes, +Rules, +Syms, -Json
          ]).

:- use_module(library(apply)).
:- use_module(library(lists)).
:- use_module(library(json)).
:- use_module(lexer).
:- use_module(resolve).

%!  source_html(+Codes, +Syms, -Html)
%
%   One <div class="ln" id="LN"> per source line, with a line number and
%   the tokens in <span class="..."> elements.

source_html(Codes, Syms, Html) :-
    token_spans(Codes, Spans),
    split_lines(Codes, Lines),
    length(Lines, NL),
    numlist(1, NL, Ns),
    maplist(line_html(Spans, Syms), Ns, Lines, Parts),
    atomic_list_concat(Parts, Html).

split_lines(Codes, Lines) :-
    split_string(Codes, "\n", "", Lines0),
    (   append(Lines1, [""], Lines0) -> Lines = Lines1 ; Lines = Lines0 ).

line_html(Spans, Syms, N, Line, Html) :-
    include(span_on_line(N), Spans, OnLine),
    string_codes(Line, Cs),
    phrase(line_parts(OnLine, Syms, Cs, 1), Parts),
    atomic_list_concat(Parts, Body),
    format(atom(Html), '<div class="ln" id="L~d"><span class="no">~d</span>~w</div>',
           [N, N, Body]).

span_on_line(N, span(comment, pos(N, _), _)) :- !.
span_on_line(N, span(tok(_, _, pos(N, _)), _)).

%   The text of the line: plain between spans, classed inside them.
line_parts([], _, Cs, Col) -->
    { drop(Col, Cs, Rest) },
    plain(Rest).
line_parts([S|Ss], Syms, Cs, Col) -->
    { span_pos(S, C, Len),
      Gap is C - Col,
      drop(Col, Cs, From),
      length(GapCs, Gap), append(GapCs, _, From),
      drop(C, Cs, AtTok),
      length(TokCs, Len), append(TokCs, _, AtTok),
      span_class(S, Syms, Class) },
    plain(GapCs),
    classed(Class, TokCs),
    { Col1 is C + Len },
    line_parts(Ss, Syms, Cs, Col1).

drop(Col, Cs, Rest) :-
    N is Col - 1,
    length(Pre, N),
    append(Pre, Rest, Cs), !.
drop(_, _, []).

span_pos(span(comment, pos(_, C), Len), C, Len) :- !.
span_pos(span(tok(_, _, pos(_, C)), Len), C, Len).

plain([]) --> !.
plain(Cs) --> { escape_codes(Cs, A) }, [A].

classed(none, Cs) --> !, plain(Cs).
classed(Class, Cs) -->
    { escape_codes(Cs, A),
      format(atom(H), '<span class="~w">~w</span>', [Class, A]) },
    [H].

escape_codes(Cs, A) :-
    foldl(escape_code, Cs, Parts, []),
    atomic_list_concat(Parts, A).

escape_code(0'&) --> !, ['&amp;'].
escape_code(0'<) --> !, ['&lt;'].
escape_code(0'>) --> !, ['&gt;'].
escape_code(0'") --> !, ['&quot;'].
escape_code(C) --> { char_code(A, C) }, [A].

%   The colour class of a token: by kind, and for names by what the
%   resolver says they are.
span_class(span(comment, _, _), _, com) :- !.
span_class(span(tok(Kind, Value, _), _), Syms, Class) :-
    token_class(Kind, Value, Syms, Class).

token_class(kw, _, _, kw) :- !.
token_class(var, _, _, var) :- !.
token_class(anon, _, _, var) :- !.
token_class(int, _, _, num) :- !.
token_class(char, _, _, str) :- !.
token_class(note, _, _, str) :- !.
token_class(string, _, _, str) :- !.
token_class(punct, P, _, op) :- memberchk(P, ['=>', '|', '@', '->']), !.
token_class(name, N, Syms, Class) :- name_class(N, Syms, Class), !.
token_class(_, _, _, none).

name_class(N, _, phase) :- builtin_phase(N), !.
name_class(N, Syms, phase) :- syms_phases(Syms, Ps), memberchk(N, Ps), !.
name_class(N, Syms, Class) :-
    sym(Syms, N, S), !,
    sym_kind(S, K),
    kind_class(K, Class).
name_class(N, Syms, enum) :- value_enums(Syms, N, [_|_]).

kind_class(fact, fact).
kind_class(action, act).
kind_class(function, fn).
kind_class(value, fn).
kind_class(const, const).
kind_class(sprite, asset).
kind_class(sound, asset).
kind_class(enum, type).

%!  rules_json(+Codes, +Rules, +Syms, -Json)
%
%   A JSON object from rule name to {line, end, text, draws}: the lines
%   the rule spans, its text on one line, and whether it only draws
%   (removes nothing, clears nothing, inserts nothing, and plays no sound),
%   so the page can
%   put it with the drawing rules.

rules_json(Codes, Rules, _Syms, Json) :-
    token_spans(Codes, Spans),
    split_lines(Codes, Lines),
    foldl(rule_entry(Spans, Lines), Rules, Pairs, []),
    dict_pairs(Dict, rules, Pairs),
    with_output_to(string(Json0), json_write_dict(current_output, Dict, [width(0)])),
    %   Inside a <script>, "</" could end the element early.
    atomic_list_concat(Parts, '</', Json0),
    atomic_list_concat(Parts, '<\\/', Json).

rule_entry(Spans, Lines, rule(Name, _, Heads, _, Body, pos(L, C))) -->
    { rule_end(Spans, L, C, End),
      rule_text(Lines, L, C, End, Text),
      ( only_draws(Heads, Body) -> Draws = true ; Draws = false ) },
    [Name-_{line: L, end: End, text: Text, draws: Draws}].

%   The line of the `.` that ends the rule: the first `.` token after its
%   start (strings, grid rows included, are single tokens).
rule_end(Spans, L, C, End) :-
    member(span(tok(punct, '.', pos(EL, EC)), _), Spans),
    ( EL > L ; EL =:= L, EC > C ), !,
    End = EL.
rule_end(_, L, _, L).

%   The rule's lines joined, comments dropped, spaces collapsed.
rule_text(Lines, L, C, End, Text) :-
    numlist(L, End, Ns),
    maplist(line_without_comment(Lines), Ns, Parts0),
    Parts0 = [First0|Rest],
    C1 is C - 1,
    sub_string(First0, C1, _, 0, First),
    atomic_list_concat([First|Rest], ' ', Joined),
    split_string(Joined, " \t", " \t", Words0),
    exclude(==(""), Words0, Words),
    atomic_list_concat(Words, ' ', Text).

%   Comments start at a `#` outside quotes.
line_without_comment(Lines, N, Text) :-
    nth1(N, Lines, Line),
    string_codes(Line, Cs),
    phrase(code_part(Out), Cs, _),
    string_codes(Text, Out).

code_part([]) --> "#", !.
code_part([Q|Cs]) --> [Q], { memberchk(Q, `"'`) }, !, quoted(Q, Cs, Cs1), code_part(Cs1).
code_part([C|Cs]) --> [C], !, code_part(Cs).
code_part([]) --> [].

quoted(Q, [0'\\, X|Cs], Rest) --> [0'\\, X], !, quoted(Q, Cs, Rest).
quoted(Q, [Q|Rest], Rest) --> [Q], !.
quoted(Q, [C|Cs], Rest) --> [C], !, quoted(Q, Cs, Rest).
quoted(_, Rest, Rest) --> [].

only_draws(Heads, Body) :-
    \+ member(head(true, _, _, _), Heads),
    \+ member(all(_, _), Heads),
    forall(member(B, Body), drawing_item(B)).

%   Sounds and restart are events worth seeing, not drawing.
drawing_item(action(N, _, _)) :- \+ memberchk(N, [sound, restart]).
