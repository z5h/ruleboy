/*  Reference interpreter: the spec's operational semantics, directly.

    Spec: docs/spec.md, "Operational semantics". Plan: docs/implementation.md,
    "Reference interpreter and testing".

    It starts from the checked program (compiler/check.pl) and uses only
    the front end and layout.pl, never ir.pl or codegen.pl: it is the test
    oracle for the generated C, so the two must stay independent.

    run(+Checked, +Script, +Options, -Blocks) runs power-on and then the
    script's frames, and returns one block per phase run:

      block(Step, Frame, Phase, Fires, Actions, Facts, Errors)
        Fires    rule names, in firing order
        Actions  action(Name, Values), in execution order
        Facts    Type-Values for every fact in the store, types in dump
                 order, each type's facts in canonical order
        Errors   pool_full(T) | key_conflict(T) | div_zero | overflow
                 | saturate(T, Field), in the order they happened

    Options: seed(N) overrides the script's seed; frames(N) its frame count.

    State, threaded through everything:
      st(Store, Rng, Frame, Log, Restart)
        Store    assoc Type -> ts(Live, Born). Live and Born are assocs
                 Id -> Values. Id is the slot for pool storage, and the
                 list of field value indexes for set storage, so assoc
                 order is canonical order (spec, Step: Canonical order).
        Rng      xorshift16 state, never 0
        Frame    frames run so far (not wrapped)
        Log      log(Fires, Actions, Errors), each reversed
        Restart  true when a rule called `restart` in this frame
*/

:- module(interp,
          [ run/4,                  % +Checked, +Script, +Options, -Blocks
            xorshift16/2            % +X0, -X
          ]).

:- use_module(library(assoc)).
:- use_module(library(apply)).
:- use_module(library(lists)).
:- use_module(library(option)).
:- use_module(library(pairs)).
:- use_module('../compiler/resolve').
:- use_module('../compiler/arith').
:- use_module('../compiler/layout').
:- use_module(inputs).
:- use_module(shapes).

% ---------------------------------------------------------------------
% Program information, computed once

%   prog(Syms, Types, Rules, Buttons)
%     Types    fact type names in dump order (layout.pl's memory table:
%              input events first, then declaration order)
%     Rules    assoc Phase -> rules of that phase, in source order
%     Buttons  the values of the `button` enum, in order

program(checked(Syms, Rules0), prog(Syms, Types, Rules, Buttons)) :-
    syms_table(Syms, Pairs),
    memory_table(Pairs, Rows, _),
    findall(T, member(row(T, _, _, _), Rows), Types),
    rules_by_phase(Rules0, Rules),
    enum_values(Syms, button, Buttons).

rules_by_phase(Rules, Assoc) :-
    findall(Ph, member(rule(_, Ph, _, _, _, _), Rules), Phs0),
    list_to_set(Phs0, Phs),
    findall(Ph-Rs, ( member(Ph, Phs), include(in_phase(Ph), Rules, Rs) ), Pairs),
    list_to_assoc(Pairs, Assoc).

in_phase(Ph, rule(_, Ph, _, _, _, _)).

phase_rules(prog(_, _, Rules, _), Ph, Rs) :-
    (   get_assoc(Ph, Rules, Rs0) -> Rs = Rs0 ; Rs = [] ).

type_sym(prog(Syms, _, _, _), T, Sym) :-
    sym(Syms, T, Sym).

% ---------------------------------------------------------------------
% Running (spec, Operational semantics: Power-on, Frame)

run(Checked, Script, Options, Blocks) :-
    program(Checked, Prog),
    Script = script(Seed0, Frames0, Lines),
    option(seed(Seed1), Options, Seed0),
    (   integer(Seed1) -> Seed2 = Seed1 ; Seed2 = 1 ),
    Seed3 is Seed2 /\ 0xFFFF,
    (   Seed3 =:= 0 -> Seed = 1 ; Seed = Seed3 ),
    length(Lines, NLines),
    option(frames(Frames1), Options, Frames0),
    (   integer(Frames1) -> Frames = Frames1 ; Frames = NLines ),
    empty_store(Prog, Store),
    S0 = st(Store, Seed, 0, log([], [], []), false),
    phrase(power_on(Prog, S0, S1, 0, Step1), Blocks, Blocks1),
    phrase(frames(0, Frames, Prog, Script, [], S1, _, Step1, _), Blocks1).

