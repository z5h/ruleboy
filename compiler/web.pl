/*  The web runner: the built sketch as WebAssembly in one HTML page.

    Plan: docs/implementation.md, "Web (platform_web.c, web_runner.html)".

    web_page/5 takes a sketch folder written by `ruleboy build` and adds
      - rb_font.h, Arduboy2's 5x7 font, read from the library in .arduino
        (make setup) when the compiler is loaded (embedded.pl), so the
        page draws text exactly as the device does;
      - NAME.wasm, compiled by clang for wasm32 and linked by wasm-ld;
      - NAME.html, web_runner.html with the wasm (base64), rb_trace.js,
        the highlighted source and rule table (web_source.pl) and
        Arduboy2's license text filled in.
*/

:- module(web,
          [ web_page/5,             % +Dir, +Name, +Source, +Checked, -Result
            wasm_build/3            % +Dir, +Name, -Result
          ]).

:- use_module(library(process)).
:- use_module(library(readutil)).
:- use_module(library(base64)).
:- use_module(library(lists)).
:- use_module(library(apply)).
:- use_module(web_source).
:- use_module(embedded).

%!  web_page(+Dir, +Name, +Source, +Checked, -Result)
%
%   Source is the .rboy file and Checked its checked program. Result is
%   ok(HtmlPath) or error(Msg), Msg a msg/4 term for messages.pl.

web_page(Dir, Name, Source, Checked, Result) :-
    wasm_build(Dir, Name, R0),
    (   R0 = ok(Wasm)
    ->  arduboy2(ok(_, License)),
        Checked = checked(Syms, Rules),
        read_file_to_codes(Source, Codes, [encoding(utf8)]),
        source_html(Codes, Syms, SourceHtml),
        rules_json(Codes, Rules, Syms, RulesJson),
        page(Dir, Name, Source, Wasm, License, SourceHtml-RulesJson, Html),
        Result = ok(Html)
    ;   Result = R0
    ).

%!  wasm_build(+Dir, +Name, -Result)
%
%   Compiles Dir/NAME.ino with the runtime into Dir/NAME.wasm. Result is
%   ok(WasmPath) or error(Msg). tools/wasm_dump.mjs runs the same file.

wasm_build(Dir, Name, Result) :-
    font_header(Dir, R1),
    tool(clang, Clang, R2),
    tool('wasm-ld', Ld, R3),
    (   member(R, [R1, R2, R3]), R \== ok
    ->  Result = R
    ;   compile_wasm(Dir, Name, Clang, Ld, Result)
    ).

% ---------------------------------------------------------------------
% The font

%   Writes Dir/rb_font.h from Arduboy2's font, which the compiler read
%   when it was loaded (embedded.pl).
font_header(Dir, Result) :-
    arduboy2(A),
    (   A = ok(Bytes, _)
    ->  directory_file_path(Dir, 'rb_font.h', Header),
        setup_call_cleanup(open(Header, write, S),
                           write_font(S, Bytes),
                           close(S)),
        Result = ok
    ;   A = missing(Lib),
        Result = error(msg(error, no_arduboy_lib, none, [Lib]))
    ).

write_font(S, Bytes) :-
    format(S, "/* Arduboy2's font5x7 (BSD license, see the page), written by ruleboy web. */~n", []),
    format(S, "static const uint8_t rb_font5x7[1280] = {~n", []),
    write_rows(S, Bytes),
    format(S, "};~n", []).

write_rows(_, []) :- !.
write_rows(S, Bytes) :-
    length(Row, 5),
    append(Row, Rest, Bytes), !,
    maplist(hex_text, Row, Hs),
    atomic_list_concat(Hs, ', ', Line),
    format(S, "    ~w,~n", [Line]),
    write_rows(S, Rest).

hex_text(B, T) :- format(atom(T), "0x~|~`0t~16r~2+", [B]).

% ---------------------------------------------------------------------
% Compiling

%   tool(+Name, -Path, -Result): the program on PATH, or for wasm-ld in
%   Homebrew's lld folders (lld is keg-only, so not on PATH).
tool(Name, Path, ok) :-
    absolute_file_name(path(Name), Path, [access(execute), file_errors(fail)]), !.
tool('wasm-ld', Path, ok) :-
    member(Dir, ['/opt/homebrew/opt/lld/bin', '/usr/local/opt/lld/bin']),
    directory_file_path(Dir, 'wasm-ld', Path),
    access_file(Path, execute), !.
tool(Name, _, error(msg(error, no_tool, none, [Name, Hint]))) :-
    tool_hint(Name, Hint).

tool_hint(clang, "install clang (on a Mac: `xcode-select --install`)").
tool_hint('wasm-ld', "install lld (on a Mac: `brew install lld`)").

