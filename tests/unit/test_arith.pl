:- use_module('../../compiler/arith').
:- use_module(library(plunit)).

:- begin_tests(arith).

% Spec: `/` truncates toward zero; `%` takes the sign of the dividend.
test(div_truncates_toward_zero) :-
    int_op(/, -7, 2, V, ok), V == -3,
    int_op(/, 7, -2, W, ok), W == -3.
test(rem_sign_of_dividend) :-
    int_op('%', -7, 2, V, ok), V == -1,
    int_op('%', 7, -2, W, ok), W == 1.
test(div_by_zero_is_zero) :-
    int_op(/, 5, 0, V, div_zero), V == 0,
    int_op('%', 5, 0, W, div_zero), W == 0.
test(overflow_wraps) :-
    int_op(+, 2147483647, 1, V, overflow), V == -2147483648,
    int_op(*, 65536, 65536, W, overflow), W == 0.
test(min_int_divided_by_minus_one_overflows) :-
    int_op(/, -2147483648, -1, V, overflow), V == -2147483648.
test(neg_and_abs_of_min_int_overflow) :-
    int_neg(-2147483648, V, overflow), V == -2147483648,
    int_abs(-2147483648, W, overflow), W == -2147483648.
test(saturate) :-
    saturate(300, 0, 255, A), A == 255,
    saturate(-5, 0, 15, B), B == 0,
    saturate(7, 0, 15, C), C == 7.

% ---- pictures, distances and angles (spec, Built-ins)

% The tables are the spec's formulas. The nearest value to a halfway
% point is 0.0005 away (S(21)), far more than floating-point error.
test(sine_table_is_the_formula) :-
    forall(between(0, 90, D),
           ( sine_table(D, S), S =:= round(sin(D * pi / 180) * 16384) )).
test(tangent_table_is_the_formula) :-
    forall(between(0, 89, K),
           ( tangent_table(K, T), T =:= round(tan((K + 0.5) * pi / 180) * 65536) )).

test(onscreen_edges) :-
    onscreen(12, 4, 0, 0), onscreen(12, 4, 116, 60),
    \+ onscreen(12, 4, 117, 60), \+ onscreen(12, 4, 116, 61),
    \+ onscreen(12, 4, -1, 0), \+ onscreen(12, 4, 2147483647, 0).
test(touches_shares_a_pixel) :-
    touches(3, 3, 10, 58, 12, 4, 0, 60),        % bottom row on the top row
    \+ touches(3, 3, 10, 57, 12, 4, 0, 60),     % just above
    \+ touches(3, 3, 12, 58, 12, 4, 0, 60),     % just to the right
    touches(3, 3, 11, 58, 12, 4, 0, 60),
    \+ touches(3, 3, -3, 58, 12, 4, 0, 60).

test(steps_at_the_compass_points) :-
    step_dx(10, 0, A, _), A == 0,   step_dy(10, 0, B, _), B == -10,
    step_dx(10, 90, C, _), C == 10, step_dy(10, 90, D, _), D == 0,
    step_dx(10, 180, E, _), E == 0, step_dy(10, 180, F, _), F == 10,
    step_dx(10, 270, G, _), G == -10, step_dy(10, 270, H, _), H == 0.
test(steps_wrap_angles) :-
    step_dx(10, -90, A, _), A == -10,
    step_dx(10, 450, B, _), B == 10,
    step_dy(7, -2147483648, C, _), step_dy(7, -2147483648 mod 360, C, _).
test(steps_round_halves_away_from_zero) :-
    % 100 x sin 30 = 100 x 8192 / 16384 = 50 exactly; 1 x sin 30 = 0.5
    step_dx(100, 30, A, _), A == 50,
    step_dx(1, 30, B, _), B == 1,
    step_dx(-1, 30, C, _), C == -1,
    step_dx(1, 29, D, _), D == 0.
% Only 2147483648 is too big: a step of length -2147483648 to the left,
% or up.
test(step_overflows_only_for_min_int) :-
    step_dx(-2147483648, 270, V, [overflow]), V == -2147483648,
    step_dy(-2147483648, 0, W, [overflow]), W == -2147483648,
    step_dx(-2147483648, 90, X, [ok]), X == -2147483648,
    step_dx(-2147483648, 271, _, [ok]),
    step_dx(2147483647, 90, Y, [ok]), Y == 2147483647.

test(angle_compass_points) :-
    angle_to(0, 0, 0, -5, A, _), A == 0,
    angle_to(0, 0, 5, 0, B, _), B == 90,
    angle_to(0, 0, 0, 5, C, _), C == 180,
    angle_to(0, 0, -5, 0, D, _), D == 270,
    angle_to(3, 3, 3, 3, E, _), E == 0.
test(angle_diagonals_and_rounding) :-
    angle_to(0, 0, 5, -5, A, _), A == 45,
    angle_to(0, 0, 5, 5, B, _), B == 135,
    angle_to(0, 0, -5, 5, C, _), C == 225,
    angle_to(0, 0, -5, -5, D, _), D == 315,
    angle_to(0, 0, 1, -100, E, _), E == 1,      % 0.57 degrees
    angle_to(0, 0, -1, -1000, F, _), F == 0.    % 359.94 rounds to 360, so 0
test(angle_follows_steps) :-
    forall(between(0, 359, A),
           ( step_dx(1000, A, X, _), step_dy(1000, A, Y, _),
             angle_to(0, 0, X, Y, B, _), B == A )).
test(angle_subtraction_overflows) :-
    angle_to(-2147483648, 0, 1, 0, _, [overflow, ok]).

test(distance_rounds) :-
    distance(0, 0, 3, 4, A, _), A == 5,
    distance(0, 0, 1, 1, B, _), B == 1,          % 1.41
    distance(0, 0, 1, 2, C, _), C == 2,          % 2.24
    distance(0, 0, 2, 2, D, _), D == 3,          % 2.83
    distance(5, 5, 5, 5, E, _), E == 0.
test(distance_too_big_overflows) :-
    distance(0, 0, 2147483647, 2147483647, _, [ok, ok, overflow]),
    distance(0, 0, 2147483647, 0, V, [ok, ok, ok]), V == 2147483647.

test(manhattan_is_the_expression) :-
    manhattan(1, 2, -3, 7, A, _), A == 9,
    manhattan(0, 0, 2147483647, 1, _, [ok, ok, ok, ok, overflow]).

:- end_tests(arith).
