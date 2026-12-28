/*  Check: rules, scopes, types, grids and lists, and the warnings.

    Spec: docs/spec.md, "Types, values and expressions", "Rules" and
    "Static checks".

    check(+Program, +Syms, -Checked, -Msgs) classifies every name, checks
    types and scopes, and returns the resolved program for later passes.
    Checked is meaningful only when Msgs has no errors.

    Checked = checked(Syms, Rules)
      Rules  list of rule(Name, Phase, Heads, Guard, Body, Pos), in source
             order. Name is the rule's name or 'phase:line'. Phase is a
             declared phase, start or restart.

    Resolved terms (all keep their position):
      head(Removed, Type, Args, Pos)
        Args: bind(V, P) first occurrence | var(V, P) equality | anon(P)
              | a constant below
      all(Types, Pos)  the head -all{...}
      Guard: list of expressions (a group)
      Body:  insert(Type, Args, P) | action(Name, Args, P)
             | place(Facts, P)  a grid or list: Facts is a list of
               Type-[X, Y] (grid) or Type-[X] (list), in row-major order
      Expressions:
        int(N, P)  bool(B, P)  enum(E, V, P)  sprite(S, P)  sound(S, P)
        str(S, P) (text only)  frame(P)
        var(V, P)  head variable or local in scope
        bind(V, P) a query argument that binds a new local
        anon(P)    a query argument `_`
        bin(Op, A, B, P)  neg(E, P)  not(E, P)
        query(Type, Args, P)  fn(F, Args, P)  count(Conds, P)  group(Conds, P)
        let(V, Expr, P)  a condition binding V (groups only)
        shape(Kind, Args, P)  a drawing action as an argument of touches
                   or onscreen; Kind is pixel, line, rect, fill, circle,
                   disc or draw
      Constants are inlined as int(V, P); width and height as int(128|64, P).
*/

%   Not called `check`: SWI-Prolog's library has a module of that name,
%   and building the standalone compiler (make dist) loads it.
:- module(rb_check,
          [ check/4                 % +Program, +Syms, -Checked, -Msgs
          ]).

:- use_module(library(apply)).
:- use_module(library(lists)).
:- use_module(library(assoc)).
:- use_module(library(pairs)).
:- use_module(library(occurs)).
:- use_module(resolve).
:- use_module(arith).

check(program(Decls), Syms, checked(Syms, Rules), Msgs) :-
    phrase(check_decls(Decls, Syms, Rules), Msgs).

check_decls(Decls, Syms, Rules) -->
    rule_decls(Decls, Syms, Rules),
    usage_warnings(Syms, Rules),
    same_fact_warnings(Rules).

err(Code, Args, Pos) --> [msg(error, Code, Pos, Args)].
warn(Code, Args, Pos) --> [msg(warning, Code, Pos, Args)].

pos_of(E, P) :-
    compound(E),
    compound_name_arity(E, _, A),
    arg(A, E, P).

% ---------------------------------------------------------------------
% Rules

rule_decls([], _, []) --> [].
rule_decls([phase_block(Ph, _, Rs, P)|Ds], Syms, Rules) --> !,
    { syms_phases(Syms, Phases) },
    (   { Phases == [] ; memberchk(Ph, Phases) ; builtin_phase(Ph) }
    ->  []
    ;   err(unknown_phase, [Ph], P)
    ),
    check_rules(Rs, Syms, Rules1),
    rule_decls(Ds, Syms, Rules2),
    { append(Rules1, Rules2, Rules) }.
rule_decls([R|Ds], Syms, [CR|Rules]) -->
    { R = rule(_, _, _, _, _, P) }, !,
    err(rule_outside_phase, [], P),
    check_rule(R, Syms, CR),
    rule_decls(Ds, Syms, Rules).
rule_decls([_|Ds], Syms, Rules) -->
    rule_decls(Ds, Syms, Rules).

check_rules([], _, []) --> [].
check_rules([R|Rs], Syms, [CR|CRs]) -->
    check_rule(R, Syms, CR),
    check_rules(Rs, Syms, CRs).

check_rule(rule(N0, Ph, Hs, G, B, P), Syms, rule(Name, Ph, RHs, RG, RB, P)) -->
    { rule_name(N0, Ph, P, Name) },
    (   { Hs == [] } -> err(no_heads, [], P) ; [] ),
    heads(Hs, Syms, sc(0, [], []), Sc, RHs),
    all_overlap(RHs),
    %   The guard's own locals (from its top-level queries and `V = e`)
    %   stay in scope for the body (spec, Queries: Scope).
    { open_scope(Sc, Sc1) },
    conds(G, ctx(Syms, guard, []), Sc1, ScG, RG),
    body(B, ctx(Syms, body, []), ScG, RB),
    guard_locals_unused(ScG, RB),
    state_growth(Ph, RHs, RG, RB, Syms),
    guard_warnings(RG),
    fold_list(RB).

rule_name(none, Ph, pos(L, _), Name) :- !, format(atom(Name), '~w:~d', [Ph, L]).
rule_name(N, _, _, N).

% ---- scopes
%
%   sc(Depth, Bindings, Gone)
%     Bindings: b(Var, Category, head | local | named, Depth, Pos, Uses)
%     (local: bound by a query argument; named: by `V = e`)
%     Gone: locals whose scope has closed, for a clearer message.

bound(V, sc(_, Bs, _)) :- memberchk(b(V, _, _, _, _, _), Bs).

use_var(V, sc(D, Bs0, G), sc(D, Bs, G), Cat) :-
    selectchk(b(V, Cat, K, BD, P, U), Bs0, b(V, Cat, K, BD, P, U1), Bs),
    U1 is U + 1.

bind_var(V, Kind, Cat, P, sc(D, Bs, G), sc(D, [b(V, Cat, Kind, D, P, 0)|Bs], G)).

