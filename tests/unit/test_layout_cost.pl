% The numbers the spec states (docs/implementation.md, M3 done-when):
% coin grab needs 100 bytes; the Rule code example (input:1) costs 9;
% move_left costs 8.

:- use_module('../../compiler/parser').
:- use_module('../../compiler/resolve').
:- use_module('../../compiler/check').
:- use_module('../../compiler/layout').
:- use_module('../../compiler/cost').
:- use_module(library(plunit)).

:- begin_tests(layout_cost).

checked_file(File, Checked) :-
    parse_file(File, P),
    resolve(P, Syms, M1),
    check(P, Syms, Checked, M2),
    \+ memberchk(msg(error, _, _, _), M1),
    \+ memberchk(msg(error, _, _, _), M2).

rule_named(checked(Syms, Rules), Name, Syms, R) :-
    member(R, Rules),
    R = rule(Name, _, _, _, _, _), !.

test(coin_grab_memory_is_100) :-
    checked_file('examples/coin_grab.rboy', checked(Syms, _)),
    syms_table(Syms, Pairs),
    memory_table(Pairs, _, Total),
    Total == 100.

test(spec_rule_code_example_costs_9) :-
    checked_file('tests/report/spec_costs.rboy', C),
    rule_named(C, 'input:11', Syms, R),
    rule_cost(Syms, R, Cost),
    Cost == 9,
    rule_levels(Syms, R, Levels),
    Levels == [level(game, 1, 1), level(pressed, 6, 1),
               level(player, 1, 1), level(wall, 1, 1)].

test(move_left_costs_8) :-
    checked_file('tests/report/spec_costs.rboy', C),
    rule_named(C, move_left, Syms, R),
    rule_cost(Syms, R, Cost),
    Cost == 8.

% A body query runs once per firing: 1 (player) + 1 * 112 (the wall
% domain, scanned by count).
test(body_query_costed_per_firing) :-
    checked_file('tests/report/spec_costs.rboy', C),
    rule_named(C, body_count, Syms, R),
    rule_cost(Syms, R, Cost),
    Cost == 113.

test(field_ctypes) :-
    field_ctype(range(0, 15), T1, 1), T1 == int8_t,
    field_ctype(range(0, 200), T2, 1), T2 == uint8_t,
    field_ctype(range(-200, 200), T3, 2), T3 == int16_t,
    field_ctype(enum(mode), T4, 1), T4 == uint8_t.

:- end_tests(layout_cost).
