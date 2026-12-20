/*  Resolve: the symbol table and the declaration checks.

    Spec: docs/spec.md, "Declarations", "Built-ins" and "Static checks".

    resolve(+Program, -Syms, -Msgs) builds the symbol table and reports the
    errors that concern declarations alone: names declared twice, built-in
    names, constants, enums, fact types, fps, phases, sprites, sounds and
    maps. Rules and init are checked by check.pl.

    Syms = syms(Table, EnumValues, Fps, Phases)
      Table       assoc Name -> Sym (built-ins and user declarations;
                  phases and rule names are not values, so they are not here)
      EnumValues  assoc Value -> list of enum names that have the value
      Fps         integer
      Phases      list of phase names, in order

    Sym is one of
      fact(Kind, Fields, Cap, Key, Keep, System, Storage, Pos)
          Kind: state | event; Fields: [field(Name, Type)]; Cap: integer;
          Key: list of field names or none; Keep, System: true | false;
          Storage: set(Domain) | pool (layout.pl)
      enum(Values, Pos)
      const(Value, Pos)
      sprite(Frames, Width, Height, Pos)     Frames: list of lists of strings
      sound(Notes, Pos)                      Notes: [Hz-Ms]
      map(Legend, Rows, Pos)                 Legend: [Char-Type]; Rows: strings
      value(Name)                            frame, width, height
      function(Arity)
      action(ArgTypes)

    Field types after resolution: i8 | u8 | i16 | u16 | bool | sprite | sound
    | range(Lo, Hi) with integer bounds | enum(E) | error (already reported).
*/

:- module(resolve,
          [ resolve/3,              % +Program, -Syms, -Msgs
            sym/3,                  % +Syms, +Name, -Sym
            value_enums/3,          % +Syms, +Value, -Enums
            enum_values/3,          % +Syms, +Enum, -Values
            syms_phases/2,          % +Syms, -Phases
            syms_fps/2,             % +Syms, -Fps
            syms_table/2,           % +Syms, -Pairs
            field_category/2,       % +FieldType, -Category
            int_type_range/3,       % +FieldType, -Lo, -Hi
            sym_kind/2,             % +Sym, -KindName
            field_domain_size/3     % +Syms, +FieldType, -Size
          ]).

:- use_module(library(assoc)).
:- use_module(library(apply)).
:- use_module(library(lists)).
:- use_module(library(pairs)).
:- use_module(arith).
:- use_module(layout).

% ---------------------------------------------------------------------
% Accessors

sym(syms(T, _, _, _), Name, Sym) :- get_assoc(Name, T, Sym).

value_enums(syms(_, EV, _, _), V, Es) :- get_assoc(V, EV, Es).

enum_values(Syms, E, Vs) :- sym(Syms, E, enum(Vs, _)).

syms_phases(syms(_, _, _, Ps), Ps).
syms_fps(syms(_, _, F, _), F).
syms_table(syms(T, _, _, _), Pairs) :- assoc_to_list(T, Pairs).

%!  field_category(+FieldType, -Category)
%
%   The expression type of a field: int, bool, enum(E), sprite, sound, or
%   err for a type that already has an error.

field_category(T, int) :- int_type_range(T, _, _), !.
field_category(bool, bool) :- !.
field_category(enum(E), enum(E)) :- !.
field_category(sprite, sprite) :- !.
field_category(sound, sound) :- !.
field_category(_, err).

int_type_range(i8, -128, 127).
int_type_range(u8, 0, 255).
int_type_range(i16, -32768, 32767).
int_type_range(u16, 0, 65535).
int_type_range(range(Lo, Hi), Lo, Hi).

sym_kind(fact(_, _, _, _, _, _, _, _), fact).
sym_kind(enum(_, _), enum).
sym_kind(const(_, _), const).
sym_kind(sprite(_, _, _, _), sprite).
sym_kind(sound(_, _), sound).
sym_kind(map(_, _, _), map).
sym_kind(value(_), value).
sym_kind(function(_), function).
sym_kind(action(_), action).

