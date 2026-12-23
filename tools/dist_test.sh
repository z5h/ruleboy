#!/bin/sh
# Checks that the standalone compiler (make dist) needs nothing from the
# repository: builds one from a copy of the sources, deletes the copy,
# then runs every command on every example with it and with the compiler
# run from the sources. Their output, sketch folders and web pages must
# be the same. Used by `make dist`.

set -eu
cd "$(dirname "$0")/.."
SWIPL=${SWIPL:-swipl}
T=.tmp/dist-test

rm -rf "$T"
mkdir -p "$T/src/.arduino/libraries/Arduboy2/src" "$T/play/dev" "$T/play/dist"
cp -R compiler interp runtime tools Makefile "$T/src/"
cp .arduino/libraries/Arduboy2/LICENSE.txt "$T/src/.arduino/libraries/Arduboy2/"
cp .arduino/libraries/Arduboy2/src/Arduboy2Data.cpp "$T/src/.arduino/libraries/Arduboy2/src/"
make -s -C "$T/src" ruleboy SWIPL="$SWIPL" >/dev/null 2>&1 || {
    echo "dist test: building the compiler from a copy failed"; exit 1; }
mv "$T/src/ruleboy" "$T/ruleboy"
rm -rf "$T/src"

DEV="$SWIPL $(pwd)/compiler/ruleboy.pl"
bad=0
cd "$T/play"

# Runs a command both ways, each in its own folder; stdout and stderr
# must match.
same() {
    (cd dev && $DEV "$@") >dev.out 2>&1 || true
    (cd dist && ../../ruleboy "$@") >dist.out 2>&1 || true
    if ! cmp -s dev.out dist.out; then
        echo "dist test: \`$*\` differs:"
        diff dev.out dist.out | head -10
        bad=1
    fi
}

for src in ../../../examples/*.rboy; do
    cp "$src" dev/
    cp "$src" dist/
    f=$(basename "$src")
    same check "$f"
    same report "$f"
    same interp "$f" --seed 7 --frames 200
    same web "$f"
done
if ! diff -r dev dist >/dev/null; then
    echo "dist test: the sketch folders or web pages differ:"
    diff -r dev dist | head -10
    bad=1
fi

../ruleboy >usage.out 2>&1 || true
if ! grep -q "^Usage: ruleboy COMMAND" usage.out; then
    echo "dist test: the usage text does not name \`ruleboy\`:"
    head -3 usage.out
    bad=1
fi

if [ "$bad" -eq 0 ]; then
    echo "dist test: the standalone compiler matches the sources on every example."
fi
exit "$bad"
