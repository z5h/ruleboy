# tree-sitter-ruleboy

A tree-sitter grammar and highlight queries for Ruleboy (`.rboy`), for
Helix and editors derived from it, such as mitos.

The grammar follows the EBNF in `docs/spec.md`. It is for highlighting
and navigation only: the compiler's parser is the definition. `make
grammar` (from the repository root) regenerates `src/parser.c`, runs the
tests in `test/`, and checks that every `.rboy` file the compiler accepts
parses here without errors.

## Helix

These steps are for Helix; a fork that keeps Helix's layout uses its own
config folder and command name instead of `~/.config/helix` and `hx`.

1. Add the language to `~/.config/helix/languages.toml`, with the path of
   this folder:

   ```toml
   [[language]]
   name = "ruleboy"
   scope = "source.ruleboy"
   file-types = ["rboy"]
   comment-tokens = ["#"]
   indent = { tab-width = 2, unit = "  " }

   [[grammar]]
   name = "ruleboy"
   source = { path = "/path/to/ruleboy/editors/tree-sitter-ruleboy" }
   ```

2. Build the grammar: `hx --grammar build`.

3. Copy (or link) the queries:

   ```sh
   mkdir -p ~/.config/helix/runtime/queries/ruleboy
   ln -s /path/to/ruleboy/editors/tree-sitter-ruleboy/queries/highlights.scm \
         ~/.config/helix/runtime/queries/ruleboy/
   ```

4. Check with `hx --health ruleboy`.

After a grammar change, run `hx --grammar build` again.

## What the colours mean

Without the compiler's symbol table, names are coloured by where they
stand:

| Scope | Names |
| --- | --- |
| `namespace` | phases |
| `label` | rule names (`name @`) |
| `type` | fact types: declared, matched, queried, inserted, cleared; enums |
| `function.builtin` | built-in actions and functions (`draw`, `sound`, `abs`, `every`, …) |
| `variable.builtin` | `frame`, `width`, `height`, and `_` |
| `constant` | other bare names: constants, enum values, sprites, sounds |
| `variable.other.member` | fields |
| `variable` | variables |

A bare name in a guard can also be a query of a type with no fields
(`got_coin`); it is coloured as a constant. The web runner, which the
compiler highlights itself, colours names by what they really are.

No two patterns in `highlights.scm` match the same node, because editors
disagree about which one wins. Keep it that way when editing it.