% ---------------------------------------------------------------------
% Built-ins (spec, "Built-ins")

builtin(pressed, fact(event, [field(b, enum(button))], 6, [b], false, true, pool, builtin)).
builtin(released, fact(event, [field(b, enum(button))], 6, [b], false, true, pool, builtin)).
builtin(held, fact(event, [field(b, enum(button))], 6, [b], false, true, pool, builtin)).
builtin(started, fact(event, [], 1, none, false, true, pool, builtin)).
builtin(button, enum([left, right, up, down, a, b], builtin)).
builtin(frame, value(frame)).
builtin(width, value(width)).
builtin(height, value(height)).
builtin(abs, function(1)).
builtin(min, function(2)).
builtin(max, function(2)).
builtin(random, function(2)).
builtin(every, function(1)).
builtin(draw, action([sprite, int, int])).
builtin(fill, action([int, int, int, int])).
builtin(erase, action([int, int, int, int])).
builtin(rect, action([int, int, int, int])).
builtin(line, action([int, int, int, int])).
builtin(pixel, action([int, int])).
builtin(text, action([int, int, str])).
builtin(number, action([int, int, int])).
builtin(sound, action([sound])).
builtin(load, action([map])).
builtin(restart, action([])).

%   The button values are reserved too (spec, Static checks).
builtin_name(N) :- builtin(N, _), !.
builtin_name(N) :- memberchk(N, [left, right, up, down, a, b]).

% ---------------------------------------------------------------------
% Entry point

resolve(program(Decls0), Syms, Msgs) :-
    merge_sprites(Decls0, Decls),
    phrase(resolve_decls(Decls, Syms), Msgs).

resolve_decls(Decls, syms(Table, EnumVals, Fps, Phases)) -->
    { first_phases(Decls, PhasesDecl),
      foldl(decl_names(PhasesDecl), Decls, Names, []),
      empty_assoc(Taken0) },
    declare(Names, Taken0, Taken),
    consts(Decls, Taken, Consts),
    enums(Decls, Taken, Enums),
    { enum_index(Enums, EnumVals) },
    fact_types(Decls, Taken, Consts, Enums, Facts),
    fps(Decls, Fps),
    phases(Decls, Phases),
    sprites(Decls, Taken, Sprites),
    sounds(Decls, Taken, Sounds),
    { findall(N-S, builtin(N, S), Builtins),
      pairs_from_assoc(Consts, ConstPairs),
      maplist(const_sym(Taken), ConstPairs, ConstSyms),
      user_enum_syms(Enums, Taken, EnumSyms),
      append([Builtins, ConstSyms, EnumSyms, Facts, Sprites, Sounds], Pairs0),
      list_to_assoc(Pairs0, Table0) },
    maps(Decls, Taken, Table0, Maps),
    { foldl(put_sym, Maps, Table0, Table) }.

put_sym(N-S, T0, T) :- put_assoc(N, T0, S, T).

pairs_from_assoc(A, Ps) :- assoc_to_list(A, Ps).

const_sym(Taken, N-V, N-const(V, P)) :- get_assoc(N, Taken, n(_, _, P)).

user_enum_syms(Enums, Taken, Syms) :-
    assoc_to_list(Enums, Ps),
    findall(N-enum(Vs, P),
            ( member(N-Vs, Ps), get_assoc(N, Taken, n(_, _, P)) ),
            Syms).

err(Code, Args, Pos) --> [msg(error, Code, Pos, Args)].
warn(Code, Args, Pos) --> [msg(warning, Code, Pos, Args)].

% ---------------------------------------------------------------------
% Sprite frames: consecutive declarations with the same name are frames
% of one sprite (spec, Declarations: Sprites).

merge_sprites([], []).
merge_sprites([sprite(N, F1, P)|Ds0], [sprite(N, Fs, P)|Ds]) :- !,
    take_frames(Ds0, N, More, Rest),
    append(F1, More, Fs),
    merge_sprites(Rest, Ds).
