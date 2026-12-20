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

.PHONY: all setup test golden-update difftest device dist clean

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

# The semantic corner tests (tests/diff/corners) already run in `make test`
# as interpreter goldens. From M5 on, this compares the interpreter with
# the headless C build.
difftest:
	@echo "difftest: the C side comes with codegen (M5); corner tests run in make test."

# Compile every hand-written sketch for the device.
# From M5 on, this also builds and compiles every examples/*.rboy.
device:
	@set -e; for ino in $(DEVICE_SKETCHES); do \
	  dir=$$(dirname $$ino); name=$$(basename $$dir); \
	  echo "== $$name"; \
	  arduino-cli compile --fqbn $(FQBN) --warnings default \
	    --build-path $(CURDIR)/$(OUT)/build/$$name \
	    --output-dir $(OUT)/device/$$name $$dir; \
	done

dist:
	$(SWIPL) -o ruleboy -c compiler/ruleboy.pl

clean:
	rm -rf $(OUT) ruleboy
