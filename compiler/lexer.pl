/*  Lexer: characters -> tokens with positions.

    Spec: docs/spec.md, "Lexical structure".

    Tokens are tok(Kind, Value, pos(Line, Col)), with Line and Col counted
    from 1 and Col counted in characters. Kinds:

      name    Value is an atom           player, tile
      var     Value is an atom           'X', 'GX'
      anon    Value is '_'               _
      int     Value is an integer        42, 0x2A, 0b101010
      char    Value is a one-char atom   '#'
      note    Value is an atom of two or more chars, in single quotes:
              a note or drum in a sound     'C#1', 'kick'
      string  Value is a string          "Score"
      kw      Value is the keyword atom  state, phase, not
      punct   Value is the symbol atom   '=>', '..', '('
      eof     Value is eof

    Lexical errors throw rb_error(msg(error, Code, Pos, Args)).
*/

:- module(lexer,
          [ tokenize_file/2,        % +File, -Tokens
            tokenize_codes/2,       % +Codes, -Tokens
            token_spans/2,          % +Codes, -Spans
            keyword/1               % ?Atom
          ]).

tokenize_file(File, Tokens) :-
    read_file_to_codes(File, Codes, [encoding(utf8)]),
    tokenize_codes(Codes, Tokens).

tokenize_codes(Codes, Tokens) :-
    lex(Codes, 1, 1, Tokens).

%!  token_spans(+Codes, -Spans)
%
%   Every token and comment with its extent, in source order, for
%   highlighting (and later a formatter or language server). Spans are
%   span(Token, Length) with Token as in tokenize_codes/2 (no eof), or
%   span(comment, pos(L, C), Length). A token never spans lines. Lexical
%   errors throw as in tokenize_codes/2.
token_spans(Codes, Spans) :-
    spans(Codes, 1, 1, Spans).