merge_sprites([D|Ds0], [D|Ds]) :-
    merge_sprites(Ds0, Ds).

take_frames([sprite(N, F, _)|Ds], N, Fs, Rest) :- !,
    take_frames(Ds, N, Fs0, Rest),
    append(F, Fs0, Fs).
take_frames(Ds, _, [], Ds).

% ---------------------------------------------------------------------
% Names: every name is declared once; built-in names are reserved except
% for phases and rules, which never appear as values.

first_phases(Decls, D) :-
    (   member(D, Decls), D = phases(_, _) -> true ; D = none ).

%!  decl_names(+FirstPhases, +Decl)// collects n(Name, Kind, Pos).

decl_names(_, const(N, _, P)) --> !, [n(N, const, P)].
decl_names(_, enum(N, _, P)) --> !, [n(N, enum, P)].
decl_names(_, fact_type(_, N, _, _, P)) --> !, [n(N, fact, P)].
decl_names(_, sprite(N, _, P)) --> !, [n(N, sprite, P)].
decl_names(_, sound(N, _, P)) --> !, [n(N, sound, P)].
decl_names(_, map(N, _, _, P)) --> !, [n(N, map, P)].
decl_names(First, D) --> { D = phases(Ns, P), D == First }, !,
    phase_names(Ns, P).
decl_names(_, phase_block(_, Rules, _)) --> !, rule_names(Rules).
decl_names(_, R) --> { R = rule(_, _, _, _, _, _) }, !, rule_names([R]).
decl_names(_, _) --> [].

phase_names([], _) --> [].
phase_names([N|Ns], P) --> [n(N, phase, P)], phase_names(Ns, P).

rule_names([]) --> [].
rule_names([rule(N, _, _, _, _, P)|Rs]) -->
    (   { N == none } -> [] ; [n(N, rule, P)] ),
    rule_names(Rs).

declare([], T, T) --> [].
declare([n(N, K, P)|Ns], T0, T) -->
    (   { get_assoc(N, T0, n(_, _, P0)) }
    ->  { T1 = T0 },
        (   { P0 == P }
        ->  err(listed_twice, [N], P)
        ;   { P0 = pos(L0, _) },
            err(dup_name, [N, L0], P)
        )
    ;   { builtin_name(N), \+ memberchk(K, [phase, rule]) }
    ->  { T1 = T0 },
        err(builtin_name, [N], P)
    ;   { put_assoc(N, T0, n(N, K, P), T1) }
    ),
    declare(Ns, T1, T).

%   A declaration takes effect only if it won its name.
winner(Taken, N, K, P) :- get_assoc(N, Taken, n(N, K, P)).

% ---------------------------------------------------------------------
% Constants: constant integer expressions, in any order, without cycles.

consts(Decls, Taken, Values) -->
    { findall(N-c(E, P),
              ( member(const(N, E, P), Decls), winner(Taken, N, const, P) ),
              Defs),
      empty_assoc(M0) },
    eval_consts(Defs, Defs, Taken, M0, Values).

eval_consts([], _, _, M, M) --> [].
eval_consts([N-_|Ds], Defs, Taken, M0, M) -->
    eval_const(N, Defs, Taken, [], M0, M1, _),
    eval_consts(Ds, Defs, Taken, M1, M).

eval_const(N, Defs, Taken, Visiting, M0, M, V) -->
    (   { get_assoc(N, M0, V) }
    ->  { M = M0 }
    ;   { memberchk(N-c(_, P), Defs) },
        (   { memberchk(N, Visiting) }
        ->  err(const_cycle, [N], P),
            { V = 0, M = M0 }
        ;   { memberchk(N-c(E, _), Defs) },
            cexpr(E, Defs, Taken, [N|Visiting], M0, M1, V),
            { put_assoc(N, M1, V, M) }
        )
    ).

