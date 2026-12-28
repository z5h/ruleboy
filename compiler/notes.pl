/*  Notes and drums: what a quoted pitch in a sound means, as tones.

    Spec: docs/spec.md, "Declarations: Sounds".

    note_tones(+Text, +Ms, -Result): Result is ok(Tones), with Tones a
    list of Hz-Ms pairs lasting Ms in all, or error(Code, Args).

      'C', 'C#1', 'Db-2'  a note: letter A to G, then # (sharp) or b (flat)
                          if wanted, then the octave if not 0, which may be
                          negative. Octave 0 runs from middle C up to the
                          B above it.
      '-'                 a rest: silence.
      'kick', 'snare', 'hat'
                          a drum: a short burst of tones (the Arduboy's
                          speaker plays one square wave at a time, so a
                          drum is a quick pitch sweep or a spray of high
                          pitches), then silence for the rest of Ms.

    Pure: the same text always gives the same tones.
*/

:- module(notes,
          [ note_tones/3,           % +Text, +Ms, -Result
            note_hz/2               % +Text, -Hz
          ]).

:- use_module(library(lists)).

note_tones('-', Ms, ok([0-Ms])) :- !.
note_tones(Text, Ms, ok(Tones)) :-
    drum(Text, Burst), !,
    fit(Burst, Ms, Tones).
note_tones(Text, Ms, Result) :-
    (   note_hz(Text, Hz)
    ->  (   Hz >= 16, Hz =< 32767
        ->  Result = ok([Hz-Ms])
        ;   Result = error(note_range, [Text])
        )
    ;   Result = error(bad_note, [Text])
    ).

%!  note_hz(+Text, -Hz) is semidet.
%
%   The pitch of a note, 440 x 2^((n - 9) / 12) Hz rounded to the nearest
%   whole number, where n is the number of semitones above middle C:
%   12 x octave, plus 0 2 4 5 7 9 11 for C D E F G A B, plus 1 for # or
%   -1 for b. Fails if Text is not a note.

note_hz(Text, Hz) :-
    atom_codes(Text, [L|Cs]),
    letter(L, S0),
    accidental(Cs, A, Cs1),
    octave(Cs1, O),
    N is 12 * O + S0 + A,
    Hz is round(440 * 2 ** ((N - 9) / 12)).

letter(0'C, 0).
letter(0'D, 2).
letter(0'E, 4).
letter(0'F, 5).
letter(0'G, 7).
letter(0'A, 9).
letter(0'B, 11).

accidental([0'#|Cs], 1, Cs) :- !.
accidental([0'b|Cs], -1, Cs) :- !.
accidental(Cs, 0, Cs).

octave([], 0) :- !.
octave([0'-|Ds], O) :- !, digits(Ds, V), O is -V.
octave(Ds, O) :- digits(Ds, O).

digits(Ds, V) :-
    Ds \== [],
    maplist(digit, Ds),
    number_codes(V, Ds).

digit(D) :- D >= 0'0, D =< 0'9.

%   The drums' bursts of tones, Hz-Ms.
drum(kick,  [150-2, 130-2, 112-2, 96-2, 82-2, 70-2, 60-2, 52-2, 45-2, 40-2]).
drum(snare, [200-3, 3100-2, 1700-2, 4800-2, 2300-2, 5600-2, 1500-2, 3900-2,
             2700-2, 5200-2, 1900-2, 4300-2, 3400-2, 2100-2, 4700-2, 1600-2]).
drum(hat,   [7100-1, 9300-1, 5600-1, 8400-1, 6200-1, 9900-1, 5100-1, 7800-1,
             8900-1, 6600-1]).

%   fit(+Burst, +Ms, -Tones): the burst cut to Ms, then a rest for what
%   is left of Ms.
fit(_, 0, []) :- !.
fit([], Ms, [0-Ms]) :- !.
fit([Hz-D|Bs], Ms, [Hz-D1|Ts]) :-
    D1 is min(D, Ms),
    Ms1 is Ms - D1,
    fit(Bs, Ms1, Ts).
