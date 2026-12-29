/*  Where a game's flash goes: `ruleboy hex --sizes`.

    Plan: docs/implementation.md, "Device".

    device.pl runs avr-nm on the compiled .elf; this module reads its
    output and sorts every piece of flash into groups a game's author can
    act on: their rules, sprites, sounds, text, grids, Ruleboy's runtime,
    the libraries, and the Arduino core that every game carries. Pure, so
    it has unit tests.

    The build uses link-time optimisation, which folds the generated
    rb_run_frame, the phases and most rules into `main`, so `main` counts
    as the game's rules.
*/

:- module(flash,
          [ nm_symbols/2,           % +Text, -Syms
            flash_groups/3          % +Syms, +Flash, -Groups
          ]).

:- use_module(library(apply)).
:- use_module(library(lists)).
:- use_module(library(pairs)).

%!  nm_symbols(+Text, -Syms)
%
%   The symbols in flash from the output of `avr-nm -C -S -l`, as
%   sym(Addr, Size, Name, File) with File '' when avr-nm gives none.
%   Each line is "ADDR SIZE TYPE NAME", then a tab and FILE:LINE if
%   known. Types t, w and v are code and constant data; d is variables
%   with a starting value, which are kept in flash too. Symbols at the
%   same address and size (aliases) are counted once.

nm_symbols(Text, Syms) :-
    split_string(Text, "\n", "\r", Lines),
    foldl(nm_line, Lines, Syms0, []),
    sort(1, @<, Syms0, ByAddr0),
    dedup(ByAddr0, Syms).

nm_line(Line, Syms, Rest) :-
    (   split_string(Line, "\t", "", [Main|Loc]),
        split_string(Main, " ", "", [A, S, T|NameWords]),
        NameWords \== [],
        string_lower(T, TL), memberchk(TL, ["t", "w", "v", "d"]),
        hex_number(A, Addr), hex_number(S, Size)
    ->  atomic_list_concat(NameWords, ' ', Name),
        loc_file(Loc, File),
        Syms = [sym(Addr, Size, Name, File)|Rest]
    ;   Syms = Rest
    ).

hex_number(S, N) :-
    string_concat("0x", S, H),
    catch(number_string(N, H), _, fail),
    integer(N).

%   FILE:LINE to FILE.
loc_file([L|_], File) :-
    split_string(L, ":", "", Parts),
    append(FileParts, [_Line], Parts), FileParts \== [], !,
    atomic_list_concat(FileParts, ':', File).
loc_file(_, '').

dedup([], []).
dedup([S|Ss], [S|Rs]) :-
    S = sym(A, Z, _, _),
    exclude(same_place(A, Z), Ss, Ss1),
    dedup(Ss1, Rs).

same_place(A, Z, sym(A, Z, _, _)).

%!  flash_groups(+Syms, +Flash, -Groups)
%
%   Groups is a list of group(Key, Bytes, Items), biggest first, with
%   Items the group's five biggest pieces as Name-Bytes (pieces with the
%   same short name, such as a function's clones, are added together).
%   Key is one of rules, sprites, sounds, text, grids, runtime, font,
%   arduboy2, tones, core, libc, other. A last group(unnamed, Bytes, [])
%   holds what no symbol covers (the interrupt table, padding), when
%   Flash, the total from arduino-cli, is larger than the sum.

flash_groups(Syms, Flash, Groups) :-
    maplist(keyed, Syms, Keyed),
    keysort(Keyed, Sorted),
    group_pairs_by_key(Sorted, ByKey),
    maplist(group, ByKey, Gs0),
    sort(2, @>=, Gs0, Gs),
    foldl(add_size, Syms, 0, Named),
    Rest is Flash - Named,
    (   Rest > 0
    ->  append(Gs, [group(unnamed, Rest, [])], Groups)
    ;   Groups = Gs
    ).

add_size(sym(_, Z, _, _), S0, S) :- S is S0 + Z.

keyed(sym(_, Z, Name0, File), Key-(Short-Z)) :-
    (   atom_concat('vtable for ', Name, Name0) -> true ; Name = Name0 ),
    group_of(Name, File, Key),
    short_name(Name, Short0),
    shown_name(Key, Short0, Short).

%   Sprites and sounds by the names in the game.
shown_name(sprites, N0, N) :- atom_concat(spr_, N, N0), !.
shown_name(sounds, N0, N) :- atom_concat(snd_, N, N0), !.
shown_name(_, N, N).

%   Text strings are numbered (str_N), which says nothing: no items.
group(text-Items, group(text, Bytes, [])) :- !,
    pairs_values(Items, Sizes),
    sum_list(Sizes, Bytes).
