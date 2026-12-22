/*  Worst-case matching cost per rule, phase and frame.

    Spec: docs/spec.md, "Compilation to C: Matching cost".

    The levels of a rule are its heads, in written order, then the queries
    of its guard, in written order. For level i:
      s_i  candidates scanned: 1 for a set-stored type with all fields
           fixed; else the size of its unfixed domain (set storage) or its
           cap (pool storage).
      m_i  maximum matches: 1 if the type's key fields are all fixed,
           else s_i.
    A field is fixed by a constant, or by a variable bound at an earlier
    level. An -all{...} head is a level with s the sum of its types' caps
    (the clearing scan) and m = 1. cost(r) = sum_i s_i * prod_{j<i} m_j.
    Queries in the body add, once per firing, their own chain's cost times
    the product of the heads' m (body_cost/3).

    Works on the checked program (check.pl).
*/

:- module(cost,
          [ rule_cost/3,            % +Syms, +Rule, -Cost
            rule_levels/3,          % +Syms, +Rule, -Levels
            frame_costs/3,          % +Syms, +Rules, -PhaseCosts
            once_costs/3            % +Syms, +Rules, -PhaseCosts
          ]).

:- use_module(library(apply)).
:- use_module(library(lists)).
:- use_module(resolve).

%!  frame_costs(+Syms, +Rules, -PhaseCosts)
%
%   PhaseCosts: list of phase(Phase, Total, [RuleName-Cost, ...]) in the
%   order of the `phases` declaration.

frame_costs(Syms, Rules, PhaseCosts) :-
    syms_phases(Syms, Phases),
    maplist(phase_cost(Syms, Rules), Phases, PhaseCosts).

%!  once_costs(+Syms, +Rules, -PhaseCosts)
%
%   The same for start and restart, which run between frames; only those
%   that have rules.

once_costs(Syms, Rules, PhaseCosts) :-
    findall(Ph, ( builtin_phase(Ph), memberchk(rule(_, Ph, _, _, _, _), Rules) ), Phases),
    maplist(phase_cost(Syms, Rules), Phases, PhaseCosts).

phase_cost(Syms, Rules, Ph, phase(Ph, Total, RuleCosts)) :-
    findall(Name-C,
            ( member(R, Rules),
              R = rule(Name, Ph, _, _, _, _),
              rule_cost(Syms, R, C) ),
            RuleCosts),
    foldl(add_rule_cost, RuleCosts, 0, Total).

add_rule_cost(_-C, A0, A) :- A is A0 + C.

rule_cost(Syms, Rule, Cost) :-
    rule_levels(Syms, Rule, Levels),
    foldl(add_level, Levels, 0-1, Cost0-_),
    body_cost(Syms, Rule, BodyCost),
    Cost is Cost0 + BodyCost.

%!  body_cost(+Syms, +Rule, -Cost)
%
%   Queries in the body run once per firing, and a rule fires at most
%   once per head tuple, so each body query costs its own levels times
%   the product of the heads' m (guard queries add no firings). Each
%   outermost query, count or group in the body is its own chain.

body_cost(Syms, rule(_, _, Heads, _, Body, _), Cost) :-
    foldl(head_level(Syms), Heads, HLevels, [], Bound),
    foldl(level_m, HLevels, 1, Firings),
    phrase(query_units(Body), Units),
    foldl(unit_cost(Syms, Bound), Units, 0, UnitsCost),
    Cost is Firings * UnitsCost.

level_m(level(_, _, M), P0, P) :- P is P0 * M.

unit_cost(Syms, Bound, Unit, C0, C) :-
    guard_queries(Unit, Queries),
    foldl(query_level(Syms), Queries, Levels, Bound, _),
    foldl(add_level, Levels, 0-1, UC-_),
    C is C0 + UC.