open_scope(sc(D, Bs, G), sc(D1, Bs, G)) :- D1 is D + 1.

%   close_scope(+Outer, +Inner, -After)//: drops the locals bound inside,
%   warning about those never used after being bound.
close_scope(sc(D0, _, _), sc(_, Bs, G), sc(D0, Kept, G1)) -->
    { partition(local_deeper(D0), Bs, Dropped, Kept),
      findall(V, member(b(V, _, _, _, _, _), Dropped), Names),
      append(Names, G, G1),
      reverse(Dropped, InOrder) },
    unused_locals(InOrder).

local_deeper(D0, b(_, _, K, D, _, _)) :- K \== head, D > D0.

%   The guard's top-level locals, used neither later in the guard nor in
%   the body. (Body uses are not counted in the scope, since each body
%   argument is checked in its own scope.)
guard_locals_unused(sc(_, Bs, _), Body) -->
    { include(top_local_unused(Body), Bs, Unused0),
      reverse(Unused0, Unused) },
    unused_locals(Unused).

top_local_unused(Body, b(V, _, K, 1, _, 0)) :-
    K \== head,
    \+ ( sub_term(S, Body), nonvar(S), S = var(V1, _), V1 == V ).

unused_locals([]) --> [].
unused_locals([b(V, _, K, _, P, U)|Bs]) -->
    (   { U =:= 0 }
    ->  (   { K == named } -> warn(name_unused, [V], P) ; warn(local_once, [V], P) )
    ;   []
    ),
    unused_locals(Bs).

% ---- heads

heads([], _, Sc, Sc, []) --> [].
heads([all(Ts, P)|Hs], Syms, Sc0, Sc, [all(Ts1, P)|Rs]) --> !,
    all_types(Ts, Syms, P, Ts1),
    heads(Hs, Syms, Sc0, Sc, Rs).
heads([head(Rem, T, Args, P)|Hs], Syms, Sc0, Sc, [head(Rem, T, RArgs, P)|Rs]) -->
    (   { sym(Syms, T, fact(_, Fields, _, _, _, _)) }
    ->  (   { same_length(Args, Fields) }
        ->  hargs(Args, Fields, Syms, Sc0, Sc1, RArgs)
        ;   arity_error(T, Fields, Args, P),
            { bind_unknown(Args, Sc0, Sc1), RArgs = [] }
        )
    ;   not_a_fact(Syms, T, P),
        { bind_unknown(Args, Sc0, Sc1), RArgs = [] }
    ),
    heads(Hs, Syms, Sc1, Sc, Rs).

%   The types of -all{...}: each must be a fact type; each is kept once.
all_types([], _, _, []) --> [].
all_types([T|Ts], Syms, P, Out) -->
    (   { sym(Syms, T, fact(_, _, _, _, _, _)) }
    ->  { Out = [T|Out1] }
    ;   not_a_fact(Syms, T, P),
        { Out = Out1 }
    ),
    all_types(Ts, Syms, P, Out1).

%   A type that -all{...} clears may not also be matched by another head.
all_overlap(Hs) -->
    (   { member(all(Ts, P), Hs),
          member(T, Ts),
          memberchk(head(_, T, _, _), Hs) }
    ->  err(all_overlap, [T], P)
    ;   []
    ).

%   After an error in a head, its variables are still bound (with an
%   unknown type), so later uses don't cause follow-on errors.
bind_unknown(Args, Sc0, Sc) :-
    foldl(bind_unknown_arg, Args, Sc0, Sc).

bind_unknown_arg(var(V, P), S0, S) :-
    \+ bound(V, S0), !,
    bind_var(V, head, err, P, S0, S).
bind_unknown_arg(_, S, S).

hargs([], [], _, Sc, Sc, []) --> [].
hargs([A|As], [field(_, FT)|Fs], Syms, Sc0, Sc, [R|Rs]) -->
    { field_category(FT, Cat) },
    harg(A, Cat, Syms, Sc0, Sc1, R),
    hargs(As, Fs, Syms, Sc1, Sc, Rs).

harg(var(V, P), Cat, _, Sc0, Sc, R) --> !,
    (   { use_var(V, Sc0, Sc, C0) }
    ->  { R = var(V, P) },
        expect(Cat, C0, P, _)
    ;   { bind_var(V, head, Cat, P, Sc0, Sc),
          R = bind(V, P) }
    ).
harg(anon(P), _, _, Sc, Sc, anon(P)) --> !.
harg(int(N, P), Cat, _, Sc, Sc, int(N, P)) --> !, expect(Cat, int, P, _).
harg(bool(B, P), Cat, _, Sc, Sc, bool(B, P)) --> !, expect(Cat, bool, P, _).
harg(name(N, P), Cat, Syms, Sc, Sc, R) -->
    { exp_of(Cat, Exp) },
    name_value(N, P, Exp, ctx(Syms, head, []), R, T0),
    (   { T0 == err } -> []
    ;   { constant_term(R) } -> expect(Exp, T0, P, _)
    ;   err(head_not_constant, [N], P)
    ).

constant_term(int(_, _)).
constant_term(bool(_, _)).
constant_term(enum(_, _, _)).
constant_term(sprite(_, _)).
constant_term(sound(_, _)).

% ---- guard groups and expressions
%
%   ex(+Expr, +Expected, +Ctx, +Sc0, -Sc, -Resolved, -Type)//
%   Ctx = ctx(Syms, Mode, []), Mode: guard | body | head.
%   Types: int | bool | enum(E) | sprite | sound | err.
%   Expected is a type or any.

group(Cs, Ctx, Sc0, Sc, RCs) -->
    { open_scope(Sc0, Sc1) },
    conds(Cs, Ctx, Sc1, Sc2, RCs),
    close_scope(Sc0, Sc2, Sc).