group(Key-Items, group(Key, Bytes, Top)) :-
    pairs_values(Items, Sizes),
    sum_list(Sizes, Bytes),
    keysort(Items, ByName),
    group_pairs_by_key(ByName, Named),
    maplist(total, Named, Totals),
    transpose_pairs(Totals, BySize0),       % Size-Name, ascending
    reverse(BySize0, BySize),
    first(5, BySize, Top0),
    maplist(swap, Top0, Top).

total(N-Zs, N-Z) :- sum_list(Zs, Z).
swap(Z-N, N-Z).

first(N, Xs, Ys) :-
    length(Xs, L),
    (   L =< N -> Ys = Xs ; length(Ys, N), append(Ys, _, Xs) ).

%   The name without its argument list or [clone ...] suffix.
short_name(Name, Short) :-
    (   sub_atom(Name, 0, _, _, 'global constructors')
    ->  Short = 'global constructors'
    ;   sub_atom(Name, B, _, _, '('), B > 0
    ->  sub_atom(Name, 0, B, _, Short)
    ;   sub_atom(Name, B, _, _, ' [')
    ->  sub_atom(Name, 0, B, _, Short)
    ;   sub_atom(Name, B, _, _, '.constprop')
    ->  sub_atom(Name, 0, B, _, Short)
    ;   Short = Name
    ).

%   group_of(+Name, +File, -Key): the first rule that matches.
group_of(main, _, rules) :- !.
group_of(Name, _, sprites) :- sub_atom(Name, 0, _, _, spr_), !.
group_of(Name, _, sounds) :- sub_atom(Name, 0, _, _, snd_), !.
group_of(Name, _, text) :- sub_atom(Name, 0, _, _, str_), !.
group_of(Name, _, grids) :- grid_table(Name), !.
group_of(Name, _, font) :-
    (   sub_atom(Name, 0, _, _, rb_glyph)
    ;   sub_atom(Name, 0, _, _, 'Arduboy2::font5x7')
    ), !.
group_of(_, File, rules) :- file_name_extension(_, ino, File), !.
group_of(Name, _, rules) :- generated(Name), !.
group_of(Name, File, runtime) :-
    (   file_base_name(File, B), ( sub_atom(B, 0, _, _, rb_) ; sub_atom(B, 0, _, _, platform_) )
    ;   sub_atom(Name, 0, _, _, rb_)
    ;   sub_atom(Name, 0, _, _, song)
    ), !.
group_of(Name, File, tones) :-
    ( sub_atom(File, _, _, _, '/ArduboyTones/') ; sub_atom(Name, 0, _, _, 'ArduboyTones') ), !.
group_of(Name, File, arduboy2) :-
    (   sub_atom(File, _, _, _, '/Arduboy2/')
    ;   sub_atom(Name, 0, _, _, 'Arduboy2')
    ;   sub_atom(Name, 0, _, _, 'Sprites')
    ), !.
group_of(Name, File, core) :-
    (   sub_atom(File, _, _, _, '/cores/arduino/')
    ;   sub_atom(File, _, _, _, '/libraries/EEPROM/')
    ;   sub_atom(Name, 0, _, _, '__vector_')
    ;   sub_atom(Name, 0, _, _, 'global constructors')
    ;   member(P, ['USB', 'Serial', 'Print', 'Send', 'CDC', 'PluggableUSB',
                   'Recv', '_cdc', '_usb', 'STRING_', 'timer0', 'delay', 'micros',
                   'millis', 'Stream']),
        sub_atom(Name, 0, _, _, P)
    ), !.
group_of(Name, File, libc) :-
    (   sub_atom(File, _, _, _, '/libgcc/')
    ;   sub_atom(Name, 0, _, _, '__')
    ;   sub_atom(Name, 0, _, _, eeprom_)
    ;   memberchk(Name, [breakValue, malloc, free])
    ), !.
group_of(_, _, other).

%   Names the generated sketch uses (codegen.pl): stores st_T_..., rules
%   rN, phases run_P, guards g_..., actions rb_act_..., the frame.
generated(Name) :-
    (   sub_atom(Name, 0, _, _, st_)
    ;   sub_atom(Name, 0, _, _, run_)
    ;   sub_atom(Name, 0, _, _, g_)
    ;   sub_atom(Name, 0, _, _, rb_act_)
    ;   sub_atom(Name, 0, _, _, rb_sprite_)
    ;   memberchk(Name, [rb_commit, rb_run_frame, rb_power_on, rb_song_req,
                         rb_invert_req, rb_restart_req, rb_fps])
    ;   atom_codes(Name, [0'r, D|_]), code_type(D, digit)
    ), !.

%   A grid or list table, plR_N, maybe inside its rule (rN()::plR_N).
grid_table(Name) :-
    atomic_list_concat(Parts, '::', Name),
    last(Parts, Tail),
    atom_codes(Tail, [0'p, 0'l, D|_]),
    code_type(D, digit).