empty_store(prog(_, Types, _, _), Store) :-
    empty_assoc(E),
    findall(T-ts(E, E), member(T, Types), Pairs),
    list_to_assoc(Pairs, Store).

%   Power-on: run start, then restart.
power_on(Prog, S0, S, Step0, Step) -->
    run_phase(start, Prog, S0, S1, Step0, Step1),
    run_phase(restart, Prog, S1, S, Step1, Step).

frames(F, N, _, _, _, S, S, Step, Step) --> { F >= N }, !.
frames(F, N, Prog, Script, Prev, S0, S, Step0, Step) -->
    { frame_buttons(Script, F, Now) },
    frame(Prog, Prev, Now, S0, S1, Step0, Step1),
    { F1 is F + 1 },
    frames(F1, N, Prog, Script, Now, S1, S, Step1, Step).

%   One frame (spec, Operational semantics: Frame). The tick and the
%   screen are the platform's; the interpreter logs actions instead.
frame(Prog, Prev, Now, S0, S, Step0, Step) -->
    { input_events(Prog, Prev, Now, S0, S1),
      syms_phases_of(Prog, Phases) },
    run_phases(Phases, Prog, S1, S2, Step0, Step1),
    { clear_kind(Prog, input, S2, S3),
      next_frame(S3, S4, Restart) },
    (   { Restart == true }
    ->  run_phase(restart, Prog, S4, S, Step1, Step)
    ;   { S = S4, Step = Step1 }
    ).

syms_phases_of(prog(Syms, _, _, _), Phases) :- syms_phases(Syms, Phases).

run_phases([], _, S, S, Step, Step) --> [].
run_phases([Ph|Phs], Prog, S0, S, Step0, Step) -->
    run_phase(Ph, Prog, S0, S1, Step0, Step1),
    run_phases(Phs, Prog, S1, S, Step1, Step).

next_frame(st(St, R, F, L, Restart), st(St, R, F1, L, false), Restart) :-
    F1 is F + 1.

%   Input events (spec, Frame step 2), in button order.
input_events(Prog, Prev, Now, S0, S) :-
    Prog = prog(_, _, _, Buttons),
    include(went_down(Prev, Now), Buttons, Pressed),
    include(went_up(Prev, Now), Buttons, Released),
    foldl(add_live(Prog, pressed), Pressed, S0, S1),
    foldl(add_live(Prog, released), Released, S1, S2),
    foldl(add_live(Prog, held), Now, S2, S).

went_down(Prev, Now, B) :- memberchk(B, Now), \+ memberchk(B, Prev).
went_up(Prev, Now, B) :- memberchk(B, Prev), \+ memberchk(B, Now).

add_live(Prog, T, B, S0, S) :-
    insert_live(Prog, T, [B], S0, S).

% ---------------------------------------------------------------------
% Running a phase: add its flags, run one step, commit, clear its flags
% (spec, Operational semantics). Emits one dump block.

run_phase(Ph, Prog, S0, S, Step0, Step) -->
    { Prog = prog(Syms, _, _, _),
      syms_flags(Syms, Ph, Flags),
      foldl(add_flag(Prog), Flags, S0, S1),
      phase_rules(Prog, Ph, Rules),
      foldl(run_rule(Prog), Rules, S1, S2),
      commit(Prog, S2, S3),
      foldl(clear_type, Flags, S3, S4),
      take_log(S4, S, Fires, Actions, Errors),
      store_facts(Prog, S, Facts),
      S = st(_, _, Frame, _, _),
      Step is Step0 + 1 },
    [block(Step0, Frame, Ph, Fires, Actions, Facts, Errors)].

