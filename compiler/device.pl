/*  Putting a game on the Arduboy: compile the sketch with arduino-cli,
    find the Arduboy among the USB ports, and upload.

    Plan: docs/implementation.md, "Device".

    The libraries come from the project's .arduino/ (make setup) when it
    has them: the one next to the compiler's sources, or else one in the
    current folder. Otherwise, or when ARDUINO_DIRECTORIES_USER is set,
    they are those of arduino-cli's own settings. The AVR core is always
    arduino-cli's own. Each step first checks what it needs and says how to install what is
    missing. The parsing of arduino-cli's output is kept in pure
    predicates (arduboy_ports/2, compile_outcome/3), which have unit tests.
*/

:- module(device,
          [ device_hex/4,           % +Dir, +OutDir, +Name, -Result
            device_upload/5,        % +Dir, +OutDir, +Name, +Options, -Result
            flash_symbols/4,        % +Dir, +OutDir, +Name, -Result
            arduboy_ports/2,        % +BoardListDict, -Ports
            compile_outcome/3,      % +ExitStatus, +Output, -Outcome
            arduino_env/3           % +Current, +ProjectDirs, -Env
          ]).

:- use_module(library(process)).
:- use_module(library(readutil)).
:- use_module(library(json)).
:- use_module(library(lists)).
:- use_module(library(apply)).
:- use_module(library(option)).

fqbn('arduino:avr:leonardo').

%   The libraries every sketch includes, at the versions `make setup`
%   pins (the web runner's font comes from this Arduboy2).
library('Arduboy2', '6.0.0').
library('ArduboyTones', '1.0.3').

%!  device_hex(+Dir, +OutDir, +Name, -Result)
%
%   Compiles the sketch folder Dir (written by build/5) for the Arduboy.
%   The .hex goes to Dir/build/, arduino-cli's work files (which hold
%   their own copies of the .hex and .elf) to OutDir/arduino-work/Name,
%   outside the sketch folder. Result is ok(Hex, Sizes) or error(Msg); Sizes is
%   sizes(Flash, MaxFlash, Ram, MaxRam), or none if arduino-cli did not
%   say.

device_hex(Dir, OutDir, Name, Result) :-
    ready(Cli, R0),
    (   R0 \== ok
    ->  Result = R0
    ;   compile(Cli, Dir, OutDir, Name, Result)
    ).

%!  device_upload(+Dir, +OutDir, +Name, +Options, -Result)
%
%   device_hex/4, then uploads to the Arduboy: the port given with
%   --port, or the one Arduboy found among the USB ports. Result is
%   ok(Port, Sizes) or error(Msg).

device_upload(Dir, OutDir, Name, Options, Result) :-
    ready(Cli, R0),
    (   R0 \== ok
    ->  Result = R0
    ;   compile(Cli, Dir, OutDir, Name, R1),
        (   R1 = ok(_, Sizes)
        ->  port(Cli, Options, R2),
            (   R2 = ok(Port)
            ->  upload(Cli, Dir, Port, R3),
                (   R3 == ok -> Result = ok(Port, Sizes) ; Result = R3 )
            ;   Result = R2
            )
        ;   Result = R1
        )
    ).

% ---------------------------------------------------------------------
% What arduino-cli needs

%   ready(-Cli, -Result): arduino-cli, the AVR core and the libraries.
ready(Cli, Result) :-
    (   absolute_file_name(path('arduino-cli'), Cli,
                           [access(execute), file_errors(fail)])
    ->  (   \+ core_installed(Cli)
        ->  Result = error(msg(error, no_avr_core, none, []))
        ;   missing_libraries(Cli, Missing), Missing \== []
        ->  maplist(library_spec, Missing, Specs),
            atomic_list_concat(Specs, ' ', Args),
            Result = error(msg(error, no_arduboy_libs, none, [Missing, Args]))
        ;   Result = ok
        )
    ;   Result = error(msg(error, no_arduino_cli, none, []))
    ).

core_installed(Cli) :-
    cli_json(Cli, [core, list], Dict),
    get_dict(platforms, Dict, Platforms),
    member(P, Platforms),
    get_dict(id, P, "arduino:avr"), !.

missing_libraries(Cli, Missing) :-
    (   cli_json(Cli, [lib, list], Dict),
        get_dict(installed_libraries, Dict, Libs)
    ->  true
    ;   Libs = []
    ),
    findall(Name,
            ( library(Name, _),
              \+ ( member(L, Libs),
                   get_dict(library, L, Lib),
                   get_dict(name, Lib, NameS),
                   atom_string(Name, NameS) ) ),
            Missing).

library_spec(Name, Spec) :-
    library(Name, Version),
    format(atom(Spec), '~w@~w', [Name, Version]).

