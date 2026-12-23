#!/bin/sh
# Checks the tree-sitter grammar (editors/tree-sitter-ruleboy) against the
# compiler: every .rboy file that `ruleboy check` accepts must parse
# without errors in tree-sitter too, and so must most files that only get
# through `ruleboy parse`. Also regenerates the parser and
# runs the grammar's own corpus tests. Used by `make grammar`.
#
# Needs the tree-sitter CLI and a C compiler; skips with a notice without
# the CLI.

set -u
cd "$(dirname "$0")/.."
SWIPL=${SWIPL:-swipl}
GRAMMAR=editors/tree-sitter-ruleboy

if ! command -v tree-sitter >/dev/null 2>&1; then
    echo "grammar: tree-sitter not found, skipped (brew install tree-sitter-cli)"
    exit 0
fi

(cd "$GRAMMAR" && tree-sitter generate) || exit 1
(cd "$GRAMMAR" && tree-sitter test) || exit 1

ok=0
bad=0
rejected=0
for f in examples/*.rboy docs/tutorial/*.rboy tests/*/*.rboy tests/*/*/*.rboy; do
    [ -f "$f" ] || continue
    "$SWIPL" compiler/ruleboy.pl parse "$f" >/dev/null 2>&1 || continue
    if out=$(cd "$GRAMMAR" && tree-sitter parse -q "../../$f" 2>/dev/null); then
        ok=$((ok + 1))
    elif ! "$SWIPL" compiler/ruleboy.pl check "$f" >/dev/null 2>&1; then
        # The compiler's parser accepts more than the spec's grammar so
        # that the checker can explain the mistake (a rule with no heads,
        # a string in a guard). Tree-sitter may reject those files.
        rejected=$((rejected + 1))
    else
        bad=$((bad + 1))
        echo "grammar: tree-sitter fails on $f"
        echo "$out" | sed 's/^/  /'
    fi
done

echo "grammar: $ok files parse, $bad fail ($rejected rejected by both)."
[ "$bad" -eq 0 ]