conds([], _, Sc, Sc, []) --> [].
%   `V = e` names the value of e for the conditions after it (and, at the
%   top of a guard, for the body). V must not have a value already.
conds([let(V, E, P)|Cs], Ctx, Sc0, Sc, [let(V, RE, P)|Rs]) --> !,
    ex(E, any, Ctx, Sc0, Sc1, RE, T),
    (   { bound(V, Sc1) }
    ->  err(already_bound, [V], P),
        { Sc2 = Sc1 }
    ;   { bind_var(V, named, T, P, Sc1, Sc2) }
    ),
    conds(Cs, Ctx, Sc2, Sc, Rs).
conds([C|Cs], Ctx, Sc0, Sc, [R|Rs]) -->
    ex(C, bool, Ctx, Sc0, Sc1, R, _),
    conds(Cs, Ctx, Sc1, Sc, Rs).

scoped(E, Exp, Ctx, Sc0, Sc, R) -->
    { open_scope(Sc0, Sc1) },
    ex(E, Exp, Ctx, Sc1, Sc2, R, _),
    close_scope(Sc0, Sc2, Sc).

expect(Exp, T0, P, T) -->
    (   { compatible(Exp, T0) }
    ->  { T = T0 }
    ;   err(type_mismatch, [Exp, T0], P),
        { T = err }
    ).

compatible(any, _) :- !.
compatible(err, _) :- !.
compatible(_, err) :- !.
compatible(T, T).

exp_of(err, any) :- !.
exp_of(T, T).

ex(int(N, P), Exp, _, Sc, Sc, int(N, P), T) --> !, expect(Exp, int, P, T).
ex(bool(B, P), Exp, _, Sc, Sc, bool(B, P), T) --> !, expect(Exp, bool, P, T).
ex(str(S, P), _, _, Sc, Sc, str(S, P), err) --> !, err(string_not_allowed, [], P).
ex(anon(P), _, _, Sc, Sc, anon(P), err) --> !, err(anon_not_arg, [], P).
ex(var(V, P), Exp, Ctx, Sc0, Sc, var(V, P), T) --> !,
    (   { use_var(V, Sc0, Sc, Cat) }
    ->  expect(Exp, Cat, P, T)
    ;   { Sc = Sc0, T = err },
        unbound(V, Ctx, Sc0, P)
    ).
ex(name(N, P), Exp, Ctx, Sc, Sc, R, T) --> !,
    name_value(N, P, Exp, Ctx, R, T0),
    (   { T0 == err } -> { T = err } ; expect(Exp, T0, P, T) ).
ex(call(F, Args, P), Exp, Ctx, Sc0, Sc, R, T) --> !,
    { Ctx = ctx(Syms, _, _) },
    (   { sym(Syms, F, S) }
    ->  call_sym(S, F, Args, P, Ctx, Sc0, Sc, R, T0)
    ;   { Sc = Sc0, R = call(F, Args, P), T0 = err },
        err(unknown_name, [F], P)
    ),
    (   { T0 == err } -> { T = err } ; expect(Exp, T0, P, T) ).
ex(count(G, P), Exp, Ctx, Sc0, Sc, count(RG, P), T) --> !,
    group(G, Ctx, Sc0, Sc, RG),
    expect(Exp, int, P, T).
ex(group(Cs, P), Exp, Ctx, Sc0, Sc, group(RCs, P), T) --> !,
    group(Cs, Ctx, Sc0, Sc, RCs),
    expect(Exp, bool, P, T).
ex(not(E, P), Exp, Ctx, Sc0, Sc, not(R, P), T) --> !,
    scoped(E, bool, Ctx, Sc0, Sc, R),
    expect(Exp, bool, P, T).
ex(bin(or, A, B, P), Exp, Ctx, Sc0, Sc, bin(or, RA, RB, P), T) --> !,
    scoped(A, bool, Ctx, Sc0, Sc1, RA),
    scoped(B, bool, Ctx, Sc1, Sc, RB),
    expect(Exp, bool, P, T).
ex(bin(Op, A, B, P), Exp, Ctx, Sc0, Sc, bin(Op, RA, RB, P), T) -->
    { memberchk(Op, ['==', '!=']) }, !,
    (   { A = name(N, _), \+ typed_name(Ctx, N) }
    ->  % `playing == M`: type the right side first, then the enum value
        ex(B, any, Ctx, Sc0, Sc1, RB, TB),
        { exp_of(TB, EA) },
        ex(A, EA, Ctx, Sc1, Sc, RA, _)
    ;   ex(A, any, Ctx, Sc0, Sc1, RA, TA),
        { exp_of(TA, EB) },
        ex(B, EB, Ctx, Sc1, Sc, RB, _)
    ),
    expect(Exp, bool, P, T).
ex(bin(Op, A, B, P), Exp, Ctx, Sc0, Sc, bin(Op, RA, RB, P), T) -->
    { memberchk(Op, ['<', '<=', '>', '>=']) }, !,
    ex(A, int, Ctx, Sc0, Sc1, RA, _),
    ex(B, int, Ctx, Sc1, Sc, RB, _),
    expect(Exp, bool, P, T).
ex(bin(Op, A, B, P), Exp, Ctx, Sc0, Sc, bin(Op, RA, RB, P), T) --> !,
    ex(A, int, Ctx, Sc0, Sc1, RA, _),
    ex(B, int, Ctx, Sc1, Sc, RB, _),
    expect(Exp, int, P, T).
ex(neg(E, P), Exp, Ctx, Sc0, Sc, neg(R, P), T) -->
    ex(E, int, Ctx, Sc0, Sc, R, _),
    expect(Exp, int, P, T).

%   A name whose type is known without context (not a bare enum value).
typed_name(ctx(Syms, _, _), N) :- sym(Syms, N, _).

