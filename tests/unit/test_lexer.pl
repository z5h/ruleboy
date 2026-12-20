:- use_module('../../compiler/lexer').
:- use_module(library(plunit)).

:- begin_tests(lexer).

toks(Text, Toks) :-
    string_codes(Text, Cs),
    tokenize_codes(Cs, Toks).

kinds_values(Text, KVs) :-
    toks(Text, Toks),
    findall(K-V, (member(tok(K, V, _), Toks), K \== eof), KVs).

lex_error(Text, Code, Pos) :-
    string_codes(Text, Cs),
    catch(( tokenize_codes(Cs, _), fail ),
          rb_error(msg(error, Code, Pos, _)),
          true).

test(names_vars_keywords) :-
    kinds_values("player X _ state sound i8 u16 wall_2 GX",
                 [ name-player, var-'X', anon-'_', kw-state, kw-sound,
                   kw-i8, kw-u16, name-wall_2, var-'GX' ]).

test(integers) :-
    kinds_values("42 0x2A 0b101010 0xff 0", KVs),
    KVs == [int-42, int-42, int-42, int-255, int-0].

test(minus_is_an_operator) :-
    kinds_values("-5", [punct-'-', int-5]).

test(longest_punct) :-
    kinds_values("=> -> .. == != <= >= = < >",
                 [ punct-'=>', punct-'->', punct-'..', punct-'==',
                   punct-'!=', punct-'<=', punct-'>=', punct-'=',
                   punct-'<', punct-'>' ]).

test(range_is_not_a_decimal) :-
    kinds_values("0..15.", [int-0, punct-'..', int-15, punct-'.']).

test(strings_and_escapes) :-
    kinds_values("\"a\\\"b\\\\c\"", [string-S]),
    S == "a\"b\\c".

test(chars) :-
    kinds_values("'#' '\\'' '''' ' ' '\\n' '\\x41\\' '|'",
                 [ char-'#', char-'\'', char-'\'', char-' ', char-'\n',
                   char-'A', char-'|' ]).

test(prolog_string_escapes) :-
    kinds_values("\"a\\nb\" \"\\x41\\\\101\\\" \"q\"\"q\" \"\\u00e9\\t\"", KVs),
    KVs == [string-"a\nb", string-"AA", string-"q\"q", string-"\u00e9\t"].

test(position_after_escapes) :-
    toks("\"\\x41\\\" x", [_, tok(name, x, P), _]),
    P == pos(1, 9).

test(comments_dropped) :-
    kinds_values("a # comment ( \" \nb", [name-a, name-b]).

test(positions) :-
    toks("ab\n  X(\t1", Toks),
    Toks == [ tok(name, ab, pos(1, 1)),
              tok(var, 'X', pos(2, 3)),
              tok(punct, '(', pos(2, 4)),
              tok(int, 1, pos(2, 6)),
              tok(eof, eof, pos(2, 7)) ].

test(position_after_string) :-
    toks("\"a\\\\b\" x", [_, tok(name, x, P), _]),
    P == pos(1, 8).

test(err_bad_char) :- lex_error("a $", bad_char, pos(1, 3)).
test(err_unterminated_string) :- lex_error("x \"abc\ny\"", unterminated_string, pos(1, 3)).
test(err_string_at_eof) :- lex_error("\"abc", unterminated_string, pos(1, 1)).
test(err_bad_escape) :- lex_error("x \"ab\\qc\"", bad_escape, pos(1, 6)).
test(err_bad_char_escape) :- lex_error("'\\q'", bad_escape, pos(1, 2)).
test(err_newline_continuation) :- lex_error("\"ab\\\ncd\"", unterminated_string, pos(1, 1)).
test(err_two_chars) :- lex_error("'ab'", bad_char_literal, pos(1, 1)).
test(err_empty_char) :- lex_error("''", bad_char_literal, pos(1, 1)).
test(err_old_quote_char) :- lex_error("'''", bad_char_literal, pos(1, 1)).
test(err_bad_number) :- lex_error("  12ab", bad_number, pos(1, 3)).
test(err_hex_without_digits) :- lex_error("0x", bad_number, pos(1, 1)).
test(err_bad_binary) :- lex_error("0b102", bad_number, pos(1, 1)).
test(err_underscore_name) :- lex_error("_x", underscore_name, pos(1, 1)).
test(err_char_literal) :- lex_error("'ab'", bad_char_literal, pos(1, 1)).
test(err_non_ascii_name) :- lex_error("caf\u00e9", bad_char, pos(1, 4)).

:- end_tests(lexer).
