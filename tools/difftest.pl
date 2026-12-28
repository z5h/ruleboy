/*  Differential test: the reference interpreter vs the headless C build
    and the web (WebAssembly) build.

    swipl tools/difftest.pl                 every case below
    swipl tools/difftest.pl FILE.rboy ...   20 random scripts per file

    Plan: docs/implementation.md, "Test layers". Cases:
      - the semantic corners (every .rboy file in tests/diff/corners), each with its
        NAME.inputs script (if any) and the options of its `# golden:`
        line;
      - every .rboy file in tests/diff, examples and docs/tutorial (the
        getting-started game, step by step), each with 20 random
        scripts of 600 frames (tools/gen_inputs.pl, seeds 1 to 20).

    Each program is built into out/difftest/NAME/ and compiled with
    -DRB_PLATFORM_HEADLESS -DRB_TRACE; the same folder is also built for
    the web (compiler/web.pl) and run under node by tools/wasm_dump.mjs,
    unless node, clang or wasm-ld is missing. All dumps must be equal byte
    for byte. For each random case, the first script also runs in wasm
    with the dump switched off until frame 300, as the page does in full
    view; its dump from there on must still match (dark_check/4). The
    frames the page shows inverted must be those whose dump says a frame
    phase called `invert` (invert_check/3). At the
    first difference the tool prints the step and the
    lines around it, and exits with status 1. Every bug it finds should
    become a corner test.
*/

:- use_module(library(process)).
:- use_module(library(readutil)).
:- use_module(library(lists)).
:- use_module(library(apply)).
:- use_module('../compiler/ruleboy').
:- use_module('../compiler/web').
:- use_module('../compiler/messages').
:- use_module(gen_inputs).

:- initialization(main, main).

random_scripts(20).
random_frames(600).

main(Argv) :-
    (   Argv == []
    ->  default_cases(Cases)
    ;   findall(random(F), member(F, Argv), Cases)
    ),
    foldl(run_case, Cases, 0-0, Runs-Failed),
    length(Cases, NC),
    (   Failed =:= 0
    ->  format("difftest: ~d programs, ~d runs, all dumps equal.~n", [NC, Runs]),
        halt(0)
    ;   format("difftest: ~d of ~d programs differ.~n", [Failed, NC]),
        halt(1)
    ).

default_cases(Cases) :-
    expand_file_name('tests/diff/corners/*.rboy', Cs),
    expand_file_name('tests/diff/*.rboy', Ds),
    expand_file_name('examples/*.rboy', Es),
    expand_file_name('docs/tutorial/*.rboy', Ts),
    findall(corner(F), member(F, Cs), C1),
    append([Ds, Es, Ts], Rs),
    findall(random(F), member(F, Rs), C2),
    append(C1, C2, Cases).

run_case(Case, R0-F0, R-F) :-
    case_file(Case, File),
    (   build_headless(File, Bin)
    ->  (   build_wasm(File, Wasm)
        ->  case_runs(Case, Runs),
            length(Runs, N),
            R is R0 + N,
            Builds = [build('headless C', c(Bin)) | Wasm],
            (   forall(member(Run, Runs), same_dumps(File, Builds, Run)),
                dark_check(Case, File, Wasm, Runs),
                invert_check(File, Wasm, Runs)
            ->  format("ok   ~w (~d runs)~n", [File, N]), F = F0
            ;   F is F0 + 1
            )
        ;   format("FAIL ~w: the web build failed~n", [File]),
            R = R0, F is F0 + 1
        )
    ;   format("FAIL ~w: the headless build failed~n", [File]),
        R = R0, F is F0 + 1
    ).

case_file(corner(F), F).
case_file(random(F), F).

%   A run is run(ScriptOrNone, Options).
case_runs(corner(File), [run(Script, Options)]) :-
    golden_options(File, Options),
    file_name_extension(Base, rboy, File),
    file_name_extension(Base, inputs, In),
    (   exists_file(In) -> Script = In ; Script = none ).
case_runs(random(File), Runs) :-
    random_scripts(N),
    random_frames(Frames),
    work_dir(File, Dir),
    findall(run(Script, []),
            ( between(1, N, Seed),
              format(atom(Name), 's~d.txt', [Seed]),
              directory_file_path(Dir, Name, Script),
              script_text(Seed, Frames, Text),
              write_file(Script, Text) ),
            Runs).

%   Options from the corner's `# golden:` line; only frames and seed
%   matter here.
golden_options(File, Options) :-
    setup_call_cleanup(open(File, read, S), read_line_to_string(S, First), close(S)),
    (   string_concat("# golden:", Rest, First)
    ->  split_string(Rest, " ", " ", Words),
        findall(O, ( member(W, Words),
                     split_string(W, "=", "", [K, V]),
                     memberchk(K, ["frames", "seed"]),
                     atom_string(Key, K), number_string(Num, V),
                     O =.. [Key, Num] ),
                Options)
    ;   Options = []
    ).

