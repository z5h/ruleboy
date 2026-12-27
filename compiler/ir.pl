/*  IR: the checked program lowered to loop-nest plans.

    Spec: docs/spec.md, "Compilation: Rule code". Plan:
    docs/implementation.md, "IR (ir.pl)".

    program_ir(+Checked, -IR) gives

      IR = ir(Info, Plans)

      Info = info(Types, Enums, Sprites, Sounds, Fps, Phases, Flags, Strings)
        Types    ty(Name, Id, Kind, Fields, Cap, Key, Storage) in dump order
                 (input events first, then declaration order); Id is the
                 position in that order. Fields: fd(Name, FType, CType,
                 Lo, Size), where Lo is the smallest value (0 for enums
                 and bool) and Size the domain size, or none. Storage is
                 pool or set(Domain).
        Enums    Name-Values, every enum
        Sprites  sp(Name, Id, Frames, Width, Height), declaration order
        Sounds   snd(Name, Id, Hz-Ms pairs), declaration order
        Fps      frames per second
        Phases   the frame's phases, in order
        Flags    Phase-FlagNames
        Strings  every `text` string, in order of first use; its id is
                 its position

      Plans: plan(Id, Name, Phase, Line, Levels, Clears, Guard, Body), in
             source order. Id numbers the rules from 0.
        Levels   one per pattern head, in written order:
                 lv(K, Type, Removed, Access, Ops, Recheck, Distinct)
                   Access    pool | set_point | set_range
                   Ops       one per field: bind(V) | eq(C) | any, where C
                             is int(N) or var(V)
                   Recheck   outer levels whose facts a firing of this
                             rule can remove (removed heads), as J-Type:
                             before each candidate the loop stops if one
                             is no longer readable, so enumeration resumes
                             at that level's next candidate
                   Distinct  outer levels of the same type, as J: heads
                             match different facts
        Clears   the types of the rule's -all{...} heads
        Guard    a group (list of conditions), expressions normalized
        Body     insert(T, Exprs) | place(Kind, Facts) | action(N, Exprs);
                 Kind is grid or list, Facts are TypeId-Coords

    Normalized expressions: every constant becomes int(N, P) (bool as
    0/1, enum values as their index, sprites and sounds as their id),
    except str(S, P), which becomes str(Id, P). The other shapes are as
    in check.pl.
*/

:- module(ir,
          [ program_ir/2            % +Checked, -IR
          ]).

:- use_module(library(apply)).
:- use_module(library(lists)).
:- use_module(library(pairs)).
:- use_module(library(occurs)).
:- use_module(resolve).
:- use_module(layout).

program_ir(checked(Syms, Rules), ir(Info, Plans)) :-
    Info = info(Types, Enums, Sprites, Sounds, Fps, Phases, Flags, Strings),
    syms_table(Syms, Pairs),
    memory_table(Pairs, Rows, _),
    findall(T, member(row(T, _, _, _), Rows), Names),
    types(Names, 0, Syms, Types),
    findall(E-Vs, member(E-enum(Vs, _), Pairs), Enums),
    by_decl(Pairs, sprite, SpPairs),
    numbered_sprites(SpPairs, 0, Sprites),
    by_decl(Pairs, sound, SnPairs),
    numbered_sounds(SnPairs, 0, Sounds),
    syms_fps(Syms, Fps),
    syms_phases(Syms, Phases),
    findall(Ph-Fs, ( member(Ph, [start, restart|Phases]),
                     syms_flags(Syms, Ph, Fs), Fs \== [] ), Flags),
    strings(Rules, Strings),
    Ctx = ctx(Syms, Types, Sprites, Sounds, Strings),
    plans(Rules, 0, Ctx, Plans).

% ---------------------------------------------------------------------
% Program information

types([], _, _, []).
types([N|Ns], Id, Syms, [ty(N, Id, Kind, Fds, Cap, Key, Storage)|Ts]) :-
    sym(Syms, N, fact(Kind, Fields, Cap, Key, Storage0, _)),
    (   Storage0 = set(D) -> Storage = set(D) ; Storage = pool ),
    maplist(field_info(Syms), Fields, Fds),
    Id1 is Id + 1,
    types(Ns, Id1, Syms, Ts).

field_info(Syms, field(N, FT), fd(N, FT, CType, Lo, Size)) :-
    field_ctype(FT, CType, _),
    (   FT = range(Lo0, _) -> Lo = Lo0 ; Lo = 0 ),
    (   field_domain_size(Syms, FT, S), integer(S) -> Size = S ; Size = none ).

%   Sprites or sounds in declaration order.
by_decl(Pairs, Kind, Sorted) :-
    findall(L-C-(N-Sym),
            ( member(N-Sym, Pairs), sym_kind(Sym, Kind), decl_pos(Sym, pos(L, C)) ),
            Keyed),
    keysort(Keyed, S),
    pairs_values(S, Sorted).

decl_pos(sprite(_, _, _, P), P).
decl_pos(sound(_, P), P).

numbered_sprites([], _, []).
numbered_sprites([N-sprite(Fs, W, H, _)|Ps], I, [sp(N, I, Fs, W, H)|Ss]) :-
    I1 is I + 1,
    numbered_sprites(Ps, I1, Ss).