%   The outermost query, count(...) and group(...) terms, in written
%   order.
query_units(X) --> { var(X) }, !.
query_units(Q) --> { query_unit(Q) }, !, [Q].
query_units(L) --> { is_list(L) }, !, query_units_list(L).
query_units(T) --> { compound(T) }, !,
    { T =.. [_|Args] },
    query_units_list(Args).
query_units(_) --> [].

query_units_list([]) --> [].
query_units_list([X|Xs]) --> query_units(X), query_units_list(Xs).

query_unit(query(_, _, _)).
query_unit(count(_, _)).
query_unit(group(_, _)).

add_level(level(_, S, M), C0-Prod0, C-Prod) :-
    C is C0 + S * Prod0,
    Prod is Prod0 * M.

%!  rule_levels(+Syms, +Rule, -Levels)
%
%   Levels: list of level(Type, S, M), heads first, then guard queries.

rule_levels(Syms, rule(_, _, Heads, Guard, _, _), Levels) :-
    foldl(head_level(Syms), Heads, HLevels, [], Bound),
    guard_queries(Guard, Queries),
    foldl(query_level(Syms), Queries, QLevels, Bound, _),
    append(HLevels, QLevels, Levels).

head_level(Syms, all(Ts, _), level(all, S, 1), Bound, Bound) :- !,
    foldl(add_cap(Syms), Ts, 0, S).
head_level(Syms, head(_, T, Args, _), Level, Bound0, Bound) :-
    maplist(arg_fixed(Bound0), Args, Fixed),
    level(Syms, T, Fixed, Level),
    bind_args(Args, Bound0, Bound).

query_level(Syms, query(T, Args, _), Level, Bound0, Bound) :-
    maplist(arg_fixed(Bound0), Args, Fixed),
    level(Syms, T, Fixed, Level),
    bind_args(Args, Bound0, Bound).

%   A head argument var(V) is fixed only if V was bound at an earlier level;
%   bind(V) and `_` are not fixed; constants and other expressions are.
arg_fixed(_, bind(_, _), false) :- !.
arg_fixed(_, anon(_), false) :- !.
arg_fixed(Bound, var(V, _), F) :- !,
    ( memberchk(V, Bound) -> F = true ; F = false ).
arg_fixed(_, _, true).

add_cap(Syms, T, S0, S) :-
    sym(Syms, T, fact(_, _, Cap, _, _, _)),
    S is S0 + Cap.

bind_args(Args, Bound0, Bound) :-
    foldl(bind_arg, Args, Bound0, Bound).

bind_arg(bind(V, _), B0, [V|B0]) :- !.
bind_arg(_, B, B).

level(Syms, T, Fixed, level(T, S, M)) :-
    sym(Syms, T, fact(_, Fields, Cap, Key, Storage, _)),
    (   Storage = set(_)
    ->  foldl(unfixed_size(Syms), Fields, Fixed, 1, S)
    ;   S = Cap
    ),
    (   Key \== none,
        forall(member(K, Key), key_fixed(K, Fields, Fixed))
    ->  M = 1
    ;   M = S
    ).

unfixed_size(_, _, true, S, S) :- !.
unfixed_size(Syms, field(_, Type), false, S0, S) :-
    field_domain_size(Syms, Type, N),
    S is S0 * N.

key_fixed(K, Fields, Fixed) :-
    nth0(I, Fields, field(K, _)),
    nth0(I, Fixed, true).

%!  guard_queries(+Guard, -Queries)
%
%   Every query in the guard, in written order (depth first, left to
%   right), including those inside not, or, count and groups.

guard_queries(Guard, Queries) :-
    phrase(queries(Guard), Queries).

queries(X) --> { var(X) }, !.
queries(Q) --> { Q = query(_, Args, _) }, !, [Q], queries(Args).
queries(L) --> { is_list(L) }, !, queries_list(L).
queries(T) --> { compound(T) }, !,
    { T =.. [_|Args] },
    queries_list(Args).
queries(_) --> [].

queries_list([]) --> [].
queries_list([X|Xs]) --> queries(X), queries_list(Xs).
