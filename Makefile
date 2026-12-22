# Ruleboy build targets. See docs/implementation.md, "Toolchain and commands".

SWIPL ?= swipl
FQBN  ?= arduino:avr:leonardo
OUT   ?= out

# Keep Arduino libraries inside the project so the build is reproducible
# and needs nothing installed in the user's sketchbook.
export ARDUINO_DIRECTORIES_USER := $(CURDIR)/.arduino

ARDUINO_LIBS := Arduboy2@6.0.0 ArduboyTones@1.0.3

# Hand-written sketches that must always build (M0 smoke test).
DEVICE_SKETCHES := $(wildcard tests/device/*/*.ino)

.PHONY: all setup test golden-update difftest device grammar dist clean

all: test

setup:
	arduino-cli core update-index
	arduino-cli core install arduino:avr
	arduino-cli lib install $(ARDUINO_LIBS)

test:
	$(SWIPL) -q tests/run_unit.pl
	$(SWIPL) -q tests/run_golden.pl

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
	    --build-path $(CURDIR)/$(OUT)/build/$$name \
	    --output-dir $(OUT)/device/$$name $$dir; \
	done
	@set -e; for src in $(EXAMPLES); do \
	  name=$$(basename $$src .rboy); \
	  echo "== $$name"; \
	  $(SWIPL) compiler/ruleboy.pl build $$src -o $(OUT); \
	  arduino-cli compile --fqbn $(FQBN) --warnings default \
	    --build-path $(CURDIR)/$(OUT)/build/$$name \
	    --output-dir $(OUT)/device/$$name $(OUT)/$$name; \
	done

# Regenerate the tree-sitter grammar's parser (editors/tree-sitter-ruleboy),
# run its corpus and highlight tests, and parse every .rboy file the
# compiler accepts. Needs the tree-sitter CLI; skipped without it.
grammar:
	SWIPL=$(SWIPL) tools/grammar_test.sh

dist:
	$(SWIPL) -o ruleboy -c compiler/ruleboy.pl

clean:
	rm -rf $(OUT) ruleboy
