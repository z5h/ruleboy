/**
 * Tree-sitter grammar for Ruleboy (.rboy), for editors such as Helix.
 *
 * It follows the EBNF in docs/spec.md ("Grammar") and is meant for
 * highlighting and navigation only: the compiler's own parser
 * (compiler/parser.pl) is the definition, and `make grammar` checks that
 * this grammar accepts every file that parser accepts.
 */

const PREC = {
  or: 1,
  not: 2,
  compare: 3,
  add: 4,
  multiply: 5,
  negate: 6,
};

function sep1(rule, separator) {
  return seq(rule, repeat(seq(separator, rule)));
}

function args(rule) {
  return seq('(', sep1(rule, ','), ')');
}

module.exports = grammar({
  name: 'ruleboy',

  extras: $ => [/\s/, $.comment],

  // Keywords are lexed as names and only become keywords where the
  // grammar allows one, so `key` stays an ordinary name outside a fact
  // declaration's options, as the spec says.
  word: $ => $.name,

  conflicts: $ => [
    // After a rule, a name starts either the next rule or the next phase
    // block; the `:` after it decides.
    [$.phase_block],
    // `name: a, b.` is a flag list, `name: a, b => ...` a rule.
    [$.flags, $.pattern],
    // `=> f(X), g(Y) | ...` is a guard, `=> f(X), g(Y).` a body; the
    // `|` or the `.` decides.
    [$._symbol, $.item],
    [$.call, $.item],
  ],

  rules: {
    program: $ => repeat($._item),

    _item: $ => choice(
      $.const_decl,
      $.enum_decl,
      $.fact_decl,
      $.sprite_decl,
      $.sound_decl,
      $.fps_decl,
      $.phases_decl,
      $.phase_block,
    ),

    // Declarations

    const_decl: $ => seq('const', field('name', $.name), '=', $._expression, '.'),

    enum_decl: $ => seq(
      'enum', field('name', $.name), '=',
      sep1(field('value', $.name), '|'), '.',
    ),

    fact_decl: $ => seq(
      'state', field('name', $.name),
      optional(args($.field_decl)),
      repeat(choice($.cap, $.key)),
      '.',
    ),

    field_decl: $ => seq(field('name', $.name), ':', field('type', $._type)),

    _type: $ => choice($.primitive_type, $.range_type, alias($.name, $.type_name)),

    primitive_type: _ => choice('bool', 'sprite', 'sound'),

    range_type: $ => seq($.bound, '..', $.bound),

    bound: $ => seq(optional('-'), choice($.int, $._symbol)),

    cap: $ => seq('cap', choice($.int, $._symbol)),

    key: $ => seq('key', '(', sep1($.name, ','), ')'),

    sprite_decl: $ => seq(
      'sprite', field('name', $.name), '=', 'art', repeat1($.string), '.',
    ),

    sound_decl: $ => seq(
      'sound', field('name', $.name), '=', '[', sep1($.note, ','), ']', '.',
    ),

    // A pitch in Hz, or a note, rest or drum in quotes: 'C', '-', 'F#1', 'kick'.
    note: $ => seq(field('pitch', choice($.int, $.char, $.note_name)), ':', $.int),

    fps_decl: $ => seq('fps', $.int, '.'),

    phases_decl: $ => seq('phases', sep1($.name, ','), '.'),

    // Phase blocks and rules

    phase_block: $ => seq(
      field('name', $.name), ':',
      optional($.flags),
      repeat($.rule),
    ),

    flags: $ => seq(sep1($.name, ','), '.'),

    rule: $ => seq(
      optional(seq(field('name', $.name), '@')),
      sep1(choice($.head, $.clear_head), ','),
      '=>',
      optional(seq($.guard, '|')),
      optional($.body),
      '.',
    ),

    head: $ => seq(optional(field('removed', '-')), $.pattern),

    clear_head: $ => seq('-', 'all', '{', sep1($.name, ','), '}'),

    pattern: $ => seq(
      field('name', $.name),
      optional(args(choice($.var, $.wildcard, $.int, $.negative, $.boolean, $._symbol))),
    ),

    negative: $ => seq('-', $.int),

    guard: $ => sep1($._condition, ','),

    body: $ => choice('true', sep1(choice($.item, $.grid, $.list), ',')),

    // An insertion or an action. `sound` is a keyword that is also the
    // name of the sound action.
    item: $ => seq(
      field('name', choice($.name, 'sound')),
      optional(args(choice($._expression, $.string))),
    ),

    grid: $ => seq('grid', $.legends, repeat1($.string)),

    list: $ => seq('list', $.legends, $.string),

    legends: $ => seq('{', sep1($.legend, ','), '}'),

    legend: $ => seq($.char, '->', $.name),

    // Conditions and expressions

    _condition: $ => choice($.let, $._expression),

    let: $ => seq(field('name', $.var), '=', field('value', $._expression)),

    _expression: $ => choice(
      $.binary,
      $.not,
      $.unary,
      $.int,
      $.boolean,
      $.var,
      $._symbol,
      $.call,
      $.count,
      $.group,
    ),

    binary: $ => choice(
      prec.left(PREC.or, seq($._expression, 'or', $._expression)),
      prec.left(PREC.compare, seq($._expression,
        choice('==', '!=', '<', '<=', '>', '>='), $._expression)),
      prec.left(PREC.add, seq($._expression, choice('+', '-'), $._expression)),
      prec.left(PREC.multiply, seq($._expression, choice('*', '/', '%'), $._expression)),
    ),

    not: $ => prec(PREC.not, seq('not', $._expression)),

    unary: $ => prec(PREC.negate, seq('-', $._expression)),

    // A function call or a query, depending on what the name is.
    call: $ => seq(field('name', $.name), args(choice($._expression, $.wildcard))),

    count: $ => seq('count', '(', sep1($._condition, ','), ')'),

    group: $ => seq('(', sep1($._condition, ','), ')'),

    // A bare name used as a value: a constant, an enum value, a sprite or
    // sound, a built-in value such as `frame`, or a query of a type with
    // no fields. Only the compiler knows which.
    _symbol: $ => alias($.name, $.symbol),

    // Tokens

    boolean: _ => choice('true', 'false'),

    name: _ => /[a-z][A-Za-z0-9_]*/,

    var: _ => /[A-Z][A-Za-z0-9_]*/,

    wildcard: _ => '_',

    int: _ => token(choice(/0x[0-9A-Fa-f]+/, /0b[01]+/, /[0-9]+/)),

    char: _ => token(seq("'", choice(/[^'\\\n]/, "''", /\\[^\n]+?/), "'")),

    // Two or more characters in single quotes: a note name in a sound.
    note_name: _ => token(seq("'", /[^'\\\n][^'\\\n]+/, "'")),

    string: _ => token(seq('"', repeat(choice(/[^"\\\n]/, '""', /\\[^\n]/)), '"')),

    comment: _ => token(seq('#', /.*/)),
  },
});
