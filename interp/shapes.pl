/*  Shapes: touches, onscreen and offscreen for the reference interpreter.

    Spec: docs/spec.md, "Built-ins: Functions about shapes" and
    "Built-ins: Shapes". The C version is in runtime/rb_common.c; this
    one is written separately from the spec, in plain integers (no
    overflow), and difftest compares the two.

    A shape is one of
      pixel(X, Y)  fill(X, Y, W, H)  rect(X, Y, W, H)  line(X1, Y1, X2, Y2)
      circle(X, Y, R)  disc(X, Y, R)  sprite(Rows, X, Y)
    where Rows are the code lists of a sprite's frame, `#` for lit.

    Each shape is prepared into sh(Kind, Box, Data), with Box its
    bounding box box(X0, Y0, X1, Y1) (inclusive) or `empty`. Every kind
    can tell whether it has a pixel (has/3); touches picks, for each pair
    of kinds, a way that visits few pixels (see touch/2). Pixels count
    only as far as whole numbers go, -2^31 .. 2^31 - 1 in each direction,
    so touches looks only inside world/1 and onscreen ignores the rest.
*/

:- module(shapes,
          [ touches/2,              % +Shape1, +Shape2
            onscreen/1,             % +Shape
            offscreen/1             % +Shape
          ]).

:- use_module(library(lists)).
:- use_module(library(apply)).

%!  touches(+S1, +S2) is semidet.
%
%   True when the two shapes have at least one pixel in common.

touches(S1, S2) :-
    prep(S1, A),
    prep(S2, B),
    once(touch(A, B)).

%!  onscreen(+S) is semidet.
%
%   True when every pixel of S is on the 128x64 screen.

onscreen(S) :-
    once(onscreen_(S)).

onscreen_(S) :-
    prep(S, sh(K, Box, D)),
    (   Box == empty
    ->  true
    ;   Box = box(X0, Y0, X1, Y1),
        (   X0 >= 0, Y0 >= 0, X1 =< 127, Y1 =< 63
        ->  true
        ;   K == sprite,
            world(W),
            \+ ( lit_pixel(D, Box, X, Y), in(W, X, Y), \+ on_screen(X, Y) )
        )
    ).

on_screen(X, Y) :- between(0, 127, X), between(0, 63, Y).

%!  offscreen(+S) is semidet.
%
%   True when no pixel of S is on the 128x64 screen: S shares no pixel
%   with a fill of the whole screen. A shape with no pixels is both
%   onscreen and offscreen.

offscreen(S) :-
    \+ touches(S, fill(0, 0, 128, 64)).

world(box(-2147483648, -2147483648, 2147483647, 2147483647)).

% ---- preparing

prep(pixel(X, Y), sh(pixel, box(X, Y, X, Y), none)).
prep(fill(X, Y, W, H), sh(fill, Box, none)) :- rect_box(X, Y, W, H, Box).
prep(rect(X, Y, W, H), sh(rect, Box, none)) :- rect_box(X, Y, W, H, Box).
prep(line(X1, Y1, X2, Y2), sh(line, box(XA, YA, XB, YB), L)) :-
    XA is min(X1, X2), XB is max(X1, X2),
    YA is min(Y1, Y2), YB is max(Y1, Y2),
    line_data(X1, Y1, X2, Y2, L).
prep(circle(X, Y, R0), sh(circle, Box, c(X, Y, R))) :- round_box(X, Y, R0, R, Box).
prep(disc(X, Y, R0), sh(disc, Box, c(X, Y, R))) :- round_box(X, Y, R0, R, Box).
prep(sprite(Rows, X, Y), sh(sprite, box(X, Y, X1, Y1), Rows)) :-
    Rows = [Row|_],
    length(Rows, H), length(Row, W),
    X1 is X + W - 1, Y1 is Y + H - 1.

rect_box(X, Y, W, H, Box) :-
    (   W > 0, H > 0
    ->  X1 is X + W - 1, Y1 is Y + H - 1, Box = box(X, Y, X1, Y1)
    ;   Box = empty
    ).

%   A negative radius has no pixels; above 255 counts as 255.
round_box(X, Y, R0, R, Box) :-
    (   R0 < 0
    ->  R = R0, Box = empty
    ;   R is min(R0, 255),
        X0 is X - R, Y0 is Y - R, X1 is X + R, Y1 is Y + R,
        Box = box(X0, Y0, X1, Y1)
    ).

%   l(Steep, M0, M1, N0, DM, DN, S): drawLine's walk along the main axis
%   (x, or y when steep) from M0 to M1, the other coordinate starting at
%   N0 and moving by S.
line_data(X1, Y1, X2, Y2, l(Steep, M0, M1, N0, DM, DN, S)) :-
    (   abs(Y2 - Y1) > abs(X2 - X1)
    ->  Steep = true, ends(Y1, X1, Y2, X2, M0, N0, M1, N1)
    ;   Steep = false, ends(X1, Y1, X2, Y2, M0, N0, M1, N1)
    ),
    DM is M1 - M0,
    DN is abs(N1 - N0),
    ( N0 < N1 -> S = 1 ; S = -1 ).

