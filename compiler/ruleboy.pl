/*  Ruleboy compiler command line.

    swipl compiler/ruleboy.pl <command> file.rboy [options]

    Commands:
      parse   print the AST (developer command; --pos keeps positions)
      check   errors and warnings
      report  check, then the memory table and the cost of every rule
      interp  run the reference interpreter and print the dump
              (--inputs script.txt, --seed N, --frames N); errors and
              warnings go to stderr
      build   write the Arduino sketch folder OUT/NAME/ (NAME.ino plus the
              runtime files); -o OUT, default out
      web     build, then the web runner page OUT/NAME/NAME.html (needs
              clang, wasm-ld and the Arduboy2 library from make setup)
      run     web, then open the page in the browser
      hex     build, then compile for the Arduboy with arduino-cli; the
              .hex (for Ardens) goes to OUT/NAME/build/
      upload  hex, then send the game to the Arduboy (--port P to choose
              the USB port; otherwise the Arduboy is found)
              hex and upload take --sizes: where the flash goes, in groups
              (your rules, sprites, sounds, libraries...), with the biggest
              pieces of each

    Options: --store-budget N (default 1000 bytes), --cost-limit N
    (default 160000 / fps checks per frame), --debug (build: blink a
    marker while the error flag is set), --profile (build: show the
    worst frame time in microseconds).
*/

:- module(ruleboy,
          [ run_command/5           % +Command, +File, +Options, +Out, -Status
          ]).

:- use_module(library(main)).
:- use_module(library(option)).
:- use_module(lexer).
:- use_module(parser).
:- use_module(ast).
:- use_module(resolve).
:- use_module(check).
:- use_module(layout).
:- use_module(cost).
:- use_module(ir).
:- use_module(codegen).
:- use_module(messages).
:- use_module(web).
:- use_module(embedded).
:- use_module(device).
:- use_module(flash).
:- use_module(library(process)).
:- use_module('../interp/interp').
:- use_module('../interp/inputs').
:- use_module('../interp/dump').
:- use_module(library(pairs)).
:- use_module(library(apply)).
:- use_module(library(lists)).
:- use_module(library(occurs)).

:- initialization(main, main).

main(Argv) :-
    argv_options(Argv, Positional, Options),
    (   Positional = [Cmd, File]
    ->  run_command(Cmd, File, Options, user_output, Status),
        halt(Status)
    ;   program_name(Prog),
        print_text(user_error, usage, [Prog]),
        halt(2)
    ).

%   How the compiler was started: `ruleboy` when it is the standalone
%   compiler (make dist), a saved state run as `swipl -x ruleboy`.
program_name(Name) :-
    current_prolog_flag(os_argv, Argv),
    (   append(_, ['-x', State|_], Argv)
    ->  file_base_name(State, Name)
    ;   Name = 'swipl compiler/ruleboy.pl'
    ).

%!  run_command(+Command, +File, +Options, +Out, -Status)
%
%   Runs Command on File, writing results and messages to Out. Status is
%   0 on success, 1 when the program has errors, 2 for usage errors.

run_command(parse, File, Options, Out, Status) :- !,
    front_end(File, Result),
    (   Result = ok(Program)
    ->  write_program(Out, Program, Options),
        Status = 0
    ;   Result = errors(Msgs),
        print_msgs(Out, File, Msgs),
        Status = 1
    ).
run_command(check, File, Options, Out, Status) :- !,
    checked_file(File, Options, Out, _, Status).
run_command(report, File, Options, Out, Status) :- !,
    checked_file(File, Options, Out, Checked, Status),
    (   Status == 0
    ->  report(Checked, Options, Report),
        print_report(Out, Report)
    ;   true
    ).
run_command(interp, File, Options, Out, Status) :- !,
    option(msg_stream(Err), Options, user_error),
    checked_file(File, Options, Err, Checked, Status0),
    (   Status0 == 0
    ->  (   script(Options, Script, Status1),
            Status1 == 0
        ->  run(Checked, Script, Options, Blocks),
            write_blocks(Out, Blocks),
            Status = 0
        ;   Status = 2
        )
    ;   Status = Status0
    ).
run_command(build, File, Options, Out, Status) :- !,
    built(File, Options, Out, _, _, Ino, Status),
    (   Status == 0
    ->  print_msgs(Out, File, [msg(info, built, none, [Ino])])
    ;   true
    ).
run_command(web, File, Options, Out, Status) :- !,
    web_command(File, Options, Out, Status, _).