unbound(V, _, sc(_, _, Gone), P) --> { memberchk(V, Gone) }, !,
    err(local_out_of_scope, [V], P).
unbound(V, _, _, P) -->
    err(unbound_var, [V], P).

%!  name_value(+Name, +Pos, +Expected, +Ctx, -Resolved, -Type)//
%
%   An enum value is resolved by the expected type (spec, Name resolution).

name_value(N, P, Exp, ctx(Syms, _, _), R, T) -->
    (   { Exp = enum(E), enum_values(Syms, E, Vs), memberchk(N, Vs) }
    ->  { R = enum(E, N, P), T = enum(E) }
    ;   { sym(Syms, N, S) }
    ->  sym_value(S, N, P, R, T)
    ;   { value_enums(Syms, N, Es) }
    ->  { R = name(N, P) },
        enum_elsewhere(N, Es, Exp, P, T)
    ;   { R = name(N, P), T = err },
        err(unknown_name, [N], P)
    ).

sym_value(const(V, _), _, P, int(V, P), int) --> !.
sym_value(value(frame), _, P, frame(P), int) --> !.
sym_value(value(N), _, P, int(V, P), int) --> { screen_const(N, V) }, !.
sym_value(fact(_, [], _, _, _, _), N, P, query(N, [], P), bool) --> !.
sym_value(fact(_, Fs, _, _, _, _), N, P, name(N, P), err) --> !,
    { length(Fs, W) },
    err(arity, [N, W, 0], P).
sym_value(sprite(_, _, _, _), N, P, sprite(N, P), sprite) --> !.
sym_value(sound(_, _), N, P, sound(N, P), sound) --> !.
sym_value(function(Ts, _), N, P, name(N, P), err) --> !,
    { length(Ts, A) },
    err(arity, [N, A, 0], P).
sym_value(S, N, P, name(N, P), err) -->
    { sym_kind(S, K) },
    err(not_a_value, [N, K], P).

enum_elsewhere(N, _, enum(E), P, err) --> !,
    err(enum_wrong, [N, E], P).
enum_elsewhere(N, _, any, P, err) --> !,
    err(enum_unknown_type, [N], P).
enum_elsewhere(_, [E|_], _, _, enum(E)) --> [].

call_sym(fact(_, Fields, _, _, _, _), F, Args, P, Ctx, Sc0, Sc, query(F, RArgs, P), bool) --> !,
    (   { same_length(Args, Fields) }
    ->  qargs(Args, Fields, Ctx, Sc0, Sc, RArgs)
    ;   arity_error(F, Fields, Args, P),
        { Sc = Sc0, RArgs = [] }
    ).
call_sym(function(Types, T), F, Args, P, Ctx, Sc0, Sc, fn(F, RArgs, P), T) --> !,
    (   { same_length(Args, Types) }
    ->  { maplist(shape_of(F), Types, ArgTypes) },
        typed_args(Args, ArgTypes, Ctx, Sc0, Sc, RArgs)
    ;   { length(Types, A), length(Args, G), Sc = Sc0, RArgs = [] },
        err(arity, [F, A, G], P)
    ).
%   width(p) and height(p): the size of a sprite (spec, Built-ins:
%   Functions about pictures). Alone, `width` is the screen's width.
call_sym(value(F), F, Args, P, Ctx, Sc0, Sc, fn(F, RArgs, P), int) -->
    { memberchk(F, [width, height]) }, !,
    (   { Args = [_] }
    ->  typed_args(Args, [sprite], Ctx, Sc0, Sc, RArgs)
    ;   { Sc = Sc0, RArgs = [] },
        err(size_needs_sprite, [F], P)
    ).
call_sym(action(_), F, Args, P, _, Sc, Sc, call(F, Args, P), err) --> !,
    (   { shape_kind(F) } -> err(shape_in_expr, [F], P) ; err(action_in_expr, [F], P) ).
call_sym(S, F, Args, P, _, Sc, Sc, call(F, Args, P), err) -->
    { sym_kind(S, K) },
    err(not_callable, [F, K], P).

typed_args([], [], _, Sc, Sc, []) --> [].
typed_args([A|As], [T|Ts], Ctx, Sc0, Sc, [R|Rs]) -->
    typed_arg(T, A, Ctx, Sc0, Sc1, R),
    typed_args(As, Ts, Ctx, Sc1, Sc, Rs).

%   A shape argument remembers its function, for the message.
shape_of(F, shape, shape(F)) :- !.
shape_of(_, T, T).

typed_arg(shape(F), A, Ctx, Sc0, Sc, R) --> !, shape_arg(A, F, Ctx, Sc0, Sc, R).
typed_arg(T, A, Ctx, Sc0, Sc, R) --> ex(A, T, Ctx, Sc0, Sc, R, _).

%   A shape: a drawing action written as an argument of touches or
%   onscreen (spec, Built-ins: Functions about shapes).
shape_arg(call(K, Args, P), _, Ctx, Sc0, Sc, shape(K, RArgs, P)) -->
    { shape_kind(K), Ctx = ctx(Syms, _, _), sym(Syms, K, action(Types)) }, !,
    (   { same_length(Args, Types) }
    ->  typed_args(Args, Types, Ctx, Sc0, Sc, RArgs)
    ;   { length(Types, W), length(Args, G), Sc = Sc0, RArgs = [] },
        err(arity, [K, W, G], P)
    ).
shape_arg(A, F, _, Sc, Sc, A) -->
    { pos_of(A, P) },
    err(not_a_shape, [F], P).

shape_kind(pixel).
shape_kind(line).
shape_kind(rect).
shape_kind(fill).
shape_kind(circle).
shape_kind(disc).
shape_kind(draw).