spans([], _, _, []) :- !.
spans([0'\n|Cs], L, _, Ss) :- !,
    L1 is L + 1,
    spans(Cs, L1, 1, Ss).
spans([X|Cs], L, C, Ss) :-
    blank(X), !,
    C1 is C + 1,
    spans(Cs, L, C1, Ss).
spans([0'#|Cs], L, C, [span(comment, pos(L, C), N)|Ss]) :- !,
    skip_comment(Cs, Rest, 1, N),
    C1 is C + N,
    spans(Rest, L, C1, Ss).
spans(Cs, L, C, [span(T, N)|Ss]) :-
    token(Cs, pos(L, C), T, Rest, N),
    C1 is C + N,
    spans(Rest, L, C1, Ss).

%!  lex(+Codes, +Line, +Col, -Tokens)

lex([], L, C, [tok(eof, eof, pos(L, C))]) :- !.
lex([0'\n|Cs], L, _, Ts) :- !,
    L1 is L + 1,
    lex(Cs, L1, 1, Ts).
lex([X|Cs], L, C, Ts) :-
    blank(X), !,
    C1 is C + 1,
    lex(Cs, L, C1, Ts).
lex([0'#|Cs], L, C, Ts) :- !,
    skip_comment(Cs, Rest, 1, N),
    C1 is C + N,
    lex(Rest, L, C1, Ts).
lex(Cs, L, C, [T|Ts]) :-
    Pos = pos(L, C),
    token(Cs, Pos, T, Rest, N),
    C1 is C + N,
    lex(Rest, L, C1, Ts).

blank(0' ).
blank(0'\t).
blank(0'\r).

skip_comment([], [], N, N).
skip_comment([0'\n|Cs], [0'\n|Cs], N, N) :- !.
skip_comment([_|Cs], Rest, N0, N) :-
    N1 is N0 + 1,
    skip_comment(Cs, Rest, N1, N).

%!  token(+Codes, +Pos, -Token, -Rest, -Length)

token([X|Cs], Pos, T, Rest, N) :-
    lower(X), !,
    ident_chars(Cs, Ys, Rest),
    atom_codes(A, [X|Ys]),
    length([X|Ys], N),
    (   keyword(A)
    ->  T = tok(kw, A, Pos)
    ;   T = tok(name, A, Pos)
    ).
token([X|Cs], Pos, tok(var, A, Pos), Rest, N) :-
    upper(X), !,
    ident_chars(Cs, Ys, Rest),
    atom_codes(A, [X|Ys]),
    length([X|Ys], N).
token([0'_|Cs], Pos, T, Rest, N) :- !,
    ident_chars(Cs, Ys, Rest),
    (   Ys == []
    ->  T = tok(anon, '_', Pos),
        N = 1
    ;   atom_codes(A, [0'_|Ys]),
        lex_error(underscore_name, [A], Pos)
    ).
token([X|Cs], Pos, tok(int, V, Pos), Rest, N) :-
    digit(X), !,
    ident_chars(Cs, Ys, Rest),
    Run = [X|Ys],
    length(Run, N),
    (   number_value(Run, V)
    ->  true
    ;   atom_codes(A, Run),
        lex_error(bad_number, [A], Pos)
    ).
token([0''|Cs], Pos, tok(Kind, A, Pos), Rest, N) :- !,
    (   quoted_body(Cs, 0'', Body, Rest)
    ->  true
    ;   lex_error(bad_char_literal, [], Pos)
    ),
    decode_quoted(0'', Body, Pos, A),
    atom_length(A, Len),
    (   Len =:= 1 -> Kind = char
    ;   Len > 1 -> Kind = note
    ;   lex_error(bad_char_literal, [], Pos)
    ),
    length(Body, N0),
    N is N0 + 2.
token([0'"|Cs], Pos, tok(string, S, Pos), Rest, N) :- !,
    (   quoted_body(Cs, 0'", Body, Rest)
    ->  true
    ;   lex_error(unterminated_string, [], Pos)
    ),
    decode_quoted(0'", Body, Pos, S),
    length(Body, N0),
    N is N0 + 2.
token(Cs, Pos, tok(punct, P, Pos), Rest, N) :-
    punct(P),
    atom_codes(P, PCs),
    append(PCs, Rest, Cs), !,
    length(PCs, N).
token([X|_], Pos, _, _, _) :-
    lex_error(bad_char, [X], Pos).

%!  quoted_body(+Codes, +Quote, -Body, -Rest) is semidet.
%
%   Finds the end of quoted text, using Prolog's rules: a doubled quote or
%   a backslash escape does not end it. Body is the raw text between the
%   quotes, still escaped. Fails if the text is not closed on this line.
%   Escapes are decoded afterwards by decode_quoted/4.

quoted_body([Q, Q|Cs], Q, [Q, Q|Body], Rest) :- !,
    quoted_body(Cs, Q, Body, Rest).
quoted_body([Q|Rest], Q, [], Rest) :- !.
quoted_body([0'\\, E|Cs], Q, [0'\\, E|Body], Rest) :-
    E \== 0'\n, !,
    (   E == 0'x
    ->  numeric_escape(Cs, hex, Body, Body1, Cs1)
    ;   between(0'0, 0'7, E)
    ->  numeric_escape(Cs, oct, Body, Body1, Cs1)
    ;   Body = Body1, Cs1 = Cs
    ),
    quoted_body(Cs1, Q, Body1, Rest).
quoted_body([X|Cs], Q, [X|Body], Rest) :-
    X \== 0'\n, X \== 0'\\,
    quoted_body(Cs, Q, Body, Rest).

%   `\x41\` and `\101\`: digits, then an optional closing backslash.
numeric_escape(Cs, Base, Body, Tail, Rest) :-
    escape_digits(Cs, Base, Body, Body1, Cs1),
    (   Cs1 = [0'\\|Cs2]
    ->  Body1 = [0'\\|Tail], Rest = Cs2
    ;   Body1 = Tail, Rest = Cs1
    ).

escape_digits([D|Cs], Base, [D|Body], Tail, Rest) :-
    escape_digit(Base, D), !,
    escape_digits(Cs, Base, Body, Tail, Rest).
escape_digits(Cs, _, Tail, Tail, Cs).

escape_digit(oct, D) :- between(0'0, 0'7, D).
escape_digit(hex, D) :- code_type(D, xdigit(_)).

%!  decode_quoted(+Quote, +Body, +Pos, -Value)
%
%   Decodes escapes exactly as SWI-Prolog does for quoted text: strings
%   become strings, characters become atoms. A bad escape is reported at
%   its backslash.

decode_quoted(Q, Body, pos(L, C), Value) :-
    append([[Q], Body, [Q]], Raw),
    string_codes(RawS, Raw),
    catch(term_string(Value, RawS, [double_quotes(string)]),
          error(syntax_error(Why), Ctx),
          bad_escape(Why, Ctx, Body, L, C)).

bad_escape(Why, Ctx, Body, L, C) :-
    (   Ctx = string(_, Off), integer(Off)
    ->  Col is C + Off
    ;   Col = C
    ),
    (   Why = undefined_char_escape(E)
    ->  format(atom(Esc), "\\~w", [E])
    ;   atom_codes(Esc, Body)
    ),
    lex_error(bad_escape, [Esc], pos(L, Col)).

ident_chars([X|Cs], [X|Ys], Rest) :-
    ident(X), !,
    ident_chars(Cs, Ys, Rest).
ident_chars(Cs, [], Cs).

%!  number_value(+Run, -Value) is semidet.
%
%   Run is a maximal run of identifier characters starting with a digit.

number_value([0'0, 0'x|Ds], V) :- !,
    Ds \== [],
    foldl(hex_digit, Ds, 0, V).
number_value([0'0, 0'b|Ds], V) :- !,
    Ds \== [],
    foldl(bin_digit, Ds, 0, V).
number_value(Ds, V) :-
    foldl(dec_digit, Ds, 0, V).

dec_digit(D, V0, V) :- digit(D), V is V0 * 10 + D - 0'0.
bin_digit(D, V0, V) :- (D == 0'0 ; D == 0'1), V is V0 * 2 + D - 0'0.
hex_digit(D, V0, V) :-
    (   digit(D)            -> X is D - 0'0
    ;   between(0'a, 0'f, D) -> X is D - 0'a + 10
    ;   between(0'A, 0'F, D) -> X is D - 0'A + 10
    ),
    V is V0 * 16 + X.

% Identifiers and keywords are ASCII only.
lower(X) :- between(0'a, 0'z, X).
upper(X) :- between(0'A, 0'Z, X).
digit(X) :- between(0'0, 0'9, X).
ident(X) :- ( lower(X) ; upper(X) ; digit(X) ; X == 0'_ ), !.

%   Longest symbols first, so that "=>" is not read as "=" then ">".
punct('=>').
punct('->').
punct('..').
punct('==').
punct('!=').
punct('<=').
punct('>=').
punct(P) :-
    member(P, ['|', '@', ',', '.', ':', '=', '(', ')', '{', '}', '[', ']',
               '+', '-', '*', '/', '%', '<', '>']).

%   `key` is not reserved: it is an ordinary name, which the parser reads
%   as the key option only after a fact declaration's fields (spec,
%   Lexical structure).
keyword(K) :-
    memberchk(K, [ all, art, bool, cap, const, count, enum, false,
                   fps, grid, list, not, or,
                   phases, sound, sprite, state, true ]).

lex_error(Code, Args, Pos) :-
    throw(rb_error(msg(error, Code, Pos, Args))).