add_flag(Prog, F, S0, S) :- insert_live(Prog, F, [], S0, S).

take_log(st(St, R, F, log(Fi, Ac, Er), Rs), st(St, R, F, log([], [], []), Rs),
         Fires, Actions, Errors) :-
    reverse(Fi, Fires),
    reverse(Ac, Actions),
    reverse(Er, Errors).

% ---------------------------------------------------------------------
% Store

type_store(st(St, _, _, _, _), T, TS) :- get_assoc(T, St, TS).

set_type_store(st(St0, R, F, L, Rs), T, TS, st(St, R, F, L, Rs)) :-
    put_assoc(T, St0, TS, St).

readable(S, T, Id, Vals) :-
    type_store(S, T, ts(Live, _)),
    get_assoc(Id, Live, Vals).

%   The live facts of T in canonical order, as Id-Values pairs.
live_pairs(S, T, Pairs) :-
    type_store(S, T, ts(Live, _)),
    assoc_to_list(Live, Pairs).

remove_fact(T, Id, S0, S) :-
    type_store(S0, T, ts(Live0, Born)),
    del_assoc(Id, Live0, _, Live),
    set_type_store(S0, T, ts(Live, Born), S).

clear_type(T, S0, S) :-
    type_store(S0, T, ts(_, Born)),
    empty_assoc(E),
    set_type_store(S0, T, ts(E, Born), S).

clear_kind(Prog, Kind, S0, S) :-
    Prog = prog(_, Types, _, _),
    include(type_kind(Prog, Kind), Types, Ts),
    foldl(clear_type, Ts, S0, S).

type_kind(Prog, Kind, T) :- type_sym(Prog, T, fact(Kind, _, _, _, _, _)).

%   The id of a fact of T with Values: its set index, or a new slot.
set_id(Prog, T, Vals, Id) :-
    type_sym(Prog, T, fact(_, Fields, _, _, _, _)),
    maplist(value_index(Prog), Fields, Vals, Id).

value_index(_, field(_, bool), V, I) :- !, ( V == false -> I = 0 ; I = 1 ).
value_index(prog(Syms, _, _, _), field(_, enum(E)), V, I) :- !,
    enum_values(Syms, E, Vs),
    nth0(I, Vs, V).
value_index(_, _, V, V).

%   Lowest slot used by neither a live nor a born fact.
free_slot(Live, Born, Cap, Slot) :-
    Max is Cap - 1,
    between(0, Max, Slot),
    \+ get_assoc(Slot, Live, _),
    \+ get_assoc(Slot, Born, _), !.

%   Insert straight into the live facts: input events and flags, which
%   the system adds where rules can see them at once.
insert_live(Prog, T, Vals, S0, S) :-
    type_sym(Prog, T, fact(_, _, Cap, _, Storage, _)),
    type_store(S0, T, ts(Live0, Born)),
    (   Storage = set(_)
    ->  set_id(Prog, T, Vals, Id)
    ;   free_slot(Live0, Born, Cap, Id)
    ),
    put_assoc(Id, Live0, Vals, Live),
    set_type_store(S0, T, ts(Live, Born), S).

%   Insert a new fact from a rule: born, not readable until commit
%   (spec, Step and Commit). A full pool drops it; for set storage a
%   second new fact with the same values is dropped here, since the born
%   plane can hold it only once.
insert_born(Prog, T, Vals, S0, S) :-
    type_sym(Prog, T, fact(_, _, Cap, _, Storage, _)),
    type_store(S0, T, ts(Live, Born0)),
    (   Storage = set(_)
    ->  set_id(Prog, T, Vals, Id),
        (   get_assoc(Id, Born0, _)
        ->  log_error(key_conflict(T), S0, S)
        ;   put_assoc(Id, Born0, Vals, Born),
            set_type_store(S0, T, ts(Live, Born), S)
        )
    ;   (   free_slot(Live, Born0, Cap, Id)
        ->  put_assoc(Id, Born0, Vals, Born),
            set_type_store(S0, T, ts(Live, Born), S)
        ;   log_error(pool_full(T), S0, S)
        )
    ).