cexpr(int(N, _), _, _, _, M, M, N) --> !.
cexpr(neg(E, P), Defs, Taken, Vis, M0, M, V) --> !,
    cexpr(E, Defs, Taken, Vis, M0, M, V0),
    { int_neg(V0, V, F) },
    overflow_warning(F, P).
cexpr(bin(Op, A, B, P), Defs, Taken, Vis, M0, M, V) -->
    { memberchk(Op, [+, -, *, /, '%']) }, !,
    cexpr(A, Defs, Taken, Vis, M0, M1, VA),
    cexpr(B, Defs, Taken, Vis, M1, M, VB),
    { int_op(Op, VA, VB, V, F) },
    overflow_warning(F, P).
cexpr(name(N, P), Defs, Taken, Vis, M0, M, V) --> !,
    (   { memberchk(N-_, Defs) }
    ->  eval_const(N, Defs, Taken, Vis, M0, M, V)
    ;   { N == width } -> { V = 128, M = M0 }
    ;   { N == height } -> { V = 64, M = M0 }
    ;   { M = M0, V = 0 },
        (   { get_assoc(N, Taken, _) ; builtin_name(N) }
        ->  err(const_not_number, [N], P)
        ;   err(unknown_name, [N], P)
        )
    ).
cexpr(str(_, P), _, _, _, M, M, 0) --> !,
    err(string_not_allowed, [], P).
cexpr(E, _, _, _, M, M, 0) -->
    { node_pos(E, P) },
    err(const_nonconst, [], P).

overflow_warning(overflow, P) --> !, warn(const_overflow, [], P).
overflow_warning(_, _) --> [].

node_pos(E, P) :-
    compound_name_arity(E, _, A),
    arg(A, E, P).

% ---------------------------------------------------------------------
% Enums

enums(Decls, Taken, Enums) -->
    { list_to_assoc([button-[left, right, up, down, a, b]], E0) },
    enum_decls(Decls, Taken, E0, Enums).

enum_decls([], _, E, E) --> [].
enum_decls([enum(N, Vs, P)|Ds], Taken, E0, E) --> { winner(Taken, N, enum, P) }, !,
    enum_value_dups(Vs, [], P),
    { length(Vs, Count) },
    (   { Count > 256 } -> err(enum_too_big, [N, Count], P) ; [] ),
    { list_to_set(Vs, Set),
      put_assoc(N, E0, Set, E1) },
    enum_decls(Ds, Taken, E1, E).
enum_decls([_|Ds], Taken, E0, E) --> enum_decls(Ds, Taken, E0, E).

enum_value_dups([], _, _) --> [].
enum_value_dups([V|Vs], Seen, P) -->
    (   { memberchk(V, Seen) } -> err(enum_value_twice, [V], P) ; [] ),
    enum_value_dups(Vs, [V|Seen], P).

enum_index(Enums, Index) :-
    assoc_to_list(Enums, Ps),
    findall(V-E, ( member(E-Vs, Ps), member(V, Vs) ), VEs),
    msort(VEs, Sorted),
    group_pairs_by_key(Sorted, Grouped),
    list_to_assoc(Grouped, Index).

% ---------------------------------------------------------------------
% Fact types

fact_types([], _, _, _, []) --> [].
fact_types([fact_type(K, N, Fs, Opts, P)|Ds], Taken, Consts, Enums, [N-Sym|Syms]) -->
    { winner(Taken, N, fact, P) }, !,
    fields(Fs, [], Consts, Enums, Taken, RFs),
    fact_opts(Opts, K, P, RFs, opts(none, none, false), opts(Cap0, Key, Keep)),
    { pairs_keys_values(RFs, Names, Types0),
      maplist(domain_size_in(Enums), Types0, Sizes),
      storage(K, Names, Key, Sizes, Storage) },
    fact_cap(K, N, Cap0, Key, Storage, Sizes, P, Cap),
    { pairs_keys_values(RFs, Names, Types),
      maplist(make_field, Names, Types, Fields),
      Sym = fact(K, Fields, Cap, Key, Keep, false, Storage, P) },
    fact_types(Ds, Taken, Consts, Enums, Syms).
