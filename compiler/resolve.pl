/*  Resolve: the symbol table and the declaration checks.

    Spec: docs/spec.md, "Declarations", "Built-ins" and "Static checks".

    resolve(+Program, -Syms, -Msgs) builds the symbol table and reports the
    errors that concern declarations alone: names declared twice, built-in
    names, constants, enums, fact types, flags, fps, phases, sprites and
    sounds. Rules are checked by check.pl.

    Syms = syms(Table, EnumValues, Fps, Phases, Flags)
      Table       assoc Name -> Sym (built-ins and user declarations;
                  phases and rule names are not values, so they are not here)
      EnumValues  assoc Value -> list of enum names that have the value
      Fps         integer
      Phases      list of the frame's phase names, in order (not start or
                  restart)
      Flags       list of Phase-FlagNames, one per phase that has flags,
                  flags in header order

    Sym is one of
      fact(Kind, Fields, Cap, Key, Storage, Pos)
          Kind: state (declared) | input (pressed, released, held)
                | flag (named in a phase header; no fields);
          Fields: [field(Name, Type)]; Cap: integer;
          Key: list of field names or none;
          Storage: set(Domain) | pool (layout.pl); Pos: builtin for inputs
      enum(Values, Pos)
      const(Value, Pos)
      sprite(Frames, Width, Height, Pos)     Frames: list of lists of strings
      sound(Notes, Pos)
      value(Name)                            frame, width, height, max_x,
                                             max_y
      function(ArgTypes, Result)             ArgTypes: int | sprite;
                                             Result: int | bool
      action(ArgTypes)

    `width` and `height` are also functions of one sprite (spec,
    Built-ins: Functions about pictures); check.pl handles that call.

    Field types after resolution: bool | sprite | sound
    | range(Lo, Hi) with integer bounds | enum(E) | error (already reported).
*/

:- module(resolve,
          [ resolve/3,              % +Program, -Syms, -Msgs
            sym/3,                  % +Syms, +Name, -Sym
            value_enums/3,          % +Syms, +Value, -Enums
            enum_values/3,          % +Syms, +Enum, -Values
            syms_phases/2,          % +Syms, -Phases
            syms_fps/2,             % +Syms, -Fps
            syms_flags/3,           % +Syms, +Phase, -FlagNames
            builtin_phase/1,        % ?Phase
            syms_table/2,           % +Syms, -Pairs
            field_category/2,       % +FieldType, -Category
            int_type_range/3,       % +FieldType, -Lo, -Hi
            sym_kind/2,             % +Sym, -KindName
            field_domain_size/3,    % +Syms, +FieldType, -Size
            screen_const/2          % ?Name, ?Value
          ]).

:- use_module(library(assoc)).
:- use_module(library(apply)).
:- use_module(library(lists)).
:- use_module(library(pairs)).
:- use_module(arith).
:- use_module(layout).
:- use_module(notes).

% ---------------------------------------------------------------------
% Accessors

sym(syms(T, _, _, _, _), Name, Sym) :- get_assoc(Name, T, Sym).

value_enums(syms(_, EV, _, _, _), V, Es) :- get_assoc(V, EV, Es).

enum_values(Syms, E, Vs) :- sym(Syms, E, enum(Vs, _)).

syms_phases(syms(_, _, _, Ps, _), Ps).
syms_fps(syms(_, _, F, _, _), F).
syms_table(syms(T, _, _, _, _), Pairs) :- assoc_to_list(T, Pairs).

syms_flags(syms(_, _, _, _, Fl), Ph, Fs) :-
    (   memberchk(Ph-Fs0, Fl) -> Fs = Fs0 ; Fs = [] ).

%   The phases that are not listed in `phases` (spec, Declarations: Phases).
builtin_phase(start).
builtin_phase(restart).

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

int_type_range(range(Lo, Hi), Lo, Hi).

sym_kind(fact(_, _, _, _, _, _), fact).
sym_kind(enum(_, _), enum).
sym_kind(const(_, _), const).
sym_kind(sprite(_, _, _, _), sprite).
sym_kind(sound(_, _), sound).
sym_kind(value(_), value).
sym_kind(function(_, _), function).
sym_kind(action(_), action).

% ---------------------------------------------------------------------
% Built-ins (spec, "Built-ins")