%   Runs arduino-cli with --json and reads its output; fails if it fails.
cli_json(Cli, Args, Dict) :-
    append(Args, ['--json'], Args1),
    run(Cli, Args1, exit(0), Out),
    catch(atom_json_dict(Out, Dict, []), _, fail).

% ---------------------------------------------------------------------
% Compiling

compile(Cli, Dir, OutDir, Name, Result) :-
    fqbn(Fqbn),
    directory_file_path(Dir, build, HexDir),
    build_path(OutDir, Name, BuildPath),
    run(Cli, [ compile, '--fqbn', Fqbn, '--warnings', default,
               '--build-path', BuildPath, '--output-dir', HexDir, Dir ],
        Status, Output),
    compile_outcome(Status, Output, Outcome),
    (   Outcome = ok(Sizes)
    ->  format(atom(HexBase), '~w.ino.hex', [Name]),
        directory_file_path(HexDir, HexBase, Hex),
        Result = ok(Hex, Sizes)
    ;   Outcome = error(Msg),
        Result = error(Msg)
    ).

%!  compile_outcome(+Status, +Output, -Outcome)
%
%   What arduino-cli compile's exit status and output mean: ok(Sizes),
%   or error(Msg) for a game too big for the flash, missing Rosetta on
%   an Apple Silicon Mac, or any other failure (a bug in Ruleboy).

compile_outcome(Status, Output, Outcome) :-
    sizes(Output, Sizes),
    (   Status == exit(0)
    ->  Outcome = ok(Sizes)
    ;   sub_string(Output, _, _, _, "Sketch too big"),
        Sizes = sizes(Flash, MaxFlash, _, _)
    ->  Outcome = error(msg(error, too_big_flash, none, [Flash, MaxFlash]))
    ;   sub_string(Output, _, _, _, "bad CPU type")
    ->  Outcome = error(msg(error, need_rosetta, none, []))
    ;   Outcome = error(msg(error, device_compile_failed, none, [Output]))
    ).

%   "Sketch uses N bytes (..) of program storage space. Maximum is M bytes."
%   "Global variables use N bytes (..) of dynamic memory, ... Maximum is M bytes."
sizes(Output, sizes(Flash, MaxFlash, Ram, MaxRam)) :-
    split_string(Output, "\n", "\r ", Lines),
    member(F, Lines), sub_string(F, 0, _, _, "Sketch uses "),
    used_max(F, Flash, MaxFlash),
    member(R, Lines), sub_string(R, 0, _, _, "Global variables use "),
    used_max(R, Ram, MaxRam), !.
sizes(_, none).

used_max(Line, Used, Max) :-
    split_string(Line, " ", "", Words),
    nth0(I, Words, "bytes"), I > 0, !,
    I0 is I - 1, nth0(I0, Words, U), number_string(Used, U),
    append(_, ["Maximum", "is", M|_], Words),
    number_string(Max, M).

%!  flash_symbols(+Dir, +OutDir, +Name, -Result)
%
%   After device_hex/4: the output of `avr-nm -C -S -l` on the compiled
%   .elf, which lists every function and table in flash with its size
%   (flash.pl reads it). avr-nm comes with arduino-cli's AVR compiler,
%   which `compile --show-properties` names. Result is ok(Text) or
%   error(Msg).

flash_symbols(Dir, OutDir, Name, Result) :-
    (   absolute_file_name(path('arduino-cli'), Cli,
                           [access(execute), file_errors(fail)]),
        fqbn(Fqbn),
        build_path(OutDir, Name, BuildPath),
        run(Cli, [ compile, '--fqbn', Fqbn, '--show-properties',
                   '--build-path', BuildPath, Dir ],
            exit(0), Props),
        compiler_path(Props, Bin),
        atom_concat(Bin, 'avr-nm', Nm),
        exists_file(Nm)
    ->  format(atom(ElfBase), '~w.ino.elf', [Name]),
        directory_file_path(Dir, build, HexDir),
        directory_file_path(HexDir, ElfBase, Elf),
        process_create(Nm, ['-C', '-S', '-l', Elf],
                       [ stdout(pipe(O)), stderr(null), process(P) ]),
        read_string(O, _, Text),
        close(O),
        process_wait(P, Status),
        (   Status == exit(0)
        ->  Result = ok(Text)
        ;   Result = error(msg(error, no_avr_nm, none, []))
        )
    ;   Result = error(msg(error, no_avr_nm, none, []))
    ).

%   "compiler.path=/.../avr-gcc/7.3.0-.../bin/" among the properties.
compiler_path(Props, Bin) :-
    split_string(Props, "\n", "\r ", Lines),
    member(L, Lines),
    string_concat("compiler.path=", B, L), !,
    atom_string(Bin0, B),
    (   sub_atom(Bin0, _, 1, 0, '/') -> Bin = Bin0 ; atom_concat(Bin0, '/', Bin) ).