fact_types([_|Ds], Taken, Consts, Enums, Syms) -->
    fact_types(Ds, Taken, Consts, Enums, Syms).

make_field(F, T, field(F, T)).

fields([], _, _, _, _, []) --> [].
fields([field(F, T, P)|Fs], Seen, Consts, Enums, Taken, RFs) -->
    field_type(T, P, Consts, Enums, Taken, RT),
    (   { memberchk(F, Seen) }
    ->  err(field_twice, [F], P),
        { RFs = RFs1 }
    ;   { RFs = [F-RT|RFs1] }
    ),
    fields(Fs, [F|Seen], Consts, Enums, Taken, RFs1).

field_type(enum(E), P, _, Enums, Taken, T) --> !,
    (   { get_assoc(E, Enums, _) }
    ->  { T = enum(E) }
    ;   { T = error },
        (   { get_assoc(E, Taken, _) ; builtin_name(E) }
        ->  err(not_a_type, [E], P)
        ;   err(unknown_type, [E], P)
        )
    ).
field_type(range(Lo0, Hi0), _, Consts, _, Taken, T) --> !,
    bound(Lo0, Consts, Taken, Lo),
    bound(Hi0, Consts, Taken, Hi),
    { bound_pos(Lo0, PLo) },
    (   { integer(Lo), integer(Hi) }
    ->  (   { Lo > Hi }
        ->  err(range_empty, [Lo, Hi], PLo),
            { T = error }
        ;   { T = range(Lo, Hi) }
        )
    ;   { T = error }
    ).
field_type(T, _, _, _, _, T) --> [].

bound_pos(B, P) :- node_pos(B, P).

bound(int(N, P), _, _, V) --> !, bound_value(N, P, V).
bound(neg(name(C, CP), P), Consts, Taken, V) --> !,
    bound(name(C, CP), Consts, Taken, V0),
    (   { integer(V0) } -> { N is -V0 }, bound_value(N, P, V) ; { V = error } ).
bound(name(C, P), Consts, Taken, V) -->
    (   { get_assoc(C, Consts, N) }
    ->  bound_value(N, P, V)
    ;   { V = error },
        (   { get_assoc(C, Taken, _) ; builtin_name(C) }
        ->  err(bound_not_const, [C], P)
        ;   err(unknown_name, [C], P)
        )
    ).

bound_value(N, P, V) -->
    (   { N >= -32768, N =< 32767 }
    ->  { V = N }
    ;   err(bound_range, [N], P),
        { V = error }
    ).

domain_size(range(Lo, Hi), _, S) :- !, S is Hi - Lo + 1.
domain_size(bool, _, 2) :- !.
domain_size(enum(E), Enums, S) :- get_assoc(E, Enums, Vs), !, length(Vs, S).
domain_size(_, _, none).

domain_size_in(Enums, T, S) :- domain_size(T, Enums, S).

%!  field_domain_size(+Syms, +FieldType, -Size)
%
%   The number of values of a range, enum or bool field; none otherwise.

field_domain_size(syms(T, _, _, _), Type, Size) :-
    (   Type = enum(E), get_assoc(E, T, enum(Vs, _))
    ->  length(Vs, Size)
    ;   domain_size(Type, t, Size)
    ).

fact_opts([], _, _, _, O, O) --> [].
fact_opts([Opt|Os], K, P, RFs, O0, O) -->
    fact_opt(Opt, K, P, RFs, O0, O1),
    fact_opts(Os, K, P, RFs, O1, O).

fact_opt(cap(N), _, P, _, opts(C, Ky, Kp), opts(C1, Ky, Kp)) -->
    (   { C \== none } -> err(option_twice, [cap], P), { C1 = C }
    ;   { N >= 1, N =< 255 } -> { C1 = N }
    ;   err(cap_range, [N], P), { C1 = 1 }
    ).
