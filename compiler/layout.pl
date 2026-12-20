/*  Storage layout: set vs pool, field sizes, memory.

    Spec: docs/spec.md, "Compilation to C: Storage" and "Memory".
    M2 needs only the storage decision (a check depends on it); M3 adds
    field C types, bytes per type and the memory report.
*/

:- module(layout,
          [ storage/5,              % +Kind, +FieldNames, +Key, +DomainSizes, -Storage
            set_domain_limit/1      % -Limit
          ]).

set_domain_limit(1024).

%!  storage(+Kind, +FieldNames, +Key, +DomainSizes, -Storage)
%
%   Storage is set or pool. Set storage is used for a state type whose key
%   covers all of its fields, whose fields are all ranges, enums or bool
%   (DomainSizes holds an integer for each), and whose domain, the product
%   of the field domain sizes, is at most 1024. Key is a list of field
%   names, or none.

storage(state, Names, Key, Sizes, set) :-
    Key \== none,
    msort(Key, K),
    msort(Names, K),
    maplist(integer, Sizes),
    foldl([S, P0, P]>>(P is P0 * S), Sizes, 1, Domain),
    set_domain_limit(Max),
    Domain =< Max, !.
storage(_, _, _, _, pool).
