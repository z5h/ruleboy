/*  Check: rules, scopes, types, init, and the warnings.

    Spec: docs/spec.md, "Types, values and expressions", "Rules",
    "Declarations: Initial facts" and "Static checks".

    check(+Program, +Syms, -Checked, -Msgs) classifies every name, checks
    types and scopes, and returns the resolved program for later passes.
    Checked is meaningful only when Msgs has no errors.

    Checked = checked(Syms, Init, Rules)
      Init   list of ifact(Type, Values, Pos) | iload(Map, Pos), in source
             order. Values are plain Prolog values: integers (saturated to
             the field), true/false, enum values, sprite and sound names.
      Rules  list of rule(Name, Phase, Heads, Guard, Body, Pos), in source
             order. Name is the rule's name or 'phase:line'.

    Resolved terms (all keep their position):
      head(Removed, Type, Args, Pos)
        Args: bind(V, P) first occurrence | var(V, P) equality | anon(P)
              | a constant below
      Guard: list of expressions (a group)
      Body:  insert(Type, Args, P) | action(Name, Args, P)
      Expressions:
        int(N, P)  bool(B, P)  enum(E, V, P)  sprite(S, P)  sound(S, P)
        map(M, P)  str(S, P) (text only)  frame(P)
        var(V, P)  head variable or local in scope
        bind(V, P) a query argument that binds a new local
        anon(P)    a query argument `_`
        bin(Op, A, B, P)  neg(E, P)  not(E, P)
        query(Type, Args, P)  fn(F, Args, P)  count(Conds, P)  group(Conds, P)
      Constants are inlined as int(V, P); width and height as int(128|64, P).
*/

:- module(check,
          [ check/4                 % +Program, +Syms, -Checked, -Msgs
          ]).

:- use_module(library(apply)).
:- use_module(library(lists)).
:- use_module(library(assoc)).
:- use_module(library(pairs)).
:- use_module(library(occurs)).
:- use_module(resolve).
:- use_module(arith).

check(program(Decls), Syms, checked(Syms, Init, Rules), Msgs) :-
    phrase(check_decls(Decls, Syms, Init, Rules), Msgs).

check_decls(Decls, Syms, Init, Rules) -->
    rule_decls(Decls, Syms, Rules),
    init_decls(Decls, Syms, Init),
    usage_warnings(Syms, Init, Rules),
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
rule_decls([phase_block(Ph, Rs, P)|Ds], Syms, Rules) --> !,
    { syms_phases(Syms, Phases) },
    (   { Phases == [] ; memberchk(Ph, Phases) } -> [] ; err(unknown_phase, [Ph], P) ),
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
    group(G, ctx(Syms, guard, []), Sc, _, RG),
    { findall(V, ( sub_term(S, RG), nonvar(S), S = bind(V, _) ), Vs0),
      sort(Vs0, Locals) },
    body(B, ctx(Syms, body, Locals), Sc, RB),
    state_growth(RHs, RB, Syms),
    guard_warnings(RG),
    fold_list(RB).

rule_name(none, Ph, pos(L, _), Name) :- !, format(atom(Name), '~w:~d', [Ph, L]).
rule_name(N, _, _, N).

% ---- scopes
%
%   sc(Depth, Bindings, Gone)
%     Bindings: b(Var, Category, head | local, Depth, Pos, Uses)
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

local_deeper(D0, b(_, _, local, D, _, _)) :- D > D0.

unused_locals([]) --> [].
unused_locals([b(V, _, _, _, P, U)|Bs]) -->
    (   { U =:= 0 } -> warn(local_once, [V], P) ; [] ),
    unused_locals(Bs).

% ---- heads

