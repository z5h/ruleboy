# Ruleboy build targets. See docs/implementation.md, "Toolchain and commands".

SWIPL ?= swipl
FQBN  ?= arduino:avr:leonardo
OUT   ?= out

# Keep Arduino libraries inside the project so the build is reproducible
# and needs nothing installed in the user's sketchbook.
export ARDUINO_DIRECTORIES_USER := $(CURDIR)/.arduino

ARDUINO_LIBS := Arduboy2@6.0.0 ArduboyTones@1.0.3

# Hand-written sketches that must always build: the M0 smoke test, and the
# tutorial game written natively in C++ for comparison.
DEVICE_SKETCHES := $(wildcard tests/device/*/*.ino) \
                   docs/tutorial/star_catch_native/star_catch_native.ino

.PHONY: all setup test golden-update difftest device grammar ruleboy dist site clean

all: test

setup:
	arduino-cli core update-index
	arduino-cli core install arduino:avr
	arduino-cli lib install $(ARDUINO_LIBS)

test:
	$(SWIPL) -q tests/run_unit.pl
	$(SWIPL) -q tests/run_golden.pl
	$(SWIPL) -q tests/run_docs.pl

# Rewrites every .expected file. Review the git diff by hand before committing.
golden-update:
	$(SWIPL) -q tests/run_golden.pl --update

# Interpreter vs headless C build (tools/difftest.pl): the semantic
# corners with their scripts, plus tests/diff/*.rboy and examples/*.rboy
# with 20 random scripts of 600 frames each. First the host tests of
# runtime code (tests/runtime/*.c). Needs cc and c++.
RUNTIME_TESTS := $(wildcard tests/runtime/*.c)

difftest:
	@mkdir -p $(OUT)/runtime-tests
	@set -e; for t in $(RUNTIME_TESTS); do \
	  bin=$(OUT)/runtime-tests/$$(basename $$t .c); \
	  cc -std=c99 -Wall -Wextra -O1 -o $$bin $$t; \
	  $$bin; \
	done
	$(SWIPL) -q tools/difftest.pl

# Compile every hand-written sketch and every example for the device.
# Each example is built into $(OUT)/NAME/ first; the .hex files land in
# $(OUT)/device/NAME/ and load directly into Ardens.
EXAMPLES := $(wildcard examples/*.rboy)

device:
	@set -e; for ino in $(DEVICE_SKETCHES); do \
	  dir=$$(dirname $$ino); name=$$(basename $$dir); \
	  echo "== $$name"; \
	  arduino-cli compile --fqbn $(FQBN) --warnings default \
	    --build-path $(CURDIR)/$(OUT)/arduino-work/$$name \
	    --output-dir $(OUT)/device/$$name $$dir; \
	done
	@set -e; for src in $(EXAMPLES); do \
	  name=$$(basename $$src .rboy); \
	  echo "== $$name"; \
	  $(SWIPL) compiler/ruleboy.pl build $$src -o $(OUT); \
	  arduino-cli compile --fqbn $(FQBN) --warnings default \
	    --build-path $(CURDIR)/$(OUT)/arduino-work/$$name \
	    --output-dir $(OUT)/device/$$name $(OUT)/$$name; \
	done

# Regenerate the tree-sitter grammar's parser (editors/tree-sitter-ruleboy),
# run its corpus and highlight tests, and parse every .rboy file the
# compiler accepts. Needs the tree-sitter CLI; skipped without it.
grammar:
	SWIPL=$(SWIPL) tools/grammar_test.sh

# The standalone compiler: one file, `ruleboy`, that needs only SWI-Prolog
# installed (it runs the `swipl` on the PATH, or $SWIPL). It carries the
# runtime files and Arduboy2's font (compiler/embedded.pl), so make setup
# must have run. `dist` also checks that it needs nothing else from this
# repository (tools/dist_test.sh).
ARDUBOY2_FONT := .arduino/libraries/Arduboy2/src/Arduboy2Data.cpp

ruleboy:
	@test -f $(ARDUBOY2_FONT) || { \
	  echo "Run make setup first: the compiler carries Arduboy2's font."; exit 1; }
	$(SWIPL) -o ruleboy -c compiler/ruleboy.pl
	$(SWIPL) tools/dist_header.pl ruleboy

dist: ruleboy
	SWIPL=$(SWIPL) tools/dist_test.sh

# The website's playable game (site/, published by GitHub Pages): tutorial
# step 5, built as star_catch so the page is titled after the game. The
# page is committed, so rerun this when step 5 or the runtime changes.
site:
	@mkdir -p $(OUT)/site site/play
	cp docs/tutorial/step5.rboy $(OUT)/site/star_catch.rboy
	$(SWIPL) compiler/ruleboy.pl web $(OUT)/site/star_catch.rboy -o $(OUT)/site
	cp $(OUT)/site/star_catch/star_catch.html site/play/star_catch.html

clean:
	rm -rf $(OUT) ruleboy