builtin(pressed, fact(input, [field(b, enum(button))], 6, [b], pool, builtin)).
builtin(released, fact(input, [field(b, enum(button))], 6, [b], pool, builtin)).
builtin(held, fact(input, [field(b, enum(button))], 6, [b], pool, builtin)).
builtin(button, enum([left, right, up, down, a, b], builtin)).
builtin(frame, value(frame)).
builtin(width, value(width)).
builtin(height, value(height)).
builtin(max_x, value(max_x)).
builtin(max_y, value(max_y)).
builtin(abs, function([int], int)).
builtin(min, function([int, int], int)).
builtin(max, function([int, int], int)).
builtin(random, function([int, int], int)).
builtin(every, function([int], bool)).
builtin(onscreen, function([shape], bool)).
builtin(offscreen, function([shape], bool)).
builtin(touches, function([shape, shape], bool)).
builtin(dx, function([int, int], int)).
builtin(dy, function([int, int], int)).
builtin(angle, function([int, int, int, int], int)).
builtin(distance, function([int, int, int, int], int)).
builtin(manhattan, function([int, int, int, int], int)).
builtin(draw, action([sprite, int, int])).
builtin(fill, action([int, int, int, int])).
builtin(erase, action([int, int, int, int])).
builtin(rect, action([int, int, int, int])).
builtin(line, action([int, int, int, int])).
builtin(pixel, action([int, int])).
builtin(circle, action([int, int, int])).
builtin(disc, action([int, int, int])).
builtin(text, action([int, int, str])).
builtin(number, action([int, int, int])).
builtin(sound, action([sound])).
builtin(song, action([sound])).
builtin(restart, action([])).
builtin(invert, action([])).

%!  screen_const(?Name, ?Value)
%
%   The screen constants (spec, Built-ins: Values), usable in constants,
%   range bounds and cap.

screen_const(width, 128).
screen_const(height, 64).
screen_const(max_x, 127).
screen_const(max_y, 63).

%   The button values and the built-in phases are reserved too (spec,
%   Static checks).
builtin_name(N) :- builtin(N, _), !.
builtin_name(N) :- builtin_phase(N), !.
builtin_name(N) :- memberchk(N, [left, right, up, down, a, b]).

% ---------------------------------------------------------------------
% Entry point

resolve(program(Decls0), Syms, Msgs) :-
    merge_sprites(Decls0, Decls),
    phrase(resolve_decls(Decls, Syms), Msgs).

resolve_decls(Decls, syms(Table, EnumVals, Fps, Phases, Flags)) -->
    { first_phases(Decls, PhasesDecl),
      foldl(decl_names(PhasesDecl), Decls, Names0, []),
      first_flags(Decls, FlagDecls),
      flag_names(FlagDecls, FlagNames),
      append(Names0, FlagNames, Names1),
      by_position(Names1, Names),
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
      flag_syms(FlagDecls, Taken, FlagSyms),
      append([Builtins, ConstSyms, EnumSyms, Facts, FlagSyms, Sprites, Sounds], Pairs),
      list_to_assoc(Pairs, Table),
      phase_flags(Decls, Flags) }.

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
decl_names(First, D) --> { D = phases(Ns, P), D == First }, !,
    phase_names(Ns, P).
decl_names(_, phase_block(_, _, Rules, _)) --> !, rule_names(Rules).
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
    { sprite_sizes(Decls, Taken, Sizes),
      findall(N-c(E, P),
              ( member(const(N, E0, P), Decls), winner(Taken, N, const, P),
                sized(Sizes, E0, E) ),
              Defs),
      empty_assoc(M0) },
    eval_consts(Defs, Defs, Taken, M0, Values).

%   Name-W-H for each sprite, from the size of its first frame (frames of
%   other sizes are reported with the sprites).
sprite_sizes(Decls, Taken, Sizes) :-
    findall(N-W-H,
            ( member(sprite(N, [F1|_], P), Decls), winner(Taken, N, sprite, P),
              F1 = [row(First, _)|_],
              string_length(First, W),
              length(F1, H) ),
            Sizes).

%   sized(+Sizes, +Expr0, -Expr): width(p) and height(p) of a sprite p
%   replaced by the number (spec, Declarations: Constants).
sized(Sizes, call(F, [name(S, _)], P), int(V, P)) :-
    memberchk(F, [width, height]),
    memberchk(S-W-H, Sizes), !,
    (   F == width -> V = W ; V = H ).
sized(Sizes, T0, T) :-
    compound(T0), !,
    T0 =.. [F|As0],
    maplist(sized(Sizes), As0, As),
    T =.. [F|As].
