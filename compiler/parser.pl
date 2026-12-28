/*  Parser: tokens -> AST.

    Spec: docs/spec.md, "Grammar (EBNF)". AST shapes: compiler/ast.pl.

    The parser is deterministic: each production commits once its first
    token identifies it, and a missing token throws
    rb_error(msg(error, Code, Pos, Args)) at the first error.

    Some things the grammar forbids are still parsed, so that the checker
    can report them with a clearer message (spec, "Static checks"):
      - a rule outside a phase block (its phase is `none`),
      - a list with more than one row,
      - a rule with no heads (`=> ...`),
      - a string anywhere in an expression (str(S, Pos)).
*/

:- module(parser,
          [ parse_file/2,           % +File, -Program
            parse_tokens/2          % +Tokens, -Program
          ]).

:- use_module(lexer).

parse_file(File, Program) :-
    tokenize_file(File, Tokens),
    parse_tokens(Tokens, Program).

parse_tokens(Tokens, program(Decls)) :-
    phrase(items(Decls), Tokens).

% ---------------------------------------------------------------------
% Token helpers

peek(T, [T|S], [T|S]).
remaining(S, S, S).

punct(V) --> [tok(punct, V, _)].

expect_punct(V) -->
    (   punct(V) -> [] ; expected(punct(V)) ).
expect_kw(K) -->
    (   [tok(kw, K, _)] -> [] ; expected(kw(K)) ).
expect_name(N, P) -->
    (   [tok(name, N, P)] -> [] ; expected(name) ).
expect_int(N) -->
    (   [tok(int, N, _)] -> [] ; expected(int) ).

expected(What) -->
    peek(T),
    { T = tok(_, _, P),
      syntax_error(expected, [What, T], P) }.

syntax_error(Code, Args, Pos) :-
    throw(rb_error(msg(error, Code, Pos, Args))).

%   Keywords that start a top-level item. They also end a phase block.
%   `sound` starts a sound declaration here; inside a rule body it is the
%   sound action, which never starts a rule.
item_keyword(K) :-
    memberchk(K, [const, enum, state, sprite, sound, fps, phases]).

%   A phase block ends at the end of the file, at a declaration, or at the
%   next phase header `name :`.
block_end --> peek(T), { block_end_token(T) }, !.
block_end --> header_ahead.

block_end_token(tok(eof, _, _)).
block_end_token(tok(kw, K, _)) :- item_keyword(K).

header_ahead --> peek2(tok(name, _, _), tok(punct, :, _)).

% ---------------------------------------------------------------------
% Items

items(Ds) -->
    (   [tok(eof, _, _)]
    ->  { Ds = [] }
    ;   item(D),
        { Ds = [D|Ds1] },
        items(Ds1)
    ).

item(D) --> peek(tok(K, V, P)), item(K, V, P, D).

item(kw, const, P, const(N, E, P)) --> !,
    [_], expect_name(N, _), expect_punct(=), expr(E), expect_punct('.').
item(kw, enum, P, enum(N, [V|Vs], P)) --> !,
    [_], expect_name(N, _), expect_punct(=),
    expect_name(V, _), enum_values(Vs),
    expect_punct('.').
item(kw, state, P, fact_type(state, N, Fs, Opts, P)) --> !,
    [_], expect_name(N, _), fields(Fs), fact_opts(Opts), expect_punct('.').
item(kw, sprite, P, sprite(N, [Rows], P)) --> !,
    [_], expect_name(N, _), expect_punct(=), expect_kw(art),
    rows(Rows), expect_punct('.').
item(kw, sound, P, sound(N, [Note|Notes], P)) --> !,
    [_], expect_name(N, _), expect_punct(=), expect_punct('['),
    note(Note), notes(Notes),
    expect_punct(']'), expect_punct('.').
item(kw, fps, P, fps(N, P)) --> !,
    [_], expect_int(N), expect_punct('.').
item(kw, phases, P, phases([N|Ns], P)) --> !,
    [_], expect_name(N, _), names(Ns), expect_punct('.').
item(name, N, P, phase_block(N, Flags, Rules, P)) -->
    header_ahead, !,
    [_, _], flags(Flags), rules(N, Rules).
item(name, _, _, R) -->
    remaining(Ts), { rule_ahead(Ts) }, !,
    rule(none, R).
item(punct, V, _, R) -->
    { memberchk(V, ['-', '=>']) }, !,
    rule(none, R).
item(_, _, _, _) -->
    expected(item).

%!  rule_ahead(+Tokens) is semidet.
%
%   True if `=>` comes before the end of the current item, so a top-level
%   name starts a misplaced rule rather than a misspelled keyword.
rule_ahead(Ts) :-
    scan_item(Ts, 0, '=>').

