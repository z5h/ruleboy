% Assets in the generated C (compiler/codegen.pl): sound arrays and the font.

:- use_module('../../compiler/lexer').
:- use_module('../../compiler/parser').
:- use_module('../../compiler/resolve').
:- use_module('../../compiler/check').
:- use_module('../../compiler/ir').
:- use_module('../../compiler/codegen').
:- use_module('../../compiler/embedded').
:- use_module(library(plunit)).

:- begin_tests(codegen_assets).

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

% The font holds only the characters the game prints: the bytes of its
% `text` strings but '\n', plus '0'-'9' and '-' for `number`, ascending,
% each with Arduboy2's 5 bytes.
test(only_the_glyphs_used) :-
    sketch("phases p.\nstate s cap 1.\nstart: go.\n  -go => s.\np:\n  s => text(0, 0, \"Hi\\nhi\"), number(0, 8, 1).\n",
           Text),
    once(sub_string(Text, _, _, _,
         "rb_glyph_codes[] PROGMEM = { 45, 48, 49, 50, 51, 52, 53, 54, 55, 56, 57, 72, 104, 105 };")),
    once(sub_string(Text, _, _, _, "rb_glyph_count = 14;")),
    arduboy2(ok(Font, _)),
    glyph(Font, 0'H, GH), glyph(Font, 0'-, GM),
    atomic_list_concat(GM, ', ', SM), atomic_list_concat(GH, ', ', SH),
    format(string(Start), "rb_glyphs[] PROGMEM = { ~w, ", [SM]),
    once(sub_string(Text, _, _, _, Start)),
    once(sub_string(Text, _, _, _, SH)).

% A game that prints nothing carries no glyphs.
test(no_glyphs_without_text) :-
    program(P),
    string_concat(P, "sound bip = [440:10].\n", Src),
    sketch(Src, Text),
    once(sub_string(Text, _, _, _, "rb_glyph_count = 0;")).

glyph(Font, C, G) :- I is C * 5, length(G, 5), length(Pre, I), append(Pre, Rest, Font), append(G, _, Rest).

:- end_tests(codegen_assets).