fact_opt(key(Fs), _, P, RFs, opts(C, Ky, Kp), opts(C, Ky1, Kp)) -->
    (   { Ky \== none }
    ->  err(option_twice, [key], P), { Ky1 = Ky }
    ;   key_fields(Fs, RFs, P),
        { Ky1 = Fs }
    ).
fact_opt(keep, K, P, _, opts(C, Ky, Kp), opts(C, Ky, true)) -->
    (   { Kp == true } -> err(option_twice, [keep], P)
    ;   { K == event } -> err(keep_event, [], P)
    ;   []
    ).

key_fields([], _, _) --> [].
key_fields([F|Fs], RFs, P) -->
    (   { memberchk(F-_, RFs) } -> [] ; err(key_field, [F], P) ),
    key_fields(Fs, RFs, P).

%   cap: given; else key() implies 1, set storage implies the domain size;
%   events default to 4 (spec, Declarations: Fact types).
fact_cap(_, _, Cap0, _, _, _, _, Cap) --> { integer(Cap0) }, !, { Cap = Cap0 }.
fact_cap(event, _, _, _, _, _, _, 4) --> !.
fact_cap(state, _, _, [], _, _, _, 1) --> !.
fact_cap(state, _, _, _, set(Domain), _, _, Domain) --> !.
fact_cap(state, N, _, _, _, _, P, 1) -->
    err(needs_cap, [N], P).

% ---------------------------------------------------------------------
% fps and phases

fps(Decls, Fps) -->
    { findall(N-P, member(fps(N, P), Decls), Fs) },
    (   { Fs = [] }
    ->  { Fps = 60 }
    ;   { Fs = [N-P|More] },
        (   { N >= 1, N =< 60 } -> { Fps = N } ; err(fps_range, [N], P), { Fps = 60 } ),
        twice(More, fps_twice)
    ).

twice([], _) --> [].
twice([_-P|Xs], Code) --> err(Code, [], P), twice(Xs, Code).

phases(Decls, Phases) -->
    { findall(Ns-P, member(phases(Ns, P), Decls), Ps) },
    (   { Ps = [] }
    ->  err(phases_missing, [], none),
        { Phases = [] }
    ;   { Ps = [Ns-P|More] },
        { list_to_set(Ns, Phases), length(Phases, Count) },
        (   { Count > 16 } -> err(phases_too_many, [Count], P) ; [] ),
        twice(More, phases_twice)
    ).

% ---------------------------------------------------------------------
% Sprites

sprites([], _, []) --> [].
sprites([sprite(N, Frames, P)|Ds], Taken, [N-Sym|Syms]) -->
    { winner(Taken, N, sprite, P) }, !,
    { Frames = [F1|_],
      F1 = [row(First, _)|_],
      string_length(First, W),
      length(F1, H) },
    frames(Frames, N, W, H),
    (   { W > 128 ; H > 64 } -> err(sprite_too_big, [W, H], P) ; [] ),
    { maplist(frame_strings, Frames, FrameStrings),
      Sym = sprite(FrameStrings, W, H, P) },
    sprites(Ds, Taken, Syms).
sprites([_|Ds], Taken, Syms) --> sprites(Ds, Taken, Syms).

frame_strings(Rows, Strings) :- maplist(row_string, Rows, Strings).

row_string(row(S, _), S).

frames([], _, _, _) --> [].
frames([Rows|Fs], N, W, H) -->
    { Rows = [row(First, P)|_],
      string_length(First, W1),
      length(Rows, H1) },
    rows(Rows, W1),
    (   { W1 == W, H1 == H } -> [] ; err(frame_size, [N, W, H, W1, H1], P) ),
    frames(Fs, N, W, H).