work_dir(File, Dir) :-
    file_base_name(File, B),
    file_name_extension(Name, _, B),
    directory_file_path('out/difftest', Name, Dir),
    make_directory_path(Dir).

write_file(Path, Text) :-
    setup_call_cleanup(open(Path, write, S), write(S, Text), close(S)).

% ---------------------------------------------------------------------
% Building

build_headless(File, Bin) :-
    with_output_to(string(Msgs),
                   ( current_output(O),
                     run_command(build, File, [out('out/difftest')], O, Status) )),
    (   Status == 0
    ->  true
    ;   format("~s", [Msgs]), fail
    ),
    work_dir(File, Dir),
    file_base_name(File, B),
    file_name_extension(Name, _, B),
    file_name_extension(Name, ino, Ino),
    directory_file_path(Dir, 'game', Bin),
    Flags = ['-DRB_TRACE', '-DRB_PLATFORM_HEADLESS', '-O1', '-Wall', '-Wextra'],
    compile(cc, Dir, [ '-std=c99', '-c', 'rb_common.c', '-o', 'rb_common.o' | Flags ]),
    compile(cc, Dir, [ '-std=c99', '-c', 'platform_headless.c', '-o', 'platform_headless.o' | Flags ]),
    compile('c++', Dir, [ '-std=c++11', '-x', 'c++', '-c', Ino, '-o', 'game.o' | Flags ]),
    compile('c++', Dir, [ '-o', game, 'game.o', 'rb_common.o', 'platform_headless.o' ]).

%   build_wasm(+File, -Builds): the web build (compiler/web.pl) of the
%   folder build_headless wrote, run by tools/wasm_dump.mjs under node.
%   Without node, clang or wasm-ld the web build is skipped, with a
%   notice (Builds = []); any other failure fails.
build_wasm(File, Builds) :-
    work_dir(File, Dir),
    file_base_name(Dir, Name),
    (   \+ node(_)
    ->  skip_notice("node is not on PATH"), Builds = []
    ;   wasm_build(Dir, Name, Result),
        (   Result = ok(Wasm)
        ->  Builds = [build('web (wasm)', wasm(Wasm))]
        ;   Result = error(msg(_, no_tool, _, [Tool, _]))
        ->  format(atom(Why), "~w is missing", [Tool]),
            skip_notice(Why), Builds = []
        ;   Result = error(Msg),
            print_msgs(user_output, File, [Msg]),
            fail
        )
    ).

node(Node) :-
    absolute_file_name(path(node), Node, [access(execute), file_errors(fail)]).

skip_notice(Why) :-
    format("     (web build skipped: ~w)~n", [Why]).

%   Runs a compiler in Dir. Its messages are shown, except macOS's xcrun
%   cache notice, which a sandbox can trigger and which is harmless.
compile(Cmd, Dir, Args) :-
    process_create(path(Cmd), Args,
                   [ cwd(Dir), stdout(null), stderr(pipe(E)), process(P) ]),
    read_string(E, _, Err),
    close(E),
    process_wait(P, exit(Code)),
    split_string(Err, "\n", "", Ls),
    exclude(noise, Ls, Shown),
    forall(member(L, Shown), format(user_error, "~s~n", [L])),
    Code =:= 0.

noise("").
noise(L) :- sub_string(L, _, _, _, "xcrun_db").

% ---------------------------------------------------------------------
% Comparing

same_dumps(File, Builds, Run) :-
    Run = run(Script, Options),
    interp_dump(File, Script, Options, Want),
    forall(member(Build, Builds), same_dump(File, Want, Run, Build)).

same_dump(File, Want, run(Script, Options), build(Label, How)) :-
    build_dump(How, Script, Options, Got),
    (   Want == Got
    ->  true
    ;   format("FAIL ~w (~w) with ~w ~w~n", [File, Label, Script, Options]),
        show_difference(Want, Got, Label),
        fail
    ).

%   dark_check(+Case, +File, +WasmBuilds, +Runs): the web page switches
%   the dump off in full view (rb_web_trace). For a random case, the
%   first script is run again in wasm with the dump off until frame
%   dark_frame; from there on its dump must equal the interpreter's, apart
%   from the step numbers. So switching the dump off changes nothing else.

dark_frame(300).

dark_check(random(_), File, [build(_, wasm(Wasm))], [run(Script, Options)|_]) :- !,
    dark_frame(D),
    interp_dump(File, Script, Options, Full),
    dump_from_frame(Full, D, Want),
    build_dump(wasm(Wasm), Script, [dark(D)|Options], Got0),
    dump_from_frame(Got0, 0, Got),
    (   Want == Got
    ->  true
    ;   format("FAIL ~w (web, dump off until frame ~d) with ~w~n", [File, D, Script]),
        atomic_list_concat(Want, '\n', W), atomic_list_concat(Got, '\n', G),
        show_difference(W, G, 'web (wasm)'),
        fail
    ).
dark_check(_, _, _, _).

%   invert_check(+File, +WasmBuilds, +Runs): with the first run, the
%   frames the page shows inverted (rb_web_inverted) must be exactly those
%   in which a rule of a frame phase called `invert`, as the interpreter's
%   dump says; a call in start or restart shows nothing (spec, Actions).

