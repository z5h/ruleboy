# Ruleboy

A rule language for Arduboy games, compiled by SWI-Prolog to C++.

## Sources of truth
- docs/spec.md defines the language. docs/implementation.md defines the build.
- docs/spec.md is written for a smart teenager: plain words, terms explained
  or in its Glossary, but every rule exact. Keep that voice when editing it.
- docs/getting-started.md, docs/commands.md, README.md and
  docs/project-layout.md describe the same things for other readers; a
  language, command or layout change updates them too. The tutorial's code
  blocks are excerpts of docs/tutorial/*.rboy, and tests/run_docs.pl (in
  make test) checks they still match, and that each step's section shows
  every line its step adds.
- If the spec is ambiguous or seems wrong, stop and ask. Do not guess;
  record the question under "Open questions" in docs/spec.md.

## Commands
- make setup      AVR core + Arduboy libraries into .arduino/ (once)
- make test       unit + golden tests (run before every commit)
- make difftest   interpreter vs generated C (headless, and wasm under node)
- make device     arduino-cli compile of all examples
- make grammar    tree-sitter grammar: regenerate, test, parse every .rboy
- make dist       standalone compiler ./ruleboy (needs make setup), tested
                  against the sources
- make golden-update  rewrite .expected files; review the diff by hand
- make site       site/play/star_catch.html from tutorial step 5 (committed;
                  rerun when step 5 or runtime/web_runner.html changes)
- swipl compiler/ruleboy.pl <check|report|build|web|run|hex|upload|interp> file.rboy
- swipl compiler/ruleboy.pl upload file.rboy [--port P]   onto the Arduboy
  (uses the pinned libraries in .arduino/ unless ARDUINO_DIRECTORIES_USER
  is set)
- swipl compiler/ruleboy.pl web file.rboy   web runner page out/NAME/NAME.html
- swipl compiler/ruleboy.pl interp file.rboy --inputs s.txt [--seed N] [--frames N]
- swipl compiler/ruleboy.pl parse file.rboy [--pos]   AST dump (golden tests)
- swipl compiler/ruleboy.pl build file.rboy [-o out]   sketch folder out/NAME/
- swipl tools/difftest.pl [file.rboy ...]   difftest, or 20 random scripts per file

## Rules
- interp/ must not import compiler/ir.pl or compiler/codegen.pl.
  It may use the front end (lexer, parser, ast, resolve, check, arith,
  messages) and layout.pl only.
- Generated C: fixed arrays, nested loops, no malloc, no C++ STL.
- All user-facing text lives in compiler/messages.pl. One plain sentence a
  child can act on, with file:line:col.
- Every bug fix adds a test: a golden test for compiler bugs, a semantic
  corner test for runtime differences.
- Corner tests (tests/diff/corners) have dumps written by hand from the
  spec. Never fix one by running golden-update: if the interpreter
  disagrees, find out which side is wrong.
- Keep the dump format stable; change it only together with both producers.
- A syntax change also updates editors/tree-sitter-ruleboy/grammar.js (and
  its highlights.scm), then `make grammar`, which commits a regenerated
  src/parser.c.
- The front end (lexer, parser, resolve, check) will also serve a future
  language server and formatter (docs/implementation.md, Open decisions).
  Keep it pure, keep positions on every node, and don't bake in
  CLI-only assumptions.
- No yall lambdas (`[X]>>Goal`) anywhere: their variable sharing depends on
  whether they were expanded at load time, which has caused real bugs.
  Use a small named helper predicate with maplist/foldl/include.
- Prolog style: no global mutable state (no assert/retract) in compiler
  passes; thread state through arguments. Errors are collected, not thrown,
  after parsing.