%!  scan_item(+Tokens, +Depth, +Punct) is semidet.
%
%   True if Punct occurs at bracket depth 0 before the `.` that ends the
%   current item.
scan_item([T|Ts], D, Want) :-
    (   T = tok(punct, Want, _), D =:= 0
    ->  true
    ;   T = tok(punct, '.', _), D =:= 0
    ->  fail
    ;   T = tok(eof, _, _)
    ->  fail
    ;   T = tok(kw, K, _), K \== sound, item_keyword(K)
    ->  fail
    ;   T = tok(punct, :, _), D =:= 0
    ->  fail
    ;   T = tok(punct, B, _), memberchk(B, ['(', '[', '{'])
    ->  D1 is D + 1,
        scan_item(Ts, D1, Want)
    ;   T = tok(punct, B, _), memberchk(B, [')', ']', '}'])
    ->  D1 is max(0, D - 1),
        scan_item(Ts, D1, Want)
    ;   scan_item(Ts, D, Want)
    ).

enum_values([V|Vs]) --> punct('|'), !, expect_name(V, _), enum_values(Vs).
enum_values([]) --> [].

names([N|Ns]) --> punct(','), !, expect_name(N, _), names(Ns).
names([]) --> [].

% ---- fact types

fields(Fs) -->
    (   punct('(')
    ->  field(F), fields_rest(Fs1), expect_punct(')'),
        { Fs = [F|Fs1] }
    ;   { Fs = [] }
    ).

fields_rest([F|Fs]) --> punct(','), !, field(F), fields_rest(Fs).
fields_rest([]) --> [].

field(field(N, T, P)) --> expect_name(N, P), expect_punct(:), type(T).

type(T) --> peek(Tok), type(Tok, T).

type(tok(kw, K, _), K) -->
    { memberchk(K, [bool, sprite, sound]) }, !, [_].
type(tok(name, N, _), T) --> !,
    (   peek2(tok(punct, '..', _))
    ->  range(T)
    ;   [_], { T = enum(N) }
    ).
type(tok(int, _, _), R) --> !, range(R).
type(tok(punct, '-', _), R) --> !, range(R).
type(_, _) --> expected(type).

peek2(T2, [T1, T2|S], [T1, T2|S]).

%   peek2(T1, T2)//: the next two tokens, not consumed.
peek2(T1, T2, [T1, T2|S], [T1, T2|S]).

range(range(Lo, Hi)) --> bound(Lo), expect_punct('..'), bound(Hi).

%   A range bound is a whole number or a constant, optionally negated:
%   int(N, P) (N may be negative) | name(C, P) | neg(name(C, P), P).
bound(B) -->
    (   [tok(punct, '-', P)]
    ->  (   [tok(int, N, _)]
        ->  { M is -N, B = int(M, P) }
        ;   [tok(name, C, CP)]
        ->  { B = neg(name(C, CP), P) }
        ;   expected(bound)
        )
    ;   [tok(int, N, P)]
    ->  { B = int(N, P) }
    ;   [tok(name, C, P)]
    ->  { B = name(C, P) }
    ;   expected(bound)
    ),
    no_bound_arith.

no_bound_arith -->
    (   peek(tok(punct, Op, P)), { memberchk(Op, ['+', '-', '*', '/', '%']) }
    ->  { syntax_error(bound_arith, [Op], P) }
    ;   []
    ).

fact_opts([O|Os]) --> fact_opt(O), !, fact_opts(Os).
fact_opts([]) --> [].

%   cap(N) for a whole number, cap(name(C, P)) for a constant.
fact_opt(cap(N)) -->
    [tok(kw, cap, _)],
    (   [tok(name, C, P)] -> { N = name(C, P) } ; expect_int(N) ).
%   `key` is a plain name everywhere else, so a game can have a `key`.
%   A key names at least one field: "just one of these" is `cap 1`.
fact_opt(key(Fs)) -->
    [tok(name, key, _)], expect_punct('('),
    (   [tok(name, F, _)]
    ->  names(Fs1), { Fs = [F|Fs1] }
    ;   peek(tok(punct, ')', P))
    ->  { syntax_error(key_empty, [], P) }
    ;   expected(name)
    ),
    expect_punct(')').

% ---- sprites, sounds, grids and lists

rows([row(S, P)|Rs]) -->
    (   [tok(string, S, P)] -> more_rows(Rs) ; expected(string) ).

more_rows([row(S, P)|Rs]) --> [tok(string, S, P)], !, more_rows(Rs).
more_rows([]) --> [].

