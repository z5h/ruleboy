/*  Makes the standalone compiler find SWI-Prolog on the PATH.

    swipl tools/dist_header.pl ruleboy

    `swipl -o ruleboy -c ...` writes a saved state: a short shell script
    that runs SWI-Prolog, followed by a zip archive of the compiled
    program. The script names the swipl of the machine that built it by
    its full path, so the file would not run where SWI-Prolog is
    installed elsewhere (Homebrew, Linux, the Mac app). This rewrites the
    script to run the `swipl` on the PATH, or $SWIPL if set.

    The archive's offsets count from the start of the file, so the new
    script is padded to exactly the old one's length. It is shorter than
    any script that names swipl by a full path.
*/

:- initialization(main, main).

main([File]) :-
    read_file_to_codes(File, Codes, [type(binary)]),
    (   header(Codes, Old, Rest)
    ->  length(Old, Len),
        new_header(Len, New),
        append(New, Rest, Codes1),
        setup_call_cleanup(open(File, write, S, [type(binary)]),
                           format(S, "~s", [Codes1]),
                           close(S))
    ;   format(user_error, "~w: not a saved state with a shell header~n", [File]),
        halt(1)
    ).

%   The old script: up to and including the blank line after `exec`.
header(Codes, Header, Rest) :-
    append(`#!`, _, Codes),
    append(Header, Rest, Codes),
    append(_, `"$@"\n\n`, Header), !.

new_header(Len, Header) :-
    Script = `#!/bin/sh\n# Ruleboy compiler (an SWI-Prolog saved state)\nexec "${SWIPL:-swipl}" -x "$0" -- "$@"\n`,
    length(Script, L0),
    Pad is Len - L0 - 2,            % a "#" line, then the blank line
    (   Pad >= 0
    ->  length(Spaces, Pad),
        maplist(=(0' ), Spaces),
        append([Script, `#`, Spaces, `\n`], Header0),
        Header = Header0
    ;   format(user_error, "The saved state's header is too short to rewrite.~n", []),
        halt(1)
    ).