qargs([], [], _, Sc, Sc, []) --> [].
qargs([A|As], [field(_, FT)|Fs], Ctx, Sc0, Sc, [R|Rs]) -->
    { field_category(FT, Cat), exp_of(Cat, Exp) },
    qarg(A, Exp, Ctx, Sc0, Sc1, R),
    qargs(As, Fs, Ctx, Sc1, Sc, Rs).

%   A variable not yet bound, as a bare query argument, binds a local.
qarg(anon(P), _, _, Sc, Sc, anon(P)) --> !.
qarg(var(V, P), Exp, _, Sc0, Sc, bind(V, P)) -->
    { \+ bound(V, Sc0) }, !,
    { exp_of(Cat, Exp) -> true ; Cat = Exp },
    { bind_var(V, local, Cat, P, Sc0, Sc) }.
qarg(A, Exp, Ctx, Sc0, Sc, R) -->
    ex(A, Exp, Ctx, Sc0, Sc, R, _).

arity_error(N, Fields, Args, P) -->
    { length(Fields, W), length(Args, G) },
    err(arity, [N, W, G], P).

not_a_fact(Syms, T, P) -->
    (   { sym(Syms, T, S) }
    ->  { sym_kind(S, K) },
        err(not_a_fact, [T, K], P)
    ;   err(unknown_name, [T], P)
    ).

% ---- body

body([], _, _, []) --> [].
body([call(N, Args, P)|Is], Ctx, Sc, [R|Rs]) --> !,
    body_item(N, Args, P, Ctx, Sc, R),
    body(Is, Ctx, Sc, Rs).
body([grid(Ls, Rows, P)|Is], Ctx, Sc, [place(Facts, P)|Rs]) --> !,
    { Ctx = ctx(Syms, _, _) },
    placement(grid, Ls, Rows, Syms, Facts),
    body(Is, Ctx, Sc, Rs).
body([list(Ls, Rows, P)|Is], Ctx, Sc, [place(Facts, P)|Rs]) -->
    { Ctx = ctx(Syms, _, _) },
    (   { Rows = [_, row(_, P2)|_] } -> err(list_rows, [], P2) ; [] ),
    placement(list, Ls, Rows, Syms, Facts),
    body(Is, Ctx, Sc, Rs).

body_item(N, Args, P, Ctx, Sc, R) -->
    { Ctx = ctx(Syms, _, _) },
    (   { sym(Syms, N, S) }
    ->  body_sym(S, N, Args, P, Ctx, Sc, R)
    ;   { R = action(N, [], P) },
        err(unknown_name, [N], P)
    ).

body_sym(fact(Kind, Fields, _, _, _, _), N, Args, P, Ctx, Sc, insert(N, RArgs, P)) --> !,
    insertable(Kind, N, P),
    (   { same_length(Args, Fields) }
    ->  { maplist(field_cat, Fields, Cats) },
        body_args(Args, Cats, Ctx, Sc, RArgs)
    ;   arity_error(N, Fields, Args, P),
        { RArgs = [] }
    ).
body_sym(action(Types), N, Args, P, Ctx, Sc, action(N, RArgs, P)) --> !,
    (   { same_length(Args, Types) }
    ->  body_args(Args, Types, Ctx, Sc, RArgs)
    ;   { length(Types, W), length(Args, G), RArgs = [] },
        err(arity, [N, W, G], P)
    ).
body_sym(S, N, _, P, _, _, action(N, [], P)) -->
    { sym_kind(S, K) },
    err(not_insertable, [N, K], P).

field_cat(field(_, FT), C) :- field_category(FT, C).

%   Only state facts can be inserted; events come from the system.
insertable(state, _, _) --> [].
insertable(input, N, P) --> err(insert_system, [N], P).
insertable(flag, N, P) --> err(insert_flag, [N], P).

%   Each argument is its own scope: locals bound by a query inside it
%   are not visible in the next argument.
body_args([], [], _, _, []) --> [].
body_args([A|As], [T|Ts], Ctx, Sc, [R|Rs]) -->
    (   { T == str }
    ->  (   { A = str(S, PS) }
        ->  { R = str(S, PS) }
        ;   { pos_of(A, PA), R = A },
            err(text_needs_string, [], PA)
        )
    ;   { exp_of(T, Exp) },
        scoped(A, Exp, Ctx, Sc, _, R)
    ),
    body_args(As, Ts, Ctx, Sc, Rs).

% ---- state-growth restriction (spec, Rules)
%
%   A rule that matches no event and removes no matched fact may insert
%   only the types its -all{...} heads clear, or whose number its guard
%   limits. start and restart run once, so they are exempt.

state_growth(Ph, Hs, Guard, Body, Syms) -->
    (   { \+ builtin_phase(Ph),
          Hs \== [],
          \+ memberchk(head(true, _, _, _), Hs),
          \+ ( member(head(_, T, _, _), Hs),
               sym(Syms, T, fact(Kind, _, _, _, _, _)),
               Kind \== state ) }
    ->  { findall(C, ( member(all(Cs, _), Hs), member(C, Cs) ), Cleared),
          findall(T2-P2,
                  ( inserted_type(Body, T2, P2),
                    sym(Syms, T2, fact(state, _, _, _, _, _)),
                    \+ memberchk(T2, Cleared) ),
                  Ins),
          first_of_each(Ins, [], Grows) },
        growing(Grows, Guard, Syms)
    ;   []
    ).

%   first_of_each(+Type-Pos pairs, +Seen, -Pairs): each type once, at its
%   first insertion.
first_of_each([], _, []).
first_of_each([T-P|Ps], Seen, Out) :-
    (   memberchk(T, Seen)
    ->  Out = Out1
    ;   Out = [T-P|Out1]
    ),
    first_of_each(Ps, [T|Seen], Out1).