ends(A, B, C, D, A, B, C, D) :- A =< C, !.
ends(A, B, C, D, C, D, A, B).

%   The minor coordinate at main index I: the nearest to the true line,
%   ties towards the start: N0 + S * ceil((I * DN - DM // 2) / DM).
minor(l(_, _, _, N0, DM, DN, S), I, N) :-
    (   DM =:= 0
    ->  K = 0
    ;   Num is I * DN - DM // 2,
        ( Num =< 0 -> K = 0 ; K is (Num + DM - 1) // DM )
    ),
    N is N0 + S * K.

%   The pixel at main index I.
line_pixel(L, I, X, Y) :-
    L = l(Steep, M0, _, _, _, _, _),
    minor(L, I, N),
    M is M0 + I,
    ( Steep == true -> X = N, Y = M ; X = M, Y = N ).

%   The main indices of line L inside Box: Lo .. Hi, or fails.
line_range(l(Steep, M0, M1, _, _, _, _), box(X0, Y0, X1, Y1), Lo, Hi) :-
    ( Steep == true -> B0 = Y0, B1 = Y1 ; B0 = X0, B1 = X1 ),
    Lo is max(M0, B0) - M0,
    Hi is min(M1, B1) - M0,
    Lo =< Hi.

% ---- membership

in(box(X0, Y0, X1, Y1), X, Y) :- X >= X0, X =< X1, Y >= Y0, Y =< Y1.

has(sh(K, Box, D), X, Y) :-
    Box \== empty,
    in(Box, X, Y),
    has_(K, Box, D, X, Y).

has_(pixel, _, _, _, _).
has_(fill, _, _, _, _).
has_(rect, box(X0, Y0, X1, Y1), _, X, Y) :-
    ( X =:= X0 ; X =:= X1 ; Y =:= Y0 ; Y =:= Y1 ), !.
has_(line, _, L, X, Y) :-
    L = l(Steep, M0, _, _, _, _, _),
    ( Steep == true -> M = Y, N = X ; M = X, N = Y ),
    I is M - M0,
    minor(L, I, N1),
    N =:= N1.
has_(circle, _, c(CX, CY, R), X, Y) :-
    A is abs(X - CX), B is abs(Y - CY),
    (   R =:= 0
    ->  true
    ;   RR is R * R,
        ( octant(A, B, RR) -> true ; octant(B, A, RR) )
    ).
has_(disc, _, c(CX, CY, R), X, Y) :-
    A is abs(X - CX), B is abs(Y - CY),
    ( R =:= 0 -> true ; A * A + B * B - max(A, B) < R * R ).
has_(sprite, box(X0, Y0, _, _), Rows, X, Y) :-
    lit(Rows, X - X0, Y - Y0).

%   drawCircle walks column A (|A| <= the octant's end) and lights the
%   one B with B(B - 1) < R² - A² =< B(B + 1).
octant(A, B, RR) :-
    ( A =:= 0 -> true ; (A - 1) * (A - 1) + A * (A - 1) < RR ),
    Rest is RR - A * A,
    B * (B - 1) < Rest,
    Rest =< B * (B + 1).

lit(Rows, CX0, CY0) :-
    CX is CX0, CY is CY0,
    nth0(CY, Rows, Row),
    nth0(CX, Row, 0'#).

% ---- walking: the pixels of a line, circle (or disc outline) or sprite
% inside Box, on backtracking

walk(sh(line, _, L), Box, X, Y) :-
    line_range(L, Box, Lo, Hi),
    between(Lo, Hi, I),
    line_pixel(L, I, X, Y),
    in(Box, X, Y).
walk(sh(K, _, c(CX, CY, R)), Box, X, Y) :-
    memberchk(K, [circle, disc]),
    midpoint(R, Pts),
    member(A-B, Pts),
    mirror(A, B, DX, DY),
    X is CX + DX, Y is CY + DY,
    in(Box, X, Y).
walk(sh(sprite, SBox, Rows), Box, X, Y) :-
    lit_pixel(Rows, SBox, X, Y),
    in(Box, X, Y).

lit_pixel(Rows, box(X0, Y0, _, _), X, Y) :-
    nth0(CY, Rows, Row),
    nth0(CX, Row, 0'#),
    X is X0 + CX, Y is Y0 + CY.

mirror(A, B, A, B).
mirror(A, B, NA, B) :- NA is -A.
mirror(A, B, A, NB) :- NB is -B.
mirror(A, B, NA, NB) :- NA is -A, NB is -B.
mirror(A, B, B, A).
mirror(A, B, NB, A) :- NB is -B.
mirror(A, B, B, NA) :- NA is -A.
mirror(A, B, NB, NA) :- NA is -A, NB is -B.

%   The points drawCircle visits in one octant, from (0, R).
midpoint(R, [0-R|Pts]) :- mid(0, R, 1 - R, 1, -2 * R, Pts).

mid(X, Y, _, _, _, []) :- X >= Y, !.
mid(X0, Y0, F0, DDX0, DDY0, [X-Y|Pts]) :-
    (   F0 >= 0
    ->  Y is Y0 - 1, DDY is DDY0 + 2, F1 is F0 + DDY
    ;   Y = Y0, DDY = DDY0, F1 = F0
    ),
    X is X0 + 1, DDX is DDX0 + 2, F is F1 + DDX,
    mid(X, Y, F, DDX, DDY, Pts).

% ---- does a shape have a pixel inside Box (which lies within its box)?

in_box(sh(pixel, _, _), _).
in_box(sh(fill, _, _), _).
in_box(sh(rect, box(X0, Y0, X1, Y1), _), box(A0, B0, A1, B1)) :-
    ( A0 =:= X0 ; A1 =:= X1 ; B0 =:= Y0 ; B1 =:= Y1 ), !.
%   A line's minor coordinate moves by at most 1 a step, so over the
%   box's columns (rows) it takes every value between its two ends.
in_box(sh(line, _, L), Box) :-
    line_range(L, Box, Lo, Hi),
    minor(L, Lo, P), minor(L, Hi, Q),
    L = l(Steep, _, _, _, _, _, _),
    Box = box(X0, Y0, X1, Y1),
    ( Steep == true -> N0 = X0, N1 = X1 ; N0 = Y0, N1 = Y1 ),
    min(P, Q) =< N1, max(P, Q) >= N0.
%   A disc only grows towards its centre: try the box's nearest pixel.
in_box(S, box(X0, Y0, X1, Y1)) :-
    S = sh(disc, _, c(CX, CY, _)), !,
    X is max(X0, min(X1, CX)), Y is max(Y0, min(Y1, CY)),
    has(S, X, Y).
in_box(S, Box) :-
    S = sh(K, _, _), memberchk(K, [circle, sprite]),
    once(walk(S, Box, _, _)).

meet(box(A0, B0, A1, B1), box(C0, D0, C1, D1), box(X0, Y0, X1, Y1)) :-
    X0 is max(A0, C0), Y0 is max(B0, D0),
    X1 is min(A1, C1), Y1 is min(B1, D1),
    X0 =< X1, Y0 =< Y1.

% ---- touches

rank(fill, 0).
rank(rect, 1).
rank(pixel, 2).
rank(line, 3).
rank(circle, 4).
rank(disc, 5).
rank(sprite, 6).

touch(A, B) :-
    A = sh(KA, BoxA, _), B = sh(KB, BoxB, _),
    BoxA \== empty, BoxB \== empty,
    meet(BoxA, BoxB, Box0),
    world(W),
    meet(Box0, W, Box),
    rank(KA, RA), rank(KB, RB),
    (   RA =< RB -> touch_(KA, A, B, Box) ; touch_(KB, B, A, Box) ).

touch_(fill, _, T, Box) :- in_box(T, Box).
touch_(rect, sh(_, box(X0, Y0, X1, Y1), _), T, Box) :-
    member(Edge, [box(X0, Y0, X1, Y0), box(X0, Y1, X1, Y1),
                  box(X0, Y0, X0, Y1), box(X1, Y0, X1, Y1)]),
    meet(Edge, Box, EBox),
    in_box(T, EBox), !.
touch_(pixel, sh(_, box(X, Y, _, _), _), T, _) :- has(T, X, Y).
touch_(line, S, T, Box) :-
    (   T = sh(line, _, _)
    ->  S = sh(_, _, L),
        line_range(L, Box, Lo, Hi),
        lines(S, T, Lo, Hi)
    ;   once(( walk(S, Box, X, Y), has(T, X, Y) ))
    ).
touch_(circle, S, T, Box) :- once(( walk(S, Box, X, Y), has(T, X, Y) )).
%   Two discs meet exactly when one's outline meets the other, or one
%   holds the other's centre (the outline holds all of a disc's edge).
touch_(disc, S, T, Box) :-
    (   T = sh(disc, _, c(CX, CY, _))
    ->  (   once(( walk(S, Box, X, Y), has(T, X, Y) )) -> true ; has(S, CX, CY) )
    ;   once(( walk(T, Box, X, Y), has(S, X, Y) ))
    ).
touch_(sprite, S, T, Box) :- once(( walk(S, Box, X, Y), has(T, X, Y) )).

%   Two lines: halve line S's indices Lo .. Hi while T still reaches the
%   box of S's pixels there; walk 16 or fewer.
lines(S, T, Lo, Hi) :-
    S = sh(_, _, L), T = sh(_, TBox, _),
    line_pixel(L, Lo, XA, YA), line_pixel(L, Hi, XB, YB),
    X0 is min(XA, XB), X1 is max(XA, XB), Y0 is min(YA, YB), Y1 is max(YA, YB),
    meet(box(X0, Y0, X1, Y1), TBox, Box),
    in_box(T, Box),
    (   Hi - Lo < 16
    ->  between(Lo, Hi, I),
        line_pixel(L, I, X, Y),
        has(T, X, Y), !
    ;   Mid is (Lo + Hi) // 2,
        Mid1 is Mid + 1,
        (   lines(S, T, Lo, Mid) -> true ; lines(S, T, Mid1, Hi) )
    ).
