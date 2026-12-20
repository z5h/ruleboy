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

:- end_tests(arith).