sized(_, T, T).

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
    ;   { screen_const(N, V0) } -> { V = V0, M = M0 }
    ;   { M = M0, V = 0 },
        (   { get_assoc(N, Taken, _) ; builtin_name(N) }
        ->  err(const_not_number, [N], P)
        ;   err(unknown_name, [N], P)
        )
    ).
cexpr(str(_, P), _, _, _, M, M, 0) --> !,
    err(string_not_allowed, [], P).
cexpr(call(F, _, P), _, _, _, M, M, 0) -->
    { memberchk(F, [width, height]) }, !,
    err(size_needs_sprite, [F], P).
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
    cap_consts(Opts, Consts, Taken, Opts1),
    fact_opts(Opts1, P, RFs, opts(none, none), opts(Cap0, Key)),
    { pairs_keys_values(RFs, Names, Types0),
      maplist(domain_size_in(Enums), Types0, Sizes),
      storage(K, Names, Key, Sizes, Cap0, Storage) },
    fact_cap(K, N, Cap0, Key, Storage, Sizes, P, Cap),
    { pairs_keys_values(RFs, Names, Types),
      maplist(make_field, Names, Types, Fields),
      Sym = fact(K, Fields, Cap, Key, Storage, P) },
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
        ;   { c_type(E, Lo, Hi) }
        ->  err(c_type, [E, Lo, Hi], P)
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
        ;   { Lo < 0, Hi > 32767 }
        ->  err(range_too_wide, [Lo, Hi], PLo),
            { T = error }
        ;   { T = range(Lo, Hi) }
        )
    ;   { T = error }
    ).
field_type(T, _, _, _, _, T) --> [].

%   C's number types, which Ruleboy writes as ranges; named only to say
%   which range to write instead.
c_type(i8, -128, 127).
c_type(u8, 0, 255).
c_type(i16, -32768, 32767).
c_type(u16, 0, 65535).

bound_pos(B, P) :- node_pos(B, P).

bound(int(N, P), _, _, V) --> !, bound_value(N, P, V).
bound(neg(name(C, CP), P), Consts, Taken, V) --> !,
    bound(name(C, CP), Consts, Taken, V0),
    (   { integer(V0) } -> { N is -V0 }, bound_value(N, P, V) ; { V = error } ).
bound(name(C, P), Consts, Taken, V) -->
    (   { const_value(C, Consts, N) }
    ->  bound_value(N, P, V)
    ;   { V = error },
        (   { get_assoc(C, Taken, _) ; builtin_name(C) }
        ->  err(bound_not_const, [C], P)
        ;   err(unknown_name, [C], P)
        )
    ).

%   const_value(+Name, +Consts, -Value): a declared or screen constant.
const_value(C, Consts, V) :- get_assoc(C, Consts, V), !.
const_value(C, _, V) :- screen_const(C, V).