invert_check(File, [build(_, wasm(Wasm))], [run(Script, Options)|_]) :- !,
    interp_dump(File, Script, Options, Dump),
    split_string(Dump, "\n", "", Ls),
    inverted_frames(Ls, none, none, Fs0),
    sort(Fs0, Want),
    build_dump(wasm(Wasm), Script, [inverted(1)|Options], Out),
    split_string(Out, "\n", "", Gs0),
    exclude(==(""), Gs0, Gs),
    maplist(number_string, Got, Gs),
    (   Want == Got
    ->  true
    ;   format("FAIL ~w (web, invert) with ~w: inverted frames ~w, want ~w~n",
               [File, Script, Got, Want]),
        fail
    ).
invert_check(_, _, _).

%   inverted_frames(+Lines, +Frame, +Phase, -Frames)
inverted_frames([], _, _, []).
inverted_frames([L|Ls], F0, Ph0, Fs) :-
    (   split_string(L, " ", "", ["step", _, "frame", FS, "phase", PhS])
    ->  number_string(F, FS), Fs = Fs1,
        inverted_frames(Ls, F, PhS, Fs1)
    ;   L == "action invert", \+ memberchk(Ph0, ["start", "restart"])
    ->  Fs = [F0|Fs1],
        inverted_frames(Ls, F0, Ph0, Fs1)
    ;   inverted_frames(Ls, F0, Ph0, Fs)
    ).

%   dump_from_frame(+Dump, +Frame, -Lines): the lines of the blocks from
%   Frame on, with each step line's number dropped.
dump_from_frame(Dump, Frame, Lines) :-
    split_string(Dump, "\n", "", Ls),
    from_frame(Ls, Frame, false, Lines).

from_frame([], _, _, []).
from_frame([L|Ls], Frame, Keep0, Out) :-
    (   split_string(L, " ", "", ["step", _, "frame", F|Rest])
    ->  number_string(N, F),
        ( N >= Frame -> Keep = true ; Keep = false ),
        atomic_list_concat(["frame", F|Rest], ' ', Head),
        Line = Head
    ;   Keep = Keep0, Line = L
    ),
    (   Keep == true -> Out = [Line|Out1] ; Out = Out1 ),
    from_frame(Ls, Frame, Keep, Out1).

build_dump(c(Bin), Script, Options, Dump) :-
    c_dump(Bin, Script, Options, Dump).
build_dump(wasm(Wasm), Script, Options, Dump) :-
    node(Node),
    run_args(Script, Options, Args),
    process_create(Node, ['tools/wasm_dump.mjs', Wasm | Args],
                   [stdout(pipe(Out)), process(P)]),
    read_string(Out, _, Dump),
    close(Out),
    process_wait(P, _).

run_args(Script, Options, Args) :-
    (   Script == none -> A1 = [] ; A1 = [Script] ),
    findall(A, ( member(O, Options), O =.. [K, V],
                 atom_concat('--', K, Flag), member(A, [Flag, V]) ), A2),
    append(A1, A2, Args).

interp_dump(File, Script, Options0, Dump) :-
    (   Script == none -> Options1 = Options0 ; Options1 = [inputs(Script)|Options0] ),
    setup_call_cleanup(
        open_null_stream(Null),
        with_output_to(string(Dump),
                       ( current_output(Out),
                         run_command(interp, File, [msg_stream(Null)|Options1], Out, _) )),
        close(Null)).

c_dump(Bin, Script, Options, Dump) :-
    run_args(Script, Options, Args),
    absolute_file_name(Bin, Abs),
    process_create(Abs, Args, [stdout(pipe(Out)), process(P)]),
    read_string(Out, _, Dump),
    close(Out),
    process_wait(P, _).

%   The first differing line, with the step it belongs to and a few lines
%   of each dump around it.
show_difference(Want, Got, Label) :-
    split_string(Want, "\n", "", Ws),
    split_string(Got, "\n", "", Gs),
    first_diff(Ws, Gs, 0, N),
    step_line(Ws, N, Step),
    format("  first difference at line ~d, in: ~s~n", [N + 1, Step]),
    format("  interpreter:~n", []), show_around(Ws, N),
    format("  ~w:~n", [Label]), show_around(Gs, N).

first_diff([W|Ws], [G|Gs], N0, N) :-
    W == G, !,
    N1 is N0 + 1,
    first_diff(Ws, Gs, N1, N).
first_diff(_, _, N, N).

step_line(Ls, N, Step) :-
    findall(L, ( nth0(I, Ls, L), I =< N, sub_string(L, 0, _, _, "step ") ), Steps),
    (   last(Steps, Step) -> true ; Step = "(before the first step)" ).

show_around(Ls, N) :-
    From is max(0, N - 4),
    To is N + 4,
    forall(( between(From, To, I), nth0(I, Ls, L) ),
           (   I =:= N
           ->  format("  > ~s~n", [L])
           ;   format("    ~s~n", [L])
           )).