% ---------------------------------------------------------------------
% Commit (spec, Step: Commit). Types in dump order; within a type, new
% facts in canonical order. A new fact whose key is held by a visible
% fact or an earlier accepted new fact is dropped.

commit(Prog, S0, S) :-
    Prog = prog(_, Types, _, _),
    foldl(commit_type(Prog), Types, S0, S).

commit_type(Prog, T, S0, S) :-
    type_store(S0, T, ts(Live0, Born)),
    assoc_to_list(Born, New),
    type_sym(Prog, T, fact(_, Fields, _, Key, _, _)),
    assoc_to_values(Live0, LiveVals),
    maplist(key_of(Fields, Key), LiveVals, Held0),
    empty_assoc(E),
    commit_new(New, T, Fields, Key, Held0, Live0, Live, S0, S1),
    set_type_store(S1, T, ts(Live, E), S).

commit_new([], _, _, _, _, Live, Live, S, S).
commit_new([Id-Vals|Ns], T, Fields, Key, Held, Live0, Live, S0, S) :-
    key_of(Fields, Key, Vals, K),
    (   (   get_assoc(Id, Live0, _)          % set storage: same values
        ;   K \== none, memberchk(K, Held)
        )
    ->  log_error(key_conflict(T), S0, S1),
        commit_new(Ns, T, Fields, Key, Held, Live0, Live, S1, S)
    ;   put_assoc(Id, Live0, Vals, Live1),
        commit_new(Ns, T, Fields, Key, [K|Held], Live1, Live, S0, S)
    ).

key_of(_, none, _, none) :- !.
key_of(Fields, Key, Vals, K) :-
    findall(V, ( member(F, Key), nth0(I, Fields, field(F, _)), nth0(I, Vals, V) ), K).

% ---------------------------------------------------------------------
% Log

log_fire(N, st(St, R, F, log(Fi, Ac, Er), Rs), st(St, R, F, log([N|Fi], Ac, Er), Rs)).
log_action(A, st(St, R, F, log(Fi, Ac, Er), Rs), st(St, R, F, log(Fi, [A|Ac], Er), Rs)).
log_error(E, st(St, R, F, log(Fi, Ac, Er), Rs), st(St, R, F, log(Fi, Ac, [E|Er]), Rs)).

flag_error(ok, S, S) :- !.
flag_error(Flag, S0, S) :- log_error(Flag, S0, S).

% ---------------------------------------------------------------------
% Step (spec, Operational semantics: Step)
%
%   Head tuples are enumerated in canonical order: one loop per pattern
%   head, in written order; -all{...} heads match once and add no loop.
%   Each loop takes the live ids when it starts and checks each one is
%   still readable when it reaches it. Before each candidate it also
%   checks that the facts of the outer loops are still readable; if one
%   was removed, it stops, so enumeration resumes at the next candidate
%   of the loop whose fact was removed (spec, Compilation: Rule code).

run_rule(Prog, Rule, S0, S) :-
    Rule = rule(_, _, Heads, _, _, _),
    include(is_pattern, Heads, Patterns),
    level(Patterns, Rule, Prog, [], [], S0, S).

is_pattern(head(_, _, _, _)).

%   Matched: m(Removed, Type, Id), innermost first.
%   The guard's first solution, if any, fires the rule; the body sees the
%   variables that solution bound (spec, Queries: Scope).
level([], Rule, Prog, Matched, Env, S0, S) :-
    Rule = rule(_, _, _, Guard, _, _),
    solve(Guard, Env, first, Prog, 0, N, S0, S1, _, Env1),
    (   N > 0
    ->  fire(Rule, Prog, Matched, Env1, S1, S)
    ;   S = S1
    ).
level([head(Rem, T, Args, _)|Hs], Rule, Prog, Matched, Env, S0, S) :-
    live_pairs(S0, T, Pairs),
    pairs_keys(Pairs, Ids),
    candidates(Ids, Rem, T, Args, Hs, Rule, Prog, Matched, Env, S0, S).

