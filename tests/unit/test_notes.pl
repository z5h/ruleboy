:- use_module('../../compiler/notes').
:- use_module(library(plunit)).

:- begin_tests(notes).

% Spec, Sounds: Hz = 440 x 2^((n - 9) / 12) rounded, n semitones above
% middle C; octave 0 starts at middle C, and no octave means 0.
test(middle_octave) :-
    note_hz('C', 262), note_hz('C0', 262), note_hz('A', 440), note_hz('B', 494).
test(sharps_and_flats) :-
    note_hz('C#', 277), note_hz('Db', 277), note_hz('C#1', 554),
    note_hz('Bb-1', 233), note_hz('Cb', 247), note_hz('B#', 523).
test(octaves) :-
    note_hz('A1', 880), note_hz('A-1', 220), note_hz('C-4', 16),
    note_hz('B6', 31609).
test(not_notes, [fail]) :- note_hz('H', _).
test(not_notes2, [fail]) :- note_hz('c', _).
test(not_notes3, [fail]) :- note_hz('C#x', _).
test(not_notes4, [fail]) :- note_hz('C-', _).
test(not_notes5, [fail]) :- note_hz('C##', _).

test(note_tones) :-
    note_tones('A', 100, R), R == ok([440-100]).
test(rest) :-
    note_tones('-', 50, R), R == ok([0-50]).
% The Arduboy's tones go from 16 Hz to 32767 Hz.
test(range_ends) :-
    note_tones('C-4', 10, ok(_)), note_tones('B6', 10, ok(_)),
    note_tones('Cb-4', 10, R1), R1 == error(note_range, ['Cb-4']),
    note_tones('C7', 10, R2), R2 == error(note_range, ['C7']).
test(bad_note) :-
    note_tones('H#', 10, R), R == error(bad_note, ['H#']).

% A drum is its burst, then a rest for the rest of the time; cut short
% if the time is shorter than the burst. Every drum lasts exactly Ms.
test(drum_padded) :-
    note_tones(kick, 100, ok(Ts)),
    last(Ts, 0-80), length(Ts, 11).
test(drum_cut_short) :-
    note_tones(kick, 5, ok(Ts)), Ts == [150-2, 130-2, 112-1].
test(no_snare) :-
    note_tones(snare, 10, R), R == error(bad_note, [snare]).
test(drum_zero) :-
    note_tones(hat, 0, ok(Ts)), Ts == [].
test(drums_last_their_time) :-
    forall(( member(D, [kick, hat]), member(Ms, [1, 5, 20, 33, 500]) ),
           ( note_tones(D, Ms, ok(Ts)), sum_ms(Ts, Ms) )).

:- end_tests(notes).

sum_ms(Ts, Ms) :- foldl(add_ms, Ts, 0, Ms).
add_ms(_-D, S0, S) :- S is S0 + D.