heads([], _, Sc, Sc, []) --> [].
heads([head(Rem, T, Args, P)|Hs], Syms, Sc0, Sc, [head(Rem, T, RArgs, P)|Rs]) -->
    (   { sym(Syms, T, fact(_, Fields, _, _, _, _, _, _)) }
    ->  (   { same_length(Args, Fields) }
        ->  hargs(Args, Fields, Syms, Sc0, Sc1, RArgs)
        ;   arity_error(T, Fields, Args, P),
            { bind_unknown(Args, Sc0, Sc1), RArgs = [] }
        )
    ;   not_a_fact(Syms, T, P),
        { bind_unknown(Args, Sc0, Sc1), RArgs = [] }
    ),
    heads(Hs, Syms, Sc1, Sc, Rs).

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
%   Ctx = ctx(Syms, Mode, GuardLocals), Mode: guard | body | init | head.
%   Types: int | bool | enum(E) | sprite | sound | map | err.
%   Expected is a type or any.

group(Cs, Ctx, Sc0, Sc, RCs) -->
    { open_scope(Sc0, Sc1) },
    conds(Cs, Ctx, Sc1, Sc2, RCs),
    close_scope(Sc0, Sc2, Sc).

conds([], _, Sc, Sc, []) --> [].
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
    (   { Ctx = ctx(_, init, _) }
    ->  { Sc = Sc0, T = err },
        err(init_nonconst, [], P)
    ;   { use_var(V, Sc0, Sc, Cat) }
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

unbound(V, ctx(_, body, Locals), _, P) --> { memberchk(V, Locals) }, !,
    err(local_in_body, [V], P).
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
sym_value(value(width), _, P, int(128, P), int) --> !.
sym_value(value(height), _, P, int(64, P), int) --> !.
sym_value(fact(_, [], _, _, _, _, _, _), N, P, query(N, [], P), bool) --> !.
sym_value(fact(_, Fs, _, _, _, _, _, _), N, P, name(N, P), err) --> !,
    { length(Fs, W) },
    err(arity, [N, W, 0], P).
sym_value(sprite(_, _, _, _), N, P, sprite(N, P), sprite) --> !.
sym_value(sound(_, _), N, P, sound(N, P), sound) --> !.
sym_value(map(_, _, _), N, P, map(N, P), map) --> !.
sym_value(function(A), N, P, name(N, P), err) --> !,
    err(arity, [N, A, 0], P).
sym_value(S, N, P, name(N, P), err) -->
    { sym_kind(S, K) },
    err(not_a_value, [N, K], P).

enum_elsewhere(N, _, enum(E), P, err) --> !,
    err(enum_wrong, [N, E], P).
enum_elsewhere(N, _, any, P, err) --> !,
    err(enum_unknown_type, [N], P).
enum_elsewhere(_, [E|_], _, _, enum(E)) --> [].

call_sym(fact(_, Fields, _, _, _, _, _, _), F, Args, P, Ctx, Sc0, Sc, query(F, RArgs, P), bool) --> !,
    (   { same_length(Args, Fields) }
    ->  qargs(Args, Fields, Ctx, Sc0, Sc, RArgs)
    ;   arity_error(F, Fields, Args, P),
        { Sc = Sc0, RArgs = [] }
    ).
call_sym(function(A), F, Args, P, Ctx, Sc0, Sc, fn(F, RArgs, P), T) --> !,
    { F == every -> T = bool ; T = int },
    (   { length(Args, A) }
    ->  int_args(Args, Ctx, Sc0, Sc, RArgs)
    ;   { length(Args, G), Sc = Sc0, RArgs = [] },
        err(arity, [F, A, G], P)
    ).
call_sym(action(_), F, Args, P, _, Sc, Sc, call(F, Args, P), err) --> !,
    err(action_in_expr, [F], P).
call_sym(S, F, Args, P, _, Sc, Sc, call(F, Args, P), err) -->
    { sym_kind(S, K) },
    err(not_callable, [F, K], P).

int_args([], _, Sc, Sc, []) --> [].
int_args([A|As], Ctx, Sc0, Sc, [R|Rs]) -->
    ex(A, int, Ctx, Sc0, Sc1, R, _),
    int_args(As, Ctx, Sc1, Sc, Rs).

qargs([], [], _, Sc, Sc, []) --> [].
qargs([A|As], [field(_, FT)|Fs], Ctx, Sc0, Sc, [R|Rs]) -->
    { field_category(FT, Cat), exp_of(Cat, Exp) },
    qarg(A, Exp, Ctx, Sc0, Sc1, R),
    qargs(As, Fs, Ctx, Sc1, Sc, Rs).

%   A variable not yet bound, as a bare query argument, binds a local.
qarg(anon(P), _, _, Sc, Sc, anon(P)) --> !.
qarg(var(V, P), Exp, Ctx, Sc0, Sc, bind(V, P)) -->
    { Ctx \= ctx(_, init, _),
      \+ bound(V, Sc0) }, !,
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
body([call(N, Args, P)|Is], Ctx, Sc, [R|Rs]) -->
    body_item(N, Args, P, Ctx, Sc, R),
    body(Is, Ctx, Sc, Rs).

body_item(N, Args, P, Ctx, Sc, R) -->
    { Ctx = ctx(Syms, _, _) },
    (   { sym(Syms, N, S) }
    ->  body_sym(S, N, Args, P, Ctx, Sc, R)
    ;   { R = action(N, [], P) },
        err(unknown_name, [N], P)
    ).

body_sym(fact(_, Fields, _, _, _, System, _, _), N, Args, P, Ctx, Sc, insert(N, RArgs, P)) --> !,
    (   { System == true } -> err(insert_system, [N], P) ; [] ),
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

state_growth(Hs, Body, Syms) -->
    (   { Hs \== [],
          \+ memberchk(head(true, _, _, _), Hs),
          \+ ( member(head(_, T, _, _), Hs),
               sym(Syms, T, fact(event, _, _, _, _, _, _, _)) ),
          member(insert(T2, _, P2), Body),
          sym(Syms, T2, fact(state, _, _, _, _, _, _, _)) }
    ->  err(state_growth, [T2], P2)
    ;   []
    ).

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
fold(map(M, _), c(M)) --> !.
fold(insert(_, As, _), nc) --> !, fold_list(As).
fold(action(_, As, _), nc) --> !, fold_list(As).
fold(query(_, As, _), nc) --> !, fold_list(As).
fold(count(Cs, _), nc) --> !, fold_list(Cs).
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
% Init (spec, Declarations: Initial facts)
%
%   St: assoc Type -> n(Count, KeyTuples) over the facts inserted so far.

init_decls(Decls, Syms, Init) -->
    { findall(E, ( member(init(Es, _), Decls), member(E, Es) ), Entries),
      empty_assoc(St0) },
    init_entries(Entries, Syms, St0, Init).

init_entries([], _, _, []) --> [].
init_entries([E|Es], Syms, St0, Init) -->
    init_entry(E, Syms, St0, St1, I1),
    init_entries(Es, Syms, St1, I2),
    { append(I1, I2, Init) }.

init_entry(fact(T, Args, P), Syms, St0, St, Out) -->
    (   { sym(Syms, T, fact(Kind, Fields, _, _, _, _, _, _)) }
    ->  (   { Kind == event }
        ->  err(init_event, [T], P),
            { St = St0, Out = [] }
        ;   { \+ same_length(Args, Fields) }
        ->  arity_error(T, Fields, Args, P),
            { St = St0, Out = [] }
        ;   init_args(Args, Fields, Syms, Vals, Ok),
            (   { Ok == true }
            ->  { init_try(T, Vals, Syms, St0, St1, Status) },
                init_status(Status, T, P),
                { Status == ok -> St = St1, Out = [ifact(T, Vals, P)] ; St = St0, Out = [] }
            ;   { St = St0, Out = [] }
            )
        )
    ;   not_a_fact(Syms, T, P),
        { St = St0, Out = [] }
    ).
init_entry(load(M, P), Syms, St0, St, Out) -->
    (   { sym(Syms, M, map(Legend, Rows, _)) }
    ->  { map_facts(Legend, Rows, Syms, Facts) },
        load_facts(Facts, M, P, Syms, St0, St, []),
        { Out = [iload(M, P)] }
    ;   { sym(Syms, M, S) }
    ->  { sym_kind(S, K), St = St0, Out = [] },
        err(not_a_map, [M, K], P)
    ;   { St = St0, Out = [] },
        err(unknown_name, [M], P)
    ).

init_args([], [], _, [], true) --> [].
init_args([A|As], [field(_, FT)|Fs], Syms, [V|Vs], Ok) -->
    { field_category(FT, Cat), exp_of(Cat, Exp) },
    ex(A, Exp, ctx(Syms, init, []), sc(0, [], []), _, R, T),
    fold(R, FV),
    (   { T == err }
    ->  { Ok1 = false, V = 0 }
    ;   { FV = c(V0) }
    ->  { saturate_value(FT, V0, V), Ok1 = true }
    ;   { pos_of(R, PA), Ok1 = false, V = 0 },
        err(init_nonconst, [], PA)
    ),
    init_args(As, Fs, Syms, Vs, Ok2),
    { Ok1 == true, Ok2 == true -> Ok = true ; Ok = false }.

saturate_value(FT, V0, V) :-
    (   int_type_range(FT, Lo, Hi), integer(V0)
    ->  saturate(V0, Lo, Hi, V)
    ;   V = V0
    ).

%!  init_try(+Type, +Values, +Syms, +St0, -St, -Status)
%
%   Status: ok | cap(Cap) | key. A fact that fails is not inserted, as at
%   run time (spec, Operational semantics: Commit).

init_try(T, Vals, Syms, St0, St, Status) :-
    sym(Syms, T, fact(_, Fields, Cap, Key, _, _, _, _)),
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

init_status(ok, _, _) --> [].
init_status(cap(Cap), T, P) --> err(init_cap, [T, Cap], P).
init_status(key, T, P) --> err(init_key, [T], P).

%   Facts a map places, in row-major order: Type-[X, Y].
map_facts(Legend, Rows, Syms, Facts) :-
    findall(T-[X, Y],
            ( nth0(Y, Rows, Row),
              string_chars(Row, Cs),
              nth0(X, Cs, Ch),
              memberchk(Ch-T, Legend),
              sym(Syms, T, fact(_, _, _, _, _, _, _, _)) ),
            Facts).

%   Reports each kind of failure once per type and load.
load_facts([], _, _, _, St, St, _) --> [].
load_facts([T-Vals0|Fs], M, P, Syms, St0, St, Reported) -->
    { sym(Syms, T, fact(Kind, [field(_, TX), field(_, TY)], _, _, _, _, _, _)),
      Vals0 = [X0, Y0],
      saturate_value(TX, X0, X),
      saturate_value(TY, Y0, Y) },
    (   { Kind == event }
    ->  { St1 = St0, Status = event }
    ;   { init_try(T, [X, Y], Syms, St0, St1, Status) }
    ),
    (   { Status == ok ; memberchk(T-Status, Reported) }
    ->  { R1 = Reported }
    ;   load_status(Status, M, T, P),
        { R1 = [T-Status|Reported] }
    ),
    load_facts(Fs, M, P, Syms, St1, St, R1).

load_status(cap(Cap), M, T, P) --> err(load_cap, [M, T, Cap], P).
load_status(key, M, T, P) --> err(load_key, [M, T], P).
load_status(event, M, T, P) --> err(load_event, [M, T], P).

% ---------------------------------------------------------------------
% Warnings: fact types never inserted or never matched

usage_warnings(Syms, Init, Rules) -->
    { findall(T, used_type(Rules, T), Used0), sort(Used0, Used),
      findall(T, made_type(Syms, Init, Rules, T), Made0), sort(Made0, Made),
      syms_table(Syms, Pairs),
      findall(P-T, ( member(T-fact(_, _, _, _, _, false, _, P), Pairs) ), Ts0),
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

made_type(_, Init, _, T) :- member(ifact(T, _, _), Init).
made_type(Syms, _, _, T) :-
    syms_table(Syms, Pairs),
    member(_-map(Legend, _, _), Pairs),
    member(_-T, Legend).
made_type(_, _, Rules, T) :-
    member(rule(_, _, _, _, B, _), Rules),
    member(insert(T, _, _), B).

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
