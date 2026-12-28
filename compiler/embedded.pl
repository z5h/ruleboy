/*  Files the compiler carries with it.

    The runtime files copied into every sketch, the web runner's template
    and script, and Arduboy2's font and license are read when this module
    is loaded, and kept as facts. So the compiler never looks for them on
    disk while it runs, and the standalone compiler (make dist), a saved
    state, carries them inside itself.

    Paths are relative to this file. Arduboy2 comes from .arduino/
    (make setup); without it, arduboy2/1 says where it was looked for.
*/

:- module(embedded,
          [ runtime_files/1,        % -Bases: the files every sketch gets
            runtime_text/2,         % ?Base, -Text
            arduboy2/1              % -ok(FontBytes, License) | missing(Dir)
          ]).

:- use_module(library(readutil)).
:- use_module(library(lists)).
:- use_module(library(apply)).

%   The files copied into every sketch folder, in this order.
runtime_files([ 'rb_platform.h', 'rb_fill.h', 'rb_draw.h', 'rb_text.h',
                'rb_circle.h', 'rb_shapes.h', 'rb_song.h', 'rb_common.c',
                'platform_headless.c',
                'platform_arduboy.cpp', 'platform_web.c' ]).

%   Read only by the web runner.
web_files([ 'web_runner.html', 'rb_trace.js' ]).

%!  runtime_text(?Base, -Text)
%
%   The text of runtime/Base, as it was when the compiler was loaded.

%!  arduboy2(-Result)
%
%   ok(FontBytes, License): Arduboy2's 5x7 font (1280 bytes) and the
%   license section of its LICENSE.txt. missing(Dir) if the library was
%   not found in Dir.

%   Expands the two directives below into facts at load time.
term_expansion((:- embed_runtime), Facts) :-
    prolog_load_context(directory, Here),
    runtime_files(Sketch),
    web_files(Web),
    append(Sketch, Web, Bases),
    maplist(runtime_fact(Here), Bases, Facts).
term_expansion((:- embed_arduboy2), arduboy2(Result)) :-
    prolog_load_context(directory, Here),
    directory_file_path(Here, '../.arduino/libraries/Arduboy2', Lib0),
    absolute_file_name(Lib0, Lib),
    arduboy2_from(Lib, Result).

runtime_fact(Here, Base, runtime_text(Base, Text)) :-
    directory_file_path(Here, '../runtime', Dir),
    directory_file_path(Dir, Base, Path),
    read_file_to_string(Path, Text, [encoding(utf8)]).

arduboy2_from(Lib, Result) :-
    directory_file_path(Lib, 'src/Arduboy2Data.cpp', Data),
    directory_file_path(Lib, 'LICENSE.txt', LicenseFile),
    (   exists_file(Data), exists_file(LicenseFile)
    ->  read_file_to_string(Data, DataText, []),
        font_bytes(DataText, Bytes),
        length(Bytes, 1280),
        read_file_to_string(LicenseFile, All, []),
        license_text(All, License),
        Result = ok(Bytes, License)
    ;   Result = missing(Lib)
    ).

%   The bytes of the font5x7 array in Arduboy2Data.cpp.
font_bytes(Text, Bytes) :-
    sub_string(Text, B, _, _, "font5x7[] = {"),
    sub_string(Text, B, _, 0, From),
    sub_string(From, Open, _, _, "{"),
    sub_string(From, Close, _, _, "};"),
    Start is Open + 1,
    Len is Close - Start,
    sub_string(From, Start, Len, _, Body), !,
    split_string(Body, ",\n", " \t\r", Tokens),
    convlist(hex_byte, Tokens, Bytes).

hex_byte(Token, Byte) :-
    sub_string(Token, 0, 2, _, "0x"),
    number_string(Byte, Token).

%   The license section of Arduboy2's LICENSE.txt, between Doxygen's
%   \verbatim and \endverbatim.
license_text(All, Text) :-
    (   sub_string(All, B, _, _, "\\verbatim\n"),
        sub_string(All, E, _, _, "\\endverbatim"),
        Start is B + 10, Len is E - Start, Len > 0
    ->  sub_string(All, Start, Len, _, Text)
    ;   Text = All
    ).

:- embed_runtime.
:- embed_arduboy2.
