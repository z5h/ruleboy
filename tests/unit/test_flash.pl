% Where the flash goes (compiler/flash.pl): reading `avr-nm -C -S -l`
% output, and sorting it into groups. The lines are real ones from the
% jukebox and sky_guard examples (paths shortened).

:- use_module('../../compiler/flash').
:- use_module(library(plunit)).

:- begin_tests(flash).

nm_text(T) :-
    atomic_list_concat(
      [ "000023f4 00000e2a T main\t/A/cores/arduino/main.cpp:33",
        "000008fb 00000500 t Arduboy2::font5x7",
        "00001d7a 00000464 T __vector_11\t/A/cores/arduino/USBCore.cpp:563",
        "000004f5 0000037e t snd_drums",
        "0000017b 0000037a t snd_groove",
        "00000180 0000000a t spr_city_pic",
        "0000172a 00000154 t rb_plat_song_poll",
        "0000187e 000000d8 t rb_text_column(unsigned char*, int, int, unsigned char)\t/W/jukebox/rb_text.h:37",
        "000014d0 0000014a t ArduboyTones::nextTone()\t/L/ArduboyTones/src/ArduboyTones.cpp:163",
        "00000fca 000003d2 t Sprites::drawBitmap(int, int, unsigned char const*)\t/L/Arduboy2/src/Sprites.cpp:73",
        "00001e7a 00000170 t st_missile_new(long, long, long, long)\t/W/sky_guard/sky_guard.ino:336",
        "000008e8 00000024 t st_launched_bits(unsigned char) [clone .constprop.22]\t/W/sky_guard/sky_guard.ino:903",
        "00000e20 00000005 t str_5",
        "00000e26 00000008 t str_6",
        "00000300 00000010 t r3()::pl3_0",
        "00004d60 00000044 T __udivmodsi4\t/J/libgcc/config/avr/lib1funcs.S:1638",
        "00000400 00000012 t vtable for Serial_",
        % aliases: one function at one address, counted once
        "00001c98 00000004 t EEPROMClass::read(int) [clone .isra.0] [clone .lto_priv.45]\t/A/libraries/EEPROM/src/EEPROM.h:42",
        "00001c98 00000004 t EEPROMClass::read(int) [clone .isra.0] [clone .lto_priv.46]\t/A/libraries/EEPROM/src/EEPROM.h:42",
        % RAM only: left out
        "00800591 00000001 b st_music_f",
        "0080015e 00000004 b song_start",
        % kept in flash as the starting value of a variable
        "00800101 00000004 d breakValue",
        % no size: left out
        "00000000 W __heap_end",
        ""
      ], "\n", T).

test(reads_flash_symbols) :-
    nm_text(T), nm_symbols(T, Syms),
    length(Syms, 19),
    memberchk(sym(0x23f4, 0xe2a, main, '/A/cores/arduino/main.cpp'), Syms),
    memberchk(sym(0x8fb, 0x500, 'Arduboy2::font5x7', ''), Syms),
    \+ memberchk(sym(_, _, st_music_f, _), Syms).

group_bytes(Groups, Key, Bytes) :- memberchk(group(Key, Bytes, _), Groups).
group_items(Groups, Key, Items) :- memberchk(group(Key, _, Items), Groups).

test(groups) :-
    nm_text(T), nm_symbols(T, Syms),
    flash_groups(Syms, 20000, Gs),
    group_bytes(Gs, rules, R), R =:= 0xe2a + 0x170 + 0x24,
    group_bytes(Gs, sounds, 1784),
    group_bytes(Gs, sprites, 10),
    group_bytes(Gs, grids, 16),
    group_bytes(Gs, text, 13),
    group_bytes(Gs, font, 1280),
    group_bytes(Gs, runtime, R2), R2 =:= 0x154 + 0xd8,
    group_bytes(Gs, tones, 0x14a),
    group_bytes(Gs, arduboy2, 0x3d2),
    group_bytes(Gs, core, C), C =:= 0x464 + 0x12 + 4,
    group_bytes(Gs, libc, L), L =:= 0x44 + 4,
    \+ group_bytes(Gs, other, _).

% Sprites and sounds by the game's names; functions without their
% arguments or clone suffixes; text strings have no useful names.
test(item_names) :-
    nm_text(T), nm_symbols(T, Syms),
    flash_groups(Syms, 20000, Gs),
    group_items(Gs, sounds, [drums-894, groove-890]),
    group_items(Gs, sprites, [city_pic-10]),
    group_items(Gs, rules, [main-3626, st_missile_new-368, st_launched_bits-36]),
    group_items(Gs, text, []).

% Biggest group first; what no symbol covers comes last.
test(order_and_unnamed) :-
    nm_text(T), nm_symbols(T, Syms),
    flash_groups(Syms, 20000, Gs),
    Gs = [group(rules, _, _)|_],
    last(Gs, group(unnamed, U, [])),
    foldl(add_group, Gs, 0, Sum), Sum =:= 20000,
    U > 0.

add_group(group(_, B, _), S0, S) :- S is S0 + B.

% The sketch's own font tables count as the font.
test(sketch_font) :-
    nm_symbols("00000100 000000e6 t rb_glyphs\n00000200 0000002e t rb_glyph_codes\n", Syms),
    flash_groups(Syms, 276, Gs),
    Gs == [group(font, 276, [rb_glyphs-230, rb_glyph_codes-46])].

:- end_tests(flash).
