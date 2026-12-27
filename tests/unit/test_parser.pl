:- use_module('../../compiler/lexer').
:- use_module('../../compiler/parser').
:- use_module('../../compiler/ast').
:- use_module(library(plunit)).

:- begin_tests(parser).

parse(Text, Decls) :-
    string_codes(Text, Cs),
    tokenize_codes(Cs, Toks),
    parse_tokens(Toks, program(Decls)).

parse_stripped(Text, Decls) :-
    parse(Text, Decls0),
    strip_pos(Decls0, Decls).

%   The guard of the single rule in Text's single phase block.
guard(Text, Guard) :-
    parse_stripped(Text, [phase_block(_, [], [rule(_, _, _, Guard, _)])]).

syntax_error(Text, Code, Pos) :-
    catch(( parse(Text, _), fail ),
          rb_error(msg(error, Code, Pos, _)),
          true).

test(empty_program) :-
    parse("", []).

test(precedence_arith) :-
    guard("p: a => 1 + 2 * 3 == 7 | true.", G),
    G == [bin(==, bin(+, int(1), bin(*, int(2), int(3))), int(7))].

test(left_assoc) :-
    guard("p: a => 8 - 2 - 1 == 5 | true.", G),
    G == [bin(==, bin(-, bin(-, int(8), int(2)), int(1)), int(5))].

test(not_binds_tighter_than_or) :-
    guard("p: a => not X == 1 or Y | true.", G),
    G == [bin(or, not(bin(==, var('X'), int(1))), var('Y'))].

test(or_binds_tighter_than_comma) :-
    guard("p: a => X, Y or Z | true.", G),
    G == [var('X'), bin(or, var('Y'), var('Z'))].

test(and_is_not_a_keyword) :-
    % `,` is the only conjunction; `and` is an ordinary name
    guard("p: a => and | true.", G),
    G == [name(and)].

test(comma_is_loosest_in_parens) :-
    guard("p: a => not (X or Y, Z) | true.", G),
    G == [not(group([bin(or, var('X'), var('Y')), var('Z')]))].

test(single_paren_is_plain_grouping) :-
    guard("p: a => not (X) | true.", G),
    G == [not(var('X'))].

test(no_guard) :-
    parse_stripped("p: a => b.", [phase_block(p, [], [rule(none, p, _, [], [call(b, [])])])]).

test(guard_bar_inside_parens_is_not_a_guard, [throws(rb_error(_))]) :-
    % `|` is never valid inside brackets; scanning must not treat it as the guard bar
    parse("p: a => b(1 | 2).", _).

test(true_body) :-
    parse_stripped("p: a => X > 1 | true.", [phase_block(p, [], [rule(_, _, _, _, [])])]).

test(sound_action_in_body) :-
    parse_stripped("p: e => sound(blip).",
                   [phase_block(p, [], [rule(_, _, _, _, [call(sound, [name(blip)])])])]).

test(sound_declaration_ends_phase_block) :-
    parse_stripped("p: e => true.\nsound s = [1:2].", [phase_block(p, [], [_]), sound(s, _)]).

test(rule_name) :-
    parse_stripped("p: go @ a => true.", [phase_block(p, [], [rule(go, p, _, _, _)])]).

test(removed_heads) :-
    parse_stripped("p: a, -b(X) => true.",
                   [phase_block(p, [], [rule(_, _, [head(false, a, []), head(true, b, [var('X')])], _, _)])]).

test(negative_head_literal) :-
    parse_stripped("p: a(-3) => true.",
                   [phase_block(p, [], [rule(_, _, [head(false, a, [int(-3)])], _, _)])]).

test(rule_outside_phase_block_is_parsed) :-
    parse_stripped("a(X) => b(X).", [rule(none, none, [head(false, a, [var('X')])], [], [call(b, [var('X')])])]).

test(rule_without_heads_is_parsed) :-
    parse_stripped("p: => draw(s, 0, 0).", [phase_block(p, [], [rule(none, p, [], [], _)])]).

test(flags) :-
    parse_stripped("start: go, again.\n  -go => s(0).",
                   [phase_block(start, [flag(go), flag(again)], [rule(_, start, _, _, _)])]).

test(header_without_flags_then_rule_without_dot_check) :-
    % `=>` before the `.` makes it a rule, not a flag list
    parse_stripped("p: a => b.", [phase_block(p, [], [_])]).

test(empty_block_ends_at_next_header) :-
    parse_stripped("p:\nq: f.", [phase_block(p, [], []), phase_block(q, [flag(f)], [])]).

test(all_head_and_empty_body) :-
    parse_stripped("p: -all{a, b}, c => .",
                   [phase_block(p, [], [rule(_, _, [all([a, b]), head(false, c, [])], [], [])])]).

test(grid_and_list) :-
    parse_stripped("p: a => grid {'#' -> w} \"#.\" \".#\", list {'c' -> k} \"c\".",
                   [phase_block(p, [], [rule(_, _, _, _, [grid([legend('#', w)], [row("#."), row(".#")]),
                                                          list([legend(c, k)], [row("c")])])])]).

test(sprite_one_frame_per_declaration) :-
    parse_stripped("sprite s = art \"#\". sprite s = art \".\".",
                   [sprite(s, [[row("#")]]), sprite(s, [[row(".")]])]).

test(positions) :-
    parse("state p(x: bool) cap 2.\nq:\n  -p(X) => X > 1 | p(X).", Ds),
    Ds = [ fact_type(state, p, [field(x, bool, FP)], [cap(2)], DP),
           phase_block(q, [], [rule(none, q, [head(true, p, [var('X', VP)], HP)],
                                [bin(>, _, _, GP)], [call(p, _, BP)], RP)], PP) ],
    FP == pos(1, 9), DP == pos(1, 1), PP == pos(2, 1),
    RP == pos(3, 3), HP == pos(3, 3), VP == pos(3, 6),
    GP == pos(3, 14), BP == pos(3, 20).

test(node_pos) :-
    node_pos(bin(+, int(1, pos(1, 1)), int(2, pos(1, 5)), pos(1, 3)), P),
    P == pos(1, 3).

test(err_chained_comparison) :-
    syntax_error("p: a => 1 < 2 < 3 | true.", chained_comparison, pos(1, 15)).
test(err_head_arith) :-
    syntax_error("p: a(X * 2) => true.", head_arith, pos(1, 8)).
test(err_head_call) :-
    syntax_error("p: a(f(X)) => true.", head_call, pos(1, 7)).
test(err_anon_in_expression) :-
    syntax_error("p: a => _ | true.", anon_not_arg, pos(1, 9)).
test(err_missing_dot) :-
    syntax_error("fps 30\nphases p.", expected, pos(2, 1)).
test(err_unknown_item) :-
    syntax_error("stat p.", expected, pos(1, 1)).
test(err_misspelled_keyword_is_not_a_rule) :-
    syntax_error("stat p(x: 0..255).", expected, pos(1, 1)).
test(err_empty_key) :-
    syntax_error("state p(x: bool) key().", key_empty, pos(1, 22)).
test(range_types) :-
    parse_stripped("state p(a: -5..max_x, b: 0..65535) cap 1.",
                   [fact_type(state, p, [field(a, range(int(-5), name(max_x)))|_],
                              [cap(1)])]).

:- end_tests(parser).