%   A type the guard provably limits is fine; one it compares a count of
%   without a proof gets a warning; any other is an error.
growing([], _, _) --> [].
growing([T-P|Ts], Guard, Syms) -->
    (   { member(G, Guard), limits(G, T) }
    ->  []
    ;   { member(G, Guard), may_limit(G, T) }
    ->  warn(growth_unsure, [T], P)
    ;   { sym(Syms, T, fact(_, Fields, _, _, _, _)),
          all_pattern(T, Fields, Pattern) },
        err(state_growth, [T, Pattern], P)
    ),
    growing(Ts, Guard, Syms).

%   limits(+Cond, +Type): a top-level guard condition that holds only
%   while there are few enough facts of Type. Either `not t(_, ...)`, or a
%   comparison whose small side (left of <, <= or ==, right of >, >= or
%   ==) provably grows with count(t(_, ...)) and whose other side doesn't
%   depend on t. Then, as t's facts pile up, the condition turns false.
limits(bin(Op, A, B, _), T) :-
    (   memberchk(Op, ['<', '<=', '==']), grows(A, T), \+ mentions(B, T)
    ;   memberchk(Op, ['>', '>=', '==']), grows(B, T), \+ mentions(A, T)
    ), !.
limits(not(Q, _), T) :- all_of(Q, T).

%   may_limit(+Cond, +Type): a comparison whose small side mentions t,
%   which limits couldn't prove a limit for. We can't tell in general.
may_limit(bin(Op, A, B, _), T) :-
    (   memberchk(Op, ['<', '<=', '==']), mentions(A, T)
    ;   memberchk(Op, ['>', '>=', '==']), mentions(B, T)
    ), !.

%   grows(+Expr, +Type): Expr goes up by at least 1 for each new fact of
%   Type, whatever the other facts are. A conservative check: only what
%   these clauses prove counts.
grows(count([Q], _), T) :- !, all_of(Q, T).
grows(group([E], _), T) :- !, grows(E, T).
grows(bin(+, A, B, _), T) :- !,
    (   grows(A, T), steady_or_grows(B, T)
    ;   grows(B, T), steady_or_grows(A, T)
    ), !.
grows(bin(-, A, B, _), T) :- !, grows(A, T), \+ mentions(B, T).
grows(bin(*, A, B, _), T) :- !,
    (   grows(A, T), positive(B)
    ;   grows(B, T), positive(A)
    ), !.
grows(fn(max, [A, B], _), T) :-
    (   grows(A, T), steady_or_grows(B, T)
    ;   grows(B, T), steady_or_grows(A, T)
    ), !.

steady_or_grows(E, T) :- \+ mentions(E, T), !.
steady_or_grows(E, T) :- grows(E, T).

positive(int(N, _)) :- N > 0.

mentions(E, T) :- sub_term(Q, E), nonvar(Q), Q = query(T, _, _), !.

all_of(query(T, Args, _), T) :- maplist(is_anon, Args).

is_anon(anon(_)).

%   all_pattern(+Type, +Fields, -Text): `t(_, _)`, or `t` with no fields.
all_pattern(T, [], T) :- !.
all_pattern(T, Fields, Text) :-
    length(Fields, N),
    length(Us, N),
    maplist(=('_'), Us),
    atomic_list_concat(Us, ', ', Inner),
    format(atom(Text), '~w(~w)', [T, Inner]).

inserted_type(Body, T, P) :- member(insert(T, _, P), Body).
inserted_type(Body, T, P) :- member(place(Facts, P), Body), member(T-_, Facts).

% ---------------------------------------------------------------------
% Constant folding: overflow warnings and always-false guards.
%
%   fold(+Resolved, -Value)//: Value is c(V) for a constant, else nc.

guard_warnings([]) --> [].
guard_warnings([C|Cs]) -->
    fold(C, V),
    (   { V == c(false) } -> { pos_of(C, P) }, warn(guard_false, [], P) ; [] ),
    guard_warnings(Cs).

fold_list([]) --> [].
fold_list([E|Es]) --> fold(E, _), fold_list(Es).

fold_values([], []) --> [].
fold_values([E|Es], [V|Vs]) --> fold(E, V), fold_values(Es, Vs).

fold(int(N, _), c(N)) --> !.
fold(bool(B, _), c(B)) --> !.
fold(enum(_, V, _), c(V)) --> !.
fold(sprite(S, _), c(S)) --> !.
fold(sound(S, _), c(S)) --> !.
fold(insert(_, As, _), nc) --> !, fold_list(As).
fold(action(_, As, _), nc) --> !, fold_list(As).
fold(shape(_, As, _), nc) --> !, fold_list(As).
fold(place(_, _), nc) --> !.
fold(query(_, As, _), nc) --> !, fold_list(As).
fold(count(Cs, _), nc) --> !, fold_list(Cs).
fold(let(_, E, _), c(true)) --> !, fold(E, _).
fold(group(Cs, _), V) --> !,
    fold_values(Cs, Vs),
    { (   memberchk(c(false), Vs) -> V = c(false)
      ;   maplist(==(c(true)), Vs) -> V = c(true)
      ;   V = nc
      ) }.
fold(fn(F, As, P), V) --> !,
    fold_values(As, Vs),
    fold_fn(F, Vs, P, V).
fold(neg(E, P), V) --> !,
    fold(E, VE),
    (   { VE = c(A), integer(A) }
    ->  { int_neg(A, X, Flag), V = c(X) },
        overflow(Flag, P)
    ;   { V = nc }
    ).
fold(not(E, _), V) --> !,
    fold(E, VE),
    { VE == c(true) -> V = c(false) ; VE == c(false) -> V = c(true) ; V = nc }.
fold(bin(Op, A, B, P), V) --> !,
    fold(A, VA),
    fold(B, VB),
    fold_bin(Op, VA, VB, P, V).
fold(_, nc) --> [].