candidates([], _, _, _, _, _, _, _, _, S, S).
candidates([Id|Ids], Rem, T, Args, Hs, Rule, Prog, Matched, Env, S0, S) :-
    (   \+ outer_readable(Matched, S0)
    ->  S = S0
    ;   readable(S0, T, Id, Vals),
        \+ memberchk(m(_, T, Id), Matched),
        match_args(Args, Vals, Env, Env1)
    ->  level(Hs, Rule, Prog, [m(Rem, T, Id)|Matched], Env1, S0, S1),
        candidates(Ids, Rem, T, Args, Hs, Rule, Prog, Matched, Env, S1, S)
    ;   candidates(Ids, Rem, T, Args, Hs, Rule, Prog, Matched, Env, S0, S)
    ).

outer_readable(Matched, S) :-
    forall(member(m(_, T, Id), Matched), readable(S, T, Id, _)).

%   Head arguments against a fact's values.
match_args([], [], Env, Env).
match_args([A|As], [V|Vs], Env0, Env) :-
    match_arg(A, V, Env0, Env1),
    match_args(As, Vs, Env1, Env).

match_arg(bind(X, _), V, Env, [X-V|Env]) :- !.
match_arg(var(X, _), V, Env, Env) :- !, memberchk(X-W, Env), W == V.
match_arg(anon(_), _, Env, Env) :- !.
match_arg(C, V, Env, Env) :- const_value(C, W), W == V.

const_value(int(N, _), N).
const_value(bool(B, _), B).
const_value(enum(_, V, _), V).
const_value(sprite(S, _), S).
const_value(sound(S, _), S).

%   A firing (spec, Step 3): remove the removed heads' facts and clear
%   the -all{...} types at once, then run the body left to right.
fire(rule(Name, _, Heads, _, Body, _), Prog, Matched, Env, S0, S) :-
    foldl(remove_matched, Matched, S0, S1),
    findall(T, ( member(all(Ts, _), Heads), member(T, Ts) ), Cleared),
    foldl(clear_type, Cleared, S1, S2),
    log_fire(Name, S2, S3),
    foldl(body_item(Prog, Env), Body, S3, S).

remove_matched(m(true, T, Id), S0, S) :- !, remove_fact(T, Id, S0, S).
remove_matched(_, S, S).

% ---------------------------------------------------------------------
% Body

body_item(Prog, Env, insert(T, Args, _), S0, S) :-
    eval_list(Args, Env, Prog, Vals0, S0, S1),
    type_sym(Prog, T, fact(_, Fields, _, _, _, _)),
    foldl(saturate_field(T), Fields, Vals0, Vals, S1, S2),
    insert_born(Prog, T, Vals, S2, S).
body_item(Prog, _, place(Facts, _), S0, S) :-
    foldl(place_fact(Prog), Facts, S0, S).
body_item(Prog, Env, action(Name, Args, _), S0, S) :-
    eval_list(Args, Env, Prog, Vals, S0, S1),
    action(Name, Vals, Prog, S1, S).

place_fact(Prog, T-Vals, S0, S) :- insert_born(Prog, T, Vals, S0, S).

%   Stored values saturate to the field's range (spec, Storing); each
%   saturation is logged but does not set the error flag.
saturate_field(T, field(F, FT), V0, V, S0, S) :-
    (   integer(V0), int_type_range(FT, Lo, Hi)
    ->  saturate(V0, Lo, Hi, V),
        (   V =:= V0 -> S = S0 ; log_error(saturate(T, F), S0, S) )
    ;   V = V0, S = S0
    ).

action(restart, [], _, st(St, R, F, L, _), S) :- !,
    log_action(action(restart, []), st(St, R, F, L, true), S).
action(draw, [Sprite, X, Y], Prog, S0, S) :- !,
    anim_index(Prog, Sprite, S0, I),
    log_action(action(draw, [Sprite, I, X, Y]), S0, S).
