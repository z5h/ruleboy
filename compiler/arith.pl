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
            saturate/4,             % +Value, +Lo, +Hi, -Saturated
            onscreen/4,             % +W, +H, +X, +Y
            touches/8,              % +W1, +H1, +X1, +Y1, +W2, +H2, +X2, +Y2
            step_dx/4,              % +Len, +Angle, -Value, -Flags
            step_dy/4,              % +Len, +Angle, -Value, -Flags
            angle_to/6,             % +X1, +Y1, +X2, +Y2, -Value, -Flags
            distance/6,             % +X1, +Y1, +X2, +Y2, -Value, -Flags
            manhattan/6,            % +X1, +Y1, +X2, +Y2, -Value, -Flags
            sine_table/2,           % ?Degrees, ?Value
            tangent_table/2         % ?K, ?Value
          ]).

:- use_module(library(aggregate)).
:- use_module(library(lists)).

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

% ---------------------------------------------------------------------
% Pictures, distances and angles (spec, Built-ins). Each returns the
% value and the list of Flags of its steps, in order, so callers report
% them in the same order as the runtime (runtime/rb_common.c).

%!  onscreen(+W, +H, +X, +Y) is semidet.
%   A W x H sprite at (X, Y) is all on the screen. Exact, no overflow.
onscreen(W, H, X, Y) :-
    X >= 0, Y >= 0, X + W =< 128, Y + H =< 64.

%!  touches(+W1, +H1, +X1, +Y1, +W2, +H2, +X2, +Y2) is semidet.
%   The two rectangles share a pixel. Exact, no overflow.
touches(W1, H1, X1, Y1, W2, H2, X2, Y2) :-
    X1 < X2 + W2, X2 < X1 + W1,
    Y1 < Y2 + H2, Y2 < Y1 + H1.

%!  step_dx(+Len, +Angle, -V, -Flags)
%!  step_dy(+Len, +Angle, -V, -Flags)
%   dx(len, a) and dy(len, a): Len x sin a / 16384 and -Len x cos a /
%   16384, rounded to nearest with halves away from zero.
step_dx(L, A, V, [F]) :-
    sine(A, S),
    P is L * S,
    scaled(P, V, F).
step_dy(L, A, V, [F]) :-
    B is A mod 360,
    sine(B + 90, C),
    P is -L * C,
    scaled(P, V, F).

scaled(P, V, F) :-
    R is sign(P) * ((abs(P) + 8192) // 16384),
    wrap32(R, V),
    (   V =:= R -> F = ok ; F = overflow ).

%   sin a from the table: S(b), S(180 - b), -S(b - 180) or -S(360 - b)
%   for b = a mod 360.
sine(A, S) :-
    B is A mod 360,
    (   B =< 90  -> sine_table(B, S)
    ;   B =< 180 -> D is 180 - B, sine_table(D, S)
    ;   B =< 270 -> D is B - 180, sine_table(D, S0), S is -S0
    ;   D is 360 - B, sine_table(D, S0), S is -S0
    ).

%!  angle_to(+X1, +Y1, +X2, +Y2, -V, -Flags)
%   angle(x1, y1, x2, y2): compass degrees from 0 to 359.
angle_to(X1, Y1, X2, Y2, V, [F1, F2]) :-
    int_op(-, X2, X1, E, F1),
    int_op(-, Y1, Y2, N, F2),
    (   E >= 0, N > 0  -> quarter_angle(N, E, D), V0 = D
    ;   E > 0, N =< 0  -> M is -N, quarter_angle(E, M, D), V0 is 90 + D
    ;   E =< 0, N < 0  -> M is -N, W is -E, quarter_angle(M, W, D), V0 is 180 + D
    ;   E < 0, N >= 0  -> W is -E, quarter_angle(W, N, D), V0 is 270 + D
    ;   V0 = 0
    ),
    V is V0 mod 360.

%   D(u, v): how many k in 0..89 have v x 65536 >= u x T(k).
quarter_angle(U, V, D) :-
    aggregate_all(count,
                  ( between(0, 89, K), tangent_table(K, T),
                    V * 65536 >= U * T ),
                  D).

%!  distance(+X1, +Y1, +X2, +Y2, -V, -Flags)
%   The square root of dx^2 + dy^2, rounded to nearest.
distance(X1, Y1, X2, Y2, V, [F1, F2, F3]) :-
    int_op(-, X2, X1, DX, F1),
    int_op(-, Y2, Y1, DY, F2),
    N is DX * DX + DY * DY,
    nth_integer_root_and_remainder(2, N, R0, Rem),
    (   Rem > R0 -> R is R0 + 1 ; R = R0 ),
    wrap32(R, V),
    (   V =:= R -> F3 = ok ; F3 = overflow ).

%!  manhattan(+X1, +Y1, +X2, +Y2, -V, -Flags)
%   abs(x2 - x1) + abs(y2 - y1), step by step.
manhattan(X1, Y1, X2, Y2, V, [F1, F2, F3, F4, F5]) :-
    int_op(-, X2, X1, A0, F1),
    int_abs(A0, A, F2),
    int_op(-, Y2, Y1, B0, F3),
    int_abs(B0, B, F4),
    int_op(+, A, B, V, F5).

%   S(d) = sin(d degrees) x 16384, rounded, for d = 0..90. Kept as
%   numbers so that no platform depends on floating point;
%   tests/unit/test_arith.pl checks them against the formula, and
%   runtime/rb_common.c has the same table.
sine_table(D, S) :-
    sines(Ss),
    nth0(D, Ss, S).

sines([0, 286, 572, 857, 1143, 1428, 1713, 1997, 2280, 2563, 2845, 3126,
       3406, 3686, 3964, 4240, 4516, 4790, 5063, 5334, 5604, 5872, 6138,
       6402, 6664, 6924, 7182, 7438, 7692, 7943, 8192, 8438, 8682, 8923,
       9162, 9397, 9630, 9860, 10087, 10311, 10531, 10749, 10963, 11174,
       11381, 11585, 11786, 11982, 12176, 12365, 12551, 12733, 12911,
       13085, 13255, 13421, 13583, 13741, 13894, 14044, 14189, 14330,
       14466, 14598, 14726, 14849, 14968, 15082, 15191, 15296, 15396,
       15491, 15582, 15668, 15749, 15826, 15897, 15964, 16026, 16083,
       16135, 16182, 16225, 16262, 16294, 16322, 16344, 16362, 16374,
       16382, 16384]).

%   T(k) = tan((k + 1/2) degrees) x 65536, rounded, for k = 0..89.
tangent_table(K, T) :-
    tangents(Ts),
    nth0(K, Ts, T).

tangents([572, 1716, 2861, 4008, 5158, 6310, 7467, 8628, 9794, 10967,
          12146, 13333, 14529, 15734, 16949, 18175, 19413, 20663, 21928,
          23208, 24503, 25815, 27146, 28496, 29866, 31259, 32675, 34116,
          35583, 37078, 38604, 40161, 41751, 43377, 45042, 46746, 48494,
          50288, 52130, 54024, 55973, 57981, 60053, 62191, 64402, 66690,
          69061, 71520, 74075, 76733, 79502, 82390, 85408, 88567, 91878,
          95355, 99014, 102871, 106945, 111258, 115834, 120702, 125893,
          131445, 137399, 143806, 150722, 158218, 166373, 175284, 185068,
          195866, 207854, 221246, 236315, 253409, 272977, 295614, 322120,
          353601, 391628, 438512, 497795, 575202, 680617, 832714, 1071504,
          1501021, 2502719, 7509682]).