%   note(Pitch, Ms, P): Pitch is a whole number of Hz, or pitch(Text) for
%   a note or drum in single quotes ('C#1', 'kick'); resolve reads it.
note(note(Pitch, Ms, P)) -->
    peek(tok(_, _, P)),
    (   [tok(K, A, _)], { memberchk(K, [char, note]) }
    ->  { Pitch = pitch(A) }
    ;   [tok(int, Hz, _)]
    ->  { Pitch = Hz }
    ;   expected(note)
    ),
    expect_punct(:), expect_int(Ms).

notes([N|Ns]) --> punct(','), !, note(N), notes(Ns).
notes([]) --> [].

legend(legend(Ch, T, P)) -->
    (   [tok(char, Ch, P)] -> [] ; expected(char) ),
    expect_punct('->'), expect_name(T, _).

legends(Ls) --> expect_punct('{'), legend(L), more_legends(Ls1), expect_punct('}'),
    { Ls = [L|Ls1] }.

more_legends([L|Ls]) --> punct(','), !, legend(L), more_legends(Ls).
more_legends([]) --> [].

% ---- phase headers

%   Flags: bare names separated by commas and ending with `.`, before the
%   first rule. Anything else is parsed as a rule, so that a rule with a
%   missing `=>` gets that error.
flags(Fs) -->
    (   \+ header_ahead,
        remaining(Ts), { flags_ahead(Ts) }
    ->  flag(F), more_flags(Fs1), expect_punct('.'),
        { Fs = [F|Fs1] }
    ;   { Fs = [] }
    ).

flags_ahead([tok(name, _, _), T|Ts]) :-
    (   T = tok(punct, '.', _)
    ->  true
    ;   T = tok(punct, ',', _),
        flags_ahead(Ts)
    ).

flag(flag(N, P)) --> expect_name(N, P).

more_flags([F|Fs]) --> punct(','), !, flag(F), more_flags(Fs).
more_flags([]) --> [].

exprs([E|Es]) --> punct(','), !, expr(E), exprs(Es).
exprs([]) --> [].

% ---------------------------------------------------------------------
% Rules

rules(Phase, Rs) -->
    (   block_end
    ->  { Rs = [] }
    ;   rule(Phase, R),
        { Rs = [R|Rs1] },
        rules(Phase, Rs1)
    ).

rule(Phase, rule(Name, Phase, Heads, Guard, Body, P)) -->
    peek(tok(_, _, P)),
    rule_name(Name),
    heads(Heads),
    expect_punct('=>'),
    remaining(Ts),
    (   { scan_item(Ts, 0, '|') }
    ->  group(Guard), expect_punct('|')
    ;   { Guard = [] }
    ),
    body(Body),
    expect_punct('.').

rule_name(N) -->
    (   [tok(name, N0, _), tok(punct, '@', _)]
    ->  { N = N0 }
    ;   { N = none }
    ).

heads(Hs) -->
    (   peek(tok(punct, '=>', _))
    ->  { Hs = [] }
    ;   head(H), more_heads(Hs1),
        { Hs = [H|Hs1] }
    ).

more_heads([H|Hs]) --> punct(','), !, head(H), more_heads(Hs).
more_heads([]) --> [].

head(all(Ts, P)) -->
    [tok(punct, '-', P), tok(kw, all, _)], !,
    expect_punct('{'), expect_name(T, _), names(Ts1), expect_punct('}'),
    { Ts = [T|Ts1] }.
head(head(Removed, T, Args, P)) -->
    (   [tok(punct, '-', P)]
    ->  { Removed = true }
    ;   peek(tok(_, _, P)),
        { Removed = false }
    ),
    (   [tok(name, T, _)] -> [] ; expected(head) ),
    (   punct('(')
    ->  harg(A), hargs(As), expect_punct(')'),
        { Args = [A|As] }
    ;   { Args = [] }
    ).

hargs([A|As]) --> punct(','), !, harg(A), hargs(As).
hargs([]) --> [].

harg(A) --> peek(T), harg(T, A), no_head_arith(A).

harg(tok(var, V, P), var(V, P)) --> !, [_].
harg(tok(anon, _, P), anon(P)) --> !, [_].
harg(tok(int, N, P), int(N, P)) --> !, [_].
harg(tok(punct, '-', P), int(N, P)) --> !, [_], expect_int(M), { N is -M }.
harg(tok(kw, B, P), bool(B, P)) --> { memberchk(B, [true, false]) }, !, [_].
harg(tok(name, N, P), name(N, P)) --> !, [_].
harg(_, _) --> expected(head_arg).

%   Heads contain no arithmetic or calls (spec, Rules: Heads).
no_head_arith(A) -->
    (   peek(tok(punct, '(', P)), { A = name(N, _) }
    ->  { syntax_error(head_call, [N], P) }
    ;   peek(tok(punct, Op, P)), { memberchk(Op, ['+', '-', '*', '/', '%']) }
    ->  { syntax_error(head_arith, [Op], P) }
    ;   []
    ).