fold_fn(abs, [c(A)], P, c(X)) --> { integer(A) }, !,
    { int_abs(A, X, Flag) },
    overflow(Flag, P).
fold_fn(min, [c(A), c(B)], _, c(X)) --> { integer(A), integer(B) }, !, { X is min(A, B) }.
fold_fn(max, [c(A), c(B)], _, c(X)) --> { integer(A), integer(B) }, !, { X is max(A, B) }.
fold_fn(_, _, _, nc) --> [].

fold_bin(or, c(A), c(B), _, c(X)) --> !,
    { ( A == true ; B == true ) -> X = true ; X = false }.
fold_bin(Op, c(A), c(B), _, c(X)) --> { memberchk(Op, ['==', '!=']) }, !,
    { (A == B) == (Op == '==') -> X = true ; X = false }.
fold_bin(Op, c(A), c(B), _, c(X)) -->
    { memberchk(Op, ['<', '<=', '>', '>=']), integer(A), integer(B) }, !,
    { Test =.. [Op, A, B],
      ( call(Test) -> X = true ; X = false ) }.
fold_bin(Op, c(A), c(B), P, c(X)) -->
    { memberchk(Op, [+, -, *, /, '%']), integer(A), integer(B) }, !,
    { int_op(Op, A, B, X, Flag) },
    overflow(Flag, P).
fold_bin(_, _, _, _, nc) --> [].

overflow(overflow, P) --> !, warn(const_overflow, [], P).
overflow(_, _) --> [].

% ---------------------------------------------------------------------
% Grids and lists (spec, Rules: Grids and lists)
%
%   placement(+Shape, +Legend, +Rows, +Syms, -Facts)//
%   Shape: grid | list. Facts: Type-[X, Y] or Type-[X] in row-major order,
%   leaving out cells whose legend entry or position has an error.

placement(Shape, Legend, Rows, Syms, Facts) -->
    legend(Legend, Shape, Syms, [], Pairs),
    { cells(Shape, Rows, Pairs, Cells) },
    cell_ranges(Pairs, Shape, Cells, Syms, InRange),
    { empty_assoc(St0) },
    place_limits(InRange, Shape, Syms, St0, [], Facts).

legend([], _, _, _, []) --> [].
legend([legend(Ch, T, P)|Ls], Shape, Syms, Seen, Pairs) -->
    (   { memberchk(Ch, Seen) }
    ->  err(legend_twice, [Ch], P),
        { Pairs = Pairs1 }
    ;   { sym(Syms, T, fact(Kind, Fields, _, _, _, _)) }
    ->  (   { Kind \== state }
        ->  insertable(Kind, T, P),
            { Pairs = Pairs1 }
        ;   { shape_fields(Shape, N), length(Fields, N),
              maplist(int_field, Fields) }
        ->  { Pairs = [Ch-T|Pairs1] }
        ;   { shape_fields(Shape, N) },
            err(legend_fields, [T, Shape, N], P),
            { Pairs = Pairs1 }
        )
    ;   not_a_fact(Syms, T, P),
        { Pairs = Pairs1 }
    ),
    legend(Ls, Shape, Syms, [Ch|Seen], Pairs1).

shape_fields(grid, 2).
shape_fields(list, 1).

int_field(field(_, T)) :- int_type_range(T, _, _).

%   cell(Type, Values, Pos): one per legend character, row-major. A list
%   uses its first row only.
cells(Shape, Rows0, Pairs, Cells) :-
    (   Shape == list, Rows0 = [R|_] -> Rows = [R] ; Rows = Rows0 ),
    findall(cell(T, Vals, pos(L, Col)),
            ( nth0(Y, Rows, row(S, pos(L, C))),
              string_chars(S, Cs),
              nth0(X, Cs, Ch),
              memberchk(Ch-T, Pairs),
              Col is C + 1 + X,
              shape_values(Shape, X, Y, Vals) ),
            Cells).

shape_values(grid, X, Y, [X, Y]).
shape_values(list, X, _, [X]).

%   Reports the first out-of-range cell of each legend type.
cell_ranges([], _, Cells, _, Cells) --> [].
cell_ranges([_-T|Ps], Shape, Cells0, Syms, Cells) -->
    { sym(Syms, T, fact(_, Fields, _, _, _, _)) },
    (   { member(cell(T, Vals, P), Cells0),
          out_of_range(Fields, Vals, F, Lo, Hi) }
    ->  { nth0(0, Vals, X) },
        err(cell_range, [T, X, F, Lo, Hi], P)
    ;   []
    ),
    { exclude(bad_cell(T, Fields), Cells0, Cells1) },
    cell_ranges(Ps, Shape, Cells1, Syms, Cells).

out_of_range([field(F, FT)|Fs], [V|Vs], Fo, Lo, Hi) :-
    int_type_range(FT, L, H),
    (   \+ between(L, H, V)
    ->  Fo = F, Lo = L, Hi = H
    ;   out_of_range(Fs, Vs, Fo, Lo, Hi)
    ).

bad_cell(T, Fields, cell(T, Vals, _)) :-
    out_of_range(Fields, Vals, _, _, _).

%   Facts beyond a type's cap, or with a key already placed by this grid,
%   can never be inserted: reported once per type and problem.
place_limits([], _, _, _, _, []) --> [].
place_limits([cell(T, Vals, P)|Cs], Shape, Syms, St0, Reported, Facts) -->
    { place_try(T, Vals, Syms, St0, St1, Status) },
    (   { Status == ok }
    ->  { Facts = [T-Vals|Facts1], R1 = Reported }
    ;   { memberchk(T-Status, Reported) }
    ->  { Facts = Facts1, R1 = Reported }
    ;   place_status(Status, Shape, T, P),
        { Facts = Facts1, R1 = [T-Status|Reported] }
    ),
    place_limits(Cs, Shape, Syms, St1, R1, Facts1).