action(Name, Vals, _, S0, S) :-
    log_action(action(Name, Vals), S0, S).

%   The animation frame of a sprite (spec, Declarations: Sprites):
%   (frame / p) mod n, with p = max(1, fps / n).
anim_index(prog(Syms, _, _, _), Sprite, S, I) :-
    sym(Syms, Sprite, sprite(Frames, _, _, _)),
    length(Frames, N),
    syms_fps(Syms, Fps),
    P is max(1, Fps // N),
    frame_value(S, F),
    I is (F // P) mod N.

frame_value(st(_, _, F, _, _), V) :- V is F mod 65536.

% ---------------------------------------------------------------------
% Groups and queries (spec, Types, values and expressions: Queries)
%
%   solve(+Conds, +Env, +Mode, +Prog, +N0, -N, +S0, -S, -Stop, -Out)
%   Counts the solutions of a group, left to right. Mode first stops at
%   the first solution (Stop = stop); Mode all counts every solution.
%   Out is the environment of the solution that stopped it (unbound
%   otherwise). State is threaded through failed attempts too, so random
%   numbers and errors follow canonical order.

solve(Cs, Env, Mode, Prog, N0, N, S0, S, Stop) :-
    solve(Cs, Env, Mode, Prog, N0, N, S0, S, Stop, _).

solve([], Env, Mode, _, N0, N, S, S, Stop, Env) :- !,
    N is N0 + 1,
    ( Mode == first -> Stop = stop ; Stop = go ).
solve([query(T, Args, _)|Cs], Env, Mode, Prog, N0, N, S0, S, Stop, Out) :- !,
    query_args(Args, Env, Prog, QArgs, S0, S1),
    live_pairs(S1, T, Pairs),
    query_loop(Pairs, T, QArgs, Cs, Env, Mode, Prog, N0, N, S1, S, Stop, Out).
%   `X = e` is always true and names the value of e (spec, Queries).
solve([let(X, E, _)|Cs], Env, Mode, Prog, N0, N, S0, S, Stop, Out) :- !,
    eval(E, Env, Prog, V, S0, S1),
    solve(Cs, [X-V|Env], Mode, Prog, N0, N, S1, S, Stop, Out).
solve([C|Cs], Env, Mode, Prog, N0, N, S0, S, Stop, Out) :-
    eval(C, Env, Prog, V, S0, S1),
    (   V == true
    ->  solve(Cs, Env, Mode, Prog, N0, N, S1, S, Stop, Out)
    ;   N = N0, S = S1, Stop = go
    ).

%   A query's argument expressions are evaluated once, before it looks
%   at any fact (spec, Step: Evaluation order).
query_args([], _, _, [], S, S).
query_args([A|As], Env, Prog, [Q|Qs], S0, S) :-
    query_arg(A, Env, Prog, Q, S0, S1),
    query_args(As, Env, Prog, Qs, S1, S).

query_arg(bind(X, _), _, _, bind(X), S, S) :- !.
query_arg(anon(_), _, _, any, S, S) :- !.
%   A local named again in the same query must equal the value its first
%   occurrence took from the fact, as in heads (spec, Queries).
query_arg(var(X, _), Env, _, same(X), S, S) :- \+ memberchk(X-_, Env), !.
query_arg(E, Env, Prog, value(V), S0, S) :- eval(E, Env, Prog, V, S0, S).

query_loop([], _, _, _, _, _, _, N, N, S, S, go, _).
query_loop([_-Vals|Ps], T, QArgs, Cs, Env, Mode, Prog, N0, N, S0, S, Stop, Out) :-
    (   query_match(QArgs, Vals, Env, Env1)
    ->  solve(Cs, Env1, Mode, Prog, N0, N1, S0, S1, Stop1, Out1),
        (   Stop1 == stop
        ->  N = N1, S = S1, Stop = stop, Out = Out1
        ;   query_loop(Ps, T, QArgs, Cs, Env, Mode, Prog, N1, N, S1, S, Stop, Out)
        )
    ;   query_loop(Ps, T, QArgs, Cs, Env, Mode, Prog, N0, N, S0, S, Stop, Out)
    ).

query_match([], [], Env, Env).
query_match([Q|Qs], [V|Vs], Env0, Env) :-
    query_match1(Q, V, Env0, Env1),
    query_match(Qs, Vs, Env1, Env).

query_match1(bind(X), V, Env, [X-V|Env]).
query_match1(any, _, Env, Env).
query_match1(value(W), V, Env, Env) :- W == V.
query_match1(same(X), V, Env, Env) :- memberchk(X-W, Env), W == V.

% ---------------------------------------------------------------------
% Expressions (spec, Types, values and expressions). Left to right;
% `or` and groups short-circuit.

eval_list([], _, _, [], S, S).
eval_list([E|Es], Env, Prog, [V|Vs], S0, S) :-
    eval(E, Env, Prog, V, S0, S1),
    eval_list(Es, Env, Prog, Vs, S1, S).

eval(int(N, _), _, _, N, S, S) :- !.
eval(bool(B, _), _, _, B, S, S) :- !.
eval(enum(_, V, _), _, _, V, S, S) :- !.
eval(sprite(X, _), _, _, X, S, S) :- !.
eval(sound(X, _), _, _, X, S, S) :- !.
eval(str(X, _), _, _, X, S, S) :- !.
eval(frame(_), _, _, V, S, S) :- !, frame_value(S, V).
eval(var(X, _), Env, _, V, S, S) :- !, memberchk(X-V, Env).
eval(query(T, Args, P), Env, Prog, V, S0, S) :- !,
    solve([query(T, Args, P)], Env, first, Prog, 0, N, S0, S, _),
    truth(N > 0, V).
eval(group(Cs, _), Env, Prog, V, S0, S) :- !,
    solve(Cs, Env, first, Prog, 0, N, S0, S, _),
    truth(N > 0, V).
eval(count(Cs, _), Env, Prog, N, S0, S) :- !,
    solve(Cs, Env, all, Prog, 0, N, S0, S, _).
eval(not(E, _), Env, Prog, V, S0, S) :- !,
    eval(E, Env, Prog, V0, S0, S),
    ( V0 == true -> V = false ; V = true ).
eval(bin(or, A, B, _), Env, Prog, V, S0, S) :- !,
    eval(A, Env, Prog, VA, S0, S1),
    (   VA == true
    ->  V = true, S = S1
    ;   eval(B, Env, Prog, V, S1, S)
    ).
eval(bin(Op, A, B, _), Env, Prog, V, S0, S) :- !,
    eval(A, Env, Prog, VA, S0, S1),
    eval(B, Env, Prog, VB, S1, S2),
    binary(Op, VA, VB, V, S2, S).
eval(neg(E, _), Env, Prog, V, S0, S) :- !,
    eval(E, Env, Prog, V0, S0, S1),
    int_neg(V0, V, Flag),
    flag_error(Flag, S1, S).
eval(shape(K, Args, _), Env, Prog, Shape, S0, S) :- !,
    eval_list(Args, Env, Prog, Vs, S0, S),
    eval_shape(K, Vs, Prog, S, Shape).
eval(fn(F, Args, _), Env, Prog, V, S0, S) :-
    eval_list(Args, Env, Prog, Vs0, S0, S1),
    (   sprite_function(F)
    ->  sizes(Vs0, Prog, Vs)
    ;   Vs = Vs0
    ),
    function(F, Vs, V, S1, S).

%   width(p) and height(p) get the sprite as its width and height.
sprite_function(width).
sprite_function(height).

%   A shape (spec, Built-ins: Shapes), as interp/shapes.pl takes it: a
%   sprite becomes the rows of its current animation frame.
eval_shape(draw, [Sprite, X, Y], Prog, S, sprite(Rows, X, Y)) :- !,
    Prog = prog(Syms, _, _, _),
    sym(Syms, Sprite, sprite(Frames, _, _, _)),
    anim_index(Prog, Sprite, S, I),
    nth0(I, Frames, Strings),
    maplist(string_codes, Strings, Rows).
eval_shape(K, Vs, _, _, Shape) :-
    Shape =.. [K|Vs].

sizes([], _, []).
sizes([V|Vs], Prog, Out) :-
    Prog = prog(Syms, _, _, _),
    (   atom(V), sym(Syms, V, sprite(_, W, H, _))
    ->  Out = [W, H|Rest]
    ;   Out = [V|Rest]
    ),
    sizes(Vs, Prog, Rest).

truth(Goal, V) :- ( call(Goal) -> V = true ; V = false ).

binary('==', A, B, V, S, S) :- !, truth(A == B, V).
binary('!=', A, B, V, S, S) :- !, truth(A \== B, V).
binary('<', A, B, V, S, S) :- !, truth(A < B, V).
binary('<=', A, B, V, S, S) :- !, truth(A =< B, V).
binary('>', A, B, V, S, S) :- !, truth(A > B, V).
binary('>=', A, B, V, S, S) :- !, truth(A >= B, V).
binary(Op, A, B, V, S0, S) :-
    int_op(Op, A, B, V, Flag),
    flag_error(Flag, S0, S).

function(abs, [A], V, S0, S) :- int_abs(A, V, Flag), flag_error(Flag, S0, S).
function(min, [A, B], V, S, S) :- V is min(A, B).
function(max, [A, B], V, S, S) :- V is max(A, B).
function(every, [N], V, S0, S) :-
    frame_value(S0, F),
    int_op('%', F, N, R, Flag),
    flag_error(Flag, S0, S),
    truth(R =:= 0, V).
function(width, [W, _], W, S, S).
function(height, [_, H], H, S, S).
function(onscreen, [A], V, S, S) :- truth(onscreen(A), V).
function(offscreen, [A], V, S, S) :- truth(offscreen(A), V).
function(touches, [A, B], V, S, S) :- truth(touches(A, B), V).
function(dx, [L, A], V, S0, S) :-
    step_dx(L, A, V, Flags), foldl(flag_error, Flags, S0, S).
function(dy, [L, A], V, S0, S) :-
    step_dy(L, A, V, Flags), foldl(flag_error, Flags, S0, S).
function(angle, [X1, Y1, X2, Y2], V, S0, S) :-
    angle_to(X1, Y1, X2, Y2, V, Flags), foldl(flag_error, Flags, S0, S).
function(distance, [X1, Y1, X2, Y2], V, S0, S) :-
    distance(X1, Y1, X2, Y2, V, Flags), foldl(flag_error, Flags, S0, S).
function(manhattan, [X1, Y1, X2, Y2], V, S0, S) :-
    manhattan(X1, Y1, X2, Y2, V, Flags), foldl(flag_error, Flags, S0, S).
function(random, [Lo, Hi], V, S0, S) :-
    next_random(S0, X, S1),
    int_op(-, Hi, Lo, D, F1),
    int_op(+, D, 1, Range, F2),
    int_op('%', X, Range, R, F3),
    int_op(+, Lo, R, V, F4),
    foldl(flag_error, [F1, F2, F3, F4], S1, S).

next_random(st(St, R0, F, L, Rs), X, st(St, X, F, L, Rs)) :-
    xorshift16(R0, X).

%!  xorshift16(+X0, -X)
%
%   The runtime's generator: x ^= x << 7; x ^= x >> 9; x ^= x << 8, on
%   16 bits (docs/implementation.md, Shared code).

xorshift16(X0, X) :-
    X1 is (X0 xor (X0 << 7)) /\ 0xFFFF,
    X2 is X1 xor (X1 >> 9),
    X is (X2 xor (X2 << 8)) /\ 0xFFFF.

% ---------------------------------------------------------------------
% Dump facts

store_facts(prog(_, Types, _, _), S, Facts) :-
    findall(T-Vals, ( member(T, Types),
                      live_pairs(S, T, Pairs),
                      member(_-Vals, Pairs) ),
            Facts).