run_command(run, File, Options, Out, Status) :- !,
    web_command(File, Options, Out, Status0, Html),
    (   Status0 == 0
    ->  open_page(File, Html, Out, Status)
    ;   Status = Status0
    ).
run_command(hex, File, Options, Out, Status) :- !,
    device_command(hex, File, Options, Out, Status).
run_command(upload, File, Options, Out, Status) :- !,
    device_command(upload, File, Options, Out, Status).
run_command(Cmd, _, _, Out, 2) :-
    program_name(Prog),
    print_text(Out, unknown_command, [Cmd, Prog]).

%!  built(+File, +Options, +Out, -Checked, -OutDir, -Ino, -Status)
%
%   Checks File, then writes its sketch folder (build/5). Status is 0 if
%   both worked; otherwise the messages have been printed.

built(File, Options, Out, Checked, OutDir, Ino, Status) :-
    checked_file(File, Options, Out, Checked, Status0),
    option(out(OutDir), Options, out),
    (   Status0 == 0
    ->  build(File, Checked, OutDir, Options, R),
        (   R = ok(Ino)
        ->  Status = 0
        ;   R = error(Msg),
            print_msgs(Out, File, [Msg]),
            Status = 1
        )
    ;   Status = Status0
    ).

%!  web_command(+File, +Options, +Out, -Status, -Html)
%
%   build, then the web page OUT/NAME/NAME.html (compiler/web.pl).

web_command(File, Options, Out, Status, Html) :-
    built(File, Options, Out, Checked, _, Ino, Status0),
    (   Status0 == 0
    ->  file_directory_name(Ino, Dir),
        file_base_name(Dir, Name),
        web_page(Dir, Name, File, Checked, Result),
        (   Result = ok(Html)
        ->  print_msgs(Out, File, [msg(info, web_built, none, [Html])]),
            Status = 0
        ;   Result = error(Msg),
            print_msgs(Out, File, [Msg]),
            Status = 1
        )
    ;   Status = Status0
    ).

%!  device_command(+What, +File, +Options, +Out, -Status)
%
%   build, then compile for the Arduboy with arduino-cli (hex), and
%   send the game to it (upload). compiler/device.pl.

device_command(What, File, Options, Out, Status) :-
    built(File, Options, Out, _, OutDir, Ino, Status0),
    (   Status0 == 0
    ->  file_directory_name(Ino, Dir),
        file_base_name(Dir, Name),
        (   What == hex
        ->  device_hex(Dir, OutDir, Name, Result),
            Done = ok(Hex, Sizes)-hex_built-[Hex, Sizes]
        ;   device_upload(Dir, OutDir, Name, Options, Result),
            Done = ok(Port, Sizes)-uploaded-[Port, Sizes]
        ),
        (   Done = Result-Code-Args
        ->  print_msgs(Out, File, [msg(info, Code, none, Args)]),
            (   option(sizes(true), Options)
            ->  Result = ok(_, Sizes),
                flash_breakdown(Dir, OutDir, Name, Sizes, File, Out, Status)
            ;   Status = 0
            )
        ;   Result = error(Msg),
            print_msgs(Out, File, [Msg]),
            Status = 1
        )
    ;   Status = Status0
    ).

%   --sizes: where the flash goes (device.pl runs avr-nm, flash.pl sorts
%   its output into groups).
flash_breakdown(Dir, OutDir, Name, Sizes, File, Out, Status) :-
    flash_symbols(Dir, OutDir, Name, R),
    (   R = ok(Text), Sizes = sizes(Flash, Max, _, _)
    ->  nm_symbols(Text, Syms),
        flash_groups(Syms, Flash, Groups),
        print_flash(Out, Flash, Max, Groups),
        Status = 0
    ;   R = error(Msg)
    ->  print_msgs(Out, File, [Msg]),
        Status = 1
    ;   print_msgs(Out, File, [msg(error, no_avr_nm, none, [])]),
        Status = 1
    ).

%   Opens the page in the default browser (macOS `open`, elsewhere
%   `xdg-open`). If that fails, says where the page is.
open_page(_File, Html, _Out, 0) :-
    (   current_prolog_flag(apple, true) -> Opener = open ; Opener = 'xdg-open' ),
    absolute_file_name(Html, Abs),
    catch(( process_create(path(Opener), [Abs],
                           [ stdout(null), stderr(null), process(P) ]),
            process_wait(P, exit(0)) ),
          _, fail), !.
open_page(File, Html, Out, 0) :-
    print_msgs(Out, File, [msg(info, open_page, none, [Html])]).

