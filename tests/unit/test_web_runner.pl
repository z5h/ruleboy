% The web runner's page template (runtime/web_runner.html).

:- use_module(library(plunit)).
:- use_module(library(readutil)).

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

:- end_tests(web_runner).