compile_wasm(Dir, Name, Clang, Ld, Result) :-
    file_name_extension(Name, ino, Ino),
    file_name_extension(Name, wasm, WasmBase),
    Common = [ '--target=wasm32', '-O2', '-ffreestanding', '-nostdlib',
               '-fno-builtin', '-DRB_PLATFORM_WEB', '-DRB_TRACE', '-I.',
               '-Wall', '-Wno-unused-function' ],
    Steps = [ step(Clang, ['-std=c99', '-c', 'rb_common.c', '-o', 'web_common.o'|Common]),
              step(Clang, ['-std=c99', '-c', 'platform_web.c', '-o', 'web_platform.o'|Common]),
              step(Clang, ['-x', 'c++', '-std=c++11', '-fno-exceptions', '-fno-rtti',
                           '-c', Ino, '-o', 'web_game.o'|Common]),
              step(Ld, [ '--no-entry', '--allow-undefined', '--strip-all',
                         '--export=rb_web_start', '--export=rb_run_frame',
                         '--export=rb_web_screen', '--export=rb_web_fps',
                         '--export=rb_web_error_flag', '--export=rb_web_frames',
                         '--export=rb_web_trace', '--export=rb_web_inverted',
                         '-o', WasmBase,
                         'web_game.o', 'web_common.o', 'web_platform.o' ]) ],
    run_steps(Steps, Dir, Output),
    %   The objects would confuse the Arduino build of the same folder.
    forall(( member(O, ['web_common.o', 'web_platform.o', 'web_game.o']),
             directory_file_path(Dir, O, OP),
             exists_file(OP) ),
           delete_file(OP)),
    (   Output == ""
    ->  directory_file_path(Dir, WasmBase, Wasm),
        Result = ok(Wasm)
    ;   Result = error(msg(error, web_compile_failed, none, [Output]))
    ).

%   Runs each step in Dir until one fails or warns; Output is its
%   messages, or "" when all succeeded quietly.
run_steps([], _, "").
run_steps([step(Cmd, Args)|Steps], Dir, Output) :-
    process_create(Cmd, Args,
                   [ cwd(Dir), stdout(pipe(O)), stderr(pipe(E)), process(P) ]),
    read_string(O, _, Out),
    read_string(E, _, Err),
    close(O), close(E),
    process_wait(P, Status),
    split_string(Err, "\n", "", Ls),
    exclude(noise, Ls, Shown),
    atomic_list_concat(Shown, '\n', Shown1),
    string_concat(Out, Shown1, Msg),
    (   Status == exit(0), Msg == ""
    ->  run_steps(Steps, Dir, Output)
    ;   Output = Msg,
        Output \== ""
    ->  true
    ;   format(string(Output), "~w exited with ~w", [Cmd, Status])
    ).

%   macOS's xcrun cache notice, which a sandbox can trigger: harmless.
noise("").
noise(L) :- sub_string(L, _, _, _, "xcrun_db").

% ---------------------------------------------------------------------
% The page

%   The program's own text goes in last, so nothing in it is taken for a
%   placeholder.
page(Dir, Name, Source, Wasm, License, SourceHtml-RulesJson, Html) :-
    runtime_text('web_runner.html', Template),
    runtime_text('rb_trace.js', TraceJs),
    read_file_to_codes(Wasm, Codes, [type(binary)]),
    atom_codes(WasmAtom, Codes),
    base64(WasmAtom, Base64),
    file_base_name(Source, SourceBase),
    html_escape(SourceBase, SourceText),
    html_escape(Name, Title),
    html_escape(License, LicenseText),
    foldl(fill, [ '%%SOURCE%%'-SourceText, '%%TITLE%%'-Title,
                  '%%LICENSE%%'-LicenseText, '%%TRACE_JS%%'-TraceJs,
                  '%%WASM%%'-Base64, '%%RULES_JSON%%'-RulesJson,
                  '%%SOURCE_HTML%%'-SourceHtml ],
          Template, Page),
    file_name_extension(Name, html, HtmlBase),
    directory_file_path(Dir, HtmlBase, Html),
    setup_call_cleanup(open(Html, write, S, [encoding(utf8)]),
                       write(S, Page),
                       close(S)).

fill(Key-Value, T0, T) :-
    atomic_list_concat(Parts, Key, T0),
    atomic_list_concat(Parts, Value, T).

html_escape(In, Out) :-
    atom_codes(In, Cs),
    foldl(escape_code, Cs, Parts, []),
    atomic_list_concat(Parts, Out).

escape_code(0'&) --> !, ['&amp;'].
escape_code(0'<) --> !, ['&lt;'].
escape_code(0'>) --> !, ['&gt;'].
escape_code(0'") --> !, ['&quot;'].
escape_code(C) --> { char_code(A, C) }, [A].