%!  checked_file(+File, +Options, +Out, -Checked, -Status)
%
%   Runs the front end and every check, printing errors and warnings.
%   Status is 1 if there is any error.

checked_file(File, Options, Out, Checked, Status) :-
    front_end(File, Result),
    (   Result = ok(Program)
    ->  analyse(Program, Options, Checked, Msgs)
    ;   Result = errors(Msgs)
    ),
    sort_msgs(Msgs, Sorted),
    print_msgs(Out, File, Sorted),
    (   memberchk(msg(error, _, _, _), Msgs) -> Status = 1 ; Status = 0 ).

%!  analyse(+Program, +Options, -Checked, -Msgs)
%
%   Resolution, checks, and then (if those found no errors) the memory
%   budget and cost limit. All errors and warnings are collected.

analyse(Program, Options, Checked, Msgs) :-
    resolve(Program, Syms, Msgs1),
    check(Program, Syms, Checked, Msgs2),
    append(Msgs1, Msgs2, Msgs12),
    (   memberchk(msg(error, _, _, _), Msgs12)
    ->  Msgs = Msgs12
    ;   report(Checked, Options, Report),
        limits(Report, Msgs3),
        append(Msgs12, Msgs3, Msgs)
    ).

%!  report(+Checked, +Options, -Report)
%
%   Report = report(MemoryRows, MemoryTotal, Budget, PhaseCosts,
%                   FrameCost, CostLimit, OnceCosts). OnceCosts are start
%   and restart, which are not part of a frame.
%
%   Defaults, measured on the device build in M6 (docs/implementation.md,
%   Budgets): Arduboy2 and the runtime take 1216 of the 2560 bytes of RAM
%   and the stack needs about 230, so the store gets 1000. A candidate
%   check takes about 50 cycles at 16 MHz; matching may use half a frame,
%   8000000 / fps cycles, hence 160000 / fps checks.

report(checked(Syms, Rules), Options,
       report(Rows, Total, Budget, PhaseCosts, Frame, Limit, OnceCosts)) :-
    syms_table(Syms, Pairs),
    memory_table(Pairs, Rows, Total),
    option(store_budget(Budget), Options, 1000),
    frame_costs(Syms, Rules, PhaseCosts),
    foldl(add_phase_cost, PhaseCosts, 0, Frame),
    syms_fps(Syms, Fps),
    DefaultLimit is 160000 // Fps,
    option(cost_limit(Limit), Options, DefaultLimit),
    once_costs(Syms, Rules, OnceCosts).

add_phase_cost(phase(_, C, _), A0, A) :- A is A0 + C.

limits(report(Rows, Total, Budget, PhaseCosts, Frame, Limit, _), Msgs) :-
    (   Total > Budget
    ->  Msgs1 = [msg(error, store_budget, none, [Total, Budget, Rows])]
    ;   Msgs1 = []
    ),
    (   integer(Limit), Frame > Limit
    ->  Msgs2 = [msg(error, cost_limit, none, [Frame, Limit, PhaseCosts])]
    ;   Msgs2 = []
    ),
    append(Msgs1, Msgs2, Msgs).

opt_type(pos, pos, boolean).
opt_type(debug, debug, boolean).
opt_type(profile, profile, boolean).
opt_type(o, out, file).
opt_type(out, out, file).
opt_type(store_budget, store_budget, nonneg).
opt_type(cost_limit, cost_limit, nonneg).
opt_type(inputs, inputs, file).
opt_type(seed, seed, nonneg).
opt_type(frames, frames, nonneg).
opt_type(port, port, atom).
opt_type(sizes, sizes, boolean).

%!  build(+File, +Checked, +OutDir, +Options, -Result)
%
%   Writes OutDir/NAME/NAME.ino and copies the runtime files next to it,
%   so the folder is a complete sketch (docs/implementation.md,
%   Repository layout). rb_config.h records the build options: --debug
%   defines RB_DEBUG (the error marker), --profile RB_PROFILE (the worst
%   frame time on screen). Result is ok(Ino), or error(Msg) when the game
%   prints text but the compiler has no Arduboy2 font (no make setup).

build(File, Checked, OutDir, Options, Result) :-
    program_ir(Checked, IR),
    (   prints_text(IR), arduboy2(missing(Lib))
    ->  Result = error(msg(error, no_arduboy_lib, none, [Lib]))
    ;   write_sketch(File, IR, OutDir, Options, Ino),
        Result = ok(Ino)
    ).

prints_text(IR) :-
    sub_term(A, IR), nonvar(A),
    ( A = action(text, _) ; A = action(number, _) ), !.

