/*  All user-facing message texts.

    A message is msg(Severity, Code, Pos, Args), with Severity error or
    warning and Pos either pos(Line, Col) or none. Each text is one plain
    sentence a child can act on. Code is printed with backticks.

    Printed form:  file.rboy:12:31: `Z` is used here, but no head gives it a value.
*/

:- module(messages,
          [ msg_line/3,             % +File, +Msg, -String
            print_msgs/3            % +Stream, +File, +Msgs
          ]).

print_msgs(Out, File, Msgs) :-
    forall(member(M, Msgs),
           ( msg_line(File, M, Line),
             format(Out, "~s~n", [Line]) )).

msg_line(File, msg(Sev, Code, Pos, Args), Line) :-
    msg_text(Code, Args, Text),
    severity_prefix(Sev, Prefix),
    (   Pos = pos(L, C)
    ->  format(string(Line), "~w:~d:~d: ~w~w", [File, L, C, Prefix, Text])
    ;   format(string(Line), "~w: ~w~w", [File, Prefix, Text])
    ).

severity_prefix(error, "").
severity_prefix(warning, "warning: ").

msg_text(Code, Args, Text) :-
    (   phrase(message(Code, Args), Parts)
    ->  maplist(part_string, Parts, Strings),
        atomics_to_string(Strings, Text)
    ;   format(string(Text), "Internal error: no message for ~q.", [Code-Args])
    ).

part_string(Fmt-Args, S) :- format(string(S), Fmt, Args).

%!  message(+Code, +Args)// is semidet.

% ---- files

message(file_not_found, []) -->
    [ "I can't find this file."-[] ].

% ---- lexical errors

message(bad_char, [Code]) -->
    { show_code(Code, S) },
    [ "The character ~w can't be used in a Ruleboy program."-[S] ].
message(unterminated_string, []) -->
    [ "This string has no closing `\"`; end it on the same line."-[] ].
message(bad_escape, [Esc]) -->
    [ "`~w` is not an escape Ruleboy knows; write `\\\\` for a backslash."-[Esc] ].
message(bad_number, [Text]) -->
    [ "`~w` is not a number; numbers look like `42`, `0x2A` or `0b101010`."-[Text] ].
message(underscore_name, [Text]) -->
    [ "`~w` can't start with `_`: names start with a small letter, variables with a capital letter, and `_` stands alone."-[Text] ].
message(bad_char_literal, []) -->
    [ "A character is one symbol between single quotes, like `'#'` or `'\\''`."-[] ].

% ---- syntax errors

message(expected, [punct('.'), Found]) --> !,
    { describe_token(Found, F) },
    [ "There should be a `.` before ~w, to end the rule or declaration before it."-[F] ].
message(expected, [What, Found]) -->
    { describe_expected(What, W),
      describe_token(Found, F) },
    [ "Here I expected ~w, but found ~w."-[W, F] ].
message(chained_comparison, []) -->
    [ "Comparisons can't be chained; write `A < B and B < C` instead."-[] ].
message(head_arith, [Op]) -->
    [ "A head can't do arithmetic like `~w`; use a new variable here and compare it in the guard, like `Z == X + 1`."-[Op] ].
message(bound_arith, [Op]) -->
    [ "A range can't do arithmetic like `~w`; make a constant with `const` and use its name here."-[Op] ].
message(head_call,[Name]) -->
    [ "A head can't contain `~w(...)`; use a new variable here and compare it in the guard."-[Name] ].
message(anon_not_arg, []) -->
    [ "`_` can only stand for an argument of a fact, like `coin(_, Y)`."-[] ].

%!  describe_expected(+What, -Text)

describe_expected(punct(P), T)  :- format(string(T), "`~w`", [P]).
describe_expected(kw(K), T)     :- format(string(T), "`~w`", [K]).
describe_expected(name, "a name").
describe_expected(int, "a whole number").
describe_expected(string, "a string in double quotes").
describe_expected(char, "a character in single quotes, like `'#'`").
describe_expected(type, "a type, such as `u8`, `bool` or `0..15`").
describe_expected(bound, "a whole number or a constant").
describe_expected(head,"a fact, such as `player(X, Y)`").
describe_expected(head_arg, "a variable, a number or a name").
describe_expected(expr, "a value or a condition").
describe_expected(body_item, "a fact to add or an action, such as `draw(...)`").
describe_expected(item, "a declaration, such as `state`, `phase` or `init`").
describe_expected(init_entry, "a fact, such as `score(0)`, or `load(...)`").

%!  describe_token(+Token, -Text)

describe_token(tok(eof, _, _), "the end of the file") :- !.
describe_token(tok(string, _, _), "a string") :- !.
describe_token(tok(char, C, _), T) :- !, format(string(T), "`'~w'`", [C]).
describe_token(tok(_, V, _), T) :- format(string(T), "`~w`", [V]).

show_code(Code, S) :-
    (   Code > 32, Code \== 0'`, Code \== 127
    ->  format(string(S), "`~c`", [Code])
    ;   format(string(S), "with code ~d", [Code])
    ).
