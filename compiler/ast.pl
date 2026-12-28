/*  AST term definitions and accessors.

    Every node carries its source position pos(Line, Col) as its last
    argument. Produced by parser.pl.

    program(Decls)

    Declarations
      const(Name, Expr, Pos)
      enum(Name, Values, Pos)                     Values: list of atoms
      fact_type(state, Name, Fields, Opts, Pos)
                                                  Opts: cap(N) | cap(name(C, P))
                                                    | key(Names), Names not empty
        field(Name, Type, Pos)                    Type: bool | sprite | sound
                                                    | range(Lo, Hi) | enum(E)
                                                  Lo, Hi: int(N, P) | name(C, P)
                                                    | neg(name(C, P), P);
                                                  resolve evaluates constants
      sprite(Name, Frames, Pos)                   Frames: list of row lists.
                                                  The parser emits one frame per
                                                  declaration; resolve merges
                                                  consecutive frames.
        row(String, Pos)
      sound(Name, Notes, Pos)
        note(Pitch, Ms, Pos)                      Pitch: Hz | pitch(Text), Text
                                                  a note or drum ('C#1', 'kick')
      fps(N, Pos)
      phases(Names, Pos)
      phase_block(Phase, Flags, Rules, Pos)
        flag(Name, Pos)
      rule(Name, Phase, Heads, Guard, Body, Pos)  Also a top-level declaration,
                                                  with Phase = none, when it is
                                                  outside any phase block.
                                                  Name: atom | none
                                                  Guard: list of expressions
                                                  (a group; [] means true)
                                                  Body: list of body items
                                                  ([] = true or empty)
        head(Removed, Type, Args, Pos)            Removed: true | false
                                                  Args: var | anon | int | bool | name
        all(Types, Pos)                           the head -all{T, ...}

    Body items
      call(F, Args, Pos)           insertion or action; resolve decides which
      grid(Legend, Rows, Pos)      Rows: list of row(String, Pos)
      list(Legend, Rows, Pos)      one row, unless the checker reports more
        legend(Char, Type, Pos)    Char: one-character atom

    Expressions
      int(N, Pos)  bool(B, Pos)  var(V, Pos)  anon(Pos)  name(N, Pos)
      str(S, Pos)                  only valid as the text of `text`
      bin(Op, A, B, Pos)           Op: or == != < <= > >= + - * / %
      neg(E, Pos)  not(E, Pos)
      call(F, Args, Pos)           function, query, insertion or action;
                                   resolve decides which
      count(Group, Pos)            Group: list of expressions
      group(Conds, Pos)            a parenthesized comma list
      let(Var, Expr, Pos)          `Var = Expr`, only as a condition of a
                                   group (guard, parentheses, count)
*/

:- module(ast,
          [ node_pos/2,             % +Node, -Pos
            strip_pos/2,            % +Term, -Stripped
            write_program/3         % +Stream, +Program, +Options
          ]).

:- use_module(library(option)).

%!  node_pos(+Node, -Pos) is semidet.
%
%   The position of an AST node: its last argument.

node_pos(Node, Pos) :-
    compound(Node),
    compound_name_arity(Node, _, A),
    A > 0,
    arg(A, Node, Pos),
    Pos = pos(_, _).

%!  strip_pos(+Term, -Stripped)
%
%   Removes every pos(_, _) argument, for readable golden output.

strip_pos(T, T) :-
    \+ compound(T), !.
strip_pos(T, S) :-
    is_list(T), !,
    maplist(strip_pos, T, S).
strip_pos(T, S) :-
    T =.. [F|As],
    exclude(is_pos, As, As1),
    maplist(strip_pos, As1, As2),
    S =.. [F|As2].

is_pos(P) :- compound(P), P = pos(_, _).

%!  write_program(+Stream, +Program, +Options)
%
%   One declaration per line; each rule of a phase block on its own line,
%   after a header line with the phase and its flags.
%   Options: pos(true) keeps positions (default false).

write_program(Out, program(Decls), Options) :-
    (   option(pos(true), Options)
    ->  Ds = Decls
    ;   strip_pos(Decls, Ds)
    ),
    forall(member(D, Ds), write_decl(Out, D)).

write_decl(Out, D) :-
    D =.. [phase_block, Phase, Flags, Rules | Rest], !,
    format(Out, "phase_block(~q, ", [Phase]),
    write_t(Out, Flags),
    forall(member(R, Rest), (write(Out, ', '), write_t(Out, R))),
    format(Out, "):~n", []),
    forall(member(R, Rules),
           ( write(Out, "  "), write_t(Out, R), nl(Out) )).
write_decl(Out, D) :-
    write_t(Out, D),
    nl(Out).

write_t(Out, T) :-
    write_term(Out, T, [quoted(true), spacing(next_argument)]).
