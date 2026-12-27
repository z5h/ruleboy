% The web runner's page template (runtime/web_runner.html).

:- use_module(library(plunit)).
:- use_module(library(readutil)).
:- use_module(library(process)).

:- begin_tests(web_runner).

% The panel redraws several times a second. Replacing a button's text
% while the mouse is down on it makes browsers drop the click, so the
% Pause button sometimes did nothing. Labels go through setLabel, which
% changes the text only when it differs.
test(button_labels_only_through_set_label) :-
    read_file_to_string('runtime/web_runner.html', Page, []),
    forall(member(Id, ["pause", "step", "restart", "trace", "mute", "view"]),
           ( format(string(Direct), "el(\"~w\").textContent", [Id]),
             \+ sub_string(Page, _, _, _, Direct) )),
    once(sub_string(Page, _, _, _, "if (b.textContent !== text) b.textContent = text;")).

% Full view hides everything marked `side`. Without !important, an id
% rule such as `#bottom { display: flex }` wins, and the panels stayed.
test(full_view_hides_side_parts) :-
    read_file_to_string('runtime/web_runner.html', Page, []),
    once(sub_string(Page, _, _, _, "body.full .side { display: none !important; }")),
    once(sub_string(Page, _, _, _, "<div id=\"bottom\" class=\"side\">")).

% In full view the panels are hidden; writing the dump anyway made big
% games pause. setFull switches the dump off in the game, and showPanel
% stops before the hidden panels. (difftest's dark_check shows that the
% switch changes nothing but the dump.)
test(full_view_stops_the_dump) :-
    read_file_to_string('runtime/web_runner.html', Page, []),
    once(sub_string(Page, _, _, _, "if (inst) inst.rb_web_trace(on ? 0 : 1);")),
    once(sub_string(Page, _, _, _, "inst.rb_web_trace(full ? 0 : 1);")),
    once(sub_string(Page, _, _, _, "if (full) return;")),
    read_file_to_string('compiler/web.pl', Web, []),
    once(sub_string(Web, _, _, _, "'--export=rb_web_trace'")).

% Running frames only by the clock made a 60 fps game on a 60 Hz display
% run two frames in one refresh and none in the next. framesPerStep (the
% page's own code, run under node) locks to the display when its refresh
% rate is a whole multiple of the fps, within 4%, and not otherwise.
test(frame_pacing_locks_to_the_display, [condition(node_path(_))]) :-
    read_file_to_string('runtime/web_runner.html', Page, []),
    sub_string(Page, B, _, _, "function framesPerStep"), !,
    sub_string(Page, B, _, 0, From),
    sub_string(From, E, _, _, "\n}\n"), !,
    E1 is E + 2,
    sub_string(From, 0, E1, _, Fn),
    format(string(Js),
           "let refreshes = 100, refreshMs;~n~s~n\c
            const r = [];~n\c
            for (const [ms, fps] of [[1000/60, 60], [1000/59.94, 60], [1000/120, 60],~n\c
                                     [1000/144, 60], [1000/60, 30], [1000/50, 60]]) {~n\c
              refreshMs = ms; r.push(framesPerStep(1000 / fps));~n\c
            }~n\c
            refreshes = 10; refreshMs = 1000/60; r.push(framesPerStep(1000 / 60));~n\c
            console.log(r.join(' '));~n", [Fn]),
    node_path(Node),
    make_directory_path('.tmp'),
    Path = '.tmp/test_frame_pacing.js',
    setup_call_cleanup(open(Path, write, S), write(S, Js), close(S)),
    process_create(Node, [Path], [stdout(pipe(Out)), process(P)]),
    read_string(Out, _, Got), close(Out),
    process_wait(P, exit(0)),
    split_string(Got, "", " \n", [Line]),
    % 60/60: every refresh; 59.94: still; 120: every 2nd; 144: clock;
    % 60 Hz at 30 fps: every 2nd; 50 Hz at 60 fps: clock; too few
    % measurements yet: clock.
    Line == "1 1 2 0 2 0 0".

node_path(Node) :-
    absolute_file_name(path(node), Node, [access(execute), file_errors(fail)]).

:- end_tests(web_runner).
