/*  Integer arithmetic with Ruleboy semantics.

    Spec: docs/spec.md, "Types, values and expressions: Arithmetic".
    Values are signed 32-bit integers. `/` truncates toward zero and `%`
    takes the sign of the dividend, as in C. Division by zero yields 0;
    32-bit overflow wraps. Each operation reports a Flag: ok, overflow or
    div_zero, so callers can warn (compiler) or set the error flag
    (interpreter).
*/

:- module(arith,
          [ int_op/5,               % +Op, +A, +B, -Value, -Flag
            int_neg/3,              % +A, -Value, -Flag
            int_abs/3,              % +A, -Value, -Flag
            wrap32/2,               % +Int, -Wrapped
            saturate/4              % +Value, +Lo, +Hi, -Saturated
          ]).

%   SWI-Prolog's // truncates toward zero by default (ISO flag
%   integer_rounding_function = toward_zero) and rem takes the sign of the
%   dividend, matching C.

int_op(Op, A, B, V, Flag) :-
    (   memberchk(Op, [/, '%']), B =:= 0
    ->  V = 0, Flag = div_zero
    ;   op_value(Op, A, B, R),
        wrap32(R, V),
        (   V =:= R -> Flag = ok ; Flag = overflow )
    ).

op_value(+, A, B, R) :- R is A + B.
op_value(-, A, B, R) :- R is A - B.
op_value(*, A, B, R) :- R is A * B.
op_value(/, A, B, R) :- R is A // B.
op_value('%', A, B, R) :- R is A rem B.

int_neg(A, V, Flag) :- int_op(-, 0, A, V, Flag).

int_abs(A, V, Flag) :-
    (   A < 0 -> int_neg(A, V, Flag) ; V = A, Flag = ok ).

wrap32(R, V) :-
    V is ((R + 2147483648) mod 4294967296) - 2147483648.

saturate(V, Lo, Hi, S) :-
    S is max(Lo, min(Hi, V)).