numbered_sounds([], _, []).
numbered_sounds([N-sound(Notes, _)|Ps], I, [snd(N, I, Notes)|Ss]) :-
    I1 is I + 1,
    numbered_sounds(Ps, I1, Ss).

strings(Rules, Strings) :-
    findall(S, ( member(R, Rules), sub_term(T, R), nonvar(T), T = str(S, _) ), Ss),
    list_to_set(Ss, Strings).

% ---------------------------------------------------------------------
% Rules

plans([], _, _, []).
plans([R|Rs], Id, Ctx, [P|Ps]) :-
    plan(R, Id, Ctx, P),
    Id1 is Id + 1,
    plans(Rs, Id1, Ctx, Ps).

plan(rule(Name, Ph, Heads, Guard0, Body0, pos(Line, _)), Id, Ctx,
     plan(Id, Name, Ph, Line, Levels, Clears, Guard, Body)) :-
    include(is_pattern, Heads, Patterns),
    levels(Patterns, 0, [], Ctx, Levels),
    findall(T, ( member(all(Ts, _), Heads), member(T, Ts) ), Clears),
    maplist(norm(Ctx), Guard0, Guard),
    maplist(body_item(Ctx), Body0, Body).

is_pattern(head(_, _, _, _)).

%   Outer: the levels so far, as o(K, Type, Removed).
levels([], _, _, _, []).
levels([head(Rem, T, Args, _)|Hs], K, Outer, Ctx, [L|Ls]) :-
    L = lv(K, T, Rem, Access, Ops, Recheck, Distinct),
    maplist(head_op(Ctx), Args, Ops),
    ctx_type(Ctx, T, ty(_, _, _, _, _, _, Storage)),
    access(Storage, Ops, Access),
    findall(J-U, member(o(J, U, true), Outer), Recheck),
    findall(J, member(o(J, T, _), Outer), Distinct),
    K1 is K + 1,
    append(Outer, [o(K, T, Rem)], Outer1),
    levels(Hs, K1, Outer1, Ctx, Ls).

head_op(_, bind(V, _), bind(V)) :- !.
head_op(_, var(V, _), eq(var(V))) :- !.
head_op(_, anon(_), any) :- !.
head_op(Ctx, C, eq(int(N))) :- norm(Ctx, C, int(N, _)).

access(pool, _, pool).
access(set(_), Ops, Access) :-
    (   maplist(is_eq, Ops) -> Access = set_point ; Access = set_range ).

is_eq(eq(_)).

ctx_type(ctx(_, Types, _, _, _), T, Ty) :-
    Ty = ty(T, _, _, _, _, _, _),
    memberchk(Ty, Types).

body_item(Ctx, insert(T, Args, _), insert(T, Es)) :-
    maplist(norm(Ctx), Args, Es).
body_item(Ctx, place(Facts, _), place(Kind, Placed)) :-
    (   Facts = [_-[_]|_] -> Kind = list ; Kind = grid ),
    maplist(placed(Ctx), Facts, Placed).
body_item(Ctx, action(N, Args, _), action(N, Es)) :-
    maplist(norm(Ctx), Args, Es).

placed(Ctx, T-Coords, Id-Coords) :-
    ctx_type(Ctx, T, ty(_, Id, _, _, _, _, _)).

% ---------------------------------------------------------------------
% Expressions: constants become integers

norm(_, int(N, P), int(N, P)) :- !.
norm(_, bool(true, P), int(1, P)) :- !.
norm(_, bool(false, P), int(0, P)) :- !.
norm(ctx(Syms, _, _, _, _), enum(E, V, P), int(I, P)) :- !,
    enum_values(Syms, E, Vs),
    nth0(I, Vs, V).
norm(ctx(_, _, Sps, _, _), sprite(S, P), int(I, P)) :- !,
    memberchk(sp(S, I, _, _, _), Sps).
norm(ctx(_, _, _, Sns, _), sound(S, P), int(I, P)) :- !,
    memberchk(snd(S, I, _), Sns).
norm(ctx(_, _, _, _, Strs), str(S, P), str(I, P)) :- !,
    nth0(I, Strs, S).
norm(_, frame(P), frame(P)) :- !.
norm(_, var(V, P), var(V, P)) :- !.
norm(_, bind(V, P), bind(V, P)) :- !.
norm(_, anon(P), anon(P)) :- !.
norm(Ctx, bin(Op, A0, B0, P), bin(Op, A, B, P)) :- !,
    norm(Ctx, A0, A),
    norm(Ctx, B0, B).
norm(Ctx, neg(A0, P), neg(A, P)) :- !, norm(Ctx, A0, A).
norm(Ctx, not(A0, P), not(A, P)) :- !, norm(Ctx, A0, A).
norm(Ctx, query(T, As0, P), query(T, As, P)) :- !, maplist(norm(Ctx), As0, As).
norm(Ctx, fn(F, As0, P), fn(F, As, P)) :- !, maplist(norm(Ctx), As0, As).
norm(Ctx, shape(K, As0, P), shape(K, As, P)) :- !, maplist(norm(Ctx), As0, As).
norm(Ctx, count(Cs0, P), count(Cs, P)) :- !, maplist(norm(Ctx), Cs0, Cs).
norm(Ctx, group(Cs0, P), group(Cs, P)) :- !, maplist(norm(Ctx), Cs0, Cs).
norm(Ctx, let(V, E0, P), let(V, E, P)) :- !, norm(Ctx, E0, E).