body(B) -->
    (   [tok(kw, true, _)]
    ->  { B = [] }
    ;   peek(tok(punct, '.', _))
    ->  { B = [] }
    ;   body_item(I), body_items(Is),
        { B = [I|Is] }
    ).

body_items([I|Is]) --> punct(','), !, body_item(I), body_items(Is).
body_items([]) --> [].

%   `sound` is a keyword but also names the sound action.
body_item(grid(Ls, Rows, P)) -->
    [tok(kw, grid, P)], !, legends(Ls), rows(Rows).
body_item(list(Ls, Rows, P)) -->
    [tok(kw, list, P)], !, legends(Ls), rows(Rows).
body_item(call(N, Args, P)) -->
    (   [tok(name, N, P)]
    ->  []
    ;   [tok(kw, sound, P)]
    ->  { N = sound }
    ;   expected(body_item)
    ),
    (   punct('(')
    ->  expr(A), exprs(As), expect_punct(')'),
        { Args = [A|As] }
    ;   { Args = [] }
    ).

% ---------------------------------------------------------------------
% Expressions. Precedence, lowest first: `,` (groups only; the only
% conjunction), or, not, comparisons (non-associative), + -, * / %, unary -.

group([E|Es]) --> cond(E), group_rest(Es).

group_rest([E|Es]) --> punct(','), !, cond(E), group_rest(Es).
group_rest([]) --> [].

%   A condition of a group: `V = expr` names a value (spec, Queries:
%   Naming a value); anything else is an expression.
cond(E) -->
    (   [tok(var, V, P), tok(punct, '=', _)]
    ->  expr(X), { E = let(V, X, P) }
    ;   expr(E)
    ).

expr(E) --> not_expr(A), or_rest(A, E).

or_rest(A, E) -->
    (   [tok(kw, or, P)]
    ->  not_expr(B), or_rest(bin(or, A, B, P), E)
    ;   { E = A }
    ).

not_expr(E) -->
    (   [tok(kw, not, P)]
    ->  not_expr(X), { E = not(X, P) }
    ;   cmp_expr(E)
    ).

cmp_expr(E) -->
    add_expr(A),
    (   [tok(punct, Op, P)], { cmp_op(Op) }
    ->  add_expr(B),
        { E = bin(Op, A, B, P) },
        no_chain
    ;   { E = A }
    ).

no_chain -->
    (   peek(tok(punct, Op, P)), { cmp_op(Op) }
    ->  { syntax_error(chained_comparison, [], P) }
    ;   []
    ).

cmp_op(Op) :- memberchk(Op, ['==', '!=', '<', '<=', '>', '>=']).

add_expr(E) --> mul_expr(A), add_rest(A, E).

add_rest(A, E) -->
    (   [tok(punct, Op, P)], { memberchk(Op, ['+', '-']) }
    ->  mul_expr(B), add_rest(bin(Op, A, B, P), E)
    ;   { E = A }
    ).

mul_expr(E) --> unary(A), mul_rest(A, E).

mul_rest(A, E) -->
    (   [tok(punct, Op, P)], { memberchk(Op, ['*', '/', '%']) }
    ->  unary(B), mul_rest(bin(Op, A, B, P), E)
    ;   { E = A }
    ).

unary(E) -->
    (   [tok(punct, '-', P)]
    ->  unary(X), { E = neg(X, P) }
    ;   primary(E)
    ).

primary(E) --> peek(T), primary(T, E).

primary(tok(int, N, P), int(N, P)) --> !, [_].
primary(tok(kw, B, P), bool(B, P)) --> { memberchk(B, [true, false]) }, !, [_].
primary(tok(var, V, P), var(V, P)) --> !, [_].
primary(tok(string, S, P), str(S, P)) --> !, [_].
primary(tok(kw, count, P), count(G, P)) --> !,
    [_], expect_punct('('), group(G), expect_punct(')').
primary(tok(name, N, P), E) --> !,
    [_],
    (   punct('(')
    ->  qarg(A), qargs(As), expect_punct(')'),
        { E = call(N, [A|As], P) }
    ;   { E = name(N, P) }
    ).
primary(tok(punct, '(', P), E) --> !,
    [_], group(G), expect_punct(')'),
    { G = [E0], E0 \= let(_, _, _) -> E = E0 ; E = group(G, P) }.
primary(tok(anon, _, P), _) --> !,
    { syntax_error(anon_not_arg, [], P) }.
primary(_, _) -->
    expected(expr).

qargs([A|As]) --> punct(','), !, qarg(A), qargs(As).
qargs([]) --> [].

qarg(A) -->
    (   [tok(anon, _, P)]
    ->  { A = anon(P) }
    ;   expr(A)
    ).