rows([], _) --> [].
rows([row(S, P)|Rs], W) -->
    { string_length(S, L) },
    (   { L =:= 0 } -> err(sprite_row_empty, [], P)
    ;   { L =\= W } -> err(sprite_rows_unequal, [W], P)
    ;   []
    ),
    sprite_chars(S, P),
    rows(Rs, W).

sprite_chars(S, pos(L, C)) -->
    { string_chars(S, Cs),
      (   nth0(I, Cs, Ch), \+ memberchk(Ch, ['#', '.', ' '])
      ->  Col is C + 1 + I,
          Bad = Ch-Col
      ;   Bad = none
      ) },
    (   { Bad = Ch-Col } -> err(sprite_char, [Ch], pos(L, Col)) ; [] ).

% ---------------------------------------------------------------------
% Sounds

sounds([], _, []) --> [].
sounds([sound(N, Notes, P)|Ds], Taken, [N-sound(Pairs, P)|Syms]) -->
    { winner(Taken, N, sound, P) }, !,
    notes(Notes, Pairs),
    sounds(Ds, Taken, Syms).
sounds([_|Ds], Taken, Syms) --> sounds(Ds, Taken, Syms).

notes([], []) --> [].
notes([note(Hz, Ms, P)|Ns], [Hz-Ms|Ps]) -->
    note_value(Hz, P),
    note_value(Ms, P),
    notes(Ns, Ps).

note_value(V, P) -->
    (   { V =< 65535 } -> [] ; err(sound_range, [V], P) ).

% ---------------------------------------------------------------------
% Maps

maps([], _, _, []) --> [].
maps([map(N, Legend, Rows, P)|Ds], Taken, Table, [N-map(Pairs, Strings, P)|Syms]) -->
    { winner(Taken, N, map, P) }, !,
    legend(Legend, Table, Pairs),
    { maplist(row_string, Rows, Strings) },
    map_cells(Pairs, Rows, Table),
    maps(Ds, Taken, Table, Syms).
maps([_|Ds], Taken, Table, Syms) --> maps(Ds, Taken, Table, Syms).

%   Legend pairs keep only types that can be placed, so later checks
%   (map cells, init) see only valid entries.
legend([], _, []) --> [].
legend([legend(Ch, T, P)|Ls], Table, Pairs) -->
    (   { get_assoc(T, Table, Sym) }
    ->  (   { Sym = fact(_, Fields, _, _, _, _, _, _) }
        ->  (   { Fields = [field(_, FX), field(_, FY)],
                  int_type_range(FX, _, _),
                  int_type_range(FY, _, _) }
            ->  { Pairs = [Ch-T|Pairs1] }
            ;   err(map_legend_fields, [T], P),
                { Pairs = Pairs1 }
            )
        ;   { sym_kind(Sym, Kind) },
            err(not_a_fact, [T, Kind], P),
            { Pairs = Pairs1 }
        )
    ;   err(unknown_name, [T], P),
        { Pairs = Pairs1 }
    ),
    legend(Ls, Table, Pairs1).

%   Reports the first out-of-range cell of each legend type.
map_cells([], _, _) --> [].
map_cells([Ch-T|Ls], Rows, Table) -->
    { get_assoc(T, Table, fact(_, [field(FX, TX), field(FY, TY)], _, _, _, _, _, _)),
      int_type_range(TX, XLo, XHi),
      int_type_range(TY, YLo, YHi),
      atom_codes(Ch, [Code]) },
    (   { nth0(Y, Rows, row(S, pos(L, C))),
          string_codes(S, Cs),
          nth0(X, Cs, Code),
          (   \+ between(XLo, XHi, X) -> Bad = [T, X, Y, FX, XLo, XHi]
          ;   \+ between(YLo, YHi, Y) -> Bad = [T, X, Y, FY, YLo, YHi]
          ) }
    ->  { Col is C + 1 + X },
        err(map_cell_range, Bad, pos(L, Col))
    ;   []
    ),
    map_cells(Ls, Rows, Table).
