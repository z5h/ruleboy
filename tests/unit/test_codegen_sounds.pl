% Sound arrays in the generated C (compiler/codegen.pl).

:- use_module('../../compiler/lexer').
:- use_module('../../compiler/parser').
:- use_module('../../compiler/resolve').
:- use_module('../../compiler/check').
:- use_module('../../compiler/ir').
:- use_module('../../compiler/codegen').
:- use_module(library(plunit)).

:- begin_tests(codegen_sounds).

sketch(Src, Text) :-
    string_codes(Src, Cs),
    tokenize_codes(Cs, Toks),
    parse_tokens(Toks, Prog),
    resolve(Prog, Syms, []),
    check(Prog, Syms, Checked, Msgs),
    \+ memberchk(msg(error, _, _, _), Msgs),
    program_ir(Checked, IR),
    once(generate(IR, 't.rboy', Text)).

program("phases p.\nstate s cap 1.\nstart: go.\n  -go => s.\np:\n  -s => sound(bip).\n").

% A 0 ms tone lasts no time (spec, Sounds). ArduboyTones would play it
% forever, so it is left out of the array; a drum given 0 ms is nothing.
test(zero_ms_tones_left_out) :-
    program(P),
    string_concat(P, "sound bip = [440:0, 0:0, 'kick':0, 'A':20, 300:0].\n", Src),
    sketch(Src, Text),
    once(sub_string(Text, _, _, _, "snd_bip[] PROGMEM __attribute__((unused)) = { 440, 20, RB_TONES_END };")).

% Drums are bursts of tones, then a rest to fill the note's time.
test(drum_then_rest) :-
    program(P),
    string_concat(P, "sound bip = ['hat':12].\n", Src),
    sketch(Src, Text),
    once(sub_string(Text, _, _, _, "= { 7100, 1, 9300, 1, 5600, 1, 8400, 1, 6200, 1, 9900, 1, 5100, 1, 7800, 1, 8900, 1, 6600, 1, 0, 2, RB_TONES_END };")).

:- end_tests(codegen_sounds).