write_sketch(File, IR, OutDir, Options, Ino) :-
    file_base_name(File, Base),
    file_name_extension(Name, _, Base),
    directory_file_path(OutDir, Name, Dir),
    make_directory_path(Dir),
    generate(IR, Base, Text),
    file_name_extension(Name, ino, InoBase),
    directory_file_path(Dir, InoBase, Ino),
    setup_call_cleanup(open(Ino, write, S, [encoding(utf8)]),
                       write(S, Text),
                       close(S)),
    directory_file_path(Dir, 'rb_config.h', Config),
    findall(D, ( config_define(Opt, D), option(Opt, Options) ), Defs0),
    shape_kinds(IR, Kinds),
    songs_define(IR, Songs),
    append(Defs0, [Kinds, Songs], Defs),
    atomic_list_concat(Defs, Lines),
    format(string(ConfigText), "/* Build options, written by ruleboy build. */~n~w", [Lines]),
    setup_call_cleanup(open(Config, write, CS), write(CS, ConfigText), close(CS)),
    runtime_files(Rs),
    maplist(write_runtime_file(Dir), Rs).

%   The runtime files are carried by the compiler (embedded.pl).
write_runtime_file(Dir, R) :-
    runtime_text(R, Text),
    directory_file_path(Dir, R, To),
    setup_call_cleanup(open(To, write, S, [encoding(utf8)]),
                       write(S, Text),
                       close(S)).

config_define(debug(true), '#define RB_DEBUG 1\n').
config_define(profile(true), '#define RB_PROFILE 1\n').

%   RB_SH_KINDS: a bit for each kind of shape the program uses in
%   touches or onscreen, numbered as runtime/rb_platform.h numbers them,
%   so rb_shapes.h leaves out the code for the others.
shape_kinds(IR, Line) :-
    findall(Bit, ( sub_term(S, IR), nonvar(S), S = shape(K, _, _),
                   shape_number(K, N), Bit is 1 << N ), Bits0),
    sort(Bits0, Bits),
    sum_list(Bits, Mask),
    format(atom(Line), '#define RB_SH_KINDS ~d\n', [Mask]).

%   RB_SONGS: 1 if the program calls `song`, so the runtime's song player
%   is left out of games that don't.
songs_define(IR, Line) :-
    (   sub_term(A, IR), nonvar(A), A = action(song, _)
    ->  V = 1
    ;   V = 0
    ),
    format(atom(Line), '#define RB_SONGS ~d\n', [V]).

shape_number(pixel, 0).
shape_number(line, 1).
shape_number(rect, 2).
shape_number(fill, 3).
shape_number(circle, 4).
shape_number(disc, 5).
shape_number(draw, 6).

%!  script(+Options, -Script, -Status)
%
%   The input script named by --inputs, or an empty one (no buttons).

script(Options, Script, Status) :-
    (   option(inputs(File), Options)
    ->  (   exists_file(File)
        ->  catch(( read_script(File, Script), Status = 0 ),
                  error(domain_error(_, What), _),
                  ( bad_script(File, What), Status = 2 ))
        ;   print_msgs(user_error, File, [msg(error, inputs_not_found, none, [])]),
            Status = 2
        )
    ;   Script = script(none, none, []),
        Status = 0
    ).

bad_script(File, What) :-
    print_msgs(user_error, File, [msg(error, bad_script, none, [What])]).

%!  sort_msgs(+Msgs, -Sorted)
%
%   By position (file-level messages first), keeping the order of
%   messages at the same position.

sort_msgs(Msgs, Sorted) :-
    map_list_to_pairs(msg_key, Msgs, Keyed),
    keysort(Keyed, SortedPairs),
    pairs_values(SortedPairs, Sorted0),
    remove_dup_msgs(Sorted0, Sorted).

msg_key(msg(_, _, pos(L, C), _), L-C) :- !.
msg_key(_, 0-0).

remove_dup_msgs([], []).
remove_dup_msgs([M|Ms], [M|Rs]) :-
    exclude(==(M), Ms, Ms1),
    remove_dup_msgs(Ms1, Rs).

%!  front_end(+File, -Result)
%
%   Lexes and parses File. Result is ok(Program) or errors(Msgs); syntax
%   errors stop at the first one.

front_end(File, Result) :-
    (   exists_file(File)
    ->  catch(( parse_file(File, Program), Result = ok(Program) ),
              rb_error(Msg),
              Result = errors([Msg]))
    ;   Result = errors([msg(error, file_not_found, none, [])])
    ).
