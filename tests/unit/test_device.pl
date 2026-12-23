% Reading arduino-cli's output (compiler/device.pl): which port is the
% Arduboy, and what a compile's output means. The JSON follows
% arduino-cli 1.6's `board list --json`.

:- use_module('../../compiler/device').
:- use_module(library(json)).
:- use_module(library(plunit)).

:- begin_tests(device).

ports(Json, Ports) :-
    atom_json_dict(Json, Dict, []),
    arduboy_ports(Dict, Ports).

% A Mac's own ports, a recognised Leonardo, and a board in the bootloader
% (arduino-cli names no board then, but the USB ids say Arduino).
test(arduboy_among_other_ports) :-
    ports('{"detected_ports": [
             {"port": {"address": "/dev/cu.Bluetooth-Incoming-Port",
                       "protocol": "serial", "properties": {}}},
             {"matching_boards": [{"name": "Arduino Leonardo",
                                   "fqbn": "arduino:avr:leonardo"}],
              "port": {"address": "/dev/cu.usbmodem1101", "protocol": "serial",
                       "properties": {"pid": "0x8036", "vid": "0x2341"}}}]}',
          Ports),
    Ports == ['/dev/cu.usbmodem1101'].

test(arduboy_in_bootloader) :-
    ports('{"detected_ports": [
             {"port": {"address": "/dev/cu.usbmodem1201", "protocol": "serial",
                       "properties": {"pid": "0x0036", "vid": "0x2341"}}}]}',
          Ports),
    Ports == ['/dev/cu.usbmodem1201'].

test(no_arduboy) :-
    ports('{"detected_ports": [
             {"port": {"address": "/dev/cu.debug-console",
                       "protocol": "serial", "properties": {}}},
             {"matching_boards": [{"name": "Arduino Uno", "fqbn": "arduino:avr:uno"}],
              "port": {"address": "/dev/cu.usbmodem3", "protocol": "serial",
                       "properties": {"pid": "0x0043", "vid": "0x2341"}}}]}',
          Ports),
    Ports == [].

test(nothing_plugged_in) :-
    ports('{}', Ports),
    Ports == [].

test(compile_ok_with_sizes) :-
    compile_outcome(exit(0),
        "Sketch uses 16184 bytes (56%) of program storage space. Maximum is 28672 bytes.\nGlobal variables use 1324 bytes (51%) of dynamic memory, leaving 1236 bytes for local variables. Maximum is 2560 bytes.\n",
        Outcome),
    Outcome == ok(sizes(16184, 28672, 1324, 2560)).

test(compile_ok_without_sizes) :-
    compile_outcome(exit(0), "", Outcome),
    Outcome == ok(none).

test(compile_too_big) :-
    compile_outcome(exit(1),
        "Sketch uses 30010 bytes (104%) of program storage space. Maximum is 28672 bytes.\nGlobal variables use 1324 bytes (51%) of dynamic memory, leaving 1236 bytes for local variables. Maximum is 2560 bytes.\nSketch too big; see https://support.arduino.cc/hc/en-us/articles/360013825179 for tips on reducing it.\nError during build: text section exceeds available space in board\n",
        Outcome),
    Outcome = error(msg(error, too_big_flash, none, [30010, 28672])).

test(compile_needs_rosetta) :-
    compile_outcome(exit(1),
        "fork/exec .../avr-g++: bad CPU type in executable\n", Outcome),
    Outcome = error(msg(error, need_rosetta, none, [])).

test(compile_other_failure_is_a_bug) :-
    compile_outcome(exit(1), "error: something else\n", Outcome),
    Outcome = error(msg(error, device_compile_failed, none, [_])).

% The project's libraries (make setup) are used unless the user chose
% others with ARDUINO_DIRECTORIES_USER.
test(project_libraries_used) :-
    arduino_env(none, ['/r/.arduino', '/w/.arduino'], Env),
    Env == ['ARDUINO_DIRECTORIES_USER'='/r/.arduino'].

test(own_setting_kept) :-
    arduino_env("/mine", ['/r/.arduino'], Env),
    Env == [].

test(no_project_libraries) :-
    arduino_env(none, [], Env),
    Env == [].

:- end_tests(device).
