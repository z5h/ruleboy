:- use_module('../../interp/shapes').
:- use_module(library(plunit)).
:- use_module(library(apply)).
:- use_module(library(lists)).
:- use_module(library(random)).

:- begin_tests(shapes).

% Each shape's pixels drawn the way Arduboy2's routines draw them (spec,
% Built-ins: Shapes), as a sorted list of X-Y, and touches and onscreen
% checked against them for random pairs of shapes.

ref(pixel(X, Y), [X-Y]).
ref(fill(X, Y, W, H), Ps) :- box_pixels(X, Y, W, H, Ps).
ref(rect(X, Y, W, H), Ps) :-
    (   W > 0, H > 0
    ->  X1 is X + W - 1, Y1 is Y + H - 1,
        box_pixels(X, Y, W, 1, A), box_pixels(X, Y1, W, 1, B),
        box_pixels(X, Y, 1, H, C), box_pixels(X1, Y, 1, H, D),
        append([A, B, C, D], Ps0), sort(Ps0, Ps)
    ;   Ps = []
    ).
ref(line(X0, Y0, X1, Y1), Ps) :- bresenham(X0, Y0, X1, Y1, Ps0), sort(Ps0, Ps).
ref(circle(X, Y, R), Ps) :- round_pixels(circle, X, Y, R, Ps).
ref(disc(X, Y, R), Ps) :- round_pixels(disc, X, Y, R, Ps).
ref(sprite(Rows, X, Y), Ps) :-
    findall(PX-PY, ( nth0(R, Rows, Row), nth0(C, Row, 0'#),
                     PX is X + C, PY is Y + R ), Ps0),
    sort(Ps0, Ps).

box_pixels(X, Y, W, H, Ps) :-
    findall(PX-PY, ( W > 0, H > 0, X1 is X + W - 1, Y1 is Y + H - 1,
                     between(Y, Y1, PY), between(X, X1, PX) ), Ps0),
    sort(Ps0, Ps).

% drawLine, as Arduboy2 writes it.
bresenham(X0, Y0, X1, Y1, Ps) :-
    (   abs(Y1 - Y0) > abs(X1 - X0)
    ->  bres(Y0, X0, Y1, X1, Qs), maplist(swap, Qs, Ps)
    ;   bres(X0, Y0, X1, Y1, Ps)
    ).
bres(X0, Y0, X1, Y1, Ps) :-
    (   X0 > X1 -> bres(X1, Y1, X0, Y0, Ps)
    ;   DX is X1 - X0, DY is abs(Y1 - Y0), Err is DX // 2,
        ( Y0 < Y1 -> S = 1 ; S = -1 ),
        bres_loop(X0, X1, Y0, Err, DX, DY, S, Ps)
    ).
bres_loop(X, X1, _, _, _, _, _, []) :- X > X1, !.
bres_loop(X, X1, Y, Err0, DX, DY, S, [X-Y|Ps]) :-
    Err1 is Err0 - DY,
    (   Err1 < 0 -> Y2 is Y + S, Err is Err1 + DX ; Y2 = Y, Err = Err1 ),
    X2 is X + 1,
    bres_loop(X2, X1, Y2, Err, DX, DY, S, Ps).
swap(A-B, B-A).

% drawCircle and fillCircle.
round_pixels(_, _, _, R, []) :- R < 0, !.
round_pixels(Kind, X, Y, R0, Ps) :-
    R is min(R0, 255),
    mid_steps(0, R, 1 - R, 1, -2 * R, Steps),
    (   Kind == circle
    ->  findall(PX-PY, ( member(A-B, [0-R|Steps]), eight(A, B, DX, DY),
                         PX is X + DX, PY is Y + DY ), Ps0)
    ;   findall(PX-PY, ( member(A-B, [0-R|Steps]), eight(A, B, DX, H),
                         DY0 is -abs(H), DY1 is abs(H), between(DY0, DY1, DY),
                         PX is X + DX, PY is Y + DY ), Ps0)
    ),
    sort(Ps0, Ps).
mid_steps(X, Y, _, _, _, []) :- X >= Y, !.
mid_steps(X0, Y0, F0, DDX0, DDY0, [X-Y|Ps]) :-
    (   F0 >= 0 -> Y is Y0 - 1, DDY is DDY0 + 2, F1 is F0 + DDY
    ;   Y = Y0, DDY = DDY0, F1 = F0
    ),
    X is X0 + 1, DDX is DDX0 + 2, F is F1 + DDX,
    mid_steps(X, Y, F, DDX, DDY, Ps).
eight(A, B, DX, DY) :-
    member(DX-DY, [A-B, NA-B, A-NB, NA-NB, B-A, NB-A, B-NA, NB-NA]),
    NA is -A, NB is -B.

random_shape(Spread, S) :-
    random_between(0, 6, K),
    near(Spread, X), near(Spread, Y),
    random_shape(K, Spread, X, Y, S).
random_shape(0, _, X, Y, pixel(X, Y)).
random_shape(1, Spread, X, Y, line(X, Y, X1, Y1)) :-
    near(Spread, X1), near(Spread, Y1).
random_shape(2, Spread, X, Y, rect(X, Y, W, H)) :-
    random_between(-2, Spread, W), random_between(-2, Spread, H).
random_shape(3, Spread, X, Y, fill(X, Y, W, H)) :-
    random_between(-2, Spread, W), random_between(-2, Spread, H).
random_shape(4, Spread, X, Y, circle(X, Y, R)) :- radius(Spread, R).
random_shape(5, Spread, X, Y, disc(X, Y, R)) :- radius(Spread, R).
random_shape(6, _, X, Y, sprite(Rows, X, Y)) :-
    random_between(1, 6, W), random_between(1, 6, H),
    length(Rows, H),
    maplist(random_row(W), Rows).
near(Spread, V) :- Lo is -Spread, random_between(Lo, Spread, V).
radius(Spread, R) :- Half is Spread // 2, random_between(-1, Half, R).
random_row(W, Row) :- length(Row, W), maplist(random_cell, Row).
random_cell(C) :- random_between(0, 2, B), ( B == 0 -> C = 0'. ; C = 0'# ).

moved(D, pixel(X, Y), pixel(X1, Y1)) :- X1 is X + D, Y1 is Y - D.
moved(D, line(X, Y, A, B), line(X1, Y1, A1, B1)) :-
    X1 is X + D, Y1 is Y - D, A1 is A + D, B1 is B - D.
moved(D, rect(X, Y, W, H), rect(X1, Y1, W, H)) :- X1 is X + D, Y1 is Y - D.
moved(D, fill(X, Y, W, H), fill(X1, Y1, W, H)) :- X1 is X + D, Y1 is Y - D.
moved(D, circle(X, Y, R), circle(X1, Y1, R)) :- X1 is X + D, Y1 is Y - D.
moved(D, disc(X, Y, R), disc(X1, Y1, R)) :- X1 is X + D, Y1 is Y - D.
moved(D, sprite(Rs, X, Y), sprite(Rs, X1, Y1)) :- X1 is X + D, Y1 is Y - D.

agrees(Spread) :-
    random_shape(Spread, S), random_shape(Spread, T),
    ref(S, PS), ref(T, PT),
    (   ord_intersect(PS, PT) -> Want = true ; Want = false ),
    (   forall(member(X-Y, PS), ( between(0, 127, X), between(0, 63, Y) ))
    ->  WantOn = true ; WantOn = false
    ),
    (   member(X-Y, PS), between(0, 127, X), between(0, 63, Y)
    ->  WantOff = false ; WantOff = true
    ),
    truth(touches(S, T), Got),
    truth(touches(T, S), Got2),
    truth(onscreen(S), GotOn),
    truth(offscreen(S), GotOff),
    moved(2000000000, S, FS), moved(2000000000, T, FT),
    truth(touches(FS, FT), GotFar),
    (   Got == Want, Got2 == Want, GotOn == WantOn, GotOff == WantOff, GotFar == Want,
        offscreen(FS)
    ->  true
    ;   format(user_error, "~q ~q: touches ~w (~w, far ~w), want ~w; onscreen ~w, want ~w; offscreen ~w, want ~w~n",
               [S, T, Got, Got2, GotFar, Want, GotOn, WantOn, GotOff, WantOff]),
        fail
    ).

ord_intersect(A, B) :- member(P, A), memberchk(P, B), !.

truth(G, V) :- ( call(G) -> V = true ; V = false ).

test(random_pairs_match_drawn_pixels) :-
    set_random(seed(31)),
    forall(between(1, 1500, _), agrees(12)),
    forall(between(1, 300, _), agrees(40)).

% The spec's example of a tie: the column at x = 1 is half way between
% rows 0 and 1, and takes the left end's row.
test(line_ties_go_to_the_left_end) :-
    touches(line(0, 0, 4, 2), pixel(1, 0)),
    \+ touches(line(0, 0, 4, 2), pixel(1, 1)).

% Far off the screen and with the longest lines, in exact integers.
test(longest_line) :-
    touches(line(-2147483648, 0, 2147483647, 1), pixel(0, 1)),
    touches(line(-2147483648, 0, 2147483647, 1), pixel(-1, 0)),
    \+ touches(line(-2147483648, 0, 2147483647, 1), pixel(0, 0)).

% Pixels past the whole numbers don't count: this rect has no right edge,
% and the sprite's only lit pixel is past the end, so it has no pixels.
test(end_of_the_whole_numbers) :-
    \+ touches(rect(2147483640, 0, 100, 3), pixel(2147483647, 1)),
    touches(fill(2147483640, 0, 100, 3), pixel(2147483647, 1)),
    touches(disc(2147483647, 0, 5), fill(2147483647, -1, 1, 3)),
    \+ touches(rect(2147483640, -5, 9, 20), circle(2147483647, 1, 1)),
    onscreen(sprite([`.#`], 2147483647, 0)).

% offscreen: no pixel on the screen. Partly on is neither on nor off; a
% shape with no pixels is both.
test(offscreen) :-
    offscreen(fill(128, 0, 5, 5)), offscreen(pixel(-1, 63)), offscreen(line(-5, -1, 200, -1)),
    \+ offscreen(fill(127, 0, 5, 5)), \+ onscreen(fill(127, 0, 5, 5)),
    \+ offscreen(circle(64, 32, 10)).
% A circle's outline can go round the screen without a pixel on it.
test(offscreen_circle_around_the_screen) :-
    offscreen(circle(64, 32, 200)), \+ offscreen(disc(64, 32, 200)).
% Only a sprite's lit pixels count: an unlit one on the screen doesn't.
test(offscreen_sprite) :-
    offscreen(sprite([`#.`], -1, 0)),
    \+ offscreen(sprite([`.#`], -1, 0)),
    \+ offscreen(sprite([`#.`], 127, 0)).
test(empty_shapes) :-
    offscreen(fill(10, 10, 0, 5)), offscreen(disc(3, 3, -1)),
    onscreen(fill(500, 500, 0, 5)), onscreen(circle(1000, 0, -1)),
    \+ touches(fill(0, 0, 0, 5), fill(0, 0, 5, 5)),
    \+ touches(disc(3, 3, -1), disc(3, 3, 5)).

:- end_tests(shapes).
