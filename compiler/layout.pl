/*  Storage layout: set vs pool, field C types, memory.

    Spec: docs/spec.md, "Compilation to C: Storage" and "Memory".

    The layout is a fixed function of the declarations, so the generated
    code and the interpreter agree on canonical order. These predicates
    work on resolved fact symbols (resolve.pl) and do not depend on any
    other compiler module.
*/

:- module(layout,
          [ storage/6,              % +Kind, +FieldNames, +Key, +DomainSizes, +Cap, -Storage
            set_domain_limit/1,     % -Limit
            field_ctype/3,          % +FieldType, -CType, -Bytes
            fact_bytes/2,           % +FactSym, -Bytes
            record_bytes/2,         % +Fields, -Bytes
            memory_table/3          % +SymPairs, -Rows, -Total
          ]).

:- use_module(library(apply)).
:- use_module(library(lists)).
:- use_module(library(pairs)).

set_domain_limit(1024).

%!  storage(+Kind, +FieldNames, +Key, +DomainSizes, +Cap, -Storage)
%
%   Storage is set(Domain) or pool. Set storage is used for a state type
%   whose key covers all of its fields, whose fields are all ranges, enums
%   or bool (DomainSizes holds an integer for each), whose domain, the
%   product of the field domain sizes, is at most 1024, and whose Cap (an
%   integer, or none) is not smaller than the domain. Key is a list of
%   field names, or none.

storage(state, Names, Key, Sizes, Cap, set(Domain)) :-
    Key \== none,
    msort(Key, K),
    msort(Names, K),
    maplist(integer, Sizes),
    foldl(multiply, Sizes, 1, Domain),
    set_domain_limit(Max),
    Domain =< Max,
    \+ ( integer(Cap), Cap < Domain ), !.
storage(_, _, _, _, _, pool).

multiply(S, P0, P) :- P is P0 * S.

%!  field_ctype(+FieldType, -CType, -Bytes)
%
%   The smallest of int8_t, uint8_t, int16_t, uint16_t that holds the
%   field. Enums, bool, sprite and sound use uint8_t.

field_ctype(i8, int8_t, 1) :- !.
field_ctype(u8, uint8_t, 1) :- !.
field_ctype(i16, int16_t, 2) :- !.
field_ctype(u16, uint16_t, 2) :- !.
field_ctype(range(Lo, Hi), CType, Bytes) :- !,
    (   Lo >= -128, Hi =< 127  -> CType = int8_t,   Bytes = 1
    ;   Lo >= 0,    Hi =< 255  -> CType = uint8_t,  Bytes = 1
    ;   Lo >= -32768, Hi =< 32767 -> CType = int16_t, Bytes = 2
    ;   CType = uint16_t, Bytes = 2
    ).
field_ctype(_, uint8_t, 1).

record_bytes(Fields, Bytes) :-
    foldl(add_field_bytes, Fields, 0, Bytes).

add_field_bytes(field(_, T), B0, B) :-
    field_ctype(T, _, N),
    B is B0 + N.

%!  fact_bytes(+FactSym, -Bytes)
%
%   Pool: cap x record size, plus ceil(2 x cap / 8) flag bytes, plus cap
%   Set: 2 x ceil(domain / 8).

%!  memory_table(+SymPairs, -Rows, -Total)
%
%   SymPairs: Name-Sym pairs (resolve.pl); only fact types are counted.
%   Rows: row(Name, Storage, Cap, Bytes), system types first, then user
%   types in declaration order.

memory_table(Pairs, Rows, Total) :-
    findall(Key-row(N, St, Cap, B),
            ( member(N-Sym, Pairs),
              Sym = fact(_, _, Cap, _, _, _, St, Pos),
              fact_bytes(Sym, B),
              row_order(N, Pos, Key) ),
            Keyed),
    keysort(Keyed, Sorted),
    pairs_values(Sorted, Rows),
    foldl(add_row_bytes, Rows, 0, Total).

add_row_bytes(row(_, _, _, B), T0, T) :- T is T0 + B.

row_order(N, builtin, 0-I-0) :- !,
    nth0(I, [pressed, released, held, started], N).
row_order(_, pos(L, C), 1-L-C).

fact_bytes(fact(_, _, _, _, _, _, set(Domain), _), Bytes) :- !,
    Bytes is 2 * ((Domain + 7) // 8).
fact_bytes(fact(_, Fields, Cap, _, _, _, pool, _), Bytes) :-
    record_bytes(Fields, Rec),
    Flags is (2 * Cap + 7) // 8,
    Bytes is Cap * Rec + Flags.