build_path(OutDir, Name, BuildPath) :-
    directory_file_path(OutDir, 'arduino-work', BuildRoot),
    directory_file_path(BuildRoot, Name, BuildPath0),
    absolute_file_name(BuildPath0, BuildPath).

% ---------------------------------------------------------------------
% Finding the Arduboy

port(_, Options, ok(Port)) :-
    option(port(Port), Options), !.
port(Cli, _, Result) :-
    (   cli_json(Cli, [board, list], Dict)
    ->  arduboy_ports(Dict, Ports)
    ;   Ports = []
    ),
    (   Ports = [Port]
    ->  Result = ok(Port)
    ;   Ports = []
    ->  Result = error(msg(error, no_arduboy, none, []))
    ;   atomic_list_concat(Ports, ', ', List),
        Result = error(msg(error, many_arduboys, none, [List]))
    ).

%!  arduboy_ports(+BoardList, -Ports)
%
%   The serial ports in arduino-cli's `board list --json` that look like
%   an Arduboy: arduino-cli recognises a Leonardo or a Micro there, or the
%   port has the USB ids of one (Arduino's, running a game or in the
%   bootloader).

arduboy_ports(Dict, Ports) :-
    (   get_dict(detected_ports, Dict, Detected) -> true ; Detected = [] ),
    include(arduboy_port, Detected, Found),
    maplist(port_address, Found, Ports0),
    sort(Ports0, Ports).

arduboy_port(D) :-
    get_dict(port, D, P),
    get_dict(protocol, P, "serial"),
    (   get_dict(matching_boards, D, Boards),
        member(B, Boards),
        get_dict(fqbn, B, Fqbn),
        memberchk(Fqbn, ["arduino:avr:leonardo", "arduino:avr:micro"])
    ->  true
    ;   get_dict(properties, P, Props),
        get_dict(vid, Props, Vid),
        get_dict(pid, Props, Pid),
        string_lower(Vid, V), string_lower(Pid, Id),
        memberchk(V, ["0x2341", "0x2a03"]),
        memberchk(Id, ["0x8036", "0x0036", "0x8037", "0x0037"])
    ).

port_address(D, Address) :-
    get_dict(port, D, P),
    get_dict(address, P, A),
    atom_string(Address, A).

% ---------------------------------------------------------------------
% Uploading

upload(Cli, Dir, Port, Result) :-
    fqbn(Fqbn),
    directory_file_path(Dir, build, HexDir),
    run(Cli, [ upload, '--fqbn', Fqbn, '--port', Port, '--input-dir', HexDir, Dir ],
        Status, Output),
    (   Status == exit(0)
    ->  Result = ok
    ;   Result = error(msg(error, upload_failed, none, [Port, Output]))
    ).

% ---------------------------------------------------------------------
% Which libraries

%   The folder of this file, recorded when it is loaded (so the standalone
%   compiler knows where its sources were built from).
term_expansion((:- record_source_dir), source_dir(Here)) :-
    prolog_load_context(directory, Here).

:- record_source_dir.

%!  arduino_env(+Current, +ProjectDirs, -Env)
%
%   The environment arduino-cli runs with. Current is the value of
%   ARDUINO_DIRECTORIES_USER, or none; ProjectDirs the project .arduino/
%   folders that hold the libraries, best first. A value already set is
%   kept; otherwise the first project folder is used, if there is one.

arduino_env(none, [Dir|_], ['ARDUINO_DIRECTORIES_USER'=Dir]) :- !.
arduino_env(_, _, []).

env(Env) :-
    (   getenv('ARDUINO_DIRECTORIES_USER', Value) -> Current = Value
    ;   Current = none
    ),
    source_dir(Here),
    directory_file_path(Here, '../.arduino', Next),
    include(has_libraries, [Next, '.arduino'], Found),
    maplist(absolute_path, Found, Dirs),
    arduino_env(Current, Dirs, Env).

has_libraries(Dir) :-
    directory_file_path(Dir, 'libraries/Arduboy2', Lib),
    exists_directory(Lib).

absolute_path(Dir, Abs) :-
    absolute_file_name(Dir, Abs, [file_type(directory)]).

% ---------------------------------------------------------------------

%   Runs arduino-cli with Args; Output is its stdout and stderr together,
%   without colours.
run(Cmd, Args, Status, Output) :-
    env(Env),
    process_create(Cmd, ['--no-color'|Args],
                   [ stdout(pipe(O)), stderr(pipe(E)), process(P),
                     environment(Env) ]),
    read_string(O, _, Out),
    read_string(E, _, Err),
    close(O), close(E),
    process_wait(P, Status),
    string_concat(Out, Err, Output).