place_status(cap(Cap), Shape, T, P) --> err(place_cap, [Shape, T, Cap], P).
place_status(key, Shape, T, P) --> err(place_key, [Shape, T], P).

%!  place_try(+Type, +Values, +Syms, +St0, -St, -Status)
%
%   St: assoc Type -> n(Count, KeyTuples) over the facts placed so far.
%   Status: ok | cap(Cap) | key.

place_try(T, Vals, Syms, St0, St, Status) :-
    sym(Syms, T, fact(_, Fields, Cap, Key, _, _)),
    (   get_assoc(T, St0, n(Count, Tuples)) -> true ; Count = 0, Tuples = [] ),
    key_tuple(Key, Fields, Vals, Tuple),
    (   Count >= Cap
    ->  Status = cap(Cap), St = St0
    ;   Tuple \== none, memberchk(Tuple, Tuples)
    ->  Status = key, St = St0
    ;   Count1 is Count + 1,
        put_assoc(T, St0, n(Count1, [Tuple|Tuples]), St),
        Status = ok
    ).

key_tuple(none, _, _, none) :- !.
key_tuple(Key, Fields, Vals, Tuple) :-
    findall(V, ( member(F, Key), nth0(I, Fields, field(F, _)), nth0(I, Vals, V) ), Tuple).

% ---------------------------------------------------------------------
% Warnings: fact types never inserted or never matched

usage_warnings(Syms, Rules) -->
    { findall(T, used_type(Rules, T), Used0), sort(Used0, Used),
      findall(T, made_type(Syms, Rules, T), Made0), sort(Made0, Made),
      syms_table(Syms, Pairs),
      findall(P-T, ( member(T-fact(Kind, _, _, _, _, P), Pairs), Kind \== input ), Ts0),
      msort(Ts0, Ts) },
    usage(Ts, Used, Made).

usage([], _, _) --> [].
usage([P-T|Ts], Used, Made) -->
    (   { memberchk(T, Used), \+ memberchk(T, Made) }
    ->  warn(never_inserted, [T], P)
    ;   { memberchk(T, Made), \+ memberchk(T, Used) }
    ->  warn(never_matched, [T], P)
    ;   []
    ),
    usage(Ts, Used, Made).

used_type(Rules, T) :-
    member(rule(_, _, Hs, G, B, _), Rules),
    (   member(head(_, T, _, _), Hs)
    ;   sub_term(S, G-B), nonvar(S), S = query(T, _, _)
    ).

%   Flags are made by their phase headers.
made_type(Syms, _, T) :-
    syms_table(Syms, Pairs),
    member(T-fact(flag, _, _, _, _, _), Pairs).
made_type(_, Rules, T) :-
    member(rule(_, _, _, _, B, _), Rules),
    inserted_type(B, T, _).

% ---------------------------------------------------------------------
% Warning: two rules in one phase that can remove the same fact with
% different patterns. The earlier rule wins.

same_fact_warnings(Rules) -->
    { findall(Ph, member(rule(_, Ph, _, _, _, _), Rules), Phs0),
      list_to_set(Phs0, Phs) },
    same_fact_phases(Phs, Rules).

same_fact_phases([], _) --> [].
same_fact_phases([Ph|Phs], Rules) -->
    { include(in_phase(Ph), Rules, InPhase) },
    same_fact_rules(InPhase, []),
    same_fact_phases(Phs, Rules).

in_phase(Ph, rule(_, Ph, _, _, _, _)).

same_fact_rules([], _) --> [].
same_fact_rules([R|Rs], Earlier) -->
    { R = rule(_, _, Hs, _, _, _),
      findall(T-Args-P, member(head(true, T, Args, P), Hs), Removed0),
      dedupe_types(Removed0, Removed) },
    same_fact_heads(Removed, Earlier),
    { append(Earlier, [R], Earlier1) },
    same_fact_rules(Rs, Earlier1).

dedupe_types([], []).
dedupe_types([T-A-P|Xs], [T-A-P|Ys]) :-
    exclude(has_type(T), Xs, Xs1),
    dedupe_types(Xs1, Ys).

has_type(T, T-_-_).

same_fact_heads([], _) --> [].
same_fact_heads([T-Args-P|Hs], Earlier) -->
    (   { member(rule(Name, _, EHs, _, _, _), Earlier),
          member(head(true, T, EArgs, _), EHs),
          can_overlap(EArgs, Args),
          \+ same_pattern(EArgs, Args) }
    ->  warn(same_fact, [T, Name], P)
    ;   []
    ),
    same_fact_heads(Hs, Earlier).

can_overlap(As, Bs) :-
    maplist(args_overlap, As, Bs).

%   Two head arguments can match the same value unless both are
%   different constants.
args_overlap(A, B) :-
    (   const_val(A, VA), const_val(B, VB) -> VA == VB ; true ).

same_pattern(As, Bs) :-
    abstract(As, X),
    abstract(Bs, X).

abstract(Args, Abs) :-
    foldl(abstract_arg, Args, Abs0, [], _),
    Abs = Abs0.

abstract_arg(A, Abs, Map0, Map) :-
    (   ( A = bind(V, _) ; A = var(V, _) )
    ->  (   nth0(I, Map0, V) -> Map = Map0 ; length(Map0, I), append(Map0, [V], Map) ),
        Abs = v(I)
    ;   A = anon(_)
    ->  Abs = '_', Map = Map0
    ;   const_val(A, V)
    ->  Abs = k(V), Map = Map0
    ;   Abs = other, Map = Map0
    ).

const_val(int(N, _), N).
const_val(bool(B, _), B).
const_val(enum(_, V, _), V).
const_val(sprite(S, _), S).
const_val(sound(S, _), S).