bound_value(N, P, V) -->
    (   { N >= -32768, N =< 65535 }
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

field_domain_size(syms(T, _, _, _, _), Type, Size) :-
    (   Type = enum(E), get_assoc(E, T, enum(Vs, _))
    ->  length(Vs, Size)
    ;   domain_size(Type, t, Size)
    ).

%   cap_consts(+Opts0, +Consts, +Taken, -Opts): `cap C` with C a constant
%   becomes cap(N); an unusable name becomes cap(error), already reported.
cap_consts([], _, _, []) --> [].
cap_consts([O0|Os0], Consts, Taken, [O|Os]) -->
    cap_const(O0, Consts, Taken, O),
    cap_consts(Os0, Consts, Taken, Os).

cap_const(cap(name(C, P)), Consts, Taken, cap(N)) --> !,
    (   { const_value(C, Consts, N0) }
    ->  { N = N0 }
    ;   { N = error },
        (   { get_assoc(C, Taken, _) ; builtin_name(C) }
        ->  err(cap_not_const, [C], P)
        ;   err(unknown_name, [C], P)
        )
    ).
cap_const(O, _, _, O) --> [].

fact_opts([], _, _, O, O) --> [].
fact_opts([Opt|Os], P, RFs, O0, O) -->
    fact_opt(Opt, P, RFs, O0, O1),
    fact_opts(Os, P, RFs, O1, O).

fact_opt(cap(N), P, _, opts(C, Ky), opts(C1, Ky)) -->
    (   { C \== none } -> err(option_twice, [cap], P), { C1 = C }
    ;   { N == error } -> { C1 = 1 }
    ;   { N >= 1, N =< 255 } -> { C1 = N }
    ;   err(cap_range, [N], P), { C1 = 1 }
    ).
fact_opt(key(Fs), P, RFs, opts(C, Ky), opts(C, Ky1)) -->
    (   { Ky \== none }
    ->  err(option_twice, [key], P), { Ky1 = Ky }
    ;   key_fields(Fs, RFs, P),
        { Ky1 = Fs }
    ).

key_fields([], _, _) --> [].
key_fields([F|Fs], RFs, P) -->
    (   { memberchk(F-_, RFs) } -> [] ; err(key_field, [F], P) ),
    key_fields(Fs, RFs, P).

%   cap: given; else set storage implies the domain size (spec,
%   Declarations: Fact types).
fact_cap(_, _, Cap0, _, _, _, _, Cap) --> { integer(Cap0) }, !, { Cap = Cap0 }.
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

listed_builtin([], _) --> [].
listed_builtin([N|Ns], P) --> err(phase_builtin, [N], P), listed_builtin(Ns, P).

twice([], _) --> [].
twice([_-P|Xs], Code) --> err(Code, [], P), twice(Xs, Code).

phases(Decls, Phases) -->
    { findall(Ns-P, member(phases(Ns, P), Decls), Ps) },
    (   { Ps = [] }
    ->  err(phases_missing, [], none),
        { Phases = [] }
    ;   { Ps = [Ns-P|More] },
        { list_to_set(Ns, Phases0), length(Phases0, Count),
          exclude(builtin_phase, Phases0, Phases),
          include(builtin_phase, Phases0, Builtin) },
        (   { Count > 16 } -> err(phases_too_many, [Count], P) ; [] ),
        listed_builtin(Builtin, P),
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
notes([note(Pitch, Ms, P)|Ns], Ps) -->
    note_value(Ms, P),
    note_pairs(Pitch, Ms, P, Ps, Ps1),
    notes(Ns, Ps1).

%   A pitch in Hz is one tone; a quoted note, rest or drum is read by
%   notes.pl (spec, Declarations: Sounds).
note_pairs(pitch(Text), Ms, P, Ps, Rest) --> !,
    { note_tones(Text, Ms, Result) },
    (   { Result = ok(Tones) }
    ->  { append(Tones, Rest, Ps) }
    ;   { Result = error(Code, Args), Ps = Rest },
        err(Code, Args, P)
    ).
note_pairs(Hz, Ms, P, [Hz-Ms|Rest], Rest) -->
    (   { Hz =:= 0 ; between(16, 32767, Hz) } -> [] ; err(pitch_range, [Hz], P) ).

note_value(V, P) -->
    (   { V =< 65535 } -> [] ; err(sound_range, [V], P) ).

%   Names in source order, so that the later of two declarations is the
%   one reported (flags are collected separately from the other names).
by_position(Names, Sorted) :-
    map_list_to_pairs(name_pos, Names, Keyed),
    keysort(Keyed, SortedPairs),
    pairs_values(SortedPairs, Sorted).

name_pos(n(_, _, P), P).

% ---------------------------------------------------------------------
% Flags (spec, Rules: Phase blocks). Naming a flag in a phase header
% declares it; the first header that names it gives its position.

first_flags(Decls, Flags) :-
    findall(N-P, ( member(phase_block(_, Fs, _, _), Decls),
                   member(flag(N, P), Fs) ), All),
    first_of_each(All, Flags).

first_of_each([], []).
first_of_each([N-P|Xs], [N-P|Ys]) :-
    exclude(same_key(N), Xs, Xs1),
    first_of_each(Xs1, Ys).

same_key(K, K-_).

flag_names([], []).
flag_names([N-P|Fs], [n(N, fact, P)|Ns]) :- flag_names(Fs, Ns).

flag_syms([], _, []).
flag_syms([N-P|Fs], Taken, Syms) :-
    (   winner(Taken, N, fact, P)
    ->  Syms = [N-fact(flag, [], 1, [], set(1), P)|Syms1]
    ;   Syms = Syms1
    ),
    flag_syms(Fs, Taken, Syms1).

%   Phase-Flags for each phase with flags, its blocks' flags in source
%   order, each flag once.
phase_flags(Decls, PhaseFlags) :-
    findall(Ph, member(phase_block(Ph, [_|_], _, _), Decls), Phs0),
    list_to_set(Phs0, Phs),
    maplist(flags_of_phase(Decls), Phs, PhaseFlags).

flags_of_phase(Decls, Ph, Ph-Flags) :-
    findall(N, ( member(phase_block(Ph, Fs, _, _), Decls),
                 member(flag(N, _), Fs) ), Ns),
    list_to_set(Ns, Flags).
